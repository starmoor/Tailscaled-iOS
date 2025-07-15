#!/usr/bin/env bash
set -euo pipefail

# Build Debian packages for rootless (iphoneos-arm64) or roothide (iphoneos-arm64e).
# Usage:
#   ./packaging/build-deb.sh rootless
#   ./packaging/build-deb.sh roothide

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="${1:-roothide}"
VERSION="0.2.0"
PKG_ID="com.starmoor.taildesk"
DAEMON_LABEL="com.starmoor.tailscale-ios"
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

echo "[*] Building binaries & TailDesk.app for ARCH=$BUILD_ARCH ($TARGET)..."
make -C "$ROOT_DIR" ARCH="$BUILD_ARCH" binaries

STAGE="$ROOT_DIR/dist/stage-$TARGET"
OUT_DEB="$ROOT_DIR/dist/${PKG_ID}_${VERSION}_${DEB_ARCH}.deb"
rm -rf "$STAGE"
mkdir -p \
    "$STAGE/DEBIAN" \
    "$STAGE${PREFIX}/Applications" \
    "$STAGE${PREFIX}/usr/bin" \
    "$STAGE${PREFIX}/usr/libexec/tailscale-ios" \
    "$STAGE${PREFIX}/usr/share/tailscale-ios/entitlements" \
    "$STAGE${PREFIX}/Library/LaunchDaemons" \
    "$STAGE${PREFIX}/var/lib/tailscale" \
    "$STAGE${PREFIX}/var/log" \
    "$STAGE${PREFIX}/var/run"

for b in tailscaled tailscale tailscale-route-guard taildesk-helper; do
    cp "$ROOT_DIR/build/$BUILD_ARCH/$b" "$STAGE${PREFIX}/usr/libexec/tailscale-ios/$b"
    chmod 0755 "$STAGE${PREFIX}/usr/libexec/tailscale-ios/$b"
done

cp -R "$ROOT_DIR/build/$BUILD_ARCH/TailDesk.app" "$STAGE${PREFIX}/Applications/TailDesk.app"
chmod 0755 "$STAGE${PREFIX}/Applications/TailDesk.app/TailDesk"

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
    "$ROOT_DIR/daemon/${DAEMON_LABEL}.plist" \
    > "$STAGE${PREFIX}/Library/LaunchDaemons/${DAEMON_LABEL}.plist"
chmod 0644 "$STAGE${PREFIX}/Library/LaunchDaemons/${DAEMON_LABEL}.plist"

sign_bin() {
    local ent="$1"
    local bin="$2"
    ldid -Cadhoc -S"$ent" "$bin" 2>/dev/null || ldid -S"$ent" "$bin"
}

if command -v ldid >/dev/null 2>&1; then
    echo "[*] Pre-signing binaries & TailDesk.app with host ldid..."
    for b in tailscaled tailscale tailscale-route-guard taildesk-helper; do
        sign_bin "$ROOT_DIR/entitlements/tailscale-ios.plist" \
                 "$STAGE${PREFIX}/usr/libexec/tailscale-ios/$b"
    done
    sign_bin "$ROOT_DIR/entitlements/tailscale-ios.plist" \
             "$STAGE${PREFIX}/Applications/TailDesk.app/TailDesk"
else
    echo "[!] Warning: ldid not found on build host; binaries will be signed on device in postinst." >&2
fi

# Set setuid bit after signing
chmod 4755 "$STAGE${PREFIX}/usr/libexec/tailscale-ios/taildesk-helper"

cat > "$STAGE/DEBIAN/control" <<EOF
Package: ${PKG_ID}
Name: TailDesk
Version: ${VERSION}
Architecture: ${DEB_ARCH}
Maintainer: Starmoor
Author: Starmoor
Section: Networking
Depends: ldid, network-cmds
Conflicts: com.starmoor.tailscale-ios
Replaces: com.starmoor.tailscale-ios
Depiction: https://repo.rusti.cc/
SileoDepiction: https://repo.rusti.cc/ios/depiction/${PKG_ID}/depiction.json?v=2
Description: Background Tailscale daemon and control app for iOS
 Runs a trimmed tailscaled daemon (v1.106.5) in the background so Tailscale
 stays online alongside other VPN apps. Includes the TailDesk control app,
 two-way Exit Node and Taildrop support, and an automatic route watchdog.
EOF
chmod 0644 "$STAGE/DEBIAN/control"

replace_prefix() {
    local file="$1"
    sed "s|__PREFIX__|${PREFIX}|g" "$file" > "${file}.tmp"
    mv "${file}.tmp" "$file"
}

cat > "$STAGE/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e
PREFIX="__PREFIX__"
LABEL="com.starmoor.tailscale-ios"
ENT="${PREFIX}/usr/share/tailscale-ios/entitlements/tailscale-ios.plist"
LIBEXEC="${PREFIX}/usr/libexec/tailscale-ios"
APP="${PREFIX}/Applications/TailDesk.app"
PLIST="${PREFIX}/Library/LaunchDaemons/${LABEL}.plist"
LDID_BIN="${PREFIX}/usr/bin/ldid"
[ -x "$LDID_BIN" ] || LDID_BIN="$(command -v ldid 2>/dev/null || true)"

