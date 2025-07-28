#import "TDLocalization.h"
#import <CoreImage/CoreImage.h>

NSString * const TDAppVersion = @"0.2.0";
NSString * const TDBundledTailscaleVersion = @"1.106.5";
NSString * const TDSettingsDidChangeNotification = @"TDSettingsDidChangeNotification";

static NSString * const kLangKey = @"TDLanguageOption";
static NSString * const kThemeKey = @"TDThemeOption";

@implementation TDPreferences

+ (TDLanguageOption)language {
    return (TDLanguageOption)[[NSUserDefaults standardUserDefaults] integerForKey:kLangKey];
}

+ (void)setLanguage:(TDLanguageOption)lang {
    [[NSUserDefaults standardUserDefaults] setInteger:lang forKey:kLangKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:TDSettingsDidChangeNotification object:nil];
}

+ (TDThemeOption)theme {
    return (TDThemeOption)[[NSUserDefaults standardUserDefaults] integerForKey:kThemeKey];
}

+ (void)setTheme:(TDThemeOption)theme {
    [[NSUserDefaults standardUserDefaults] setInteger:theme forKey:kThemeKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:TDSettingsDidChangeNotification object:nil];
}

+ (UIUserInterfaceStyle)interfaceStyle {
    switch ([self theme]) {
        case TDThemeLight: return UIUserInterfaceStyleLight;
        case TDThemeDark: return UIUserInterfaceStyleDark;
        default: return UIUserInterfaceStyleUnspecified;
    }
}

+ (NSString *)effectiveLangCode {
    switch ([self language]) {
        case TDLanguageZhHans: return @"zh";
        case TDLanguageEn: return @"en";
        case TDLanguageRu: return @"ru";
        case TDLanguageSystem:
        default: {
            NSString *preferred = [[NSLocale preferredLanguages] firstObject] ?: @"en";
            if ([preferred hasPrefix:@"zh"]) return @"zh";
            if ([preferred hasPrefix:@"ru"]) return @"ru";
            return @"en";
        }
    }
}

