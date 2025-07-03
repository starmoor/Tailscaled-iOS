# tailscale-ios 设计备忘

越狱 iOS 常驻 Tailscale 守护进程与轻量控制开关，绕过系统单 `NEPacketTunnelProvider` 限制，实现与小火箭（Shadowrocket）等代理 App 长期共存。

## 命名与标识

- 目录：`~/MyProjects/iOS/tailscale-ios`
- 包标识：`com.starmoor.tailscale-ios`（roothide / rootless）
- 目标实测设备：iPhone 15 Pro（iOS 17.2，roothide Dopamine 3，详见 `~/MyProjects/iOS/IPHONE.md`）

## 目标与核心边界

1. **绕开系统 VPN 单槽位**：以 root LaunchDaemon 运行裁剪编译的上游 Go `tailscaled`，直接向 XNU 申请独立 `utun`，与小火箭的 `NEPacketTunnelProvider`（`198.18.0.0/15`）并存。
2. **与小火箭共存**：
   - 默认 `--accept-dns=false`，不抢 `SCDynamicStore` DNS，保护小火箭 Fake-IP 分流。
   - 默认不启用 Exit Node，仅接管 `100.64.0.0/10`（及按需配置的子网路由）。
   - 监听 `com.apple.system.config.network_change`，在小火箭反复开关后校验并兜底 `100.64.0.0/10` 路由。
   - 保留清晰的小火箭分流建议（`100.64.0.0/10` 加入跳过路由/代理，控制面与 P2P UDP 按需直连）。
3. **低资源常驻**：
   - 编译时使用 `ts_omit_*` 裁剪无用模块，运行时配置 `GOMEMLIMIT` / `GOGC` 压低常驻内存。
   - 暴露标准 `tailscaled` Unix Socket（`localapi`），方便 CLI、UI 开关及外部工具（如 AirGate）直接读取状态而无需频繁 fork CLI。
4. **控制入口**：
   - `tailscale` CLI（及必要的封装脚本）。
   - **图形化小开关**：除 CLI 外提供一个可在手机上直接一键启停、查看在线状态/IP/登录链接的小开关（优先考虑设置页 PreferenceLoader 面板或轻量控制开关，待新会话确认具体形态）。
5. **与 AirGate 解耦**：
   - 本项目完全独立运行，不依赖 AirGate。
   - 后续可在 AirGate 侧按需补充对 `100.64.0.0/10` `utun` 的自动避让与可选状态展示。

## 下一步（PoC 验证清单）

1. 交叉编译裁剪版 `tailscaled` + `tailscale`（`arm64` / `PLATFORM_IOS` + roothide 签名与 entitlements）。
2. 在 iPhone 15 Pro 上验证 root 态直接创建内核 `utun` 与写入 `100.64.0.0/10` 路由。
3. 实测同时开启小火箭并反复切换小火箭开关时的连通性、直连打洞、路由稳定性与常驻 RSS 内存。
4. PoC 通过后补齐 LaunchDaemon、路由守护、打包脚本与手机端小开关。
