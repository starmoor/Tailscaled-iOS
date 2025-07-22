# TailDesk

[English](#english)

越狱 iOS 上的常驻 Tailscale 守护进程与原生控制 App。

iOS 系统只提供一个 `NEPacketTunnelProvider` VPN 槽位，平时开着 Shadowrocket、Surge 这类代理 App 时，官方 Tailscale 就会被顶掉。TailDesk 把裁剪编译的上游 `tailscaled`（当前基线 `v1.106.5`）做成 LaunchDaemon，直接挂在内核 `utun` 接口上，再配一个 C 写的路由守护进程和纯 UIKit 控制面板，让 Tailscale 在后台长期运行而不抢系统 VPN 槽位。

## 里面有什么

安装后包含四个部分，不注入 SpringBoard，也不依赖网页套壳：

- `tailscaled` + `tailscale`：基于上游 `v1.106.5` 打了 3 个小型 iOS 补丁交叉编译，去除了服务端和桌面端无关模块。
- `tailscale-route-guard`：常驻 C 守护进程，订阅系统 `network_change` 通知；切换 Wi-Fi / 蜂窝或重启代理导致路由丢失时，自动补回 `100.64.0.0/10` 与 `fd7a:115c:a1e0::/48`。
- `taildesk-helper`：白名单提权助手，负责启停 LaunchDaemon、读取日志、跑 `netcheck` 以及处理需要 root 权限的 LocalAPI 写操作。
- `TailDesk.app`：纯 Objective-C / UIKit 写的桌面控制面板，支持简体中文、English、Русский 与浅色 / 深色外观。

App 内可以直接完成：

- 连接开关、登录二维码与多账号切换
- 设备列表、连接路径查看与实时 Disco Ping
- Taildrop 收件箱和向其他节点发送文件或文本片段
- 作为 Exit Node 共享本机网络，或选择全局 Exit Node 与局域网放行
- 接收与广播子网路由
- 本机 `netcheck`（UDP、NAT 类型、DERP 区域延迟）与手动路由校验修复
- 查看 `tailscaled` 与路由守护实时日志、修改监听端口

## 使用边界与已知取舍

- 仅支持 iOS 15+ 越狱环境，提供 `roothide`（`iphoneos-arm64e`）与 `rootless`（`iphoneos-arm64`）两种包；非越狱设备无法使用。
- 为了不破坏 Shadowrocket 等代理 App 的 Fake-IP DNS，`GOOS=ios` 下默认禁用 `AcceptDNS`。访问组网设备请直接使用 Tailscale IP，或在代理配置里自行接管 MagicDNS。
- 本机作为 Exit Node 可以与代理共存；但开启「全局 Exit Node」时，内核会写入 `/1` 分裂默认路由，如果同时开着接管全局的代理 App 会发生路由抢占，建议关闭代理后使用全局 Exit Node。

## 安装

在 Sileo 添加源 `https://repo.rusti.cc/ios/`，按越狱类型安装 `TailDesk` 即可。登录态保存在越狱目录的 `var/lib/tailscale/tailscaled.state`，覆盖升级不会掉登录。

代理 App 并存规则见 [Proxy Rules](#proxy-rules)，源码编译见 [Build](#build)，模块结构见 [ARCHITECTURE.md](ARCHITECTURE.md)。

---

# English

A resident Tailscale daemon, route watchdog, and native UIKit control app for jailbroken iOS.

iOS only allows one active `NEPacketTunnelProvider` VPN at a time, so running Shadowrocket or Surge kicks off the App Store Tailscale app. TailDesk runs a trimmed upstream `tailscaled` (`v1.106.5`, with three small iOS patches) as a LaunchDaemon directly on a kernel `utun` interface, paired with a native C route guard and a standalone UIKit app. No SpringBoard injection and no WebView wrapper.

## What's Included

- `tailscaled` and `tailscale`: cross-compiled from upstream `v1.106.5` with server/desktop-only features stripped.
- `tailscale-route-guard`: a small C daemon listening to Darwin `network_change` notifications to restore `100.64.0.0/10` and `fd7a:115c:a1e0::/48` routes whenever Wi-Fi/cellular switches or proxy restarts drop them.
- `taildesk-helper`: allowlisted setuid-root helper for LaunchDaemon control, log reading, `netcheck`, and LocalAPI write requests.
- `TailDesk.app`: pure Objective-C / UIKit app with Simplified Chinese, English, and Russian localization plus Light/Dark themes.

From the app you can toggle connection state, sign in via browser or QR code, switch accounts, browse peers, run live Disco Ping, send and receive Taildrop files or text snippets, advertise or use an Exit Node, manage subnet routes, run on-device `netcheck`, and inspect both daemon and route-guard logs.

## Trade-offs & Scope

- Requires jailbroken iOS 15+ (`roothide` `iphoneos-arm64e` or `rootless` `iphoneos-arm64`). Does not work on stock iOS.
- `AcceptDNS` is disabled by design so `tailscaled` does not clobber Shadowrocket Fake-IP DNS. Use Tailscale IPs directly or handle MagicDNS in your proxy rules.
- Advertising the iPhone as an Exit Node works alongside proxy apps. Using a Global Exit Node installs `/1` split default routes, which will conflict with a proxy TUN taking over default traffic — pause the proxy app when routing all traffic through a Global Exit Node.

## Install

Add `https://repo.rusti.cc/ios/` in Sileo and install `TailDesk` for your jailbreak architecture. Daemon state lives at `var/lib/tailscale/tailscaled.state` inside the jailbreak prefix and survives package upgrades.

See [Proxy Rules](#proxy-rules) and [Build](#build) below, or [ARCHITECTURE.md](ARCHITECTURE.md) for layout details.

---

## Proxy Rules

Add these direct rules to Shadowrocket or your proxy config so Tailnet traffic bypasses the proxy TUN:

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

The script pulls upstream Tailscale `v1.106.5`, applies the patches under `patches/`, cross-compiles all binaries and `TailDesk.app`, signs them, and writes `.deb` packages to `dist/`.

## License

- TailDesk code and patches: [MIT](LICENSE)
- Upstream Tailscale (`v1.106.5`): BSD 3-Clause — see [THIRD_PARTY_LICENSES](THIRD_PARTY_LICENSES)
