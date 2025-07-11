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
        case TDLanguageJa: return @"ja";
        case TDLanguageSystem:
        default: {
            NSString *preferred = [[NSLocale preferredLanguages] firstObject] ?: @"en";
            if ([preferred hasPrefix:@"zh"]) return @"zh";
            if ([preferred hasPrefix:@"ja"]) return @"ja";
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
                @"state.needs_login": @"需要登录",
                @"state.needs_auth": @"待审批",
                @"state.daemon_off": @"服务未运行",
                @"state.daemon_on": @"运行中",
                @"state.unknown": @"未知",
                @"state.active": @"已共享",
                @"state.inactive": @"未开启",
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
                @"action.start_daemon": @"启动后台服务",
                @"action.restart_daemon": @"重启后台服务",
                @"action.stop_daemon": @"停止后台服务",
                @"action.cancel": @"取消",
                @"action.confirm": @"确定",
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
                @"field.last_seen": @"最近在线",
                @"field.rx_tx": @"收 / 发流量",
                @"field.key_expiry": @"密钥过期",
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
                @"setting.advertise_exit": @"作为 Exit Node 共享网络",
                @"setting.advertise_exit_sub": @"允许其他设备经本机上网",
                @"setting.advertise_exit_info": @"将本机作为 Exit Node 共享给 Tailnet 内的其他设备。其他设备选择本机为全局 Exit Node 后，其全部流量将通过本机 5G/Wi-Fi 转发。\n\n注意：这是“把本机共享出去”，而非让本机走别人的 Exit Node。首次开启需在 Tailscale Admin 控制台批准。",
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
                @"lang.ja": @"日本語",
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
                @"search.placeholder": @"搜索设备名、IP 或系统",
                @"toast.copied": @"已复制",
                @"toast.routes_ok": @"路由正常",
                @"toast.saved": @"已保存",
                @"alert.error": @"操作失败",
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
            },
            @"en": @{
                @"tab.overview": @"Overview",
                @"tab.devices": @"Devices",
                @"tab.settings": @"Settings",
                @"tab.logs": @"Logs",
                @"state.running": @"Connected",
                @"state.stopped": @"Disconnected",
                @"state.starting": @"Starting",
                @"state.needs_login": @"Needs Login",
                @"state.needs_auth": @"Needs Approval",
                @"state.daemon_off": @"Service Stopped",
                @"state.daemon_on": @"Running",
                @"state.unknown": @"Unknown",
                @"state.active": @"Offering",
                @"state.inactive": @"Off",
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
                @"action.start_daemon": @"Start Service",
                @"action.restart_daemon": @"Restart Service",
                @"action.stop_daemon": @"Stop Service",
                @"action.cancel": @"Cancel",
                @"action.confirm": @"OK",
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
                @"field.last_seen": @"Last Seen",
                @"field.rx_tx": @"Rx / Tx",
                @"field.key_expiry": @"Key Expiry",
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
                @"setting.advertise_exit": @"Run as Exit Node",
                @"setting.advertise_exit_sub": @"Share this device's internet",
                @"setting.advertise_exit_info": @"Advertises this iPhone as an Exit Node so other Tailnet devices can route internet traffic through it.\n\nThis shares this device as an exit rather than routing this device through another Exit Node. Requires approval in Tailscale Admin.",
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
                @"lang.ja": @"日本語",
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
                @"search.placeholder": @"Search name, IP, or OS",
                @"toast.copied": @"Copied",
                @"toast.routes_ok": @"Routes OK",
                @"toast.saved": @"Saved",
                @"alert.error": @"Error",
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
            },
            @"ja": @{
                @"tab.overview": @"概要",
                @"tab.devices": @"デバイス",
                @"tab.settings": @"設定",
                @"tab.logs": @"ログ",
                @"state.running": @"接続済み",
                @"state.stopped": @"切断済み",
                @"state.starting": @"起動中",
                @"state.needs_login": @"ログインが必要",
                @"state.needs_auth": @"承認待ち",
                @"state.daemon_off": @"停止中",
                @"state.daemon_on": @"実行中",
                @"state.unknown": @"不明",
                @"state.active": @"共有中",
                @"state.inactive": @"オフ",
                @"state.unused": @"未使用",
                @"action.connect": @"接続",
                @"action.disconnect": @"切断",
                @"action.login": @"ログイン",
                @"action.open_browser": @"Safari で開く",
                @"action.copy_link": @"リンクをコピー",
                @"action.qr_code": @"QR コードを表示",
                @"action.cancel_login": @"ログインをキャンセル",
                @"action.admin_console": @"Tailscale Admin を開く",
                @"action.route_check": @"ルートを確認・修復",
                @"action.start_daemon": @"サービス開始",
                @"action.restart_daemon": @"サービス再起動",
                @"action.stop_daemon": @"サービス停止",
                @"action.cancel": @"キャンセル",
                @"action.confirm": @"確定",
                @"action.save": @"保存",
                @"action.add": @"追加",
                @"action.delete": @"削除",
                @"action.copy_all": @"すべてコピー",
                @"action.clear": @"クリア",
                @"action.wrap": @"折り返し",
                @"action.refresh": @"更新",
                @"section.status": @"ステータス",
                @"section.auth": @"認証",
                @"section.this_device": @"このデバイス",
                @"section.health": @"警告",
                @"section.actions": @"クイック操作",
                @"section.routing": @"ネットワーク・セキュリティ",
                @"section.subnets": @"サブネットルート",
                @"section.subnets_footer": @"上のスイッチは他ノードのLANへのアクセス、下のリストはこの端末からの公開CIDRです。",
                @"section.daemon": @"バックグラウンドサービス",
                @"section.accounts": @"アカウント",
                @"section.preferences": @"設定・情報",
                @"section.peer_info": @"デバイス情報",
                @"section.peer_conn": @"接続・トラフィック",
                @"section.peer_routes": @"ルート・タグ",
                @"section.ping": @"Ping テスト",
                @"field.tailnet": @"Tailnet",
                @"field.online": @"オンライン",
                @"field.offer_exit_node": @"Exit Node 公開",
                @"field.use_exit_node": @"使用中 Exit Node",
                @"field.version": @"バージョン",
                @"field.ipv4": @"IPv4",
                @"field.ipv6": @"IPv6",
                @"field.magicdns": @"MagicDNS",
                @"field.hostname": @"ホスト名",
                @"field.os": @"OS",
                @"field.owner": @"所有者",
                @"field.conn_type": @"接続方式",
                @"field.last_seen": @"最終接続",
                @"field.rx_tx": @"受信 / 送信",
                @"field.key_expiry": @"鍵の有効期限",
                @"field.routes": @"サブネット",
                @"field.tags": @"タグ",
                @"field.self": @"このデバイス",
                @"field.exit_badge": @"Exit Node",
                @"field.direct": @"直連",
                @"field.relay": @"DERP",
                @"field.idle": @"待機",
                @"field.online_status": @"オンライン",
                @"field.offline_status": @"オフライン",
                @"field.daemon_status": @"稼働状態",
                @"setting.advertise_exit": @"Exit Node として共有",
                @"setting.advertise_exit_sub": @"この端末の回線を他端末へ共有",
                @"setting.advertise_exit_info": @"この端末を Exit Node として公開し、他の Tailnet 端末の通信を中継します。初回は Tailscale Admin での承認が必要です。",
                @"setting.accept_routes": @"他ノードのサブネットを受信",
                @"setting.accept_routes_sub": @"他ノードが公開するLANへアクセス",
                @"setting.accept_routes_info": @"自宅ルーター等が 192.168.1.0/24 を公開している場合、オンにすると自宅LAN内の機器へ直接アクセスできます。",
                @"setting.shields_up": @"Shields Up",
                @"setting.shields_up_sub": @"着信接続をすべて遮断",
                @"setting.shields_up_info": @"Tailnet からの着信接続をすべてブロックし、発信接続のみ許可します。",
                @"setting.add_subnet": @"公開サブネットを追加 (CIDR)",
                @"setting.listen_port": @"UDP 待受ポート",
                @"setting.port_random": @"0 (ランダム)",
                @"setting.port_info": @"WireGuard UDP ポート番号。0 で自動割り当て。",
                @"setting.add_account": @"アカウントを追加",
                @"setting.logout": @"ログアウト",
                @"setting.language": @"言語",
                @"setting.theme": @"外観",
                @"setting.homepage": @"GitHub リポジトリ",
                @"setting.admin": @"Tailscale Admin",
                @"lang.system": @"システムに従う",
                @"lang.zh": @"简体中文",
                @"lang.en": @"English",
                @"lang.ja": @"日本語",
                @"theme.system": @"システム",
                @"theme.light": @"ライト",
                @"theme.dark": @"ダーク",
                @"log.daemon": @"Tailscaled",
                @"log.guard": @"ルート監視",
                @"log.empty": @"ログなし",
                @"log.filter_all": @"すべて表示",
                @"log.filter_err": @"警告・エラーのみ",
                @"ping.start": @"Ping 開始",
                @"ping.pause": @"一時停止",
                @"ping.latest": @"最新",
                @"ping.avg": @"平均",
                @"ping.min": @"最小",
                @"ping.loss": @"ロス",
                @"ping.timeout": @"タイムアウト",
                @"search.placeholder": @"名前、IP、OSで検索",
                @"toast.copied": @"コピーしました",
                @"toast.routes_ok": @"ルート正常",
                @"toast.saved": @"保存しました",
                @"alert.error": @"エラー",
                @"alert.stop_daemon_title": @"サービスを停止しますか？",
                @"alert.stop_daemon_msg": @"Tailscale は完全に切断されます。",
                @"alert.logout_title": @"ログアウトしますか？",
                @"alert.logout_msg": @"再接続には再認証が必要です。",
                @"alert.delete_profile_title": @"アカウントを削除しますか？",
                @"alert.clear_log_title": @"ログをクリアしますか？",
                @"alert.restart_needed": @"ポートを保存しました。今すぐ再起動しますか？",
                @"alert.invalid_cidr": @"有効な CIDR を入力してください (例: 192.168.1.0/24)",
                @"alert.invalid_port": @"ポートは 0 または 1024-65535 です",
                @"update.title": @"バージョン確認",
                @"update.checking": @"確認中…",
                @"update.up_to_date": @"最新バージョンです",
                @"update.available": @"新しいバージョンがあります",
                @"update.open_release": @"リリースを見る",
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

+ (void)presentError:(NSString *)message from:(UIViewController *)vc {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"alert.error")
                                                                message:message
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
