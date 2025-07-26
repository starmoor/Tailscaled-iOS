# TailDesk

[English](#english)

越狱 iOS 后台 Tailscale 服务与控制 App，基于官方 [tailscale/tailscale](https://github.com/tailscale/tailscale)（`v1.106.5`）打少量 iOS 补丁构建。

它以系统后台进程运行，**不占用 iOS 唯一的系统 VPN 槽位**，可与其他 VPN 同时开启；切换 Wi-Fi / 蜂窝网络时自动维护组网路由。

## 支持的功能

- 后台常驻运行，支持开机自启与手动启停、自定义监听端口
- 扫码 / 浏览器登录、多账号切换
- 设备列表、实时 Ping、网络诊断（`netcheck`）
- Exit Node（共享本机或作为客户端使用）、子网路由（接收与广播）
- Taildrop 文件与文本互传
- 进程资源占用查看与实时日志

## 说明与限制

- 仅支持越狱 iOS 15+，提供 `roothide`（`iphoneos-arm64e`）与 `rootless`（`iphoneos-arm64`）两种包。
- 默认不接管系统 DNS，避免与其他 VPN 冲突；访问节点请直接使用 Tailscale IP，或在你的分流规则里自行处理域名。
- 开启全局 Exit Node 时，请先关闭同样接管全局流量的其他 VPN。

## 安装

在 Sileo 添加源 `https://repo.rusti.cc/ios/`，按越狱类型安装 `TailDesk`。登录状态会跨版本保留。

与其他代理类 VPN 并存的分流规则见 [Proxy Rules](#proxy-rules)，源码编译见 [Build](#build)。

---

# English

Background Tailscale daemon and control app for jailbroken iOS, built from upstream [tailscale/tailscale](https://github.com/tailscale/tailscale) (`v1.106.5`) with a small iOS patch series.

Runs as a background service without claiming iOS's single system VPN slot, so it stays online alongside other VPN apps, with a route watchdog that restores Tailnet routes across network changes.

## Supported Features

- Resident daemon with start/stop/restart control and custom UDP port
- Browser / QR code login and multi-account switching
- Device list, live Ping, and on-device `netcheck`
- Exit Node (advertise and use) and subnet routes (accept and advertise)
- Taildrop file and text snippet transfers
- Live CPU/memory stats and daemon logs

## Notes & Limitations

- Requires jailbroken iOS 15+ (`roothide` `iphoneos-arm64e` or `rootless` `iphoneos-arm64`).
- System DNS is intentionally not modified to avoid conflicting with other VPN apps. Use Tailscale IPs directly or configure DNS in your VPN rules.
- Pause any other VPN that takes over default routing when using a Global Exit Node.

## Install

Add `https://repo.rusti.cc/ios/` in Sileo and install `TailDesk` for your jailbreak architecture. Login state survives upgrades.

See [Proxy Rules](#proxy-rules), [Build](#build), or [ARCHITECTURE.md](ARCHITECTURE.md).

---

## Proxy Rules

If you run a rule-based VPN app alongside TailDesk, bypass Tailscale's address ranges:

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
