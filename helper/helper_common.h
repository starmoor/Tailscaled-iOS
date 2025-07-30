#ifndef HELPER_COMMON_H
#define HELPER_COMMON_H

#include <limits.h>
#include <stdbool.h>
#include <stddef.h>
#include <sys/types.h>

extern char g_jbroot[PATH_MAX];
extern uid_t g_caller_uid;
extern gid_t g_caller_gid;

/* Privilege management (defined in taildesk-helper.c) */
bool drop_privs(void);
bool restore_privs(void);

/* System & daemon commands (defined in helper_sys.c) */
int resolve_jbroot(char *out, size_t out_size);
int read_configured_port(void);
int cmd_daemon(const char *action);
int cmd_route_check(void);
int cmd_set_port(const char *port_str);
int cmd_get_info(void);
int cmd_read_log(const char *which, int max_lines);
int cmd_clear_log(const char *which);
int cmd_netcheck(void);

/* LocalAPI & file streaming commands (defined in helper_http.c) */
int connect_tailscaled_sock(int timeout_sec);
bool write_all(int fd, const char *buf, size_t len);
int cmd_localapi(const char *method, const char *path);
int cmd_file_put(const char *peer_id, const char *escaped_name, const char *local_path);
int cmd_file_get(const char *escaped_name, const char *dest_path);

#endif /* HELPER_COMMON_H */