+ (NSDictionary<NSString *, NSDictionary<NSString *, NSString *> *> *)table {
    static NSDictionary *dict = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dict = @{
            @"zh": @{
                @"tab.overview": @"概览",
                @"tab.devices": @"设备",
                @"tab.settings": @"设置",
                @"tab.logs": @"日志",
                @"state.running": @"已连接",
                @"state.stopped": @"已断开",
                @"state.starting": @"启动中",
                @"state.connecting": @"正在连接…",
                @"state.disconnecting": @"正在断开…",
                @"state.starting_daemon": @"正在启动服务…",
                @"state.restarting_daemon": @"正在重启服务…",
                @"state.stopping_daemon": @"正在停止服务…",
                @"state.needs_login": @"需要登录",
                @"state.needs_auth": @"待审批",
                @"state.daemon_off": @"服务未运行",
                @"state.daemon_on": @"运行中",
                @"state.unknown": @"未知",
                @"state.active": @"已共享",
                @"state.inactive": @"未开启",
                @"state.offering_exit": @"共享中",
                @"state.unused": @"未使用",
                @"action.connect": @"连接",
                @"action.disconnect": @"断开",
                @"action.login": @"登录账号",
                @"action.open_browser": @"在 Safari 中打开",
                @"action.copy_link": @"复制链接",
                @"action.qr_code": @"显示二维码",
                @"action.cancel_login": @"取消登录",
                @"action.admin_console": @"打开 Tailscale Admin",
                @"action.route_check": @"检测并修复路由",
                @"action.route_check_sub": @"校验并恢复 iOS 内核 utun 路由表",
                @"action.route_check_info": @"iOS 切换 Wi-Fi / 蜂窝网络或重启代理 App 时，内核路由表中的 Tailscale 网段（100.64.0.0/10 与 fd7a:115c:a1e0::/48）可能被系统重置。\n\n点击后会立即校验这两条路由是否指向当前 utun 接口，如缺失或错位则自动重新写入。后台路由守护进程也会在网络切换时自动执行相同检查。",
                @"action.start_daemon": @"启动后台服务",
                @"action.restart_daemon": @"重启后台服务",
                @"action.stop_daemon": @"停止后台服务",
                @"action.cancel": @"取消",
                @"action.confirm": @"确定",
                @"action.done": @"完成",
                @"action.save": @"保存",
                @"action.add": @"添加",
                @"action.delete": @"删除",
                @"action.copy_all": @"复制全部日志",
                @"action.clear": @"清空日志",
                @"action.wrap": @"自动换行",
                @"action.refresh": @"刷新",
                @"section.status": @"连接状态",
                @"section.auth": @"登录认证",
                @"section.this_device": @"本机信息",
                @"section.health": @"健康告警",
                @"section.actions": @"快捷操作",
                @"section.routing": @"网络与安全",
                @"section.subnets": @"子网路由",
                @"section.subnets_footer": @"上方开关控制是否访问他人共享的内网；下方列表用于把本机所在内网共享给他人（左滑删除）。",
                @"section.daemon": @"后台服务",
                @"section.accounts": @"账号",
                @"section.preferences": @"偏好与关于",
                @"section.peer_info": @"节点信息",
                @"section.peer_conn": @"连接与流量",
                @"section.peer_routes": @"路由与标签",
                @"section.ping": @"延迟测试",
                @"field.tailnet": @"Tailnet",
                @"field.online": @"在线设备",
                @"field.offer_exit_node": @"本机作为 Exit Node",
                @"field.use_exit_node": @"全局 Exit Node",
                @"field.version": @"版本",
                @"field.ipv4": @"IPv4",
                @"field.ipv6": @"IPv6",
                @"field.magicdns": @"MagicDNS",
                @"field.hostname": @"主机名",
                @"field.os": @"系统",
                @"field.owner": @"所属账号",
                @"field.conn_type": @"连接方式",
                @"field.home_derp": @"首选 DERP 节点",
                @"field.home_derp_info": @"本机当前连接的最近 DERP 中继节点，用于控制信令与直连失败时的兜底转发，并非本机连本机走了中转。\n\n后面的缩写为机房区域代码（如 GZ=广州、HKG=香港、TOK=东京、SIN=新加坡）。",
                @"field.last_seen": @"最近在线",
                @"field.rx_tx": @"收 / 发流量",
                @"field.key_expiry": @"密钥过期",
                @"field.key_never": @"永不过期",
                @"field.none": @"无",
                @"field.conn_type_info": @"• 直连：已通过 UDP 打洞点对点直连，延迟最低。\n• DERP + 区域代码：无法直连时经 Tailscale 中继服务器加密转发，后面的字母为机房区域代码（如 GZ=广州、HKG=香港、TOK=东京）。\n• 空闲：近期无通信，尚未建立隧道，因此暂时无法预知会走直连还是中继；点击下方「开始 Ping」即可立即探测实际路径。",
                @"field.routes": @"子网路由",
                @"field.tags": @"标签",
                @"field.self": @"本机",
                @"field.exit_badge": @"Exit Node",
                @"field.direct": @"直连",
                @"field.relay": @"DERP",
                @"field.idle": @"空闲",
                @"field.online_status": @"在线",
                @"field.offline_status": @"离线",
                @"field.daemon_status": @"运行状态",
                @"field.proc_col": @"进程",
                @"field.mem_col": @"内存",
                @"field.route_guard_short": @"路由守护",
                @"setting.advertise_exit": @"作为 Exit Node 共享网络",
                @"setting.advertise_exit_sub": @"允许其他设备经本机上网",
                @"setting.advertise_exit_info": @"将本机作为 Exit Node 共享给 Tailnet 内的其他设备，使其可通过本机 5G / Wi-Fi 转发流量。首次开启需在 Tailscale Admin 批准。",
                @"setting.dns_disabled_footer": @"为兼容 iOS 系统 DNS 与 Shadowrocket，已默认禁用 Tailscale AcceptDNS。",
                @"exitnode.title": @"全局 Exit Node",
                @"exitnode.switched": @"已切换全局 Exit Node",
                @"exitnode.cleared": @"已关闭全局 Exit Node",
                @"exitnode.sheet_msg": @"两种模式互斥：可使用其他节点出口，或将本机共享为出口。",
                @"exitnode.none": @"不使用",
                @"exitnode.allow_lan": @"允许访问局域网",
                @"exitnode.allow_lan_sub": @"启用全局 Exit Node 时保留本地局域网直连",
                @"exitnode.empty": @"当前 Tailnet 中没有可用的 Exit Node",
                @"exitnode.footer": @"全局 Exit Node 会接管本机全部出站流量。若同时开启 Shadowrocket，两者可能争抢默认路由，建议二选一；且因 AcceptDNS 已禁用，DNS 仍由系统解析。",
                @"netcheck.title": @"网络诊断",
                @"netcheck.sub": @"检测 UDP、NAT 类型与各 DERP 节点延迟",
                @"netcheck.summary": @"连通性与 NAT",
                @"netcheck.derp_list": @"DERP 节点延迟",
                @"netcheck.udp": @"UDP 连通",
                @"netcheck.ipv4": @"IPv4 出口",
                @"netcheck.ipv6": @"IPv6 出口",
                @"netcheck.nat_type": @"NAT 类型",
                @"netcheck.nat_easy": @"Easy NAT（易直连）",
                @"netcheck.nat_hard": @"Hard NAT（易走 DERP）",
                @"netcheck.portmap": @"端口映射",
                @"netcheck.preferred_derp": @"首选 DERP",
                @"netcheck.yes": @"正常",
                @"netcheck.no": @"受限",
                @"netcheck.running": @"正在探测网络与 DERP 节点…",
                @"setting.accept_routes": @"接收其他设备的子网路由",
                @"setting.accept_routes_sub": @"访问其他节点共享的内网网段",
                @"setting.accept_routes_info": @"例如家里的路由器或 NAS 通过 Tailscale 共享了 192.168.1.0/24，开启此项后，本机就能直接访问家里局域网里的普通设备（即使那些设备没有安装 Tailscale）。",
                @"setting.shields_up": @"Shields Up",
                @"setting.shields_up_sub": @"屏蔽所有入站连接",
                @"setting.shields_up_info": @"开启后本机仍可主动访问其他 Tailnet 设备，但会拒绝来自其他设备的所有入站连接。",
                @"setting.add_subnet": @"添加本机广播的子网（CIDR）",
                @"setting.listen_port": @"UDP 监听端口",
                @"setting.port_random": @"0（随机）",
                @"setting.port_info": @"指定 WireGuard UDP 监听端口。设为 0 表示每次启动自动随机分配；固定端口有助于特定网络环境下的直连打洞。",
                @"setting.add_account": @"添加账号",
                @"setting.logout": @"退出当前账号",
                @"setting.language": @"语言",
                @"setting.theme": @"外观",
                @"setting.homepage": @"GitHub 仓库",
                @"setting.admin": @"Tailscale Admin",
                @"lang.system": @"跟随系统",
                @"lang.zh": @"简体中文",
                @"lang.en": @"English",
                @"lang.ru": @"Русский",
                @"theme.system": @"跟随系统",
                @"theme.light": @"浅色",
                @"theme.dark": @"深色",
                @"log.daemon": @"Tailscaled",
                @"log.guard": @"路由守护",
                @"log.empty": @"暂无日志",
                @"log.filter_all": @"显示全部日志",
                @"log.filter_err": @"仅看告警与错误",
                @"ping.start": @"开始 Ping",
                @"ping.pause": @"暂停",
                @"ping.latest": @"最新",
                @"ping.avg": @"平均",
                @"ping.min": @"最小",
                @"ping.loss": @"丢包",
                @"ping.timeout": @"超时",
                @"ping.probing": @"正在探测…",
                @"search.placeholder": @"搜索设备名、IP 或系统",
                @"toast.copied": @"已复制",
                @"toast.routes_ok": @"路由正常",
                @"toast.saved": @"已保存",
                @"alert.error": @"操作失败",
                @"err.daemon_unreachable": @"无法连接守护进程，请确认 tailscaled 已启动。",
                @"err.timeout": @"请求超时，请检查网络连接后重试。",
                @"err.exit_conflict": @"使用全局 Exit Node 时不能同时作为 Exit Node 共享网络，请先关闭其中一项。",
                @"err.not_logged_in": @"尚未登录 Tailscale 账号。",
                @"err.route_check_failed": @"路由检测或修复失败，请查看路由守护日志。",
                @"alert.stop_daemon_title": @"停止后台服务？",
                @"alert.stop_daemon_msg": @"停止后 Tailscale 将完全断开。",
                @"alert.logout_title": @"退出当前账号？",
                @"alert.logout_msg": @"需要重新认证才能再次连接。",
                @"alert.delete_profile_title": @"删除此账号配置？",
                @"alert.clear_log_title": @"清空当前日志？",
                @"alert.restart_needed": @"端口已保存，是否立即重启后台服务使其生效？",
                @"alert.invalid_cidr": @"请输入合法的 CIDR，例如 192.168.1.0/24",
                @"alert.invalid_port": @"端口必须为 0 或 1024-65535",
                @"update.title": @"版本检查",
                @"update.checking": @"正在检查更新…",
                @"update.up_to_date": @"当前已是最新版本",
                @"update.available": @"发现上游新版本",
                @"update.open_release": @"查看发布页",
                @"taildrop.title": @"Taildrop 收件箱",
                @"taildrop.section": @"Taildrop",
                @"taildrop.send_file": @"发送文件",
                @"taildrop.send_text": @"发送文字片段",
                @"taildrop.send_text_placeholder": @"输入或粘贴要发送的文字",
                @"taildrop.paste_clipboard": @"粘贴剪贴板",
                @"taildrop.send": @"发送",
                @"taildrop.sending": @"正在发送…",
                @"taildrop.sent": @"已发送",
                @"taildrop.empty": @"暂无收到的文件\n可从其他设备的 Tailscale 通过 Taildrop 发送到此设备",
                @"taildrop.inbox_count": @"%ld 个待接收",
                @"taildrop.copy_text": @"复制内容",
                @"taildrop.share_save": @"分享 / 存储",
                @"taildrop.downloading": @"正在读取…",
                @"taildrop.delete_confirm": @"删除此文件？",
                @"hostname.default_hint": @"留空则使用系统默认名称：%@",
                @"cidr.presets": @"常用网段",
                @"toast.switched": @"已切换账号",
                @"login.continue": @"继续登录",
                @"login.advanced": @"高级选项",
                @"login.control_url": @"控制服务器",
                @"login.switch_notice": @"添加新账号会暂时断开当前连接，取消将自动恢复原账号。",
                @"login.advanced_footer": @"控制服务器留空将使用官方 Tailscale；填写 Auth Key 可免浏览器直接注册。",
                @"login.invalid_control_url": @"控制服务器地址须以 http:// 或 https:// 开头",
                @"login.creating_profile": @"正在创建新配置…",
                @"login.fetching_url": @"正在获取登录链接…",
                @"login.auth_with_key": @"正在使用 Auth Key 注册…",
                @"login.waiting_auth": @"等待授权完成…",
                @"login.browser_hint": @"在浏览器完成登录后返回此页面，状态会自动更新。",
                @"login.machine_auth_hint": @"设备已注册，需管理员在控制台批准后方可接入。",
                @"login.restoring_prev": @"正在恢复原账号…",
                @"login.success": @"登录成功",
                @"login.timeout": @"获取登录链接超时，请检查网络或控制服务器地址。",
                @"login.retry": @"重试",
            },
            @"en": @{
                @"tab.overview": @"Overview",
                @"tab.devices": @"Devices",
                @"tab.settings": @"Settings",
                @"tab.logs": @"Logs",
                @"state.running": @"Connected",
                @"state.stopped": @"Disconnected",
                @"state.starting": @"Starting",
                @"state.connecting": @"Connecting…",
                @"state.disconnecting": @"Disconnecting…",
                @"state.starting_daemon": @"Starting Service…",
                @"state.restarting_daemon": @"Restarting Service…",
                @"state.stopping_daemon": @"Stopping Service…",
                @"state.needs_login": @"Needs Login",
                @"state.needs_auth": @"Needs Approval",
                @"state.daemon_off": @"Service Stopped",
                @"state.daemon_on": @"Running",
                @"state.unknown": @"Unknown",
                @"state.active": @"Offering",
                @"state.inactive": @"Off",
                @"state.offering_exit": @"Offering",
                @"state.unused": @"None",
                @"action.connect": @"Connect",
                @"action.disconnect": @"Disconnect",
                @"action.login": @"Sign In",
                @"action.open_browser": @"Open in Safari",
                @"action.copy_link": @"Copy Link",
                @"action.qr_code": @"Show QR Code",
                @"action.cancel_login": @"Cancel Login",
                @"action.admin_console": @"Open Tailscale Admin",
                @"action.route_check": @"Check & Repair Routes",
                @"action.route_check_sub": @"Verify and restore iOS kernel utun routes",
                @"action.route_check_info": @"When iOS switches Wi-Fi/cellular networks or restarts a proxy app, kernel routes for Tailscale (100.64.0.0/10 and fd7a:115c:a1e0::/48) can be dropped.\n\nTapping this immediately checks whether both routes point to the active utun interface and restores them if missing. The background Route Guard also performs this automatically on network changes.",
                @"action.start_daemon": @"Start Service",
                @"action.restart_daemon": @"Restart Service",
                @"action.stop_daemon": @"Stop Service",
                @"action.cancel": @"Cancel",
                @"action.confirm": @"OK",
                @"action.done": @"Done",
                @"action.save": @"Save",
                @"action.add": @"Add",
                @"action.delete": @"Delete",
                @"action.copy_all": @"Copy All Logs",
                @"action.clear": @"Clear Logs",
                @"action.wrap": @"Line Wrap",
                @"action.refresh": @"Refresh",
                @"section.status": @"Status",
                @"section.auth": @"Authentication",
                @"section.this_device": @"This Device",
                @"section.health": @"Health Warnings",
                @"section.actions": @"Quick Actions",
                @"section.routing": @"Network & Security",
                @"section.subnets": @"Subnet Routes",
                @"section.subnets_footer": @"Toggle above controls accessing others' LANs; list below shares your LAN CIDRs (swipe to delete).",
                @"section.daemon": @"Background Service",
                @"section.accounts": @"Accounts",
                @"section.preferences": @"Preferences & About",
                @"section.peer_info": @"Device Info",
                @"section.peer_conn": @"Connection & Traffic",
                @"section.peer_routes": @"Routes & Tags",
                @"section.ping": @"Ping Test",
                @"field.tailnet": @"Tailnet",
                @"field.online": @"Online",
                @"field.offer_exit_node": @"Offer Exit Node",
                @"field.use_exit_node": @"Using Exit Node",
                @"field.version": @"Version",
                @"field.ipv4": @"IPv4",
                @"field.ipv6": @"IPv6",
                @"field.magicdns": @"MagicDNS",
                @"field.hostname": @"Hostname",
                @"field.os": @"OS",
                @"field.owner": @"Owner",
                @"field.conn_type": @"Connection",
                @"field.home_derp": @"Home DERP",
                @"field.home_derp_info": @"The nearest DERP relay region this device maintains for signaling and fallback — not self-to-self traffic.\n\nThe code indicates the region (e.g. GZ = Guangzhou, HKG = Hong Kong, TOK = Tokyo, SIN = Singapore).",
                @"field.last_seen": @"Last Seen",
                @"field.rx_tx": @"Rx / Tx",
                @"field.key_expiry": @"Key Expiry",
                @"field.key_never": @"Never",
                @"field.none": @"None",
                @"field.conn_type_info": @"• Direct: Peer-to-peer UDP tunnel with lowest latency.\n• DERP + Code: Encrypted relay via Tailscale DERP servers when direct NAT traversal fails (e.g. GZ, HKG, TOK).\n• Idle: No recent traffic, so no active tunnel exists yet. Tap \"Start Ping\" below to probe whether it connects Direct or via DERP.",
                @"field.routes": @"Subnet Routes",
                @"field.tags": @"Tags",
                @"field.self": @"This Device",
                @"field.exit_badge": @"Exit Node",
                @"field.direct": @"Direct",
                @"field.relay": @"DERP",
                @"field.idle": @"Idle",
                @"field.online_status": @"Online",
                @"field.offline_status": @"Offline",
                @"field.daemon_status": @"Status",
                @"field.proc_col": @"Process",
                @"field.mem_col": @"Memory",
                @"field.route_guard_short": @"Guard",
                @"setting.advertise_exit": @"Run as Exit Node",
                @"setting.advertise_exit_sub": @"Share this device's internet",
                @"setting.advertise_exit_info": @"Advertises this iPhone as an Exit Node so other Tailnet devices can route internet traffic through it. Requires approval in Tailscale Admin.",
                @"setting.dns_disabled_footer": @"Tailscale AcceptDNS is disabled by default for iOS and Shadowrocket compatibility.",
                @"exitnode.title": @"Global Exit Node",
                @"exitnode.switched": @"Global Exit Node updated",
                @"exitnode.cleared": @"Global Exit Node disabled",
                @"exitnode.sheet_msg": @"Mutually exclusive: route through another node, or share this device as an Exit Node.",
                @"exitnode.none": @"None",
                @"exitnode.allow_lan": @"Allow LAN Access",
                @"exitnode.allow_lan_sub": @"Keep direct access to local network",
                @"exitnode.empty": @"No Exit Nodes available in your Tailnet",
                @"exitnode.footer": @"Routes all outbound traffic through the selected Exit Node. Avoid running alongside Shadowrocket to prevent default-route conflicts. DNS stays on the system resolver since AcceptDNS is disabled.",
                @"netcheck.title": @"Network Diagnostics",
                @"netcheck.sub": @"Test UDP, NAT type, and DERP latencies",
                @"netcheck.summary": @"Connectivity & NAT",
                @"netcheck.derp_list": @"DERP Region Latencies",
                @"netcheck.udp": @"UDP",
                @"netcheck.ipv4": @"IPv4 Endpoint",
                @"netcheck.ipv6": @"IPv6 Endpoint",
                @"netcheck.nat_type": @"NAT Type",
                @"netcheck.nat_easy": @"Easy NAT (Direct-friendly)",
                @"netcheck.nat_hard": @"Hard NAT (Likely DERP)",
                @"netcheck.portmap": @"Port Mapping",
                @"netcheck.preferred_derp": @"Home DERP",
                @"netcheck.yes": @"OK",
                @"netcheck.no": @"Blocked",
                @"netcheck.running": @"Probing network and DERP regions…",
                @"setting.accept_routes": @"Accept Subnet Routes",
                @"setting.accept_routes_sub": @"Reach LANs shared by other nodes",
                @"setting.accept_routes_info": @"For example, if your home router shares 192.168.1.0/24, enabling this lets this iPhone reach devices on your home LAN even if they don't run Tailscale.",
                @"setting.shields_up": @"Shields Up",
                @"setting.shields_up_sub": @"Block all incoming connections",
                @"setting.shields_up_info": @"Blocks all incoming Tailnet connections while still allowing outbound connections from this device.",
                @"setting.add_subnet": @"Add Advertised Subnet (CIDR)",
                @"setting.listen_port": @"UDP Listen Port",
                @"setting.port_random": @"0 (Random)",
                @"setting.port_info": @"WireGuard UDP listen port. Set to 0 for an automatic random port.",
                @"setting.add_account": @"Add Account",
                @"setting.logout": @"Log Out",
                @"setting.language": @"Language",
                @"setting.theme": @"Appearance",
                @"setting.homepage": @"GitHub Repository",
                @"setting.admin": @"Tailscale Admin",
                @"lang.system": @"System",
                @"lang.zh": @"简体中文",
                @"lang.en": @"English",
                @"lang.ru": @"Русский",
                @"theme.system": @"System",
                @"theme.light": @"Light",
                @"theme.dark": @"Dark",
                @"log.daemon": @"Tailscaled",
                @"log.guard": @"Route Guard",
                @"log.empty": @"No logs yet",
                @"log.filter_all": @"Show All Logs",
                @"log.filter_err": @"Warnings & Errors Only",
                @"ping.start": @"Start Ping",
                @"ping.pause": @"Pause",
                @"ping.latest": @"Latest",
                @"ping.avg": @"Avg",
                @"ping.min": @"Min",
                @"ping.loss": @"Loss",
                @"ping.timeout": @"Timeout",
                @"ping.probing": @"Probing…",
                @"search.placeholder": @"Search name, IP, or OS",
                @"toast.copied": @"Copied",
                @"toast.routes_ok": @"Routes OK",
                @"toast.saved": @"Saved",
                @"alert.error": @"Error",
                @"err.daemon_unreachable": @"Cannot reach tailscaled. Make sure the daemon is running.",
                @"err.timeout": @"Request timed out. Check your network and try again.",
                @"err.exit_conflict": @"Cannot advertise as an Exit Node while using a global Exit Node. Disable one first.",
                @"err.not_logged_in": @"Not signed in to Tailscale.",
                @"err.route_check_failed": @"Route check or repair failed. See the Route Guard log for details.",
                @"alert.stop_daemon_title": @"Stop Background Service?",
                @"alert.stop_daemon_msg": @"Tailscale will disconnect completely.",
                @"alert.logout_title": @"Log Out?",
                @"alert.logout_msg": @"You will need to re-authenticate to reconnect.",
                @"alert.delete_profile_title": @"Delete Account Profile?",
                @"alert.clear_log_title": @"Clear Current Log?",
                @"alert.restart_needed": @"Port saved. Restart service now to apply?",
                @"alert.invalid_cidr": @"Enter a valid CIDR such as 192.168.1.0/24",
                @"alert.invalid_port": @"Port must be 0 or 1024-65535",
                @"update.title": @"Version Check",
                @"update.checking": @"Checking…",
                @"update.up_to_date": @"Up to date",
                @"update.available": @"Upstream update available",
                @"update.open_release": @"View Release",
                @"taildrop.title": @"Taildrop Inbox",
                @"taildrop.section": @"Taildrop",
                @"taildrop.send_file": @"Send File",
                @"taildrop.send_text": @"Send Text Snippet",
                @"taildrop.send_text_placeholder": @"Type or paste text to send",
                @"taildrop.paste_clipboard": @"Paste Clipboard",
                @"taildrop.send": @"Send",
                @"taildrop.sending": @"Sending…",
                @"taildrop.sent": @"Sent",
                @"taildrop.empty": @"No received files yet\nSend files here via Taildrop from another Tailscale device",
                @"taildrop.inbox_count": @"%ld waiting",
                @"taildrop.copy_text": @"Copy Text",
                @"taildrop.share_save": @"Share / Save",
                @"taildrop.downloading": @"Loading…",
                @"taildrop.delete_confirm": @"Delete this file?",
                @"hostname.default_hint": @"Leave blank to use system default: %@",
                @"cidr.presets": @"Common Subnets",
                @"toast.switched": @"Account switched",
                @"login.continue": @"Continue to Sign In",
                @"login.advanced": @"Advanced Options",
                @"login.control_url": @"Control Server",
                @"login.switch_notice": @"Adding an account temporarily disconnects your current Tailnet. Canceling restores your previous account.",
                @"login.advanced_footer": @"Leave Control Server blank for Tailscale.com. Enter an Auth Key to register without a browser.",
                @"login.invalid_control_url": @"Control Server URL must start with http:// or https://",
                @"login.creating_profile": @"Creating profile…",
                @"login.fetching_url": @"Fetching sign-in link…",
                @"login.auth_with_key": @"Authenticating with Auth Key…",
                @"login.waiting_auth": @"Waiting for authorization…",
                @"login.browser_hint": @"Complete sign-in in your browser, then return here.",
                @"login.machine_auth_hint": @"This device is registered and awaiting administrator approval.",
                @"login.restoring_prev": @"Restoring previous account…",
                @"login.success": @"Signed In",
                @"login.timeout": @"Timed out waiting for sign-in link. Check your network or Control Server URL.",
                @"login.retry": @"Retry",
            },
            @"ru": @{
                @"tab.overview": @"Обзор",
                @"tab.devices": @"Устройства",
                @"tab.settings": @"Настройки",
                @"tab.logs": @"Журнал",
                @"state.running": @"Подключено",
                @"state.stopped": @"Отключено",
                @"state.starting": @"Запуск",
                @"state.connecting": @"Подключение…",
                @"state.disconnecting": @"Отключение…",
                @"state.starting_daemon": @"Запуск службы…",
                @"state.restarting_daemon": @"Перезапуск службы…",
                @"state.stopping_daemon": @"Остановка службы…",
                @"state.needs_login": @"Требуется вход",
                @"state.needs_auth": @"Ожидает одобрения",
                @"state.daemon_off": @"Служба остановлена",
                @"state.daemon_on": @"Работает",
                @"state.unknown": @"Неизвестно",
                @"state.active": @"Активен",
                @"state.inactive": @"Выкл",
                @"state.offering_exit": @"Раздача",
                @"state.unused": @"Не выбран",
                @"action.connect": @"Подключить",
                @"action.disconnect": @"Отключить",
                @"action.login": @"Войти",
                @"action.open_browser": @"Открыть в Safari",
                @"action.copy_link": @"Копировать ссылку",
                @"action.qr_code": @"Показать QR-код",
                @"action.cancel_login": @"Отменить вход",
                @"action.admin_console": @"Открыть Tailscale Admin",
                @"action.route_check": @"Проверить и починить маршруты",
                @"action.route_check_sub": @"Проверка и восстановление маршрутов utun",
                @"action.route_check_info": @"При смене Wi-Fi/сотовой сети или перезапуске прокси-приложения iOS может сбросить маршруты ядра Tailscale (100.64.0.0/10 и fd7a:115c:a1e0::/48).\n\nНажатие сразу проверяет, указывают ли оба маршрута на активный utun, и восстанавливает их при необходимости. Фоновый Route Guard делает то же самое автоматически.",
                @"action.start_daemon": @"Запустить службу",
                @"action.restart_daemon": @"Перезапустить службу",
                @"action.stop_daemon": @"Остановить службу",
                @"action.cancel": @"Отмена",
                @"action.confirm": @"ОК",
                @"action.done": @"Готово",
                @"action.save": @"Сохранить",
                @"action.add": @"Добавить",
                @"action.delete": @"Удалить",
                @"action.copy_all": @"Копировать весь журнал",
                @"action.clear": @"Очистить журнал",
                @"action.wrap": @"Перенос строк",
                @"action.refresh": @"Обновить",
                @"section.status": @"Статус",
                @"section.auth": @"Авторизация",
                @"section.this_device": @"Это устройство",
                @"section.health": @"Предупреждения",
                @"section.actions": @"Быстрые действия",
                @"section.routing": @"Сеть и безопасность",
                @"section.subnets": @"Маршруты подсетей",
                @"section.subnets_footer": @"Переключатель выше открывает доступ к чужим локальным сетям; список ниже публикует ваши CIDR (свайп для удаления).",
                @"section.daemon": @"Фоновая служба",
                @"section.accounts": @"Аккаунты",
                @"section.preferences": @"Параметры и о программе",
                @"section.peer_info": @"Устройство",
                @"section.peer_conn": @"Соединение и трафик",
                @"section.peer_routes": @"Маршруты и теги",
                @"section.ping": @"Проверка Ping",
                @"field.tailnet": @"Tailnet",
                @"field.online": @"В сети",
                @"field.offer_exit_node": @"Как Exit Node",
                @"field.use_exit_node": @"Глобальный Exit Node",
                @"field.version": @"Версия",
                @"field.ipv4": @"IPv4",
                @"field.ipv6": @"IPv6",
                @"field.magicdns": @"MagicDNS",
                @"field.hostname": @"Имя хоста",
                @"field.os": @"ОС",
                @"field.owner": @"Владелец",
                @"field.conn_type": @"Подключение",
                @"field.home_derp": @"Домашний DERP",
                @"field.home_derp_info": @"Ближайший ретранслятор DERP для сигнализации и резервной связи этого устройства.\n\nКод обозначает регион (например: GZ — Гуанчжоу, HKG — Гонконг, TOK — Токио).",
                @"field.last_seen": @"Последний визит",
                @"field.rx_tx": @"Приём / Отдача",
                @"field.key_expiry": @"Срок ключа",
                @"field.key_never": @"Бессрочно",
                @"field.none": @"Нет",
                @"field.conn_type_info": @"• Напрямую: P2P-туннель по UDP с минимальной задержкой.\n• DERP + код: шифрованная ретрансляция через серверы Tailscale, если прямой NAT не пробивается (GZ, HKG, TOK и т.д.).\n• Ожидание: недавно не было трафика, активного туннеля ещё нет. Нажмите «Начать Ping» ниже, чтобы проверить фактический маршрут.",
                @"field.routes": @"Маршруты подсетей",
                @"field.tags": @"Теги",
                @"field.self": @"Это устройство",
                @"field.exit_badge": @"Exit Node",
                @"field.direct": @"Напрямую",
                @"field.relay": @"DERP",
                @"field.idle": @"Ожидание",
                @"field.online_status": @"В сети",
                @"field.offline_status": @"Не в сети",
                @"field.daemon_status": @"Состояние",
                @"field.proc_col": @"Процесс",
                @"field.mem_col": @"Память",
                @"field.route_guard_short": @"Страж",
                @"setting.advertise_exit": @"Работать как Exit Node",
                @"setting.advertise_exit_sub": @"Раздавать интернет другим устройствам",
                @"setting.advertise_exit_info": @"Публикует этот iPhone как Exit Node, чтобы другие устройства Tailnet могли направлять через него трафик. Требуется одобрение в Tailscale Admin.",
                @"setting.dns_disabled_footer": @"Tailscale AcceptDNS отключён по умолчанию для совместимости с iOS и Shadowrocket.",
                @"exitnode.title": @"Глобальный Exit Node",
                @"exitnode.switched": @"Глобальный Exit Node переключён",
                @"exitnode.cleared": @"Глобальный Exit Node отключён",
                @"exitnode.sheet_msg": @"Режимы взаимоисключающие: использовать чужой узел или раздавать сеть с этого устройства.",
                @"exitnode.none": @"Не выбран",
                @"exitnode.allow_lan": @"Доступ к локальной сети",
                @"exitnode.allow_lan_sub": @"Сохранять прямой доступ к LAN",
                @"exitnode.empty": @"В вашем Tailnet нет доступных Exit Node",
                @"exitnode.footer": @"Направляет весь исходящий трафик через выбранный Exit Node. Не рекомендуется включать одновременно с Shadowrocket во избежание конфликта маршрутов. DNS остаётся системным (AcceptDNS отключён).",
                @"netcheck.title": @"Диагностика сети",
                @"netcheck.sub": @"Проверка UDP, типа NAT и задержки DERP",
                @"netcheck.summary": @"Подключение и NAT",
                @"netcheck.derp_list": @"Задержка узлов DERP",
                @"netcheck.udp": @"UDP",
                @"netcheck.ipv4": @"IPv4",
                @"netcheck.ipv6": @"IPv6",
                @"netcheck.nat_type": @"Тип NAT",
                @"netcheck.nat_easy": @"Easy NAT (прямое соединение)",
                @"netcheck.nat_hard": @"Hard NAT (вероятно DERP)",
                @"netcheck.portmap": @"Проброс портов",
                @"netcheck.preferred_derp": @"Домашний DERP",
                @"netcheck.yes": @"ОК",
                @"netcheck.no": @"Ограничен",
                @"netcheck.running": @"Проверка сети и узлов DERP…",
                @"setting.accept_routes": @"Принимать маршруты подсетей",
                @"setting.accept_routes_sub": @"Доступ к локальным сетям других узлов",
                @"setting.accept_routes_info": @"Например, если домашний роутер публикует 192.168.1.0/24, включение этой опции позволит iPhone обращаться к устройствам домашней LAN напрямую.",
                @"setting.shields_up": @"Shields Up",
                @"setting.shields_up_sub": @"Блокировать все входящие соединения",
                @"setting.shields_up_info": @"Блокирует все входящие подключения из Tailnet, сохраняя исходящий доступ.",
                @"setting.add_subnet": @"Добавить подсеть (CIDR)",
                @"setting.listen_port": @"UDP-порт",
                @"setting.port_random": @"0 (случайный)",
                @"setting.port_info": @"UDP-порт WireGuard. Значение 0 выбирает случайный порт при запуске.",
                @"setting.add_account": @"Добавить аккаунт",
                @"setting.logout": @"Выйти из аккаунта",
                @"setting.language": @"Язык",
                @"setting.theme": @"Оформление",
                @"setting.homepage": @"Репозиторий GitHub",
                @"setting.admin": @"Tailscale Admin",
                @"lang.system": @"Как в системе",
                @"lang.zh": @"简体中文",
                @"lang.en": @"English",
                @"lang.ru": @"Русский",
                @"theme.system": @"Системное",
                @"theme.light": @"Светлое",
                @"theme.dark": @"Тёмное",
                @"log.daemon": @"Tailscaled",
                @"log.guard": @"Защита маршрутов",
                @"log.empty": @"Журнал пуст",
                @"log.filter_all": @"Показать всё",
                @"log.filter_err": @"Только ошибки и предупреждения",
                @"ping.start": @"Запустить Ping",
                @"ping.pause": @"Пауза",
                @"ping.latest": @"Послед.",
                @"ping.avg": @"Средн.",
                @"ping.min": @"Мин.",
                @"ping.loss": @"Потери",
                @"ping.timeout": @"Тайм-аут",
                @"ping.probing": @"Проверка…",
                @"search.placeholder": @"Поиск по имени, IP или ОС",
                @"toast.copied": @"Скопировано",
                @"toast.routes_ok": @"Маршруты в порядке",
                @"toast.saved": @"Сохранено",
                @"alert.error": @"Ошибка",
                @"err.daemon_unreachable": @"Нет связи с tailscaled. Убедитесь, что демон запущен.",
                @"err.timeout": @"Превышено время ожидания. Проверьте сеть и повторите.",
                @"err.exit_conflict": @"Нельзя одновременно раздавать и использовать Exit Node. Отключите одно из них.",
                @"err.not_logged_in": @"Вы не вошли в аккаунт Tailscale.",
                @"err.route_check_failed": @"Ошибка проверки маршрутов. Подробности в логе Route Guard.",
                @"alert.stop_daemon_title": @"Остановить фоновую службу?",
                @"alert.stop_daemon_msg": @"Tailscale будет полностью отключён.",
                @"alert.logout_title": @"Выйти из аккаунта?",
                @"alert.logout_msg": @"Для повторного подключения потребуется авторизация.",
                @"alert.delete_profile_title": @"Удалить профиль аккаунта?",
                @"alert.clear_log_title": @"Очистить текущий журнал?",
                @"alert.restart_needed": @"Порт сохранён. Перезапустить службу сейчас?",
                @"alert.invalid_cidr": @"Введите корректный CIDR, например 192.168.1.0/24",
                @"alert.invalid_port": @"Порт должен быть 0 или 1024–65535",
                @"update.title": @"Проверка обновлений",
                @"update.checking": @"Проверка…",
                @"update.up_to_date": @"Установлена последняя версия",
                @"update.available": @"Доступно обновление",
                @"update.open_release": @"Открыть релиз",
                @"taildrop.title": @"Входящие Taildrop",
                @"taildrop.section": @"Taildrop",
                @"taildrop.send_file": @"Отправить файл",
                @"taildrop.send_text": @"Отправить текст",
                @"taildrop.send_text_placeholder": @"Введите или вставьте текст",
                @"taildrop.paste_clipboard": @"Вставить из буфера",
                @"taildrop.send": @"Отправить",
                @"taildrop.sending": @"Отправка…",
                @"taildrop.sent": @"Отправлено",
                @"taildrop.empty": @"Нет полученных файлов\nОтправляйте файлы сюда через Taildrop с других устройств Tailscale",
                @"taildrop.inbox_count": @"Ожидают: %ld",
                @"taildrop.copy_text": @"Копировать текст",
                @"taildrop.share_save": @"Поделиться / Сохранить",
                @"taildrop.downloading": @"Загрузка…",
                @"taildrop.delete_confirm": @"Удалить этот файл?",
                @"hostname.default_hint": @"Оставьте пустым для системного имени: %@",
                @"cidr.presets": @"Типовые подсети",
                @"toast.switched": @"Аккаунт переключён",
                @"login.continue": @"Продолжить вход",
                @"login.advanced": @"Дополнительно",
                @"login.control_url": @"Сервер управления",
                @"login.switch_notice": @"Добавление аккаунта временно отключит текущий Tailnet. При отмене восстановится прежний аккаунт.",
                @"login.advanced_footer": @"Оставьте сервер пустым для Tailscale.com. Укажите Auth Key для регистрации без браузера.",
                @"login.invalid_control_url": @"URL сервера должен начинаться с http:// или https://",
                @"login.creating_profile": @"Создание профиля…",
                @"login.fetching_url": @"Получение ссылки для входа…",
                @"login.auth_with_key": @"Вход по Auth Key…",
                @"login.waiting_auth": @"Ожидание авторизации…",
                @"login.browser_hint": @"Завершите вход в браузере и вернитесь в приложение.",
                @"login.machine_auth_hint": @"Устройство зарегистрировано и ожидает одобрения администратора.",
                @"login.restoring_prev": @"Восстановление прежнего аккаунта…",
                @"login.success": @"Вход выполнен",
                @"login.timeout": @"Не удалось получить ссылку для входа. Проверьте сеть или URL сервера.",
                @"login.retry": @"Повторить",
            },
        };
    });
    return dict;
}

