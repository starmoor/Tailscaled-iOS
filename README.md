# TailDesk

[English](#english)

面向越狱 iOS 的后台 Tailscale 服务与原生控制 App，基于官方 [tailscale/tailscale](https://github.com/tailscale/tailscale) 源码（`v1.106.5`）打少量 iOS 补丁构建。

它以系统后台进程运行，**不占用 iOS 唯一的系统 VPN 槽位**，可以与其他 VPN 或代理类应用同时开启、互不顶掉，并附带独立的原生控制界面（不注入系统桌面，也非网页套壳）。

## 主要功能

- **后台常驻与路由自愈**：不占系统 VPN 槽位，手机切换 Wi-Fi / 蜂窝网络或重启其他 VPN 后自动恢复组网路由。
- **双向 Exit Node 与子网路由**：可以把 iPhone 共享为 Exit Node 给其他设备当出口，也可以让本机流量经其他 Exit Node 转发；支持接收与广播子网路由。
- **Taildrop 文件与文本互传**：内置收件箱，支持在 iPhone 与其他组网设备之间直接收发文件和文本片段。
- **设备管理与实时测速**：查看组网设备状态、连接路径（直连或中继）并随时发起实时 Ping 测速；支持扫码登录与多账号切换。
- **网络诊断与运行状态**：在手机上直接检测 UDP、NAT 类型与各中继节点延迟，查看后台内存占用、运行时长与实时日志。

## 适用范围与说明

- 仅支持越狱 iOS 15+，提供 `roothide`（`iphoneos-arm64e`）与 `rootless`（`iphoneos-arm64`）两种安装包。
- 为避免与其他 VPN 应用的 DNS 产生冲突，默认不接管系统 DNS；访问组网设备请直接使用 Tailscale IP，或在你的代理规则中自行处理域名解析。
- 将本机作为 Exit Node 共享网络时，可与其他 VPN 同时运行；若开启「全局 Exit Node」，请先关闭同样接管全局流量的其他 VPN。

## 安装

在 Sileo 添加源 `https://repo.rusti.cc/ios/`，按越狱类型搜索安装 `TailDesk` 即可。登录状态保存在越狱目录内，覆盖升级无需重新登录。

如需与其他代理类 VPN 并存，参考文末 [分流规则](#proxy-rules)；源码构建见 [构建指南](#build)。

---

# English

A root-level Tailscale daemon and native control app for jailbroken iOS, built from upstream [tailscale/tailscale](https://github.com/tailscale/tailscale) (`v1.106.5`) with a small iOS patch series.

Because it runs as a background service instead of claiming iOS's single system VPN slot, Tailscale stays online alongside other VPN apps. It comes with a standalone native UIKit app — no tweak injection and no WebView.

## Features

- **Runs Alongside Other VPN Apps**: Does not occupy the system VPN slot, with a background watchdog that restores Tailnet routes after Wi-Fi/cellular changes.
- **Two-Way Exit Node & Subnet Routes**: Share your iPhone as an Exit Node or route traffic through another Exit Node, plus accept and advertise subnet routes.
- **Taildrop File & Text Transfer**: Built-in inbox and peer sending for files and text snippets across your Tailnet.
- **Devices, Live Ping & Multi-Account**: Inspect peer status and connection paths, run live Ping tests, sign in via browser or QR code, and switch between accounts.
- **On-Device Diagnostics & Logs**: Check UDP reachability, NAT type, and relay latencies directly on iPhone, plus view memory usage, uptime, and live logs.

## Scope & Notes

- Requires jailbroken iOS 15+ (`roothide` `iphoneos-arm64e` or `rootless` `iphoneos-arm64`).
- System DNS is intentionally left untouched so Tailscale does not conflict with other VPN apps. Reach peers via their Tailscale IPs or handle MagicDNS in your VPN rules.
- Advertising the iPhone as an Exit Node works alongside other VPN apps; when using a Global Exit Node, pause any other VPN that takes over default routing.

## Install

Add `https://repo.rusti.cc/ios/` in Sileo and install `TailDesk` matching your jailbreak. Login state is preserved across upgrades.

See [Proxy Rules](#proxy-rules) for coexistence rules, [Build](#build) for building from source, or [ARCHITECTURE.md](ARCHITECTURE.md) for repository layout.

---

## Proxy Rules

If you run a rule-based VPN app alongside TailDesk, bypass Tailscale's address ranges so Tailnet traffic goes direct:

```ini
IP-CIDR,100.64.0.0/10,DIRECT,no-resolve
IP-CIDR6,fd7a:115c:a1e0::/48,DIRECT,no-resolve
```

## Build

Requires macOS with Xcode Command Line Tools (`clang`), Go 1.24+, a Theos iOS SDK (`~/theos/sdks/iPhoneOS16.5.sdk` or override `SDK=...`), `ldid`, and `dpkg-deb`.

```bash
# roothide (iphoneos-arm64e)
./packaging/build-deb.sh roothide

# rootless (iphoneos-arm64)
./packaging/build-deb.sh rootless
```

Outputs `.deb` packages under `dist/`.

## License

- TailDesk code and patches: [MIT](LICENSE)
- Upstream Tailscale (`v1.106.5`): BSD 3-Clause — see [THIRD_PARTY_LICENSES](THIRD_PARTY_LICENSES)
