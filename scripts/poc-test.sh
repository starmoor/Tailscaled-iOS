#!/usr/bin/env bash
set -euo pipefail

# On-device PoC verification script for tailscale-ios (roothide iPhone 15 Pro).
# Requires phone-ssh.py connectivity (USB, WiFi, or Tailscale).

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PHONE_SSH="$HOME/MyProjects/iOS/tools/phone-ssh.py"
DEB_PATH="$(ls -1 "$ROOT_DIR"/dist/com.starmoor.tailscale-ios_*_iphoneos-arm64e.deb 2>/dev/null | tail -n 1 || true)"

if [ -z "$DEB_PATH" ] || [ ! -f "$DEB_PATH" ]; then
    echo "[*] Building roothide deb first..."
    make -C "$ROOT_DIR" deb-roothide
    DEB_PATH="$(ls -1 "$ROOT_DIR"/dist/com.starmoor.tailscale-ios_*_iphoneos-arm64e.deb | tail -n 1)"
fi

echo "[1/4] Checking phone SSH connectivity..."
python3 "$PHONE_SSH" exec 'uname -a && id'

echo "[2/4] Pushing $(basename "$DEB_PATH") to iPhone..."
REMOTE_DEB="/tmp/$(basename "$DEB_PATH")"
python3 "$PHONE_SSH" push "$DEB_PATH" "$REMOTE_DEB"

echo "[3/4] Installing package as root..."
python3 "$PHONE_SSH" exec "dpkg -i '$REMOTE_DEB' && rm -f '$REMOTE_DEB'"

echo "[4/4] Verifying daemon, socket, utun, and route..."
python3 "$PHONE_SSH" exec '
set -e
echo "--- socket ---"
tailscale-ios socket
ls -la "$(tailscale-ios socket)" || true
echo "--- tailscale status ---"
tailscale-ios status || true
echo "--- utun interfaces ---"
/usr/sbin/ifconfig | grep -E "^utun|inet 100\.|inet6 fd7a:" || true
echo "--- route 100.64.0.1 ---"
/usr/sbin/route -n get 100.64.0.1 || true
echo "--- daemon log tail ---"
tailscale-ios logs 30 || true
'