+ (NSString *)localized:(NSString *)key {
    NSString *code = [self effectiveLangCode];
    NSDictionary *langTable = [self table][code] ?: [self table][@"en"];
    return langTable[key] ?: [self table][@"en"][key] ?: key;
}

@end

@implementation TDUI

+ (void)showToast:(NSString *)message inView:(UIView *)view {
    if (!view || message.length == 0) return;
    UILabel *label = [UILabel new];
    label.text = message;
    label.textColor = [UIColor whiteColor];
    label.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.80];
    label.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    label.textAlignment = NSTextAlignmentCenter;
    label.layer.cornerRadius = 16;
    label.clipsToBounds = YES;
    label.alpha = 0;

    CGSize sz = [label sizeThatFits:CGSizeMake(view.bounds.size.width - 64, 44)];
    CGFloat w = MAX(sz.width + 28, 96);
    CGFloat h = MAX(sz.height + 14, 34);
    label.frame = CGRectMake((view.bounds.size.width - w) / 2.0,
                             view.bounds.size.height - view.safeAreaInsets.bottom - h - 24,
                             w, h);
    label.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin;
    [view addSubview:label];

    [UIView animateWithDuration:0.18 animations:^{
        label.alpha = 1.0;
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.25 delay:1.4 options:0 animations:^{
            label.alpha = 0.0;
        } completion:^(BOOL done) {
            [label removeFromSuperview];
        }];
    }];
}

