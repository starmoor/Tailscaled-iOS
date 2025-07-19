# TailDesk

[English](#english)

iOS 只允许同时激活一个系统 VPN，开了小火箭（Shadowrocket）或其他代理 App，官方 Tailscale 就只能断开？

**TailDesk** 将裁剪版 `tailscaled` 作为越狱 iOS 常驻 LaunchDaemon 直接运行在内核 `utun` 接口上，彻底绕开 `NEPacketTunnelProvider` 单 VPN 槽位限制，并附带原生 UIKit 控制面板与 C 语言路由守护进程。你的 Tailnet 可以与代理 App 长期并存、永不互踢。

## 核心能力

- **与小火箭等 VPN 代理共存**：守护进程直挂内核 `utun`，默认禁用 `AcceptDNS`，不干扰代理 App 的 Fake-IP DNS 与分流规则。
- **常驻后台与自动路由兜底**：独立 C 语言 `tailscale-route-guard` 监听系统网络切换事件，网络抖动或代理重启后自动校验并恢复 `100.64.0.0/10` 路由。
- **原生 UIKit 控制面板**：零网页套壳、零 SpringBoard 注入，覆盖连接开关、设备列表、实时 Disco Ping、多账号切换、二维码登录与实时日志查看。
- **双向 Exit Node 与子网路由**：支持将 iPhone 作为 Exit Node 共享网络，也支持选择全局 Exit Node 与局域网放行；内置紧凑型 CIDR 子网路由编辑器。
- **Taildrop 文件与文本互传**：内置收件箱与点对点发送入口，在手机与局域网/公网设备间直接传输文件或文本片段。
- **本机网络诊断**：直接运行 `netcheck` 检测 UDP 连通性、NAT 类型、公网映射与各 DERP 区域实时延迟。
- **多语言与主题**：内置简体中文、English、Русский，支持跟随系统或手动切换浅色 / 深色外观。

## 安装与使用

### 通过 Sileo 安装

添加源 `https://repo.rusti.cc/ios/`，按越狱环境搜索安装 `TailDesk`：

- **roothide**（如 Dopamine roothide）：`iphoneos-arm64e`
- **rootless**（如 Dopamine / palera1n）：`iphoneos-arm64`

安装后桌面会出现 **TailDesk** 图标，`tailscaled` 守护进程会自动拉起。登录态保存在越狱目录内的 `var/lib/tailscale/tailscaled.state`，跨版本升级无需重新登录。

### 与小火箭共存配置

开启 Shadowrocket 等代理 App 时，只需确保 Tailscale 网段走直连即可，参考下方 [代理共存规则](#shadowrocket--proxy-rules)。

### 源码构建与目录说明

参见文末 [构建指南](#build--构建指南) 与 [ARCHITECTURE.md](ARCHITECTURE.md)。

---

# English

iOS only allows one active system VPN at a time — turning on Shadowrocket or another proxy app immediately tears down the official Tailscale app.

**TailDesk** runs a trimmed `tailscaled` LaunchDaemon directly on a kernel `utun` interface on jailbroken iOS, bypassing the single `NEPacketTunnelProvider` slot limit, paired with a native UIKit control app and a native C route watchdog. Your Tailnet stays online permanently alongside your VPN proxy app.

## Features

- **Coexists with VPN Proxy Apps**: Runs directly on kernel `utun` with `AcceptDNS` disabled by default so Shadowrocket Fake-IP DNS and proxy rules keep working untouched.
- **Resident Daemon & Route Watchdog**: A native C daemon subscribes to Darwin network change notifications and automatically restores `100.64.0.0/10` routes after Wi-Fi/cellular switches or proxy restarts.
- **Pure Native UIKit App**: Zero WebView, zero SpringBoard tweak injection. Manage connection state, peer list, live Disco Ping, multi-account profiles, QR code login, and live logs.
- **Full Exit Node & Subnet Routing**: Advertise your iPhone as an Exit Node or route traffic through a Global Exit Node with LAN access control, plus a structured CIDR subnet route editor.
- **Taildrop Transfers**: Send files or text snippets to any Tailnet peer and receive incoming files in the built-in Inbox.
- **On-Device Network Diagnostics**: Run `netcheck` directly on iPhone to inspect UDP reachability, NAT type, mapped endpoints, and DERP region latencies.
- **Multilingual & Appearance**: Built-in Simplified Chinese, English, and Russian with System / Light / Dark themes.

## Installation

Add `https://repo.rusti.cc/ios/` in Sileo and install `TailDesk` matching your jailbreak:

- **roothide**: `iphoneos-arm64e`
- **rootless**: `iphoneos-arm64`

Once installed, launch **TailDesk** from the Home Screen. The daemon starts automatically and persists login state in `var/lib/tailscale/tailscaled.state` across upgrades.

For proxy coexistence rules and building from source, see [Proxy Rules](#shadowrocket--proxy-rules) and [Build Guide](#build--构建指南) below.

---

## Shadowrocket / Proxy Rules

Add the following rules to Shadowrocket or your proxy subscription so Tailscale traffic bypasses the proxy TUN:

```ini
IP-CIDR,100.64.0.0/10,DIRECT,no-resolve
IP-CIDR6,fd7a:115c:a1e0::/48,DIRECT,no-resolve
```

## Build / 构建指南

### Prerequisites / 环境要求

- macOS with Xcode Command Line Tools (`clang`)
- Go 1.24+
- Theos iOS SDK (`~/theos/sdks/iPhoneOS16.5.sdk` or set `SDK=...`)
- `ldid` and `dpkg-deb`

### Commands / 构建命令

```bash
# Build roothide package (iphoneos-arm64e)
./packaging/build-deb.sh roothide

# Build rootless package (iphoneos-arm64)
./packaging/build-deb.sh rootless
```

The build script fetches pinned upstream Tailscale (`v1.106.5`), applies the 3 minimal iOS compatibility patches under `patches/`, cross-compiles `tailscaled`, `tailscale`, `tailscale-route-guard`, `taildesk-helper`, and `TailDesk.app`, ad-hoc signs all binaries, and outputs `.deb` packages under `dist/`.

## License / 开源协议

- TailDesk code & patches: [MIT License](LICENSE)
- Upstream Tailscale (`v1.106.5`): BSD 3-Clause License — see [THIRD_PARTY_LICENSES](THIRD_PARTY_LICENSES)
