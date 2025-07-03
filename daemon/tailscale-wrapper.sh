#!/bin/sh
set -eu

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
BIN="${REAL_ROOT}/usr/libexec/tailscale-ios/tailscale"
SOCK="${REAL_ROOT}/var/run/tailscaled.sock"

has_socket=0
for arg in "$@"; do
    case "$arg" in
        --socket|--socket=*)
            has_socket=1
            break
            ;;
    esac
done

if [ "$has_socket" -eq 1 ]; then
    exec "$BIN" "$@"
else
    exec "$BIN" --socket="$SOCK" "$@"
fi
