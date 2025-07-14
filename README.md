# tailscaled for iOS

[English](#english)

iOS 后台 Tailscale 服务与控制 App（TailDesk）。基于官方 [tailscale/tailscale](https://github.com/tailscale/tailscale)（`v1.106.5`）打少量 iOS 补丁构建，切换 Wi-Fi / 蜂窝网络时自动维护组网路由。

## 没用过 Tailscale？

Tailscale 可以把你的手机、家里电脑、NAS、服务器连成同一个虚拟局域网，不需要公网 IP，也不用折腾路由器端口转发。

**常见场景**：出门在外用流量时，可以直接用手机访问家里的 NAS 看电影、远程连电脑、进软路由后台，或者跨设备互传文件。这个插件让 Tailscale 作为服务在后台常驻。

## 支持的功能

- 后台常驻运行，支持开机自启、手动启停与自定义监听端口
- 扫码 / 浏览器登录、多账号切换
- 设备列表、实时 Ping、网络诊断（`netcheck`）
- Exit Node（共享本机或作为客户端使用）、子网路由（接收与广播）
- Taildrop 文件与文本互传

## 环境要求与说明

- 需要越狱 iOS 15+，提供 `roothide`（`iphoneos-arm64e`）与 `rootless`（`iphoneos-arm64`）两种包。
- 默认不接管系统 DNS，避免与 VPN 冲突；访问节点请直接使用 Tailscale IP，或在你的分流规则里自行处理域名。
- 开启全局 Exit Node 时，请先关闭同样接管全局流量的其他 VPN。

## 安装

在 Sileo 添加源 `https://repo.rusti.cc/ios/`，按越狱类型安装 `TailDesk`。登录状态会跨版本保留。

与其他代理类 VPN 并存的分流规则见 [Proxy Rules](#proxy-rules)，界面预览见 [截图](#screenshots--截图)，源码编译见 [Build](#build)。

---

# English

Background Tailscale daemon and control app (TailDesk) for iOS. Built from upstream [tailscale/tailscale](https://github.com/tailscale/tailscale) (`v1.106.5`) with a small iOS patch series and automatic route restoration across network changes.

## New to Tailscale?

Tailscale connects your phone, home computer, NAS, and servers into a single private virtual LAN—no public IP or router port forwarding required.

**Example use case**: When you're out on cellular data, you can reach your home NAS to stream movies, remote into your computer, open your router dashboard, or transfer files between devices. This package keeps Tailscale running as a background service.

## Supported Features

- Resident background daemon with start/stop/restart control and custom UDP port
- Browser / QR code login and multi-account switching
- Device list, live Ping, and on-device `netcheck`
- Exit Node (advertise and use) and subnet routes (accept and advertise)
- Taildrop file and text snippet transfers

## Requirements & Notes

- Requires jailbroken iOS 15+ (`roothide` `iphoneos-arm64e` or `rootless` `iphoneos-arm64`).
- System DNS is intentionally not modified to avoid conflicting with VPN apps. Use Tailscale IPs directly or configure DNS in your VPN rules.
- Pause any other VPN that takes over default routing when using a Global Exit Node.

## Install

Add `https://repo.rusti.cc/ios/` in Sileo and install `TailDesk` for your jailbreak architecture. Login state survives upgrades.

See [Screenshots](#screenshots--截图), [Proxy Rules](#proxy-rules), [Build](#build), or [ARCHITECTURE.md](ARCHITECTURE.md).

---

## Screenshots / 截图

<p align="center">
  <img src="docs/screenshots/overview.png" width="320" alt="TailDesk Overview">
  &nbsp;&nbsp;&nbsp;&nbsp;
  <img src="docs/screenshots/settings.png" width="320" alt="TailDesk Settings">
</p>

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

- Tailscaled-iOS & TailDesk code and patches: [MIT](LICENSE)
- Upstream Tailscale (`v1.106.5`): BSD 3-Clause — see [THIRD_PARTY_LICENSES](THIRD_PARTY_LICENSES)