+ (void)copyText:(NSString *)text inView:(UIView *)view {
    if (text.length == 0) return;
    [UIPasteboard generalPasteboard].string = text;
    UISelectionFeedbackGenerator *fb = [UISelectionFeedbackGenerator new];
    [fb selectionChanged];
    [self showToast:[NSString stringWithFormat:@"%@: %@", TDLoc(@"toast.copied"), text] inView:view];
}

+ (nullable UIImage *)qrImageForString:(NSString *)text size:(CGFloat)size {
    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
    CIFilter *filter = [CIFilter filterWithName:@"CIQRCodeGenerator"];
    if (!filter) return nil;
    [filter setValue:data forKey:@"inputMessage"];
    [filter setValue:@"M" forKey:@"inputCorrectionLevel"];
    CIImage *ciImg = filter.outputImage;
    if (!ciImg) return nil;

    CGFloat scale = size / CGRectGetWidth(ciImg.extent);
    CIImage *scaled = [ciImg imageByApplyingTransform:CGAffineTransformMakeScale(scale, scale)];
    CIContext *ctx = [CIContext contextWithOptions:nil];
    CGImageRef cgImg = [ctx createCGImage:scaled fromRect:scaled.extent];
    if (!cgImg) return nil;
    UIImage *img = [UIImage imageWithCGImage:cgImg];
    CGImageRelease(cgImg);
    return img;
}

