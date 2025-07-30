/*
 * tailscale-route-guard — Lightweight Darwin network_change route watchdog
 *
 * Listens for com.apple.system.config.network_change (e.g. Shadowrocket VPN
 * toggling or WiFi/Cellular handover), finds the active Tailscale utun
 * interface (100.64.0.0/10), and verifies/restores the 100.64.0.0/10 (and
 * fd7a:115c:a1e0::/48 if present) kernel routes.
 *
 * Designed for minimal overhead (~0% idle CPU, <1 MB RSS, zero polling).
 */

#include <arpa/inet.h>
#include <dispatch/dispatch.h>
#include <errno.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netinet/in.h>
#include <notify.h>
#include <signal.h>
#include <spawn.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

extern char **environ;

static const char *g_route_bin = "route";
static dispatch_queue_t g_queue = NULL;
static dispatch_source_t g_debounce_timer = NULL;

typedef enum {
    ROUTE_STATUS_NO_UTUN = 0,
    ROUTE_STATUS_HEALTHY,
    ROUTE_STATUS_REPAIRED,
    ROUTE_STATUS_FAILED,
    ROUTE_STATUS_SKIPPED,
} route_status_t;

typedef struct {
    char utun[IFNAMSIZ];
    route_status_t v4;
    route_status_t v6;
    bool ok;
} repair_result_t;

static const char *route_status_str(route_status_t st) {
    switch (st) {
        case ROUTE_STATUS_HEALTHY:  return "healthy";
        case ROUTE_STATUS_REPAIRED: return "repaired";
        case ROUTE_STATUS_FAILED:   return "failed";
        case ROUTE_STATUS_SKIPPED:  return "skipped";
        case ROUTE_STATUS_NO_UTUN:
        default:                    return "no_utun";
    }
}

static void log_guard(const char *fmt, ...) {
    time_t now = time(NULL);
    struct tm tm_now;
    char ts[32] = "0000/00/00 00:00:00";
    if (localtime_r(&now, &tm_now) != NULL) {
        strftime(ts, sizeof(ts), "%Y/%m/%d %H:%M:%S", &tm_now);
    }
    fprintf(stderr, "%s [route-guard] ", ts);
    va_list ap;
    va_start(ap, fmt);
    vfprintf(stderr, fmt, ap);
    va_end(ap);
    fputc('\n', stderr);
}

typedef struct {
    char ifname[IFNAMSIZ];
    bool has_ipv4;
    bool has_ipv6_ula;
} ts_utun_t;

static bool is_cgnat_v4(uint32_t host_addr) {
    /* 100.64.0.0/10 -> 0x64400000 .. 0x647FFFFF */
    return (host_addr & 0xFFC00000u) == 0x64400000u;
}

static bool is_ts_ula_v6(const struct in6_addr *a) {
    /* fd7a:115c:a1e0::/48 */
    static const uint8_t prefix[6] = {0xfd, 0x7a, 0x11, 0x5c, 0xa1, 0xe0};
    return memcmp(a->s6_addr, prefix, sizeof(prefix)) == 0;
}

static bool find_tailscale_utun(ts_utun_t *out) {
    memset(out, 0, sizeof(*out));
    struct ifaddrs *ifap = NULL;
    if (getifaddrs(&ifap) != 0) {
        return false;
    }

    /* First pass: locate a UP utun* with a 100.64.0.0/10 IPv4 address */
    for (struct ifaddrs *ifa = ifap; ifa != NULL; ifa = ifa->ifa_next) {
        if (!ifa->ifa_name || !ifa->ifa_addr) continue;
        if (!(ifa->ifa_flags & IFF_UP)) continue;
        if (strncmp(ifa->ifa_name, "utun", 4) != 0) continue;
        if (ifa->ifa_addr->sa_family == AF_INET) {
            const struct sockaddr_in *sin = (const struct sockaddr_in *)ifa->ifa_addr;
            uint32_t host_ip = ntohl(sin->sin_addr.s_addr);
            if (is_cgnat_v4(host_ip)) {
                strlcpy(out->ifname, ifa->ifa_name, sizeof(out->ifname));
                out->has_ipv4 = true;
                break;
            }
        }
    }

    /* Second pass: check if the same utun also has Tailscale IPv6 ULA */
    if (out->has_ipv4) {
        for (struct ifaddrs *ifa = ifap; ifa != NULL; ifa = ifa->ifa_next) {
            if (!ifa->ifa_name || !ifa->ifa_addr) continue;
            if (strcmp(ifa->ifa_name, out->ifname) != 0) continue;
            if (ifa->ifa_addr->sa_family == AF_INET6) {
                const struct sockaddr_in6 *sin6 = (const struct sockaddr_in6 *)ifa->ifa_addr;
                if (is_ts_ula_v6(&sin6->sin6_addr)) {
                    out->has_ipv6_ula = true;
                    break;
                }
            }
        }
    }

    freeifaddrs(ifap);
    return out->has_ipv4;
}

