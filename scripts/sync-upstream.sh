#!/usr/bin/env bash
set -euo pipefail

# Upstream Tailscale version checker, patch sync helper, and patch refresher.
#
# Usage:
#   ./scripts/sync-upstream.sh --check [--json]
#   ./scripts/sync-upstream.sh [<tag>] [--no-build]
#   ./scripts/sync-upstream.sh --refresh [<tag>]
#
# Exit codes:
#   0 - Success
#   1 - Usage / network / build error
#   2 - Patch conflict (manual or AI resolution required in vendor/tailscale)

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION_FILE="$ROOT_DIR/UPSTREAM_VERSION"
VENDOR_DIR="$ROOT_DIR/vendor/tailscale"
PATCH_DIR="$ROOT_DIR/patches"
UPSTREAM_REPO="tailscale/tailscale"
SYNC_BRANCH="taildesk-sync"

current_version() {
    tr -d '[:space:]' < "$VERSION_FILE"
}

# Fetch latest stable Tailscale tag (even minor version, e.g. v1.106.x).
fetch_latest_stable() {
    python3 - "$UPSTREAM_REPO" <<'PY'
import json, os, re, sys, urllib.request

repo = sys.argv[1]
url = f"https://api.github.com/repos/{repo}/releases?per_page=30"
headers = {
    "Accept": "application/vnd.github+json",
    "User-Agent": "TailDesk-Upstream-Sync",
}
token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
if token:
    headers["Authorization"] = f"Bearer {token}"

req = urllib.request.Request(url, headers=headers)
with urllib.request.urlopen(req, timeout=20) as resp:
    releases = json.load(resp)

best = None
for r in releases:
    if r.get("draft") or r.get("prerelease"):
        continue
    tag = r.get("tag_name", "")
    m = re.fullmatch(r"v(\d+)\.(\d+)\.(\d+)", tag)
    if not m:
        continue
    major, minor, patch = int(m.group(1)), int(m.group(2)), int(m.group(3))
    if minor % 2 != 0:
        continue
    ver = (major, minor, patch)
    if best is None or ver > best[0]:
        best = (ver, tag, r.get("html_url", ""))

if best is None:
    sys.stderr.write("error: no stable Tailscale release found\n")
    sys.exit(1)

print(f"{best[1]}\t{best[2]}")
PY
}

cmd_check() {
    local as_json=0
    if [[ "${1:-}" == "--json" ]]; then
        as_json=1
    fi

    local cur latest_line latest url up_to_date
    cur="$(current_version)"
    latest_line="$(fetch_latest_stable)"
    latest="${latest_line%%$'\t'*}"
    url="${latest_line#*$'\t'}"

    if [[ "$cur" == "$latest" ]]; then
        up_to_date="true"
    else
        up_to_date="false"
    fi

    if [[ "$as_json" -eq 1 ]]; then
        python3 - "$cur" "$latest" "$url" "$up_to_date" <<'PY'
import json, sys
print(json.dumps({
    "current": sys.argv[1],
    "latest": sys.argv[2],
    "release_url": sys.argv[3],
    "up_to_date": sys.argv[4] == "true",
}, indent=2))
PY
    else
        echo "Current upstream: $cur"
        echo "Latest stable:    $latest"
        echo "Release URL:      $url"
        if [[ "$up_to_date" == "true" ]]; then
            echo "Status:           up to date"
        else
            echo "Status:           update available ($cur -> $latest)"
        fi
    fi
}

ensure_vendor_repo() {
    local ref="$1"
    if [[ ! -d "$VENDOR_DIR/.git" ]]; then
        echo "[*] Cloning $UPSTREAM_REPO ($ref)..."
        git clone --depth 1 --branch "$ref" "https://github.com/$UPSTREAM_REPO.git" "$VENDOR_DIR"
    fi
}

fetch_tag() {
    local tag="$1"
    git -C "$VENDOR_DIR" fetch --depth 1 origin "refs/tags/$tag:refs/tags/$tag"
}