+ (void)presentQRCodeForURL:(NSString *)urlString from:(UIViewController *)vc {
    UIViewController *sheet = [UIViewController new];
    sheet.view.backgroundColor = [UIColor systemBackgroundColor];
    sheet.title = TDLoc(@"action.qr_code");

    UIImage *qr = [self qrImageForString:urlString size:240];
    UIImageView *iv = [[UIImageView alloc] initWithImage:qr];
    iv.contentMode = UIViewContentModeScaleAspectFit;
    iv.layer.magnificationFilter = kCAFilterNearest;
    iv.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *lbl = [UILabel new];
    lbl.text = urlString;
    lbl.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    lbl.textColor = [UIColor secondaryLabelColor];
    lbl.numberOfLines = 0;
    lbl.textAlignment = NSTextAlignmentCenter;
    lbl.translatesAutoresizingMaskIntoConstraints = NO;

    [sheet.view addSubview:iv];
    [sheet.view addSubview:lbl];
    [NSLayoutConstraint activateConstraints:@[
        [iv.centerXAnchor constraintEqualToAnchor:sheet.view.centerXAnchor],
        [iv.centerYAnchor constraintEqualToAnchor:sheet.view.centerYAnchor constant:-36],
        [iv.widthAnchor constraintEqualToConstant:240],
        [iv.heightAnchor constraintEqualToConstant:240],
        [lbl.topAnchor constraintEqualToAnchor:iv.bottomAnchor constant:20],
        [lbl.leadingAnchor constraintEqualToAnchor:sheet.view.leadingAnchor constant:24],
        [lbl.trailingAnchor constraintEqualToAnchor:sheet.view.trailingAnchor constant:-24],
    ]];

    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:sheet];
    sheet.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                                            target:vc
                                                                                            action:@selector(dismissModalIfPresented)];
    [vc presentViewController:nav animated:YES completion:nil];
}

