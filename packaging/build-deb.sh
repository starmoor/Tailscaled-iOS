#!/usr/bin/env bash
set -euo pipefail

# Build Debian packages for rootless (iphoneos-arm64) or roothide (iphoneos-arm64e).
# Usage:
#   ./packaging/build-deb.sh rootless
#   ./packaging/build-deb.sh roothide

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="${1:-roothide}"
VERSION="0.1.0"
PKG_ID="com.starmoor.tailscale-ios"
BUILD_ARCH="arm64"

case "$TARGET" in
    rootless)
        DEB_ARCH="iphoneos-arm64"
        PREFIX="/var/jb"
        ;;
    roothide)
        DEB_ARCH="iphoneos-arm64e"
        PREFIX=""
        ;;
    *)
        echo "Usage: $0 <rootless|roothide>" >&2
        exit 2
        ;;
esac

echo "[*] Building binaries for ARCH=$BUILD_ARCH ($TARGET)..."
make -C "$ROOT_DIR" ARCH="$BUILD_ARCH" binaries

STAGE="$ROOT_DIR/dist/stage-$TARGET"
OUT_DEB="$ROOT_DIR/dist/${PKG_ID}_${VERSION}_${DEB_ARCH}.deb"
rm -rf "$STAGE"
mkdir -p \
    "$STAGE/DEBIAN" \
    "$STAGE${PREFIX}/usr/bin" \
    "$STAGE${PREFIX}/usr/libexec/tailscale-ios" \
    "$STAGE${PREFIX}/usr/share/tailscale-ios/entitlements" \
    "$STAGE${PREFIX}/Library/LaunchDaemons" \
    "$STAGE${PREFIX}/var/lib/tailscale" \
    "$STAGE${PREFIX}/var/log" \
    "$STAGE${PREFIX}/var/run"

for b in tailscaled tailscale tailscale-route-guard; do
    cp "$ROOT_DIR/build/$BUILD_ARCH/$b" "$STAGE${PREFIX}/usr/libexec/tailscale-ios/$b"
    chmod 0755 "$STAGE${PREFIX}/usr/libexec/tailscale-ios/$b"
done

cp "$ROOT_DIR/daemon/tailscaled-wrapper.sh" "$STAGE${PREFIX}/usr/libexec/tailscale-ios/tailscaled-wrapper.sh"
chmod 0755 "$STAGE${PREFIX}/usr/libexec/tailscale-ios/tailscaled-wrapper.sh"

cp "$ROOT_DIR/daemon/tailscale-wrapper.sh" "$STAGE${PREFIX}/usr/bin/tailscale"
chmod 0755 "$STAGE${PREFIX}/usr/bin/tailscale"

cp "$ROOT_DIR/daemon/tailscale-ios-ctl.sh" "$STAGE${PREFIX}/usr/bin/tailscale-ios"
chmod 0755 "$STAGE${PREFIX}/usr/bin/tailscale-ios"

cp "$ROOT_DIR/entitlements/tailscale-ios.plist" \
   "$STAGE${PREFIX}/usr/share/tailscale-ios/entitlements/tailscale-ios.plist"
chmod 0644 "$STAGE${PREFIX}/usr/share/tailscale-ios/entitlements/tailscale-ios.plist"

sed "s|__PREFIX__|${PREFIX}|g" \
    "$ROOT_DIR/daemon/com.starmoor.tailscale-ios.plist" \
    > "$STAGE${PREFIX}/Library/LaunchDaemons/${PKG_ID}.plist"
chmod 0644 "$STAGE${PREFIX}/Library/LaunchDaemons/${PKG_ID}.plist"

sign_bin() {
    local ent="$1"
    local bin="$2"
    ldid -Cadhoc -S"$ent" "$bin" 2>/dev/null || ldid -S"$ent" "$bin"
}

if command -v ldid >/dev/null 2>&1; then
    echo "[*] Pre-signing binaries with host ldid..."
    for b in tailscaled tailscale tailscale-route-guard; do
        sign_bin "$ROOT_DIR/entitlements/tailscale-ios.plist" \
                 "$STAGE${PREFIX}/usr/libexec/tailscale-ios/$b"
    done
else
    echo "[!] Warning: ldid not found on build host; binaries will be signed on device in postinst." >&2
fi

cat > "$STAGE/DEBIAN/control" <<EOF
Package: ${PKG_ID}
Name: tailscale-ios
Version: ${VERSION}
Architecture: ${DEB_ARCH}
Maintainer: Starmoor
Section: Networking
Depends: ldid, network-cmds
Description: Resident Tailscale daemon and route guard for jailbroken iOS
 Runs a trimmed tailscaled LaunchDaemon directly on a kernel utun interface,
 bypassing the iOS single-NEPacketTunnelProvider VPN slot limit so Tailscale
 can coexist with Shadowrocket and other VPN proxy apps.
 Includes a lightweight Darwin network_change route watchdog for 100.64.0.0/10.
EOF
chmod 0644 "$STAGE/DEBIAN/control"

cat > "$STAGE/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e
PREFIX="__PREFIX__"
LABEL="com.starmoor.tailscale-ios"
ENT="${PREFIX}/usr/share/tailscale-ios/entitlements/tailscale-ios.plist"
LIBEXEC="${PREFIX}/usr/libexec/tailscale-ios"
PLIST="${PREFIX}/Library/LaunchDaemons/${LABEL}.plist"
LDID_BIN="${PREFIX}/usr/bin/ldid"
[ -x "$LDID_BIN" ] || LDID_BIN="$(command -v ldid 2>/dev/null || true)"

if [ -n "$LDID_BIN" ] && [ -x "$LDID_BIN" ]; then
    for b in tailscaled tailscale tailscale-route-guard; do
        "$LDID_BIN" -Cadhoc -S"$ENT" "${LIBEXEC}/${b}" || true
    done
fi

chmod 0644 "$PLIST"
chown 0:0 "$PLIST" 2>/dev/null || true
mkdir -p "${PREFIX}/var/lib/tailscale" "${PREFIX}/var/log" "${PREFIX}/var/run"
chmod 0700 "${PREFIX}/var/lib/tailscale"

if [ "$1" = "configure" ]; then
    launchctl bootout "system/${LABEL}" 2>/dev/null || true
    launchctl bootstrap system "$PLIST" 2>/dev/null || launchctl kickstart -k "system/${LABEL}" || true
fi
exit 0
EOF
sed -i '' "s|__PREFIX__|${PREFIX}|g" "$STAGE/DEBIAN/postinst"
chmod 0755 "$STAGE/DEBIAN/postinst"

cat > "$STAGE/DEBIAN/prerm" <<'EOF'
#!/bin/sh
set -e
PREFIX="__PREFIX__"
LABEL="com.starmoor.tailscale-ios"
PLIST="${PREFIX}/Library/LaunchDaemons/${LABEL}.plist"
if [ "$1" = "remove" ] || [ "$1" = "upgrade" ]; then
    launchctl bootout "system/${LABEL}" 2>/dev/null || launchctl bootout system "$PLIST" 2>/dev/null || true
fi
exit 0
EOF
sed -i '' "s|__PREFIX__|${PREFIX}|g" "$STAGE/DEBIAN/prerm"
chmod 0755 "$STAGE/DEBIAN/prerm"

mkdir -p "$ROOT_DIR/dist"
if command -v dpkg-deb >/dev/null 2>&1; then
    dpkg-deb --root-owner-group -b -Zxz "$STAGE" "$OUT_DEB"
    echo "[+] Built $OUT_DEB"
else
    echo "[!] dpkg-deb not found; staged package tree at $STAGE"
fi
