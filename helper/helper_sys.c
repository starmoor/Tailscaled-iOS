#include "helper_common.h"

#include <errno.h>
#include <fcntl.h>
#include <mach/mach_time.h>
#include <mach-o/dyld.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

extern int proc_pid_rusage(int pid, int flavor, rusage_info_t *buffer);

static const char *kDaemonLabel = "com.starmoor.tailscale-ios";

/* Resolve jailbreak root (<jbroot> or /var/jb or "") from our own executable path:
 * <root>/usr/libexec/tailscale-ios/taildesk-helper -> <root>
 */
int resolve_jbroot(char *out, size_t out_size) {
    char raw[PATH_MAX];
    uint32_t sz = sizeof(raw);
    if (_NSGetExecutablePath(raw, &sz) != 0) {
        return -1;
    }
    char real[PATH_MAX];
    if (!realpath(raw, real)) {
        strncpy(real, raw, sizeof(real) - 1);
        real[sizeof(real) - 1] = '\0';
    }
    /* Strip 4 components: /usr/libexec/tailscale-ios/taildesk-helper */
    for (int i = 0; i < 4; i++) {
        char *slash = strrchr(real, '/');
        if (!slash) {
            out[0] = '\0';
            return 0;
        }
        *slash = '\0';
    }
    if (strcmp(real, "/") == 0) {
        out[0] = '\0';
    } else {
        snprintf(out, out_size, "%s", real);
    }
    return 0;
}

static int run_cmd(const char *path, char *const argv[]) {
    pid_t pid = fork();
    if (pid < 0) {
        perror("fork");
        return 127;
    }
    if (pid == 0) {
        execv(path, argv);
        perror("execv");
        _exit(127);
    }
    int status = 0;
    while (waitpid(pid, &status, 0) < 0) {
        if (errno != EINTR) return 127;
    }
    if (WIFEXITED(status)) return WEXITSTATUS(status);
    return 128;
}

static const char *find_launchctl(char *buf, size_t bufsz) {
    snprintf(buf, bufsz, "%s/usr/bin/launchctl", g_jbroot);
    if (access(buf, X_OK) == 0) return buf;
    if (access("/bin/launchctl", X_OK) == 0) return "/bin/launchctl";
    if (access("/usr/bin/launchctl", X_OK) == 0) return "/usr/bin/launchctl";
    return "/bin/launchctl";
}

int cmd_daemon(const char *action) {
    char lctl_buf[PATH_MAX];
    const char *lctl = find_launchctl(lctl_buf, sizeof(lctl_buf));

    char plist[PATH_MAX];
    snprintf(plist, sizeof(plist), "%s/Library/LaunchDaemons/%s.plist", g_jbroot, kDaemonLabel);
    if (access(plist, R_OK) != 0) {
        snprintf(plist, sizeof(plist), "/Library/LaunchDaemons/%s.plist", kDaemonLabel);
    }

    char target[128];
    snprintf(target, sizeof(target), "system/%s", kDaemonLabel);

    if (strcmp(action, "start") == 0) {
        char *a1[] = {(char *)lctl, "bootstrap", "system", plist, NULL};
        int rc = run_cmd(lctl, a1);
        if (rc != 0) {
            char *a2[] = {(char *)lctl, "kickstart", "-k", target, NULL};
            rc = run_cmd(lctl, a2);
        }
        return rc;
    }
    if (strcmp(action, "stop") == 0) {
        char *a1[] = {(char *)lctl, "bootout", target, NULL};
        int rc = run_cmd(lctl, a1);
        if (rc != 0) {
            char *a2[] = {(char *)lctl, "bootout", "system", plist, NULL};
            run_cmd(lctl, a2);
        }
        return 0;
    }
    if (strcmp(action, "restart") == 0) {
        char *a1[] = {(char *)lctl, "kickstart", "-k", target, NULL};
        int rc = run_cmd(lctl, a1);
        if (rc != 0) {
            char *a2[] = {(char *)lctl, "bootout", target, NULL};
            run_cmd(lctl, a2);
            char *a3[] = {(char *)lctl, "bootstrap", "system", plist, NULL};
            rc = run_cmd(lctl, a3);
        }
        return rc;
    }
    fprintf(stderr, "unknown daemon action: %s\n", action);
    return 2;
}