+ (NSString *)friendlyErrorMessage:(NSString *)raw {
    if (raw.length == 0) return @"";
    NSString *low = raw.lowercaseString;
    NSString *hint = nil;
    if ([low containsString:@"no such file"] || [low containsString:@"connection refused"] ||
        [low containsString:@"connect failed"] || [low containsString:@"socket"]) {
        hint = TDLoc(@"err.daemon_unreachable");
    } else if ([low containsString:@"timed out"] || [low containsString:@"timeout"]) {
        hint = TDLoc(@"err.timeout");
    } else if ([low containsString:@"cannot advertise"] && [low containsString:@"exit node"]) {
        hint = TDLoc(@"err.exit_conflict");
    } else if ([low containsString:@"not logged in"] || [low containsString:@"needslogin"]) {
        hint = TDLoc(@"err.not_logged_in");
    } else if ([low containsString:@"route-check failed"]) {
        hint = TDLoc(@"err.route_check_failed");
    }
    if (hint.length > 0) {
        return [NSString stringWithFormat:@"%@\n\n%@", hint, raw];
    }
    return raw;
}

+ (void)presentError:(NSString *)message from:(UIViewController *)vc {
    NSString *display = [self friendlyErrorMessage:message];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"alert.error")
                                                                message:display
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.confirm") style:UIAlertActionStyleDefault handler:nil]];
    [vc presentViewController:ac animated:YES completion:nil];
}

