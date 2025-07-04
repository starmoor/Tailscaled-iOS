# tailscale-ios Architecture

越狱 iOS 常驻 Tailscale 守护进程与路由兜底工具，绕开系统单 `NEPacketTunnelProvider` 限制，与小火箭（Shadowrocket）等代理 App 长期共存。

## 模块定位表

| 路径 | 职责 |
| --- | --- |
| `Makefile` | 拉取上游 Tailscale（`v1.106.5`）、应用补丁、交叉编译裁剪版 `tailscaled`/`tailscale` 与 `tailscale-route-guard`，编排 rootless/roothide 打包 |
| `patches/0001-ios-bsd-router.patch` | 修复上游 `wgengine/router/osrouter/router_userspace_bsd.go` 在 `GOOS=ios` 下跳过 ULA 路由与误用 `route del`（应为 `route delete`）的问题 |
| `patches/0002-ios-noop-dns.patch` | 在 `GOOS=ios` 下让 `net/dns.NewOSConfigurator` 返回 `NewNoopManager()`，避免调用不存在的 `/usr/sbin/scutil` 并保护小火箭 Fake-IP DNS |
| `watchdog/main.c` | 原生 C 路由守护 `tailscale-route-guard`，订阅 `com.apple.system.config.network_change`，防抖后校验并恢复 `100.64.0.0/10` 与 `fd7a:115c:a1e0::/48` 内核路由 |
| `daemon/com.starmoor.tailscale-ios.plist` | root 态 LaunchDaemon 模板（`RunAtLoad` + `KeepAlive`） |
| `daemon/tailscaled-wrapper.sh` | 解析 roothide `jbroot` / rootless `/var/jb` 真实路径，补齐 `PATH`（供 `ifconfig`/`route` 使用），配置 `GOMEMLIMIT`/`GOGC`，拉起 `tailscale-route-guard` 与 `tailscaled` |
| `daemon/tailscale-wrapper.sh` | `/usr/bin/tailscale` 薄封装，自动注入解析后的 `--socket` 路径 |
| `daemon/tailscale-ios-ctl.sh` | `/usr/bin/tailscale-ios` 运维 CLI（`start/stop/restart/up/down/status/ip/socket/route-check/logs`），`up` 默认追加 `--accept-dns=false` |
| `entitlements/tailscale-ios.plist` | roothide 四件套 entitlements（`platform-application`、`no-sandbox`、`AppBundles`、`AppDataContainers`） |
| `packaging/build-deb.sh` | 构建 `rootless`（`iphoneos-arm64`）与 `roothide`（`iphoneos-arm64e`）双架构 `.deb`，`postinst` 在设备端 `ldid -Cadhoc -S` 重签并 bootstrap LaunchDaemon |
| `scripts/poc-test.sh` | 通过 `phone-ssh.py` 推包安装并在真机采集 socket/utun/route/日志的 PoC 验证脚本 |

## 运行时数据边界

- **二进制落点**：`/usr/libexec/tailscale-ios/{tailscaled,tailscale,tailscale-route-guard,tailscaled-wrapper.sh}`
- **命令入口**：`/usr/bin/tailscale`、`/usr/bin/tailscale-ios`
- **状态与 Socket**（均落越狱目录内，卸载无 rootfs 残留）：
  - 状态目录：`var/lib/tailscale/`（`tailscaled.state`，`0700`）
  - LocalAPI Socket：`var/run/tailscaled.sock`（外部进程与未来 UI 开关统一通过 `tailscale-ios socket` 或 `jbroot("/var/run/tailscaled.sock")` 访问）
  - 运行日志：`var/log/tailscale-ios.log`
  - 可选环境覆盖：`etc/tailscale-ios.env`（可覆盖 `GOMEMLIMIT`、`GOGC`、`TAILSCALED_EXTRA_ARGS`）
