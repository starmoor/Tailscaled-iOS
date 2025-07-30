#!/bin/sh
set -eu

LABEL="com.starmoor.tailscale-ios"

resolve_root() {
    if command -v jbroot >/dev/null 2>&1; then
        jbroot / | sed 's:/*$::'
    elif [ -d /var/jb/usr/libexec/tailscale-ios ]; then
        printf '/var/jb\n'
    else
        printf '\n'
    fi
}

resolve_launchctl() {
    if [ -n "$REAL_ROOT" ] && [ -x "${REAL_ROOT}/usr/bin/launchctl" ]; then
        printf '%s\n' "${REAL_ROOT}/usr/bin/launchctl"
    elif [ -x /bin/launchctl ]; then
        printf '/bin/launchctl\n'
    elif [ -x /usr/bin/launchctl ]; then
        printf '/usr/bin/launchctl\n'
    else
        printf 'launchctl\n'
    fi
}

validate_pos_int() {
    case "$1" in
        ''|*[!0-9]*)
            printf 'Error: line count must be a positive integer: %s\n' "$1" >&2
            exit 2
            ;;
    esac
    if [ "$1" -le 0 ]; then
        printf 'Error: line count must be a positive integer: %s\n' "$1" >&2
        exit 2
    fi
}

REAL_ROOT="$(resolve_root)"
LAUNCHCTL="$(resolve_launchctl)"
PLIST_VROOT="/Library/LaunchDaemons/${LABEL}.plist"
if [ -n "$REAL_ROOT" ] && [ -f "${REAL_ROOT}${PLIST_VROOT}" ]; then
    PLIST="${REAL_ROOT}${PLIST_VROOT}"
else
    PLIST="$PLIST_VROOT"
fi
SOCK="${REAL_ROOT}/var/run/tailscaled.sock"
LOG_FILE="${REAL_ROOT}/var/log/tailscale-ios.log"
GUARD_LOG_FILE="${REAL_ROOT}/var/log/tailscale-route-guard.log"
LIBEXEC="${REAL_ROOT}/usr/libexec/tailscale-ios"

cmd="${1:-status}"
shift 2>/dev/null || true

case "$cmd" in
    start)
        "$LAUNCHCTL" bootstrap system "$PLIST" 2>/dev/null || "$LAUNCHCTL" kickstart -k "system/${LABEL}"
        ;;
    stop)
        "$LAUNCHCTL" bootout "system/${LABEL}" 2>/dev/null || "$LAUNCHCTL" bootout system "$PLIST" 2>/dev/null || true
        ;;
    restart)
        "$LAUNCHCTL" kickstart -k "system/${LABEL}" 2>/dev/null || {
            "$LAUNCHCTL" bootout "system/${LABEL}" 2>/dev/null || true
            "$LAUNCHCTL" bootstrap system "$PLIST"
        }
        ;;
    up)
        # Default --accept-dns=false to avoid breaking Shadowrocket Fake-IP DNS.
        has_dns=0
        for a in "$@"; do
            case "$a" in
                --accept-dns|--accept-dns=*) has_dns=1 ;;
            esac
        done
        if [ "$has_dns" -eq 1 ]; then
            exec "${LIBEXEC}/tailscale" --socket="$SOCK" up "$@"
        else
            exec "${LIBEXEC}/tailscale" --socket="$SOCK" up --accept-dns=false "$@"
        fi
        ;;
    down)
        exec "${LIBEXEC}/tailscale" --socket="$SOCK" down "$@"
        ;;
    status)
        exec "${LIBEXEC}/tailscale" --socket="$SOCK" status "$@"
        ;;
    ip)
        exec "${LIBEXEC}/tailscale" --socket="$SOCK" ip "$@"
        ;;
    socket)
        printf '%s\n' "$SOCK"
        ;;
    info)
        exec "${LIBEXEC}/taildesk-helper" get-info
        ;;
    route-check)
        ROUTE_BIN="${REAL_ROOT}/usr/sbin/route"
        [ -x "$ROUTE_BIN" ] || ROUTE_BIN="$(command -v route 2>/dev/null || printf 'route')"
        exec "${LIBEXEC}/tailscale-route-guard" --once --route-bin "$ROUTE_BIN"
        ;;
    logs)
        N="${1:-80}"
        validate_pos_int "$N"
        exec tail -n "$N" "$LOG_FILE"
        ;;
    guard-logs)
        N="${1:-80}"
        validate_pos_int "$N"
        exec tail -n "$N" "$GUARD_LOG_FILE"
        ;;
    *)
        cat <<EOF
Usage: tailscale-ios <command> [args...]

Commands:
  start           Start the LaunchDaemon
  stop            Stop the LaunchDaemon
  restart         Restart the LaunchDaemon
  up [args]       Connect to tailnet (defaults to --accept-dns=false)
  down            Disconnect from tailnet
  status [args]   Show Tailscale status (supports --json)
  ip [args]       Print Tailscale IP(s)
  socket          Print resolved tailscaled Unix socket path
  info            Print daemon & route-guard status JSON
  route-check     Verify and repair 100.64.0.0/10 kernel route once
  logs [N]        Show last N lines of daemon log (default 80)
  guard-logs [N]  Show last N lines of route-guard log (default 80)
EOF
        exit 2
        ;;
esac