+ (void)presentInfoTitle:(NSString *)title message:(NSString *)message from:(UIViewController *)vc {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                                message:message
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.confirm") style:UIAlertActionStyleDefault handler:nil]];
    [vc presentViewController:ac animated:YES completion:nil];
}

+ (UIView *)copyAccessoryWithTarget:(id)target action:(SEL)action tag:(NSInteger)tag {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.tag = tag;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightMedium];
    [btn setImage:[UIImage systemImageNamed:@"doc.on.doc" withConfiguration:cfg] forState:UIControlStateNormal];
    btn.tintColor = [UIColor secondaryLabelColor];
    btn.frame = CGRectMake(0, 0, 32, 32);
    [btn addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

+ (UIView *)externalLinkAccessory {
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold];
    UIImageView *iv = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.up.right.square" withConfiguration:cfg]];
    iv.tintColor = [UIColor tertiaryLabelColor];
    iv.contentMode = UIViewContentModeScaleAspectFit;
    iv.frame = CGRectMake(0, 0, 20, 20);
    return iv;
}

+ (UIView *)statusDotViewWithText:(NSString *)text color:(UIColor *)color {
    UIView *container = [UIView new];
    UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 8)];
    dot.backgroundColor = color;
    dot.layer.cornerRadius = 4;

    UILabel *lbl = [UILabel new];
    lbl.text = text;
    lbl.font = [UIFont systemFontOfSize:15 weight:UIFontWeightRegular];
    lbl.textColor = [UIColor secondaryLabelColor];
    [lbl sizeToFit];

    CGFloat h = MAX(20, lbl.bounds.size.height);
    dot.frame = CGRectMake(0, (h - 8) / 2.0, 8, 8);
    lbl.frame = CGRectMake(14, (h - lbl.bounds.size.height) / 2.0, lbl.bounds.size.width, lbl.bounds.size.height);
    container.frame = CGRectMake(0, 0, CGRectGetMaxX(lbl.frame), h);
    [container addSubview:dot];
    [container addSubview:lbl];
    return container;
}

