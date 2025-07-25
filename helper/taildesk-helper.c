#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <libgen.h>
#include <limits.h>
#include <mach/mach_time.h>
#include <mach-o/dyld.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/time.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

extern int proc_pid_rusage(int pid, int flavor, rusage_info_t *buffer);

static const char *kDaemonLabel = "com.starmoor.tailscale-ios";

/* Resolve jailbreak root (<jbroot> or /var/jb or "") from our own executable path:
 * <root>/usr/libexec/tailscale-ios/taildesk-helper -> <root>
 */
static int resolve_jbroot(char *out, size_t out_size) {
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

static const char *find_launchctl(const char *jbroot, char *buf, size_t bufsz) {
    snprintf(buf, bufsz, "%s/usr/bin/launchctl", jbroot);
    if (access(buf, X_OK) == 0) return buf;
    if (access("/bin/launchctl", X_OK) == 0) return "/bin/launchctl";
    if (access("/usr/bin/launchctl", X_OK) == 0) return "/usr/bin/launchctl";
    return "/bin/launchctl";
}

static int cmd_daemon(const char *jbroot, const char *action) {
    char lctl_buf[PATH_MAX];
    const char *lctl = find_launchctl(jbroot, lctl_buf, sizeof(lctl_buf));

    char plist[PATH_MAX];
    snprintf(plist, sizeof(plist), "%s/Library/LaunchDaemons/%s.plist", jbroot, kDaemonLabel);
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

static int cmd_route_check(const char *jbroot) {
    char guard[PATH_MAX];
    snprintf(guard, sizeof(guard), "%s/usr/libexec/tailscale-ios/tailscale-route-guard", jbroot);

    char route_bin[PATH_MAX];
    snprintf(route_bin, sizeof(route_bin), "%s/usr/sbin/route", jbroot);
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

static int read_configured_port(const char *jbroot) {
    char env_path[PATH_MAX];
    snprintf(env_path, sizeof(env_path), "%s/etc/tailscale-ios.env", jbroot);
    FILE *fp = fopen(env_path, "r");
    if (!fp) return 0;
    char line[512];
    int port = 0;
    while (fgets(line, sizeof(line), fp)) {
        char *p = line;
        while (*p == ' ' || *p == '\t') p++;
        if (strncmp(p, "export ", 7) == 0) p += 7;
        if (strncmp(p, "TAILSCALED_PORT=", 16) == 0) {
            port = atoi(p + 16);
        }
    }
    fclose(fp);
    return (port >= 0 && port <= 65535) ? port : 0;
}

static int cmd_set_port(const char *jbroot, const char *port_str) {
    char *end = NULL;
    long port = strtol(port_str, &end, 10);
    if (!end || *end != '\0' || (port != 0 && (port < 1024 || port > 65535))) {
        fprintf(stderr, "invalid port (must be 0 or 1024-65535)\n");
        return 2;
    }

    char etc_dir[PATH_MAX];
    snprintf(etc_dir, sizeof(etc_dir), "%s/etc", jbroot);
    mkdir(etc_dir, 0755);

    char env_path[PATH_MAX];
    char tmp_path[PATH_MAX];
    snprintf(env_path, sizeof(env_path), "%s/etc/tailscale-ios.env", jbroot);
    snprintf(tmp_path, sizeof(tmp_path), "%s/etc/tailscale-ios.env.tmp", jbroot);

    FILE *in = fopen(env_path, "r");
    FILE *out = fopen(tmp_path, "w");
    if (!out) {
        if (in) fclose(in);
        perror("fopen");
        return 1;
    }

    bool replaced = false;
    if (in) {
        char line[512];
        while (fgets(line, sizeof(line), in)) {
            char *p = line;
            while (*p == ' ' || *p == '\t') p++;
            if (strncmp(p, "TAILSCALED_PORT=", 16) == 0 ||
                strncmp(p, "export TAILSCALED_PORT=", 23) == 0) {
                fprintf(out, "TAILSCALED_PORT=%ld\n", port);
                replaced = true;
            } else {
                fputs(line, out);
            }
        }
        fclose(in);
    }
    if (!replaced) {
        fprintf(out, "TAILSCALED_PORT=%ld\n", port);
    }
    fclose(out);
    chmod(tmp_path, 0644);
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

static int cmd_get_info(const char *jbroot) {
    char sock[PATH_MAX];
    snprintf(sock, sizeof(sock), "%s/var/run/tailscaled.sock", jbroot);
    bool exists = (access(sock, F_OK) == 0);
    bool running = exists && probe_socket_alive(sock);
    int port = read_configured_port(jbroot);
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

static const char *resolve_log_path(const char *jbroot, const char *which, char *buf, size_t bufsz) {
    if (strcmp(which, "daemon") == 0) {
        snprintf(buf, bufsz, "%s/var/log/tailscale-ios.log", jbroot);
        return buf;
    }
    if (strcmp(which, "guard") == 0) {
        snprintf(buf, bufsz, "%s/var/log/tailscale-route-guard.log", jbroot);
        return buf;
    }
    return NULL;
}

static int cmd_read_log(const char *jbroot, const char *which, int max_lines) {
    char path[PATH_MAX];
    if (!resolve_log_path(jbroot, which, path, sizeof(path))) {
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
    ssize_t n = read(fd, buf, (size_t)read_len);
    close(fd);
    if (n <= 0) {
        free(buf);
        return 0;
    }
    buf[n] = '\0';

    /* Find the start of the last max_lines lines */
    int lines = 0;
    ssize_t pos = n;
    while (pos > 0) {
        pos--;
        if (buf[pos] == '\n') {
            if (pos != n - 1) {
                lines++;
                if (lines >= max_lines) {
                    pos++;
                    break;
                }
            }
        }
    }
    fwrite(buf + pos, 1, (size_t)(n - pos), stdout);
    free(buf);
    return 0;
}

static int cmd_clear_log(const char *jbroot, const char *which) {
    char path[PATH_MAX];
    if (!resolve_log_path(jbroot, which, path, sizeof(path))) {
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

static bool write_all(int fd, const char *buf, size_t len) {
    size_t sent = 0;
    while (sent < len) {
        ssize_t n = write(fd, buf + sent, len - sent);
        if (n < 0) {
            if (errno == EINTR) continue;
            return false;
        }
        sent += (size_t)n;
    }
    return true;
}

static void write_chunked_decoded(const char *data, size_t len) {
    size_t pos = 0;
    while (pos < len) {
        const char *crlf = memmem(data + pos, len - pos, "\r\n", 2);
        if (!crlf) break;
        size_t line_len = (size_t)(crlf - (data + pos));
        char hexbuf[32];
        if (line_len >= sizeof(hexbuf)) break;
        memcpy(hexbuf, data + pos, line_len);
        hexbuf[line_len] = '\0';
        char *semi = strchr(hexbuf, ';');
        if (semi) *semi = '\0';
        unsigned long chunk_size = strtoul(hexbuf, NULL, 16);
        pos = (size_t)(crlf - data) + 2;
        if (chunk_size == 0) break;
        if (pos + chunk_size > len) chunk_size = len - pos;
        fwrite(data + pos, 1, chunk_size, stdout);
        pos += chunk_size;
        if (pos + 2 <= len && data[pos] == '\r' && data[pos + 1] == '\n') {
            pos += 2;
        }
    }
}

static int cmd_localapi(const char *jbroot, const char *method, const char *path) {
    if (strcmp(method, "GET") != 0 && strcmp(method, "POST") != 0 &&
        strcmp(method, "PUT") != 0 && strcmp(method, "PATCH") != 0 &&
        strcmp(method, "DELETE") != 0) {
        fprintf(stderr, "invalid HTTP method\n");
        return 2;
    }
    if (strncmp(path, "/localapi/v0/", 13) != 0) {
        fprintf(stderr, "path must start with /localapi/v0/\n");
        return 2;
    }
    for (const char *p = path; *p; p++) {
        if (*p == '\r' || *p == '\n' || *p == ' ') {
            fprintf(stderr, "invalid characters in path\n");
            return 2;
        }
    }

    /* Read optional request body from stdin only for methods that carry a body */
    char *body = NULL;
    size_t body_len = 0;
    size_t body_cap = 0;
    bool may_have_body = (strcmp(method, "POST") == 0 ||
                          strcmp(method, "PUT") == 0 ||
                          strcmp(method, "PATCH") == 0);
    if (may_have_body && !isatty(STDIN_FILENO)) {
        char tmp[4096];
        ssize_t n;
        while ((n = read(STDIN_FILENO, tmp, sizeof(tmp))) > 0) {
            if (body_len + (size_t)n > 1024 * 1024) break;
            if (body_len + (size_t)n > body_cap) {
                body_cap = (body_cap == 0) ? 4096 : body_cap * 2;
                while (body_cap < body_len + (size_t)n) body_cap *= 2;
                body = realloc(body, body_cap);
                if (!body) return 1;
            }
            memcpy(body + body_len, tmp, (size_t)n);
            body_len += (size_t)n;
        }
    }

    char sock_path[PATH_MAX];
    snprintf(sock_path, sizeof(sock_path), "%s/var/run/tailscaled.sock", jbroot);

    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) {
        free(body);
        perror("socket");
        return 1;
    }
    struct timeval tv = {.tv_sec = 15, .tv_usec = 0};
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    if (strlen(sock_path) >= sizeof(addr.sun_path)) {
        close(fd);
        free(body);
        return 1;
    }
    strcpy(addr.sun_path, sock_path);
    if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        fprintf(stderr, "connect %s: %s\n", sock_path, strerror(errno));
        close(fd);
        free(body);
        return 1;
    }

    char req_hdr[2048];
    int hlen;
    if (body_len > 0) {
        hlen = snprintf(req_hdr, sizeof(req_hdr),
                        "%s %s HTTP/1.1\r\n"
                        "Host: local-tailscaled.sock\r\n"
                        "Content-Type: application/json\r\n"
                        "Content-Length: %zu\r\n"
                        "Connection: close\r\n\r\n",
                        method, path, body_len);
    } else {
        hlen = snprintf(req_hdr, sizeof(req_hdr),
                        "%s %s HTTP/1.1\r\n"
                        "Host: local-tailscaled.sock\r\n"
                        "Content-Length: 0\r\n"
                        "Connection: close\r\n\r\n",
                        method, path);
    }
    if (!write_all(fd, req_hdr, (size_t)hlen) ||
        (body_len > 0 && !write_all(fd, body, body_len))) {
        close(fd);
        free(body);
        return 1;
    }
    free(body);

    /* Read full response */
    char *resp = NULL;
    size_t resp_len = 0;
    size_t resp_cap = 0;
    char rbuf[8192];
    ssize_t rn;
    while ((rn = read(fd, rbuf, sizeof(rbuf))) > 0) {
        if (resp_len + (size_t)rn > 8 * 1024 * 1024) break;
        if (resp_len + (size_t)rn > resp_cap) {
            resp_cap = (resp_cap == 0) ? 8192 : resp_cap * 2;
            while (resp_cap < resp_len + (size_t)rn) resp_cap *= 2;
            resp = realloc(resp, resp_cap);
            if (!resp) {
                close(fd);
                return 1;
            }
        }
        memcpy(resp + resp_len, rbuf, (size_t)rn);
        resp_len += (size_t)rn;
    }
    close(fd);

    if (!resp || resp_len == 0) {
        free(resp);
        fprintf(stderr, "empty response from tailscaled\n");
        return 1;
    }

    const char *sep = memmem(resp, resp_len, "\r\n\r\n", 4);
    if (!sep) {
        free(resp);
        fprintf(stderr, "malformed HTTP response\n");
        return 1;
    }
    size_t hdr_len = (size_t)(sep - resp);
    int status_code = 0;
    sscanf(resp, "HTTP/%*d.%*d %d", &status_code);

    bool is_chunked = false;
    char *hdr_copy = malloc(hdr_len + 1);
    if (hdr_copy) {
        memcpy(hdr_copy, resp, hdr_len);
        hdr_copy[hdr_len] = '\0';
        for (size_t i = 0; i < hdr_len; i++) {
            hdr_copy[i] = (char)tolower((unsigned char)hdr_copy[i]);
        }
        if (strstr(hdr_copy, "transfer-encoding: chunked") != NULL) {
            is_chunked = true;
        }
        free(hdr_copy);
    }

    printf("STATUS %d\n", status_code);
    const char *resp_body = sep + 4;
    size_t resp_body_len = resp_len - hdr_len - 4;
    if (is_chunked) {
        write_chunked_decoded(resp_body, resp_body_len);
    } else if (resp_body_len > 0) {
        fwrite(resp_body, 1, resp_body_len, stdout);
    }
    free(resp);
    return (status_code >= 200 && status_code < 300) ? 0 : 1;
}

static bool is_safe_url_segment(const char *s) {
    if (!s || s[0] == '\0') return false;
    for (const char *p = s; *p; p++) {
        if (*p == '/' || *p == ' ' || *p == '\r' || *p == '\n') return false;
    }
    if (strcmp(s, ".") == 0 || strcmp(s, "..") == 0) return false;
    return true;
}

static int connect_tailscaled_sock(const char *jbroot, int timeout_sec) {
    char sock_path[PATH_MAX];
    snprintf(sock_path, sizeof(sock_path), "%s/var/run/tailscaled.sock", jbroot);
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return -1;
    struct timeval tv = {.tv_sec = timeout_sec, .tv_usec = 0};
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    if (strlen(sock_path) >= sizeof(addr.sun_path)) {
        close(fd);
        return -1;
    }
    strcpy(addr.sun_path, sock_path);
    if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        fprintf(stderr, "connect %s: %s\n", sock_path, strerror(errno));
        close(fd);
        return -1;
    }
    return fd;
}

/* Stream a local file to tailscaled's PUT /localapi/v0/file-put/<peerID>/<escapedName> */
static int cmd_file_put(const char *jbroot, const char *peer_id, const char *escaped_name, const char *local_path) {
    if (!is_safe_url_segment(peer_id) || !is_safe_url_segment(escaped_name)) {
        fprintf(stderr, "invalid peer_id or filename\n");
        return 2;
    }
    int in_fd = open(local_path, O_RDONLY);
    if (in_fd < 0) {
        perror("open input file");
        return 1;
    }
    struct stat st;
    if (fstat(in_fd, &st) != 0 || !S_ISREG(st.st_mode)) {
        close(in_fd);
        fprintf(stderr, "not a regular file\n");
        return 1;
    }

    int fd = connect_tailscaled_sock(jbroot, 120);
    if (fd < 0) {
        close(in_fd);
        return 1;
    }

    char req_hdr[4096];
    int hlen = snprintf(req_hdr, sizeof(req_hdr),
                        "PUT /localapi/v0/file-put/%s/%s HTTP/1.1\r\n"
                        "Host: local-tailscaled.sock\r\n"
                        "Content-Type: application/octet-stream\r\n"
                        "Content-Length: %lld\r\n"
                        "Connection: close\r\n\r\n",
                        peer_id, escaped_name, (long long)st.st_size);
    if (hlen <= 0 || (size_t)hlen >= sizeof(req_hdr) || !write_all(fd, req_hdr, (size_t)hlen)) {
        close(in_fd);
        close(fd);
        return 1;
    }

    char buf[65536];
    ssize_t n;
    while ((n = read(in_fd, buf, sizeof(buf))) > 0) {
        if (!write_all(fd, buf, (size_t)n)) {
            close(in_fd);
            close(fd);
            fprintf(stderr, "socket write failed during upload\n");
            return 1;
        }
    }
    close(in_fd);
    if (n < 0) {
        close(fd);
        perror("read input file");
        return 1;
    }

    /* Read HTTP response */
    char resp[16384];
    size_t rlen = 0;
    while (rlen + 1 < sizeof(resp) && (n = read(fd, resp + rlen, sizeof(resp) - 1 - rlen)) > 0) {
        rlen += (size_t)n;
    }
    close(fd);
    resp[rlen] = '\0';

    const char *sep = memmem(resp, rlen, "\r\n\r\n", 4);
    if (!sep) {
        fprintf(stderr, "malformed HTTP response\n");
        return 1;
    }
    int status_code = 0;
    sscanf(resp, "HTTP/%*d.%*d %d", &status_code);
    printf("STATUS %d\n", status_code);
    const char *body = sep + 4;
    size_t blen = rlen - (size_t)(body - resp);
    if (blen > 0) fwrite(body, 1, blen, stdout);
    return (status_code >= 200 && status_code < 300) ? 0 : 1;
}

/* Stream GET /localapi/v0/files/<escapedName> directly to dest_path owned by caller */
static int cmd_file_get(const char *jbroot, const char *escaped_name, const char *dest_path,
                        uid_t caller_uid, gid_t caller_gid) {
    if (!is_safe_url_segment(escaped_name)) {
        fprintf(stderr, "invalid filename\n");
        return 2;
    }
    int fd = connect_tailscaled_sock(jbroot, 120);
    if (fd < 0) return 1;

    char req_hdr[4096];
    int hlen = snprintf(req_hdr, sizeof(req_hdr),
                        "GET /localapi/v0/files/%s HTTP/1.1\r\n"
                        "Host: local-tailscaled.sock\r\n"
                        "Connection: close\r\n\r\n",
                        escaped_name);
    if (hlen <= 0 || (size_t)hlen >= sizeof(req_hdr) || !write_all(fd, req_hdr, (size_t)hlen)) {
        close(fd);
        return 1;
    }

    /* Read until end of HTTP headers */
    char hbuf[16384];
    size_t hused = 0;
    const char *sep = NULL;
    ssize_t n;
    while (hused < sizeof(hbuf) && (n = read(fd, hbuf + hused, sizeof(hbuf) - hused)) > 0) {
        hused += (size_t)n;
        sep = memmem(hbuf, hused, "\r\n\r\n", 4);
        if (sep) break;
    }
    if (!sep) {
        close(fd);
        fprintf(stderr, "malformed HTTP response\n");
        return 1;
    }

    size_t hdr_len = (size_t)(sep - hbuf);
    int status_code = 0;
    sscanf(hbuf, "HTTP/%*d.%*d %d", &status_code);
    printf("STATUS %d\n", status_code);
    if (status_code < 200 || status_code >= 300) {
        const char *err_body = sep + 4;
        size_t err_len = hused - hdr_len - 4;
        if (err_len > 0) fwrite(err_body, 1, err_len, stdout);
        close(fd);
        return 1;
    }

    int out_fd = open(dest_path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (out_fd < 0) {
        perror("open output file");
        close(fd);
        return 1;
    }
    (void)fchown(out_fd, caller_uid, caller_gid);

    const char *initial = sep + 4;
    size_t init_len = hused - hdr_len - 4;
    bool ok = true;
    if (init_len > 0 && !write_all(out_fd, initial, init_len)) {
        ok = false;
    }
    char rbuf[65536];
    while (ok && (n = read(fd, rbuf, sizeof(rbuf))) > 0) {
        if (!write_all(out_fd, rbuf, (size_t)n)) {
            ok = false;
            break;
        }
    }
    close(out_fd);
    close(fd);
    if (!ok) {
        unlink(dest_path);
        fprintf(stderr, "failed writing output file\n");
        return 1;
    }
    return 0;
}

static int cmd_netcheck(const char *jbroot) {
    char cli[PATH_MAX];
    char sock_arg[PATH_MAX + 16];
    snprintf(cli, sizeof(cli), "%s/usr/libexec/tailscale-ios/tailscale", jbroot);
    snprintf(sock_arg, sizeof(sock_arg), "--socket=%s/var/run/tailscaled.sock", jbroot);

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

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "Usage: taildesk-helper <daemon|route-check|set-port|get-info|read-log|clear-log|localapi|file-put|file-get|netcheck> ...\n");
        return 2;
    }

    uid_t caller_uid = getuid();
    gid_t caller_gid = getgid();

    /* Promote to root (binary is installed 4755 owned by root:wheel) */
    setgid(0);
    setuid(0);

    char jbroot[PATH_MAX];
    if (resolve_jbroot(jbroot, sizeof(jbroot)) != 0) {
        fprintf(stderr, "failed to resolve jbroot\n");
        return 1;
    }

    const char *cmd = argv[1];
    if (strcmp(cmd, "daemon") == 0 && argc >= 3) {
        return cmd_daemon(jbroot, argv[2]);
    }
    if (strcmp(cmd, "route-check") == 0) {
        return cmd_route_check(jbroot);
    }
    if (strcmp(cmd, "set-port") == 0 && argc >= 3) {
        return cmd_set_port(jbroot, argv[2]);
    }
    if (strcmp(cmd, "get-info") == 0) {
        return cmd_get_info(jbroot);
    }
    if (strcmp(cmd, "read-log") == 0 && argc >= 3) {
        int lines = (argc >= 4) ? atoi(argv[3]) : 500;
        return cmd_read_log(jbroot, argv[2], lines);
    }
    if (strcmp(cmd, "clear-log") == 0 && argc >= 3) {
        return cmd_clear_log(jbroot, argv[2]);
    }
    if (strcmp(cmd, "localapi") == 0 && argc >= 4) {
        return cmd_localapi(jbroot, argv[2], argv[3]);
    }
    if (strcmp(cmd, "file-put") == 0 && argc >= 5) {
        return cmd_file_put(jbroot, argv[2], argv[3], argv[4]);
    }
    if (strcmp(cmd, "file-get") == 0 && argc >= 4) {
        return cmd_file_get(jbroot, argv[2], argv[3], caller_uid, caller_gid);
    }
    if (strcmp(cmd, "netcheck") == 0) {
        return cmd_netcheck(jbroot);
    }

    fprintf(stderr, "invalid arguments\n");
    return 2;
}
