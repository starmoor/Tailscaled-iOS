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

REAL_ROOT="$(resolve_root)"
PLIST_VROOT="/Library/LaunchDaemons/${LABEL}.plist"
if [ -n "$REAL_ROOT" ] && [ -f "${REAL_ROOT}${PLIST_VROOT}" ]; then
    PLIST="${REAL_ROOT}${PLIST_VROOT}"
else
    PLIST="$PLIST_VROOT"
fi
SOCK="${REAL_ROOT}/var/run/tailscaled.sock"
LOG_FILE="${REAL_ROOT}/var/log/tailscale-ios.log"
LIBEXEC="${REAL_ROOT}/usr/libexec/tailscale-ios"

cmd="${1:-status}"
shift 2>/dev/null || true

case "$cmd" in
    start)
        launchctl bootstrap system "$PLIST" 2>/dev/null || launchctl kickstart -k "system/${LABEL}"
        ;;
    stop)
        launchctl bootout "system/${LABEL}" 2>/dev/null || launchctl bootout system "$PLIST" 2>/dev/null || true
        ;;
    restart)
        launchctl kickstart -k "system/${LABEL}" 2>/dev/null || {
            launchctl bootout "system/${LABEL}" 2>/dev/null || true
            launchctl bootstrap system "$PLIST"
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
    route-check)
        ROUTE_BIN="${REAL_ROOT}/usr/sbin/route"
        [ -x "$ROUTE_BIN" ] || ROUTE_BIN="$(command -v route 2>/dev/null || printf 'route')"
        exec "${LIBEXEC}/tailscale-route-guard" --once --route-bin "$ROUTE_BIN"
        ;;
    logs)
        exec tail -n "${1:-80}" "$LOG_FILE"
        ;;
    *)
        cat <<EOF
Usage: tailscale-ios <command> [args...]

Commands:
  start          Start the LaunchDaemon
  stop           Stop the LaunchDaemon
  restart        Restart the LaunchDaemon
  up [args]      Connect to tailnet (defaults to --accept-dns=false)
  down           Disconnect from tailnet
  status [args]  Show Tailscale status (supports --json)
  ip [args]      Print Tailscale IP(s)
  socket         Print resolved tailscaled Unix socket path
  route-check    Verify and repair 100.64.0.0/10 kernel route once
  logs [N]       Show last N lines of daemon log (default 80)
EOF
        exit 2
        ;;
esac