+ (UIView *)pillBadgeWithText:(NSString *)text color:(UIColor *)color {
    UILabel *lbl = [UILabel new];
    lbl.text = text;
    lbl.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    lbl.textColor = color;
    lbl.backgroundColor = [color colorWithAlphaComponent:0.14];
    lbl.textAlignment = NSTextAlignmentCenter;
    lbl.layer.cornerRadius = 6;
    lbl.clipsToBounds = YES;
    CGSize sz = [lbl sizeThatFits:CGSizeMake(120, 22)];
    lbl.frame = CGRectMake(0, 0, sz.width + 12, 20);
    return lbl;
}

+ (UIView *)switchWithInfoAccessoryOn:(BOOL)isOn
                              enabled:(BOOL)enabled
                                  tag:(NSInteger)tag
                               target:(id)target
                         switchAction:(SEL)switchAction
                           infoAction:(SEL)infoAction {
    UIButton *infoBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    infoBtn.tag = tag;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightRegular];
    [infoBtn setImage:[UIImage systemImageNamed:@"info.circle" withConfiguration:cfg] forState:UIControlStateNormal];
    infoBtn.tintColor = [UIColor secondaryLabelColor];
    infoBtn.frame = CGRectMake(0, 0, 30, 31);
    [infoBtn addTarget:target action:infoAction forControlEvents:UIControlEventTouchUpInside];

    UISwitch *sw = [UISwitch new];
    sw.tag = tag;
    sw.on = isOn;
    sw.enabled = enabled;
    [sw addTarget:target action:switchAction forControlEvents:UIControlEventValueChanged];
    sw.frame = CGRectMake(36, 0, sw.bounds.size.width, sw.bounds.size.height);

    CGFloat h = MAX(31, sw.bounds.size.height);
    UIView *box = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 36 + sw.bounds.size.width, h)];
    infoBtn.center = CGPointMake(15, h / 2.0);
    [box addSubview:infoBtn];
    [box addSubview:sw];
    return box;
}

@end

@implementation UIViewController (TDModalDismiss)
- (void)dismissModalIfPresented {
    [self dismissViewControllerAnimated:YES completion:nil];
}
@end