static int run_route(char *const argv[]) {
    pid_t pid = 0;
    int rc = posix_spawnp(&pid, g_route_bin, NULL, NULL, argv, environ);
    if (rc != 0) {
        log_guard("posix_spawnp(%s) failed: %s", g_route_bin, strerror(rc));
        return -1;
    }
    int status = 0;
    while (waitpid(pid, &status, 0) < 0) {
        if (errno != EINTR) return -1;
    }
    return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}

/* Query `route -n get <family_flag> <probe_ip>` and check if interface matches expected_if. */
static bool route_points_to_iface(const char *family_flag, const char *probe_ip, const char *expected_if) {
    int pipefd[2];
    if (pipe(pipefd) != 0) return false;

    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_addclose(&actions, pipefd[0]);
    posix_spawn_file_actions_adddup2(&actions, pipefd[1], STDOUT_FILENO);
    posix_spawn_file_actions_adddup2(&actions, pipefd[1], STDERR_FILENO);
    posix_spawn_file_actions_addclose(&actions, pipefd[1]);

    char *argv[] = {
        (char *)g_route_bin, "-n", "get", (char *)family_flag, (char *)probe_ip, NULL
    };

    pid_t pid = 0;
    int rc = posix_spawnp(&pid, g_route_bin, &actions, NULL, argv, environ);
    posix_spawn_file_actions_destroy(&actions);
    close(pipefd[1]);

    if (rc != 0) {
        close(pipefd[0]);
        return false;
    }

    char buf[2048];
    size_t total = 0;
    while (total + 1 < sizeof(buf)) {
        ssize_t n = read(pipefd[0], buf + total, sizeof(buf) - 1 - total);
        if (n < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (n == 0) break;
        total += (size_t)n;
    }
    buf[total] = '\0';
    close(pipefd[0]);

    int status = 0;
    while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {}
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) {
        return false;
    }

    /* Look for line "interface: <ifname>" */
    char needle[IFNAMSIZ + 16];
    snprintf(needle, sizeof(needle), "interface: %s", expected_if);
    const char *p = strstr(buf, needle);
    if (!p) return false;
    char next = p[strlen(needle)];
    return next == '\0' || next == '\n' || next == '\r' || next == ' ';
}

static route_status_t ensure_route(const char *family_flag, const char *cidr, const char *probe_ip, const char *ifname) {
    if (route_points_to_iface(family_flag, probe_ip, ifname)) {
        return ROUTE_STATUS_HEALTHY;
    }

    log_guard("route %s missing or drifted; restoring via %s", cidr, ifname);
    char *del_argv[] = {
        (char *)g_route_bin, "-q", "-n", "delete", (char *)family_flag, (char *)cidr, NULL
    };
    (void)run_route(del_argv);

    char *add_argv[] = {
        (char *)g_route_bin, "-q", "-n", "add", (char *)family_flag, (char *)cidr, "-iface", (char *)ifname, NULL
    };
    int rc = run_route(add_argv);
    if (rc == 0) {
        log_guard("restored %s -> %s", cidr, ifname);
        return ROUTE_STATUS_REPAIRED;
    }
    log_guard("failed to restore %s -> %s (rc=%d)", cidr, ifname, rc);
    return ROUTE_STATUS_FAILED;
}