int cmd_route_check(void) {
    char guard[PATH_MAX];
    snprintf(guard, sizeof(guard), "%s/usr/libexec/tailscale-ios/tailscale-route-guard", g_jbroot);

    char route_bin[PATH_MAX];
    snprintf(route_bin, sizeof(route_bin), "%s/usr/sbin/route", g_jbroot);
    if (access(route_bin, X_OK) != 0) {
        if (access("/sbin/route", X_OK) == 0) {
            snprintf(route_bin, sizeof(route_bin), "/sbin/route");
        } else {
            snprintf(route_bin, sizeof(route_bin), "/usr/sbin/route");
        }
    }
    char *argv[] = {guard, "--once", "--route-bin", route_bin, NULL};
    return run_cmd(guard, argv);
}

int read_configured_port(void) {
    char env_path[PATH_MAX];
    snprintf(env_path, sizeof(env_path), "%s/etc/tailscale-ios.env", g_jbroot);
    FILE *fp = fopen(env_path, "r");
    if (!fp) return 0;
    char line[512];
    int port = 0;
    while (fgets(line, sizeof(line), fp)) {
        char *p = line;
        while (*p == ' ' || *p == '\t') p++;
        if (strncmp(p, "export ", 7) == 0) {
            p += 7;
            while (*p == ' ' || *p == '\t') p++;
        }
        if (strncmp(p, "TAILSCALED_PORT=", 16) == 0) {
            const char *val = p + 16;
            char quote = '\0';
            if (*val == '\'' || *val == '"') {
                quote = *val++;
            }
            char *end = NULL;
            errno = 0;
            long parsed = strtol(val, &end, 10);
            if (errno == 0 && end && end != val) {
                if (quote != '\0' && *end == quote) end++;
                while (*end == ' ' || *end == '\t' || *end == '\r' || *end == '\n') end++;
                if (*end == '\0' && parsed >= 0 && parsed <= 65535) {
                    port = (int)parsed;
                }
            }
        }
    }
    fclose(fp);
    return port;
}

int cmd_set_port(const char *port_str) {
    char *end = NULL;
    errno = 0;
    long port = strtol(port_str, &end, 10);
    if (errno != 0 || !end || end == port_str || *end != '\0' ||
        (port != 0 && (port < 1024 || port > 65535))) {
        fprintf(stderr, "invalid port (must be 0 or 1024-65535)\n");
        return 2;
    }

    char etc_dir[PATH_MAX];
    snprintf(etc_dir, sizeof(etc_dir), "%s/etc", g_jbroot);
    mkdir(etc_dir, 0755);

    char env_path[PATH_MAX];
    char tmp_path[PATH_MAX];
    snprintf(env_path, sizeof(env_path), "%s/etc/tailscale-ios.env", g_jbroot);
    snprintf(tmp_path, sizeof(tmp_path), "%s/etc/.tailscale-ios.env.XXXXXX", g_jbroot);

    int tmp_fd = mkstemp(tmp_path);
    if (tmp_fd < 0) {
        perror("mkstemp");
        return 1;
    }
    FILE *out = fdopen(tmp_fd, "w");
    if (!out) {
        perror("fdopen");
        close(tmp_fd);
        unlink(tmp_path);
        return 1;
    }

    FILE *in = fopen(env_path, "r");
    bool replaced = false;
    bool needs_newline = false;
    if (in) {
        char line[512];
        while (fgets(line, sizeof(line), in)) {
            char *p = line;
            while (*p == ' ' || *p == '\t') p++;
            if (strncmp(p, "TAILSCALED_PORT=", 16) == 0 ||
                strncmp(p, "export TAILSCALED_PORT=", 23) == 0) {
                if (needs_newline) {
                    fputc('\n', out);
                }
                fprintf(out, "TAILSCALED_PORT=%ld\n", port);
                replaced = true;
                needs_newline = false;
            } else {
                fputs(line, out);
                size_t len = strlen(line);
                needs_newline = (len > 0 && line[len - 1] != '\n');
            }
        }
        fclose(in);
    }
    if (!replaced) {
        if (needs_newline) {
            fputc('\n', out);
        }
        fprintf(out, "TAILSCALED_PORT=%ld\n", port);
    }

    bool ok = !ferror(out) && fflush(out) == 0 && fsync(fileno(out)) == 0 &&
              fchmod(fileno(out), 0644) == 0;
    if (fclose(out) != 0) {
        ok = false;
    }
    if (!ok) {
        perror("write env file");
        unlink(tmp_path);
        return 1;
    }
    if (rename(tmp_path, env_path) != 0) {
        perror("rename");
        unlink(tmp_path);
        return 1;
    }
    printf("port=%ld\n", port);
    return 0;
}

