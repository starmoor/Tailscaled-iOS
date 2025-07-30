#include "helper_common.h"

#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/un.h>
#include <unistd.h>

typedef struct {
    int status_code;
    bool is_chunked;
    bool has_content_length;
    uint64_t content_length;
} http_headers_t;

int connect_tailscaled_sock(int timeout_sec) {
    char sock_path[PATH_MAX];
    snprintf(sock_path, sizeof(sock_path), "%s/var/run/tailscaled.sock", g_jbroot);
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) { perror("socket"); return -1; }
    struct timeval tv = {.tv_sec = timeout_sec, .tv_usec = 0};
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    if (strlen(sock_path) >= sizeof(addr.sun_path)) {
        fprintf(stderr, "socket path too long: %s\n", sock_path);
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

bool write_all(int fd, const char *buf, size_t len) {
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

static bool copy_fd_to_fd(int in_fd, int out_fd, uint64_t *written) {
    char buf[65536];
    for (;;) {
        ssize_t n = read(in_fd, buf, sizeof(buf));
        if (n < 0) { if (errno == EINTR) continue; return false; }
        if (n == 0) return true;
        if (!write_all(out_fd, buf, (size_t)n)) return false;
        if (written) *written += (uint64_t)n;
    }
}

static int read_all_or_err(int fd, size_t max_bytes, char **out_buf, size_t *out_len, const char *label) {
    char *buf = NULL;
    size_t len = 0, cap = 0;
    char tmp[8192];
    for (;;) {
        ssize_t n = read(fd, tmp, sizeof(tmp));
        if (n < 0) {
            if (errno == EINTR) continue;
            fprintf(stderr, "read %s: %s\n", label, strerror(errno));
            free(buf);
            return -1;
        }
        if (n == 0) break;
        if ((size_t)n > max_bytes - len) {
            fprintf(stderr, "%s exceeds maximum size (%zu bytes)\n", label, max_bytes);
            free(buf);
            return -1;
        }
        if (len + (size_t)n > cap) {
            size_t next_cap = (cap == 0) ? 8192 : cap * 2;
            while (next_cap < len + (size_t)n) next_cap *= 2;
            if (next_cap > max_bytes) next_cap = max_bytes;
            char *nbuf = realloc(buf, next_cap);
            if (!nbuf) { fprintf(stderr, "out of memory reading %s\n", label); free(buf); return -1; }
            buf = nbuf;
            cap = next_cap;
        }
        memcpy(buf + len, tmp, (size_t)n);
        len += (size_t)n;
    }
    *out_buf = buf;
    *out_len = len;
    return 0;
}

static bool token_list_contains_ci(const char *val, size_t len, const char *needle) {
    size_t nlen = strlen(needle), i = 0;
    while (i < len) {
        while (i < len && (val[i] == ' ' || val[i] == '\t' || val[i] == ',')) i++;
        size_t start = i;
        while (i < len && val[i] != ',') i++;
        size_t end = i;
        while (end > start && (val[end - 1] == ' ' || val[end - 1] == '\t')) end--;
        if (end - start == nlen && strncasecmp(val + start, needle, nlen) == 0) return true;
    }
    return false;
}

static bool parse_http_headers(const char *hdr, size_t hdr_len, http_headers_t *out) {
    memset(out, 0, sizeof(*out));
    if (hdr_len == 0) return false;
    const char *p = hdr, *end = hdr + hdr_len;
    bool first_line = true;
    while (p < end) {
        const char *nl = memchr(p, '\n', (size_t)(end - p));
        const char *line_end = nl ? nl : end;
        const char *next = nl ? nl + 1 : end;
        if (line_end > p && line_end[-1] == '\r') line_end--;

        if (first_line) {
            first_line = false;
            size_t llen = (size_t)(line_end - p);
            char sline[128];
            if (llen >= sizeof(sline)) llen = sizeof(sline) - 1;
            memcpy(sline, p, llen);
            sline[llen] = '\0';
            if (sscanf(sline, "HTTP/%*d.%*d %d", &out->status_code) != 1) return false;
        } else if (line_end > p) {
            const char *colon = memchr(p, ':', (size_t)(line_end - p));
            if (colon) {
                size_t nlen = (size_t)(colon - p);
                const char *val = colon + 1, *vend = line_end;
                while (val < vend && (*val == ' ' || *val == '\t')) val++;
                while (vend > val && (vend[-1] == ' ' || vend[-1] == '\t')) vend--;
                size_t vlen = (size_t)(vend - val);

                if (nlen == 17 && strncasecmp(p, "transfer-encoding", 17) == 0) {
                    if (token_list_contains_ci(val, vlen, "chunked")) out->is_chunked = true;
                } else if (nlen == 14 && strncasecmp(p, "content-length", 14) == 0 && vlen > 0 && vlen < 32) {
                    char clbuf[32];
                    memcpy(clbuf, val, vlen);
                    clbuf[vlen] = '\0';
                    char *ep = NULL;
                    errno = 0;
                    unsigned long long cl = strtoull(clbuf, &ep, 10);
                    if (errno == 0 && ep && ep != clbuf && *ep == '\0') {
                        out->has_content_length = true;
                        out->content_length = (uint64_t)cl;
                    }
                }
            }
        }
        p = next;
    }
    return true;
}

static bool parse_chunk_size_line(const char *line, size_t line_len, size_t *out_size) {
    char hexbuf[64];
    if (line_len == 0 || line_len >= sizeof(hexbuf)) return false;
    memcpy(hexbuf, line, line_len);
    hexbuf[line_len] = '\0';
    char *semi = strchr(hexbuf, ';');
    if (semi) *semi = '\0';
    char *s = hexbuf;
    while (*s == ' ' || *s == '\t') s++;
    size_t slen = strlen(s);
    while (slen > 0 && (s[slen - 1] == ' ' || s[slen - 1] == '\t')) s[--slen] = '\0';
    if (slen == 0 || !isxdigit((unsigned char)s[0])) return false;

    char *endptr = NULL;
    errno = 0;
    unsigned long val = strtoul(s, &endptr, 16);
    if (errno == ERANGE || !endptr || endptr == s || *endptr != '\0') return false;
    *out_size = (size_t)val;
    return true;
}

static bool write_chunked_decoded(const char *data, size_t len) {
    size_t pos = 0;
    while (pos < len) {
        const char *crlf = memmem(data + pos, len - pos, "\r\n", 2);
        if (!crlf) return false;
        size_t chunk_size = 0;
        if (!parse_chunk_size_line(data + pos, (size_t)(crlf - (data + pos)), &chunk_size)) return false;
        pos = (size_t)(crlf - data) + 2;
        if (chunk_size == 0) return true;
        if (chunk_size > len - pos) return false;
        if (fwrite(data + pos, 1, chunk_size, stdout) != chunk_size) return false;
        pos += chunk_size;
        if (pos + 2 > len || data[pos] != '\r' || data[pos + 1] != '\n') return false;
        pos += 2;
    }
    return false;
}

static int emit_buffered_http_response(const char *resp, size_t resp_len) {
    if (!resp || resp_len == 0) {
        fprintf(stderr, "empty response from tailscaled\n");
        return 1;
    }
    const char *sep = memmem(resp, resp_len, "\r\n\r\n", 4);
    http_headers_t hdrs;
    if (!sep || !parse_http_headers(resp, (size_t)(sep - resp), &hdrs)) {
        fprintf(stderr, "malformed HTTP response\n");
        return 1;
    }
    printf("STATUS %d\n", hdrs.status_code);
    const char *body = sep + 4;
    size_t blen = resp_len - (size_t)(body - resp);
    if (hdrs.is_chunked) {
        if (!write_chunked_decoded(body, blen)) {
            fprintf(stderr, "malformed chunked response\n");
            return 1;
        }
    } else if (blen > 0) {
        fwrite(body, 1, blen, stdout);
    }
    return (hdrs.status_code >= 200 && hdrs.status_code < 300) ? 0 : 1;
}

int cmd_localapi(const char *method, const char *path) {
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

    char *body = NULL;
    size_t body_len = 0;
    bool may_have_body = (strcmp(method, "POST") == 0 ||
                          strcmp(method, "PUT") == 0 ||
                          strcmp(method, "PATCH") == 0);
    if (may_have_body && !isatty(STDIN_FILENO)) {
        if (read_all_or_err(STDIN_FILENO, 1024 * 1024, &body, &body_len, "stdin") != 0) return 1;
    }

    int fd = connect_tailscaled_sock(15);
    if (fd < 0) { free(body); return 1; }

    char req_hdr[2048];
    int hlen = (body_len > 0)
        ? snprintf(req_hdr, sizeof(req_hdr),
                   "%s %s HTTP/1.1\r\nHost: local-tailscaled.sock\r\n"
                   "Content-Type: application/json\r\nContent-Length: %zu\r\nConnection: close\r\n\r\n",
                   method, path, body_len)
        : snprintf(req_hdr, sizeof(req_hdr),
                   "%s %s HTTP/1.1\r\nHost: local-tailscaled.sock\r\n"
                   "Content-Length: 0\r\nConnection: close\r\n\r\n",
                   method, path);
    if (hlen <= 0 || (size_t)hlen >= sizeof(req_hdr)) {
        fprintf(stderr, "request header too large\n");
        close(fd); free(body); return 1;
    }
    if (!write_all(fd, req_hdr, (size_t)hlen) || (body_len > 0 && !write_all(fd, body, body_len))) {
        fprintf(stderr, "socket write failed\n");
        close(fd); free(body); return 1;
    }
    free(body);

    char *resp = NULL;
    size_t resp_len = 0;
    int rrc = read_all_or_err(fd, 8 * 1024 * 1024, &resp, &resp_len, "response");
    close(fd);
    if (rrc != 0) return 1;
    int rc = emit_buffered_http_response(resp, resp_len);
    free(resp);
    return rc;
}

static bool is_safe_url_segment(const char *s) {
    if (!s || s[0] == '\0' || strcmp(s, ".") == 0 || strcmp(s, "..") == 0) return false;
    for (const char *p = s; *p; p++) {
        if (*p == '/' || *p == ' ' || *p == '\r' || *p == '\n') return false;
    }
    return true;
}

/* Stream a local file to tailscaled's PUT /localapi/v0/file-put/<peerID>/<escapedName> */
int cmd_file_put(const char *peer_id, const char *escaped_name, const char *local_path) {
    if (!is_safe_url_segment(peer_id) || !is_safe_url_segment(escaped_name)) {
        fprintf(stderr, "invalid peer_id or filename\n");
        return 2;
    }
    if (!drop_privs()) return 1;
    int in_fd = open(local_path, O_RDONLY);
    int open_err = errno;
    struct stat st;
    bool stat_ok = (in_fd >= 0 && fstat(in_fd, &st) == 0 && S_ISREG(st.st_mode));
    if (!restore_privs()) { if (in_fd >= 0) close(in_fd); return 1; }
    if (in_fd < 0) { errno = open_err; perror("open input file"); return 1; }
    if (!stat_ok) { close(in_fd); fprintf(stderr, "not a regular file\n"); return 1; }

    int fd = connect_tailscaled_sock(120);
    if (fd < 0) { close(in_fd); return 1; }

    char req_hdr[4096];
    int hlen = snprintf(req_hdr, sizeof(req_hdr),
                        "PUT /localapi/v0/file-put/%s/%s HTTP/1.1\r\n"
                        "Host: local-tailscaled.sock\r\n"
                        "Content-Type: application/octet-stream\r\n"
                        "Content-Length: %lld\r\nConnection: close\r\n\r\n",
                        peer_id, escaped_name, (long long)st.st_size);
    bool sent = (hlen > 0 && (size_t)hlen < sizeof(req_hdr) &&
                 write_all(fd, req_hdr, (size_t)hlen) && copy_fd_to_fd(in_fd, fd, NULL));
    close(in_fd);
    if (!sent) { fprintf(stderr, "upload transfer failed\n"); close(fd); return 1; }

    char *resp = NULL;
    size_t rlen = 0;
    int rrc = read_all_or_err(fd, 65536, &resp, &rlen, "upload response");
    close(fd);
    if (rrc != 0) return 1;
    int rc = emit_buffered_http_response(resp, rlen);
    free(resp);
    return rc;
}

typedef struct {
    int fd;
    char buf[65536];
    size_t pos;
    size_t len;
} sock_reader_t;

static bool reader_fill(sock_reader_t *r) {
    if (r->pos < r->len) return true;
    r->pos = r->len = 0;
    for (;;) {
        ssize_t n = read(r->fd, r->buf, sizeof(r->buf));
        if (n < 0) { if (errno == EINTR) continue; return false; }
        if (n == 0) return false;
        r->len = (size_t)n;
        return true;
    }
}

static bool reader_byte(sock_reader_t *r, char *out) {
    if (!reader_fill(r)) return false;
    *out = r->buf[r->pos++];
    return true;
}

static bool stream_chunked_to_fd(int sock_fd, const char *initial, size_t init_len, int out_fd) {
    sock_reader_t r = {.fd = sock_fd, .pos = 0, .len = 0};
    if (init_len > sizeof(r.buf)) return false;
    if (init_len > 0) { memcpy(r.buf, initial, init_len); r.len = init_len; }
    for (;;) {
        char line[64];
        size_t llen = 0;
        bool got_crlf = false;
        while (llen < sizeof(line) - 1) {
            char c = 0;
            if (!reader_byte(&r, &c)) return false;
            line[llen++] = c;
            if (llen >= 2 && line[llen - 2] == '\r' && line[llen - 1] == '\n') {
                llen -= 2;
                got_crlf = true;
                break;
            }
        }
        size_t chunk_size = 0;
        if (!got_crlf || !parse_chunk_size_line(line, llen, &chunk_size)) return false;
        if (chunk_size == 0) return true;
        while (chunk_size > 0) {
            if (!reader_fill(&r)) return false;
            size_t avail = r.len - r.pos;
            size_t take = avail < chunk_size ? avail : chunk_size;
            if (!write_all(out_fd, r.buf + r.pos, take)) return false;
            r.pos += take;
            chunk_size -= take;
        }
        char cr = 0, lf = 0;
        if (!reader_byte(&r, &cr) || !reader_byte(&r, &lf) || cr != '\r' || lf != '\n') return false;
    }
}

/* Stream GET /localapi/v0/files/<escapedName> directly to dest_path owned by caller */
int cmd_file_get(const char *escaped_name, const char *dest_path) {
    if (!is_safe_url_segment(escaped_name)) { fprintf(stderr, "invalid filename\n"); return 2; }
    int fd = connect_tailscaled_sock(120);
    if (fd < 0) return 1;

    char req_hdr[4096];
    int hlen = snprintf(req_hdr, sizeof(req_hdr),
                        "GET /localapi/v0/files/%s HTTP/1.1\r\n"
                        "Host: local-tailscaled.sock\r\nConnection: close\r\n\r\n",
                        escaped_name);
    if (hlen <= 0 || (size_t)hlen >= sizeof(req_hdr) || !write_all(fd, req_hdr, (size_t)hlen)) {
        close(fd);
        return 1;
    }

    char hbuf[16384];
    size_t hused = 0;
    const char *sep = NULL;
    while (hused < sizeof(hbuf)) {
        ssize_t n = read(fd, hbuf + hused, sizeof(hbuf) - hused);
        if (n < 0) {
            if (errno == EINTR) continue;
            perror("read response headers");
            close(fd);
            return 1;
        }
        if (n == 0) break;
        hused += (size_t)n;
        sep = memmem(hbuf, hused, "\r\n\r\n", 4);
        if (sep) break;
    }
    http_headers_t hdrs;
    if (!sep || !parse_http_headers(hbuf, (size_t)(sep - hbuf), &hdrs)) {
        close(fd);
        fprintf(stderr, "malformed HTTP response\n");
        return 1;
    }
    printf("STATUS %d\n", hdrs.status_code);
    const char *initial = sep + 4;
    size_t init_len = hused - (size_t)(initial - hbuf);
    if (hdrs.status_code < 200 || hdrs.status_code >= 300) {
        if (init_len > 0) fwrite(initial, 1, init_len, stdout);
        close(fd);
        return 1;
    }

    if (!drop_privs()) { close(fd); return 1; }
    int out_fd = open(dest_path, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW, 0644);
    if (out_fd < 0) {
        perror("open output file");
        close(fd);
        (void)restore_privs();
        return 1;
    }

    bool ok = true;
    if (hdrs.is_chunked) {
        ok = stream_chunked_to_fd(fd, initial, init_len, out_fd);
    } else {
        uint64_t total_written = 0;
        if (init_len > 0) {
            ok = write_all(out_fd, initial, init_len);
            if (ok) total_written += (uint64_t)init_len;
        }
        if (ok) ok = copy_fd_to_fd(fd, out_fd, &total_written);
        if (ok && hdrs.has_content_length && total_written != hdrs.content_length) {
            fprintf(stderr, "content length mismatch: expected %llu, wrote %llu\n",
                    (unsigned long long)hdrs.content_length, (unsigned long long)total_written);
            ok = false;
        }
    }

    if (close(out_fd) != 0) ok = false;
    close(fd);
    if (!ok) {
        unlink(dest_path);
        (void)restore_privs();
        fprintf(stderr, "failed writing output file\n");
        return 1;
    }
    (void)restore_privs();
    return 0;
}
