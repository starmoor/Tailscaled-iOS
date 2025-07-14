#!/bin/sh
set -eu

# Resolve real filesystem prefix (external Go binaries do not have roothide vroot).
resolve_root() {
    if command -v jbroot >/dev/null 2>&1; then
        jbroot / | sed 's:/*$::'
    elif [ -d /var/jb/usr/libexec/tailscale-ios ]; then
        printf '/var/jb\n'
    else
        printf '\n'
    fi
}

cap_log() {
    _f="$1"
    [ -f "$_f" ] || return 0
    _sz="$(wc -c < "$_f" 2>/dev/null | tr -d ' ')"
    case "$_sz" in
        ''|*[!0-9]*) return 0 ;;
    esac
    if [ "$_sz" -gt 4194304 ]; then
        _tmp="${_f}.trim.$$"
        if tail -c 524288 "$_f" > "$_tmp" 2>/dev/null; then
            cat "$_tmp" > "$_f" 2>/dev/null || true
        fi
        rm -f "$_tmp"
    fi
}

REAL_ROOT="$(resolve_root)"
LIBEXEC="${REAL_ROOT}/usr/libexec/tailscale-ios"
STATE_DIR="${REAL_ROOT}/var/lib/tailscale"
RUN_DIR="${REAL_ROOT}/var/run"
LOG_DIR="${REAL_ROOT}/var/log"
SOCKET="${RUN_DIR}/tailscaled.sock"
ENV_FILE="${REAL_ROOT}/etc/tailscale-ios.env"

export PATH="${REAL_ROOT}/usr/sbin:${REAL_ROOT}/usr/bin:/usr/sbin:/usr/bin:/sbin:/bin"
export TAILSCALE_IOS_JBROOT="${REAL_ROOT}"
export GOMEMLIMIT="${GOMEMLIMIT:-40MiB}"
export GOGC="${GOGC:-25}"
export TS_DEBUG_DISABLE_PORTLIST="true"

# Optional user overrides (e.g. GOMEMLIMIT, GOGC, TAILSCALED_EXTRA_ARGS, TAILSCALE_SSH_DEFAULT_PATH)
if [ -r "$ENV_FILE" ]; then
    # shellcheck disable=SC1090
    . "$ENV_FILE"
fi

if [ -n "${TAILSCALE_SSH_DEFAULT_PATH:-}" ]; then
    export TAILSCALE_SSH_DEFAULT_PATH
elif [ -n "${REAL_ROOT}" ]; then
    export TAILSCALE_SSH_DEFAULT_PATH="${REAL_ROOT}/usr/local/sbin:${REAL_ROOT}/usr/local/bin:${REAL_ROOT}/usr/sbin:${REAL_ROOT}/usr/bin:${REAL_ROOT}/sbin:${REAL_ROOT}/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
fi

mkdir -p "$STATE_DIR" "$RUN_DIR" "$LOG_DIR"
chmod 700 "$STATE_DIR"
rm -f "$SOCKET"

cap_log "${LOG_DIR}/tailscale-ios.log"
cap_log "${LOG_DIR}/tailscale-route-guard.log"

GUARD_PID=""
DAEMON_PID=""

cleanup() {
    if [ -n "$GUARD_PID" ]; then
        kill "$GUARD_PID" 2>/dev/null || true
    fi
    if [ -n "$DAEMON_PID" ]; then
        kill "$DAEMON_PID" 2>/dev/null || true
        wait "$DAEMON_PID" 2>/dev/null || true
    fi
    rm -f "$SOCKET"
}
trap cleanup INT TERM HUP

ROUTE_BIN="${REAL_ROOT}/usr/sbin/route"
if [ ! -x "$ROUTE_BIN" ]; then
    ROUTE_BIN="$(command -v route 2>/dev/null || printf 'route')"
fi

GUARD_LOG="${LOG_DIR}/tailscale-route-guard.log"
if [ -x "${LIBEXEC}/tailscale-route-guard" ]; then
    "${LIBEXEC}/tailscale-route-guard" --route-bin "$ROUTE_BIN" >>"$GUARD_LOG" 2>&1 &
    GUARD_PID=$!
fi

PORT_ARG=""
if [ -n "${TAILSCALED_PORT:-}" ] && [ "${TAILSCALED_PORT}" != "0" ]; then
    PORT_ARG="--port=${TAILSCALED_PORT}"
fi

# shellcheck disable=SC2086
"${LIBEXEC}/tailscaled" \
    --tun=utun \
    --statedir="$STATE_DIR" \
    --socket="$SOCKET" \
    --no-logs-no-support \
    ${PORT_ARG} \
    ${TAILSCALED_EXTRA_ARGS:-} &
DAEMON_PID=$!

set +e
wait "$DAEMON_PID"
RC=$?
set -e

if [ -n "$GUARD_PID" ]; then
    kill "$GUARD_PID" 2>/dev/null || true
    wait "$GUARD_PID" 2>/dev/null || true
fi
exit "$RC"
