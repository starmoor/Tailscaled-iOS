# TailDesk Feature Spec

TailDesk is a resident Tailscale daemon, route watchdog, and native UIKit control app for jailbroken iOS (roothide & rootless).

## Core Capabilities

### 1. Overview & Connection
- Real-time daemon & backend state (`Running`, `Stopped`, `Starting`, `NeedsLogin`, `NeedsMachineAuth`, or daemon stopped) with full transition state machine and fast-verify polling
- One-tap Connect / Disconnect (`WantRunning`) and LaunchDaemon Start / Restart / Stop
- Interactive summary metrics: tap **Online Devices** to jump to Devices, **Offer Exit Node** to highlight the Settings switch, or **Global Exit Node** to open the Exit Node selector
- Copyable Hostname, IPv4, IPv6, and MagicDNS hostname; health warning list when `tailscaled` reports issues
- Quick Actions: **Taildrop Inbox** (with waiting-files badge), **Network Diagnostics**, and **Check & Repair Routes**

### 2. Auth & Interactive Login
- Start interactive login (`POST /localapi/v0/login-interactive`)
- Open Auth URL in Safari, Copy Link, or display scannable QR code (`CIQRCodeGenerator`)
- Cancel pending login and restore previous profile when switching/adding accounts
- Direct Admin Console shortcut for `NeedsMachineAuth`

### 3. Devices, Taildrop & Live Disco Ping
- Peer list with search (name, DNS, IP, OS, owner); self pinned first, then online peers, then offline peers
- Peer detail sheet: copyable IPv4/IPv6/MagicDNS, OS, owner, connection path (Direct endpoint vs DERP region vs idle; Home DERP for self), last seen, rx/tx bytes, advertised routes, tags, key expiry
- Continuous Disco Ping (`POST /localapi/v0/ping?ip=<ip>&type=disco`): start/pause/clear, latest/avg/min latency, packet loss %, route type, recent history
- Peer-to-peer **Taildrop**: send files via `UIDocumentPickerViewController` or text snippets (`snippet-HHMMSS.txt`), and manage incoming files in the **Taildrop Inbox** (preview text, 1-tap copy, iOS Share Sheet, swipe-to-delete)

### 4. Network, Exit Node & Subnet Routing
- **Global Exit Node**: select any peer advertising an Exit Node (uses `/1` split routes on iOS to avoid colliding with the system default gateway), toggle **Allow LAN Access** (`ExitNodeAllowLANAccess`), with live switching transition feedback
- **Advertise Exit Node**: share this iPhone's network as an Exit Node (`0.0.0.0/0` + `::/0`)
- **Subnet Routes**: toggle **Accept Routes** (`RouteAll`), add IPv4/IPv6 CIDR routes via compact structured CIDR input, and swipe-to-delete
- **Shields Up** (`ShieldsUp`), **Tailscale SSH** (`RunSSH`, off by default, confirmation prompt on enable, live ACL policy warning indicator and Overview `IP:22` quick entry), and custom device **Hostname**

### 5. Network Diagnostics & Route Watchdog
- **Network Diagnostics**: runs `tailscale netcheck --format=json` via `taildesk-helper` combined with `/localapi/v0/derpmap` to display UDP status, NAT type, mapped IPv4/IPv6 endpoints, port mapping protocols, Home DERP, and color-coded DERP region latencies
- **Route Watchdog**: `tailscale-route-guard` subscribes to `com.apple.system.config.network_change` and auto-restores `100.64.0.0/10` and `fd7a:115c:a1e0::/48` routes

### 6. Daemon & Multi-Account Profiles
- Start / Restart / Stop LaunchDaemon (Stop requires confirmation)
- Custom UDP listen port (`0` = random, or `1024–65535`) stored in `etc/taildesk.env` with restart prompt
- Multi-account profiles: list, switch, add, delete inactive profile, log out current account

### 7. Logs & Preferences
- Dual log viewer: `tailscaled` log and `tailscale-route-guard` log (last 500 lines) with line-wrap toggle (full date when wrapped, compact `HH:MM:SS` on single-line), syntax highlighting, Copy All, and Clear Log
- In-app language switcher (`System` / `简体中文` / `English` / `Русский`)
- In-app appearance switcher (`System` / `Light` / `Dark`)
- Version check against upstream Tailscale releases and external links to Admin Console & GitHub

## Deliberate iOS-Specific Decisions
1. **No TUN vs Userspace mode switcher**: iOS daemon runs exclusively on kernel `utun` + gVisor netstack router.
2. **`AcceptDNS` intentionally disabled**: `GOOS=ios` uses a noop OS DNS configurator so Tailscale never breaks Shadowrocket Fake-IP DNS.
3. **`/1` split routes for Global Exit Node**: replaces `0.0.0.0/0` with `0.0.0.0/1` + `128.0.0.0/1` (and `::/1` + `8000::/1`) so iOS never rejects default-route additions with `File exists`.