static repair_result_t check_and_repair(void) {
    repair_result_t res;
    memset(&res, 0, sizeof(res));
    res.v4 = ROUTE_STATUS_NO_UTUN;
    res.v6 = ROUTE_STATUS_NO_UTUN;
    res.ok = false;

    ts_utun_t utun;
    if (!find_tailscale_utun(&utun)) {
        return res;
    }

    strlcpy(res.utun, utun.ifname, sizeof(res.utun));
    res.v4 = ensure_route("-inet", "100.64.0.0/10", "100.64.0.1", utun.ifname);
    if (utun.has_ipv6_ula) {
        res.v6 = ensure_route("-inet6", "fd7a:115c:a1e0::/48", "fd7a:115c:a1e0::1", utun.ifname);
    } else {
        res.v6 = ROUTE_STATUS_SKIPPED;
    }

    bool v4_ok = (res.v4 == ROUTE_STATUS_HEALTHY || res.v4 == ROUTE_STATUS_REPAIRED);
    bool v6_ok = (!utun.has_ipv6_ula || res.v6 == ROUTE_STATUS_HEALTHY || res.v6 == ROUTE_STATUS_REPAIRED);
    res.ok = v4_ok && v6_ok;
    return res;
}

static void schedule_check(uint64_t delay_ms) {
    if (!g_debounce_timer) return;
    dispatch_source_set_timer(
        g_debounce_timer,
        dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay_ms * NSEC_PER_MSEC)),
        DISPATCH_TIME_FOREVER,
        50 * NSEC_PER_MSEC
    );
}

static void print_usage(FILE *fp, const char *prog) {
    fprintf(fp, "Usage: %s [--once] [--json] [--route-bin /path/to/route]\n", prog);
}

int main(int argc, char **argv) {
    bool once = false;
    bool json_mode = false;
    const char *env_route = getenv("ROUTE_BIN");
    if (env_route && env_route[0] != '\0') {
        g_route_bin = env_route;
    }

    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--once") == 0) {
            once = true;
        } else if (strcmp(argv[i], "--json") == 0) {
            json_mode = true;
        } else if (strcmp(argv[i], "--route-bin") == 0) {
            if (i + 1 >= argc || argv[i + 1][0] == '\0') {
                fprintf(stderr, "missing value for --route-bin\n");
                print_usage(stderr, argv[0]);
                return 2;
            }
            g_route_bin = argv[++i];
        } else if (strcmp(argv[i], "--help") == 0 || strcmp(argv[i], "-h") == 0) {
            print_usage(stdout, argv[0]);
            return 0;
        } else {
            fprintf(stderr, "unknown option: %s\n", argv[i]);
            print_usage(stderr, argv[0]);
            return 2;
        }
    }

    if (once) {
        repair_result_t res = check_and_repair();
        if (json_mode) {
            if (res.utun[0] != '\0') {
                printf("{\"utun\":\"%s\",\"v4\":\"%s\",\"v6\":\"%s\",\"ok\":%s}\n",
                       res.utun,
                       route_status_str(res.v4),
                       route_status_str(res.v6),
                       res.ok ? "true" : "false");
            } else {
                printf("{\"utun\":null,\"v4\":\"%s\",\"v6\":\"%s\",\"ok\":%s}\n",
                       route_status_str(res.v4),
                       route_status_str(res.v6),
                       res.ok ? "true" : "false");
            }
        }
        return res.ok ? 0 : 1;
    }

    setvbuf(stderr, NULL, _IOLBF, 0);
    g_queue = dispatch_queue_create("com.starmoor.tailscale-ios.route-guard", DISPATCH_QUEUE_SERIAL);

    g_debounce_timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, g_queue);
    if (!g_debounce_timer) {
        log_guard("failed to create debounce timer");
        return 1;
    }
    dispatch_source_set_timer(g_debounce_timer, DISPATCH_TIME_FOREVER, DISPATCH_TIME_FOREVER, 50 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(g_debounce_timer, ^{
        (void)check_and_repair();
    });
    dispatch_resume(g_debounce_timer);

    int token = 0;
    uint32_t status = notify_register_dispatch(
        "com.apple.system.config.network_change",
        &token,
        g_queue,
        ^(int t) {
            (void)t;
            schedule_check(600);
        }
    );
    if (status != NOTIFY_STATUS_OK) {
        log_guard("notify_register_dispatch failed: %u", status);
        return 1;
    }

    /* Handle SIGUSR1 to trigger an immediate check */
    signal(SIGUSR1, SIG_IGN);
    dispatch_source_t sigusr1 = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGUSR1, 0, g_queue);
    dispatch_source_set_event_handler(sigusr1, ^{
        (void)check_and_repair();
    });
    dispatch_resume(sigusr1);

    /* Run an initial check shortly after startup */
    schedule_check(1000);
    log_guard("watching com.apple.system.config.network_change (route=%s)", g_route_bin);

    dispatch_main();
    return 0;
}