static bool probe_socket_alive(const char *sock_path) {
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return false;
    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    if (strlen(sock_path) >= sizeof(addr.sun_path)) {
        close(fd);
        return false;
    }
    strcpy(addr.sun_path, sock_path);
    bool alive = (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) == 0);
    close(fd);
    return alive;
}

static uint64_t mach_ticks_to_ns(uint64_t ticks) {
    static mach_timebase_info_data_t tb = {0, 0};
    if (tb.denom == 0) mach_timebase_info(&tb);
    return (tb.denom > 0) ? (ticks * (uint64_t)tb.numer / (uint64_t)tb.denom) : ticks;
}

static void collect_proc_stats(uint64_t *ts_mem, uint64_t *ts_cpu_ns, long *ts_uptime,
                               uint64_t *guard_mem, uint64_t *guard_cpu_ns) {
    *ts_mem = 0;
    *ts_cpu_ns = 0;
    *ts_uptime = 0;
    *guard_mem = 0;
    *guard_cpu_ns = 0;

    int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0};
    size_t sz = 0;
    if (sysctl(mib, 3, NULL, &sz, NULL, 0) != 0 || sz == 0) return;
    sz += sz / 8;
    struct kinfo_proc *procs = malloc(sz);
    if (!procs) return;
    if (sysctl(mib, 3, procs, &sz, NULL, 0) != 0) {
        free(procs);
        return;
    }

    size_t count = sz / sizeof(struct kinfo_proc);
    time_t now = time(NULL);
    for (size_t i = 0; i < count; i++) {
        const char *comm = procs[i].kp_proc.p_comm;
        pid_t pid = procs[i].kp_proc.p_pid;
        if (strcmp(comm, "tailscaled") == 0) {
            struct rusage_info_v2 ri;
            memset(&ri, 0, sizeof(ri));
            if (proc_pid_rusage(pid, RUSAGE_INFO_V2, (rusage_info_t *)&ri) == 0) {
                *ts_mem = ri.ri_phys_footprint;
                *ts_cpu_ns = mach_ticks_to_ns(ri.ri_user_time + ri.ri_system_time);
            }
            time_t st = procs[i].kp_proc.p_starttime.tv_sec;
            if (st > 0 && now >= st) *ts_uptime = (long)(now - st);
        } else if (strncmp(comm, "tailscale-route", 15) == 0) {
            struct rusage_info_v2 ri;
            memset(&ri, 0, sizeof(ri));
            if (proc_pid_rusage(pid, RUSAGE_INFO_V2, (rusage_info_t *)&ri) == 0) {
                *guard_mem = ri.ri_phys_footprint;
                *guard_cpu_ns = mach_ticks_to_ns(ri.ri_user_time + ri.ri_system_time);
            }
        }
    }
    free(procs);
}

int cmd_get_info(void) {
    char sock[PATH_MAX];
    snprintf(sock, sizeof(sock), "%s/var/run/tailscaled.sock", g_jbroot);
    bool exists = (access(sock, F_OK) == 0);
    bool running = exists && probe_socket_alive(sock);
    int port = read_configured_port();
    uint64_t ts_mem = 0, ts_cpu_ns = 0, guard_mem = 0, guard_cpu_ns = 0;
    long ts_uptime = 0;
    collect_proc_stats(&ts_mem, &ts_cpu_ns, &ts_uptime, &guard_mem, &guard_cpu_ns);
    uint64_t sample_ns = mach_ticks_to_ns(mach_absolute_time());
    printf("{\"socket_exists\":%s,\"daemon_running\":%s,\"port\":%d,"
           "\"tailscaled_mem\":%llu,\"tailscaled_cpu_ns\":%llu,\"tailscaled_uptime\":%ld,"
           "\"guard_mem\":%llu,\"guard_cpu_ns\":%llu,\"sample_ns\":%llu}\n",
           exists ? "true" : "false",
           running ? "true" : "false",
           port,
           (unsigned long long)ts_mem,
           (unsigned long long)ts_cpu_ns,
           ts_uptime,
           (unsigned long long)guard_mem,
           (unsigned long long)guard_cpu_ns,
           (unsigned long long)sample_ns);
    return 0;
}

