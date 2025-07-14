# TailDesk Architecture

越狱 iOS 常驻 Tailscale 守护进程、路由兜底工具与原生 UIKit 控制面板，绕开系统单 `NEPacketTunnelProvider` 限制，与 Shadowrocket 等代理 App 长期共存。

## 模块定位表

| 路径 | 职责 |
| --- | --- |
| `UPSTREAM_VERSION` | 锁定上游 Tailscale 稳定版 tag，供 `Makefile`、同步脚本与 CI 共用 |
| `Makefile` | 拉取上游 Tailscale、幂等切换版本与应用补丁、交叉编译裁剪版 `tailscaled`/`tailscale`、`tailscale-route-guard`、`taildesk-helper` 与 `TailDesk.app`，编排 rootless/roothide 打包 |
| `scripts/sync-upstream.sh` | 上游稳定版检查（`--check`/`--json`）、补丁试打与冲突 rebase 工作流、补丁重导出（`--refresh`） |
| `.github/workflows/upstream-sync.yml` | 每周定时巡检上游新稳定版，在 macOS runner 上应用补丁并交叉编译验证，成功自动提 PR，失败自动提 Issue |
| `patches/0001-ios-bsd-router.patch` | 修复上游 `router_userspace_bsd.go` 在 `GOOS=ios` 下跳过 ULA 路由、误用 `route del` 以及 `/0` 默认路由冲突问题（拆分为 `/1` 双路由以支持全局 Exit Node） |
| `patches/0002-ios-noop-dns.patch` | 在 `GOOS=ios` 下让 `net/dns.NewOSConfigurator` 返回 `NewNoopManager()`，避免调用不存在的 `/usr/sbin/scutil` 并保护代理 App Fake-IP DNS |
| `patches/0003-ios-daemon-exitnode-compat.patch` | 适配 iOS `utun` 默认名、开启 netstack Exit Node 路由、绕开空 `/etc/resolv.conf` DNS 解析、启用 `LOCAL_PEERCRED` 允许非 root 读取 `tailscaled.sock` |
| `patches/0004-ios-tailssh.patch` | 为 `GOOS=ios` 开放 `tailssh` 编译，适配 Darwin 16 组上限、FD 清理、`os.Executable()` 回退以及 `roothide`/`rootless` shell 路径解析 |
| `watchdog/main.c` | 原生 C 路由守护 `tailscale-route-guard`，订阅 `com.apple.system.config.network_change`，防抖后校验并恢复 `100.64.0.0/10` 与 `fd7a:115c:a1e0::/48` 内核路由；支持 `--once`（明确退出码）与 `--json` 结构化输出 |
| `helper/` | setuid-root 提权助手 `taildesk-helper`（`taildesk-helper.c` 入口调度、`helper_sys.c` 守护进程/端口/资源/日志/netcheck、`helper_http.c` Unix socket `localapi` 与按调用者权限降权打开文件的 Taildrop 流式收发） |
| `daemon/` | LaunchDaemon plist、wrapper 脚本（含启动日志大小上限裁剪）与 `tailscale` / `tailscale-ios` CLI 封装（含 `info` JSON 与 `guard-logs`） |
| `app/` | 纯 ObjC/UIKit 原生 iOS App（`TailDesk.app`）：核心层（`TDPaths`、`TDModels`、`TDLocalAPIClient`、`TDHelperClient`、`TDPreferences`、`TDUI`、`TDLocalization`）与独立视图/组件（`TDOverviewViewController`/`TDOverviewHeroCell`、`TDDevicesViewController`/`TDPeerDetailViewController`、`TDExitNodeViewController`、`TDLoginViewController`、`TDSettingsViewController`/`TDResourceMonitor`/`TDUpdateChecker`/`TDSettingsDialogs`、`TDCIDRInputViewController`、`TDLogsViewController`、`TDNetcheckViewController`、`TDTaildropViewController`） |
| `entitlements/tailscale-ios.plist` | roothide 四件套 entitlements（`platform-application`、`no-sandbox`、`AppBundles`、`AppDataContainers`） |
| `packaging/build-deb.sh` | 构建 `rootless`（`iphoneos-arm64`）与 `roothide`（`iphoneos-arm64e`）双架构 `.deb`，`postinst`/`postrm` 负责重签、注册 `uicache` 与托管 LaunchDaemon |
| `packaging/sileo/depiction.json` | Sileo 原生介绍页配置 |
| `docs/FEATURES.md` | TailDesk 功能规格与 iOS 专项取舍说明 |

## 运行时数据边界

- **应用与二进制落点**：
  - 原生 App：`/Applications/TailDesk.app`
  - 守护进程与助手：`/usr/libexec/tailscale-ios/{tailscaled,tailscale,tailscale-route-guard,taildesk-helper,tailscaled-wrapper.sh}`
  - CLI 入口：`/usr/bin/tailscale`、`/usr/bin/tailscale-ios`
- **路径解析（零硬编码 `/var/jb`）**：
  - `TailDesk.app` 通过 `NSBundle.mainBundle.bundlePath` 剥离 `/Applications/TailDesk.app` 动态推导 `<jbroot>`
  - `taildesk-helper` 通过 `_NSGetExecutablePath()` + `realpath()` 剥离 `/usr/libexec/tailscale-ios/taildesk-helper` 动态推导 `<jbroot>`
  - 同一份 `arm64` 二进制同时兼容 roothide、rootless 与 rootful
- **状态、Socket 与日志（均落越狱目录内，卸载无 rootfs 残留）**：
  - 状态目录：`var/lib/tailscale/`（`tailscaled.state`，`0700`，跨版本升级保留登录态）
  - LocalAPI Socket：`var/run/tailscaled.sock`（`0666` + Darwin `LOCAL_PEERCRED`）
  - 运行日志：`var/log/tailscale-ios.log`（`tailscaled`）与 `var/log/tailscale-route-guard.log`（路由守护）
  - 可选环境覆盖：`etc/taildesk.env` 与 `etc/tailscale-ios.env`（支持 `GOMEMLIMIT`、`GOGC`、`TAILSCALED_PORT`、`TAILSCALED_EXTRA_ARGS`、`TAILSCALE_SSH_DEFAULT_PATH`）