sign_on_device() {
    "$LDID_BIN" -Cadhoc -S"$ENT" "$1" 2>/dev/null || "$LDID_BIN" -S"$ENT" "$1" || true
}

if [ -n "$LDID_BIN" ] && [ -x "$LDID_BIN" ]; then
    for b in tailscaled tailscale tailscale-route-guard taildesk-helper; do
        sign_on_device "${LIBEXEC}/${b}"
    done
    sign_on_device "${APP}/TailDesk"
fi

chown 0:0 "${LIBEXEC}/taildesk-helper" 2>/dev/null || true
chmod 4755 "${LIBEXEC}/taildesk-helper"

chmod 0644 "$PLIST"
chown 0:0 "$PLIST" 2>/dev/null || true
mkdir -p "${PREFIX}/var/lib/tailscale" "${PREFIX}/var/log" "${PREFIX}/var/run"
chmod 0700 "${PREFIX}/var/lib/tailscale"

uicache -p "$APP" >/dev/null 2>&1 || true

if [ "$1" = "configure" ]; then
    launchctl bootout "system/${LABEL}" 2>/dev/null || true
    if ! launchctl bootstrap system "$PLIST" 2>/dev/null; then
        sleep 1
        launchctl bootstrap system "$PLIST" 2>/dev/null || launchctl kickstart -k "system/${LABEL}" || true
    fi
fi
exit 0
EOF
replace_prefix "$STAGE/DEBIAN/postinst"
chmod 0755 "$STAGE/DEBIAN/postinst"

cat > "$STAGE/DEBIAN/prerm" <<'EOF'
#!/bin/sh
PREFIX="__PREFIX__"
LABEL="com.starmoor.tailscale-ios"
PLIST="${PREFIX}/Library/LaunchDaemons/${LABEL}.plist"
case "$1" in
    remove|upgrade|deconfigure)
        launchctl bootout "system/${LABEL}" 2>/dev/null || launchctl bootout system "$PLIST" 2>/dev/null || true
        ;;
esac
exit 0
EOF
replace_prefix "$STAGE/DEBIAN/prerm"
chmod 0755 "$STAGE/DEBIAN/prerm"

cat > "$STAGE/DEBIAN/postrm" <<'EOF'
#!/bin/sh
PREFIX="__PREFIX__"
APP="${PREFIX}/Applications/TailDesk.app"
BUNDLE_ID="com.starmoor.taildesk"
case "$1" in
    remove|purge)
        uicache -u "$APP" >/dev/null 2>&1 || true

        rm -f "${PREFIX}/var/run/tailscaled.sock" \
              "${PREFIX}/var/log/tailscale-ios.log" \
              "${PREFIX}/var/log/tailscale-ios.log.trim."* \
              "${PREFIX}/var/log/tailscale-route-guard.log" \
              "${PREFIX}/var/log/tailscale-route-guard.log.trim."* \
              "${PREFIX}/etc/tailscale-ios.env" \
              "${PREFIX}/etc/.tailscale-ios.env."* \
              "${PREFIX}/etc/taildesk.env" 2>/dev/null || true
        rm -rf "${PREFIX}/var/lib/tailscale" \
               "${PREFIX}/tmp/taildrop-inbox" \
               /tmp/taildrop-inbox \
               /rootfs/tmp/taildrop-inbox 2>/dev/null || true

        for base in "${PREFIX}/var/mobile/Library" "/var/mobile/Library" "/rootfs/var/mobile/Library"; do
            [ -d "$base" ] || continue
            rm -f "${base}/Preferences/${BUNDLE_ID}.plist" \
                  "${base}/Cookies/${BUNDLE_ID}.binarycookies" 2>/dev/null || true
            rm -rf "${base}/Caches/${BUNDLE_ID}" \
                   "${base}/HTTPStorages/${BUNDLE_ID}" \
                   "${base}/Saved Application State/${BUNDLE_ID}.savedState" \
                   "${base}/SplashBoard/Snapshots/${BUNDLE_ID}" \
                   "${base}/WebKit/${BUNDLE_ID}" 2>/dev/null || true
        done
        ;;
esac
exit 0
EOF
replace_prefix "$STAGE/DEBIAN/postrm"
chmod 0755 "$STAGE/DEBIAN/postrm"

mkdir -p "$ROOT_DIR/dist"
if command -v dpkg-deb >/dev/null 2>&1; then
    dpkg-deb --root-owner-group -b -Zxz "$STAGE" "$OUT_DEB"
    echo "[+] Built $OUT_DEB"
else
    echo "[!] dpkg-deb not found; staged package tree at $STAGE"
fi