static const char *resolve_log_path(const char *which, char *buf, size_t bufsz) {
    if (strcmp(which, "daemon") == 0) {
        snprintf(buf, bufsz, "%s/var/log/tailscale-ios.log", g_jbroot);
        return buf;
    }
    if (strcmp(which, "guard") == 0) {
        snprintf(buf, bufsz, "%s/var/log/tailscale-route-guard.log", g_jbroot);
        return buf;
    }
    return NULL;
}

int cmd_read_log(const char *which, int max_lines) {
    char path[PATH_MAX];
    if (!resolve_log_path(which, path, sizeof(path))) {
        fprintf(stderr, "invalid log target: %s\n", which);
        return 2;
    }
    if (max_lines <= 0) max_lines = 500;
    if (max_lines > 2000) max_lines = 2000;

    int fd = open(path, O_RDONLY);
    if (fd < 0) {
        if (errno == ENOENT) return 0;
        perror("open");
        return 1;
    }
    struct stat st;
    if (fstat(fd, &st) != 0 || st.st_size <= 0) {
        close(fd);
        return 0;
    }
    /* Read at most last 256 KiB */
    const off_t max_bytes = 256 * 1024;
    off_t read_len = st.st_size > max_bytes ? max_bytes : st.st_size;
    off_t start_off = st.st_size - read_len;
    if (lseek(fd, start_off, SEEK_SET) < 0) {
        close(fd);
        return 1;
    }
    char *buf = malloc((size_t)read_len + 1);
    if (!buf) {
        close(fd);
        return 1;
    }

    size_t total = 0;
    while (total < (size_t)read_len) {
        ssize_t n = read(fd, buf + total, (size_t)read_len - total);
        if (n < 0) {
            if (errno == EINTR) continue;
            perror("read");
            free(buf);
            close(fd);
            return 1;
        }
        if (n == 0) break;
        total += (size_t)n;
    }
    close(fd);
    if (total == 0) {
        free(buf);
        return 0;
    }
    buf[total] = '\0';

    /* Find the start of the last max_lines lines */
    int lines = 0;
    size_t pos = total;
    while (pos > 0) {
        pos--;
        if (buf[pos] == '\n') {
            if (pos != total - 1) {
                lines++;
                if (lines >= max_lines) {
                    pos++;
                    break;
                }
            }
        }
    }
    fwrite(buf + pos, 1, total - pos, stdout);
    free(buf);
    return 0;
}

int cmd_clear_log(const char *which) {
    char path[PATH_MAX];
    if (!resolve_log_path(which, path, sizeof(path))) {
        fprintf(stderr, "invalid log target: %s\n", which);
        return 2;
    }
    int fd = open(path, O_WRONLY | O_TRUNC);
    if (fd < 0 && errno != ENOENT) {
        perror("open");
        return 1;
    }
    if (fd >= 0) close(fd);
    return 0;
}

int cmd_netcheck(void) {
    char cli[PATH_MAX];
    char sock_arg[PATH_MAX + 16];
    snprintf(cli, sizeof(cli), "%s/usr/libexec/tailscale-ios/tailscale", g_jbroot);
    snprintf(sock_arg, sizeof(sock_arg), "--socket=%s/var/run/tailscaled.sock", g_jbroot);

    pid_t pid = fork();
    if (pid < 0) {
        perror("fork");
        return 127;
    }
    if (pid == 0) {
        int devnull = open("/dev/null", O_WRONLY);
        if (devnull >= 0) {
            dup2(devnull, STDERR_FILENO);
            close(devnull);
        }
        char *argv[] = {cli, sock_arg, "netcheck", "--format=json", NULL};
        execv(cli, argv);
        _exit(127);
    }
    int status = 0;
    while (waitpid(pid, &status, 0) < 0) {
        if (errno != EINTR) return 127;
    }
    return WIFEXITED(status) ? WEXITSTATUS(status) : 128;
}
