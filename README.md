# tailscaled for iOS

[English](#english)

iOS 后台 Tailscale 服务与控制 App（TailDesk）。基于官方 [tailscale/tailscale](https://github.com/tailscale/tailscale) `v1.106.5` 打少量 iOS 补丁构建，切换 Wi-Fi 与蜂窝网络时自动维护组网路由。

## 相比官方 App 与 Shadowrocket 有什么变化？

**相比非越狱官方 Tailscale App**

- **不占系统 VPN 槽位**：iOS 同一时间只能开一个 VPN，官方 App 无法和 Shadowrocket、Surge、Stash 等代理软件同时运行。作为后台服务直接创建独立虚拟网卡，代理和组网可以长期并存。
- **没有 50MB 内存上限**：官方 App 运行在系统 VPN 扩展沙盒中，高码率串流或长时间后台容易被系统查杀断连。独立守护进程常驻后台且开机自启，大流量访问 NAS 或传文件更稳定。
- **补齐共享能力**：官方 iOS 客户端无法把手机本身作为 Exit Node 或子网路由器对外共享，后台服务支持完整的双向角色。
- **内置 Tailscale SSH 兜底**：官方 iOS 客户端不支持作为 SSH 服务端。这里内置 Tailscale SSH，按需开启后可在 OpenSSH 异常时作为备用远程通道。

**相比 Shadowrocket 内置 Tailscale**

- **完整官方客户端与双向组网**：代理软件内置实现通常只提供单向出站代理，这里运行完整的官方 `tailscaled`，支持其他设备反向访问本机与 NAT 直连打洞，并保留下方全部原生功能。
- **独立于代理软件运行**：重启、切换或关闭代理 App 都不会让组网断开。

## 没用过 Tailscale？

Tailscale 可以把你的手机、家里电脑、NAS、服务器连成同一个虚拟局域网，不需要公网 IP，也不用折腾路由器端口转发。

**常见场景**：出门在外用流量时，可以直接用手机访问家里的 NAS 看电影、远程连电脑、进软路由后台，或者跨设备互传文件。

## 支持的功能

- 后台常驻运行，支持开机自启、手动启停与自定义监听端口
- 扫码 / 浏览器登录、多账号切换
- 设备列表、实时 Ping、网络诊断（`netcheck`）
- Exit Node 共享与使用、子网路由接收与广播
- Tailscale SSH，默认关闭、按需开启
- Taildrop 文件与文本互传

## iOS 补丁

基于官方源码仅应用 4 个补丁：

- **BSD 路由适配**：支持 iOS `utun` 路由管理与 `route delete` 命令；将 `/0` 默认路由拆为两条 `/1` 路由，避免覆盖系统默认网关。
- **跳过系统 DNS 修改**：在 iOS 上启用 noop DNS 管理器，不修改系统 DNS。
- **守护进程与 Exit Node 兼容**：将 `ios` 纳入 `utun` 命名、netstack 子网处理、接口识别与 Unix socket 对端凭据校验，并改用 Go `net` 包处理 Exit Node DNS 转发。
- **Tailscale SSH 适配**：为 `ios` 开放 `tailssh` 编译，补齐 16 组权限上限、文件描述符清理、`os.Executable()` 回退，以及兼容 `roothide` 与 `rootless` 的登录 shell 路径解析。

## 环境要求与说明

- 需要越狱 iOS 15+，提供 `roothide`（`iphoneos-arm64e`）与 `rootless`（`iphoneos-arm64`）两种包。
- 默认不接管系统 DNS，避免与 VPN 冲突；访问节点请直接使用 Tailscale IP，或在你的分流规则里自行处理域名。
- 开启全局 Exit Node 时，请先关闭同样接管全局流量的其他 VPN。

## 安装

在 Sileo 添加源 `https://repo.rusti.cc/ios/`，按越狱类型安装 `TailDesk`。登录状态会跨版本保留。

与其他代理类 VPN 并存的分流规则见 [Proxy Rules](#proxy-rules)，界面预览见 [截图](#screenshots--截图)，源码编译见 [Build](#build)。

---

# English

Background Tailscale daemon and control app (TailDesk) for iOS. Built from upstream [tailscale/tailscale](https://github.com/tailscale/tailscale) `v1.106.5` with a small iOS patch series and automatic route restoration across network changes.

## What Changes Compared to the Official App & Shadowrocket?

**Compared to the stock iOS Tailscale app**

- **No VPN slot conflict**: Stock iOS allows only one active VPN at a time, so the official app cannot run alongside Shadowrocket, Surge, or Stash. Running as a background daemon with its own virtual interface lets your proxy VPN and Tailscale coexist.
- **No 50MB memory ceiling**: The official app runs inside a sandboxed VPN extension that iOS kills under heavy throughput or long background uptime. A standalone daemon stays resident across reboots and handles high-bitrate NAS streaming or large transfers reliably.
- **Full node capabilities**: Unlike the stock iOS app, this daemon can advertise the device itself as an Exit Node or subnet router.
- **Built-in Tailscale SSH fallback**: The stock iOS app cannot act as an SSH server. Tailscale SSH is built in and can be enabled on demand as a fallback remote shell if OpenSSH goes down.

**Compared to Shadowrocket's built-in Tailscale**

- **Full upstream daemon and two-way mesh**: Proxy apps typically offer outbound-only access to peers. Running upstream `tailscaled` enables inbound access from other peers, direct NAT traversal, and the full native feature set below.
- **Independent lifecycle**: Stopping, restarting, or switching your proxy app never drops your Tailscale connection.

## New to Tailscale?

Tailscale connects your phone, home computer, NAS, and servers into a single private virtual LAN—no public IP or router port forwarding required.

**Example use case**: When you're out on cellular data, you can reach your home NAS to stream movies, remote into your computer, open your router dashboard, or transfer files between devices.

## Supported Features

- Resident background daemon with start/stop/restart control and custom UDP port
- Browser / QR code login and multi-account switching
- Device list, live Ping, and on-device `netcheck`
- Exit Node advertising and client use, subnet route accepting and advertising
- Tailscale SSH, off by default and enabled on demand
- Taildrop file and text snippet transfers

## iOS Patches

Only 4 small patches are applied on top of upstream:

- **BSD router support**: Enables iOS `utun` route management with `route delete` and splits `/0` default routes into two `/1` routes to avoid colliding with the OS default gateway.
- **No-op DNS manager**: Uses the no-op DNS manager on iOS so system DNS is left untouched.
- **Daemon & Exit Node compatibility**: Adds `ios` to `utun` naming, netstack subnet handling, interface detection, and Unix socket peer-credential checks, and routes Exit Node DNS queries through Go's `net` package.
- **Tailscale SSH support**: Enables `tailssh` on `ios`, handles Darwin's 16-group limit, FD cleanup, `os.Executable()` fallback, and resolves login shell paths across `roothide` and `rootless` jailbreaks.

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
