#include "helper_common.h"

#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

char g_jbroot[PATH_MAX];
uid_t g_caller_uid = 0;
gid_t g_caller_gid = 0;

bool drop_privs(void) {
    if (setegid(g_caller_gid) != 0 || seteuid(g_caller_uid) != 0) {
        perror("drop privileges");
        return false;
    }
    return true;
}

bool restore_privs(void) {
    if (seteuid(0) != 0 || setegid(0) != 0) {
        perror("restore privileges");
        return false;
    }
    return true;
}

int main(int argc, char **argv) {
    signal(SIGPIPE, SIG_IGN);

    if (argc < 2) {
        fprintf(stderr, "Usage: taildesk-helper <daemon|route-check|set-port|get-info|read-log|clear-log|localapi|file-put|file-get|netcheck> ...\n");
        return 2;
    }

    g_caller_uid = getuid();
    g_caller_gid = getgid();

    /* Promote to root (binary is installed 4755 owned by root:wheel) */
    if (setgid(0) != 0 || setuid(0) != 0) {
        perror("privilege elevation failed");
        return 1;
    }

    if (resolve_jbroot(g_jbroot, sizeof(g_jbroot)) != 0) {
        fprintf(stderr, "failed to resolve jbroot\n");
        return 1;
    }

    const char *cmd = argv[1];
    if (strcmp(cmd, "daemon") == 0 && argc >= 3) {
        return cmd_daemon(argv[2]);
    }
    if (strcmp(cmd, "route-check") == 0) {
        return cmd_route_check();
    }
    if (strcmp(cmd, "set-port") == 0 && argc >= 3) {
        return cmd_set_port(argv[2]);
    }
    if (strcmp(cmd, "get-info") == 0) {
        return cmd_get_info();
    }
    if (strcmp(cmd, "read-log") == 0 && argc >= 3) {
        int lines = (argc >= 4) ? atoi(argv[3]) : 500;
        return cmd_read_log(argv[2], lines);
    }
    if (strcmp(cmd, "clear-log") == 0 && argc >= 3) {
        return cmd_clear_log(argv[2]);
    }
    if (strcmp(cmd, "localapi") == 0 && argc >= 4) {
        return cmd_localapi(argv[2], argv[3]);
    }
    if (strcmp(cmd, "file-put") == 0 && argc >= 5) {
        return cmd_file_put(argv[2], argv[3], argv[4]);
    }
    if (strcmp(cmd, "file-get") == 0 && argc >= 4) {
        return cmd_file_get(argv[2], argv[3]);
    }
    if (strcmp(cmd, "netcheck") == 0) {
        return cmd_netcheck();
    }

    fprintf(stderr, "invalid arguments\n");
    return 2;
}
