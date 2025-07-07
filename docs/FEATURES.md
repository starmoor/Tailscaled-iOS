# TailDesk Feature Spec

TailDesk is a resident Tailscale daemon, route watchdog, and native UIKit control app for jailbroken iOS (roothide & rootless).

## Core Capabilities

### 1. Overview & Connection
- Real-time daemon & backend state (`Running`, `Stopped`, `Starting`, `NeedsLogin`, `NeedsMachineAuth`, `NoState`, or daemon stopped)
- One-tap Connect / Disconnect (`WantRunning`)
- Copyable IPv4, IPv6, MagicDNS hostname, Tailnet name, online peer count, active Exit Node badge, TailDesk & bundled Tailscale versions
- Health warning list when `tailscaled` reports issues
- One-tap **Check & Repair Routes** (`tailscale-route-guard --once`)

### 2. Auth & Interactive Login
- Start interactive login (`POST /localapi/v0/login-interactive`)
- Open Auth URL in Safari, Copy Link, or display scannable QR code (`CIQRCodeGenerator`)
- Cancel pending login and restore previous profile when switching/adding accounts
- Direct Admin Console shortcut for `NeedsMachineAuth`

### 3. Devices & Live Disco Ping
- Peer list with search (name, DNS, IP, OS, owner); self pinned first, then online peers, then offline peers
- Exit Node capability indicator & online status dot
- Peer detail sheet: copyable IPv4/IPv6/MagicDNS, OS, owner, connection path (Direct endpoint vs DERP region vs idle), last seen, rx/tx bytes, advertised routes, tags, key expiry
- Continuous Disco Ping (`POST /localapi/v0/ping?ip=<ip>&type=disco`): start/pause/clear, latest/avg/min latency, packet loss %, route type, recent history

### 4. Network & Routing Settings
- Advertise this device as an Exit Node (`0.0.0.0/0` + `::/0`)
- Advertise Subnet Routes (CIDR validation, add & swipe-to-delete)
- Accept Subnet Routes (`RouteAll`)
- Shields Up (`ShieldsUp`)
- Custom device Hostname

### 5. Daemon & Service Control
- Start / Restart / Stop LaunchDaemon (Stop requires confirmation)
- Custom UDP listen port (`0` = random) stored in `etc/taildesk.env` with restart prompt

### 6. Multi-Account Profiles
- List profiles, highlight active profile, switch profile, add new account, delete inactive profile (with confirmation), log out current account (with confirmation)

### 7. Logs & Diagnostics
- Dual log viewer: `tailscaled` log and `tailscale-route-guard` log (last 500 lines)
- Refresh, line-wrap toggle, Copy All, Clear Log (with confirmation)

### 8. Preferences & Links
- In-app language switcher (`System` / `简体中文` / `English` / `日本語`)
- In-app appearance switcher (`System` / `Light` / `Dark`)
- Quick links to Tailscale Admin Console and project homepage

## Deliberate iOS-Specific Decisions
1. **No TUN vs Userspace mode switcher**: iOS daemon runs exclusively on kernel `utun` + gVisor netstack router.
2. **Client `--exit-node` omitted in v1**: `router_userspace_bsd.go` default-route replacement collides with Shadowrocket / iOS default routes; advertising *this* iPhone as an Exit Node is fully supported.
3. **`--accept-dns` hidden**: `GOOS=ios` uses a noop OS DNS configurator so Tailscale never breaks Shadowrocket Fake-IP DNS.
4. **Second log tab maps to `tailscale-route-guard`** alongside a one-tap route repair trigger.