cmd_sync() {
    local target_tag=""
    local no_build=0

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --no-build) no_build=1 ;;
            v*) target_tag="$1" ;;
            *)
                echo "Unknown argument: $1" >&2
                exit 1
                ;;
        esac
        shift
    done

    local old_tag
    old_tag="$(current_version)"

    if [[ -z "$target_tag" ]]; then
        local latest_line
        latest_line="$(fetch_latest_stable)"
        target_tag="${latest_line%%$'\t'*}"
    fi

    if [[ ! "$target_tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        echo "error: invalid tag '$target_tag' (expected vX.Y.Z)" >&2
        exit 1
    fi

    echo "[*] Syncing upstream: $old_tag -> $target_tag"
    ensure_vendor_repo "$old_tag"

    git -C "$VENDOR_DIR" reset --hard HEAD >/dev/null
    git -C "$VENDOR_DIR" clean -fd >/dev/null
    fetch_tag "$target_tag"
    git -C "$VENDOR_DIR" checkout -f "$target_tag" >/dev/null

    local failed_patches=()
    local p
    for p in "$PATCH_DIR"/*.patch; do
        [[ -f "$p" ]] || continue
        if git -C "$VENDOR_DIR" apply --check "$p" >/dev/null 2>&1; then
            echo "[+] Patch clean: $(basename "$p")"
        else
            echo "[!] Patch conflict: $(basename "$p")"
            failed_patches+=("$(basename "$p")")
        fi
    done

    if [[ "${#failed_patches[@]}" -eq 0 ]]; then
        for p in "$PATCH_DIR"/*.patch; do
            [[ -f "$p" ]] || continue
            git -C "$VENDOR_DIR" apply "$p"
        done

        printf '%s\n' "$target_tag" > "$VERSION_FILE"
        rm -f "$ROOT_DIR"/build/*/.patched
        echo "[*] Updated UPSTREAM_VERSION -> $target_tag"

        if [[ "$no_build" -eq 0 ]]; then
            echo "[*] Verifying cross-compilation of tailscaled and tailscale..."
            make -C "$ROOT_DIR" build/arm64/tailscaled build/arm64/tailscale
        fi
        echo "[*] Upstream sync to $target_tag succeeded."
        return 0
    fi

    echo ""
    echo "[!] ${#failed_patches[@]} patch(es) conflicted: ${failed_patches[*]}"
    echo "[*] Preparing rebase branch '$SYNC_BRANCH' in $VENDOR_DIR..."

    fetch_tag "$old_tag"
    git -C "$VENDOR_DIR" checkout -B "$SYNC_BRANCH" "$old_tag" >/dev/null
    for p in "$PATCH_DIR"/*.patch; do
        [[ -f "$p" ]] || continue
        git -C "$VENDOR_DIR" apply "$p"
        git -C "$VENDOR_DIR" add -A
        git -C "$VENDOR_DIR" -c user.name="TailDesk Sync" -c user.email="sync@taildesk.local" \
            commit -m "patch: $(basename "$p")" >/dev/null
    done

    if [[ "$(git -C "$VENDOR_DIR" rev-parse --is-shallow-repository)" == "true" ]]; then
        echo "[*] Fetching additional history for 3-way rebase..."
        git -C "$VENDOR_DIR" fetch --depth=200 origin "$old_tag" "$target_tag" >/dev/null 2>&1 || true
    fi

    if ! git -C "$VENDOR_DIR" rebase "$target_tag"; then
        cat <<EOF

========================================================================
Patch rebase paused due to conflicts ($old_tag -> $target_tag).

Next steps:
  1. Resolve conflicts inside: $VENDOR_DIR
  2. Run: git -C "$VENDOR_DIR" add -A && git -C "$VENDOR_DIR" rebase --continue
     (repeat until rebase completes)
  3. Export updated patches & bump UPSTREAM_VERSION:
     ./scripts/sync-upstream.sh --refresh $target_tag
========================================================================
EOF
        exit 2
    fi

    echo "[*] Rebase succeeded automatically; refreshing patches..."
    cmd_refresh "$target_tag"
    if [[ "$no_build" -eq 0 ]]; then
        make -C "$ROOT_DIR" build/arm64/tailscaled build/arm64/tailscale
    fi
}

cmd_refresh() {
    local target_tag="${1:-}"
    if [[ ! -d "$VENDOR_DIR/.git" ]]; then
        echo "error: $VENDOR_DIR not found" >&2
        exit 1
    fi

    if [[ -d "$VENDOR_DIR/.git/rebase-merge" || -d "$VENDOR_DIR/.git/rebase-apply" ]]; then
        echo "error: rebase still in progress in $VENDOR_DIR" >&2
        exit 1
    fi

    local branch
    branch="$(git -C "$VENDOR_DIR" rev-parse --abbrev-ref HEAD)"
    if [[ "$branch" != "$SYNC_BRANCH" ]]; then
        echo "error: expected branch '$SYNC_BRANCH' in $VENDOR_DIR (got '$branch')" >&2
        exit 1
    fi

    local commits
    commits="$(git -C "$VENDOR_DIR" log --reverse --grep='^patch: ' --format='%H %s')"
    if [[ -z "$commits" ]]; then
        echo "error: no 'patch: <file>' commits found on $SYNC_BRANCH" >&2
        exit 1
    fi

    local sha subj name
    while IFS= read -r line; do
        sha="${line%% *}"
        subj="${line#* }"
        name="${subj#patch: }"
        echo "[*] Exporting patches/$name from $sha"
        git -C "$VENDOR_DIR" diff "${sha}~1" "$sha" > "$PATCH_DIR/$name"
    done <<< "$commits"

    if [[ -n "$target_tag" ]]; then
        printf '%s\n' "$target_tag" > "$VERSION_FILE"
        echo "[*] Updated UPSTREAM_VERSION -> $target_tag"
    fi

    local final_tag
    final_tag="$(current_version)"
    git -C "$VENDOR_DIR" checkout -f "$final_tag" >/dev/null
    git -C "$VENDOR_DIR" branch -D "$SYNC_BRANCH" >/dev/null 2>&1 || true
    rm -f "$ROOT_DIR"/build/*/.patched
    make -C "$ROOT_DIR" patch
    echo "[*] Patches refreshed cleanly against $final_tag."
}

case "${1:-}" in
    --check)
        shift
        cmd_check "$@"
        ;;
    --refresh)
        shift
        cmd_refresh "$@"
        ;;
    -h|--help)
        sed -n '3,16p' "$0"
        ;;
    *)
        cmd_sync "$@"
        ;;
esac
