#import "TDLocalization.h"
#import <CoreImage/CoreImage.h>

NSString * const TDAppVersion = @"0.2.0";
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
                @"state.needs_auth": @"待管理员批准",
                @"state.daemon_off": @"服务未运行",
                @"state.unknown": @"未知状态",
                @"action.connect": @"连接",
                @"action.disconnect": @"断开",
                @"action.login": @"登录账号",
                @"action.open_browser": @"在浏览器中打开",
                @"action.copy_link": @"复制链接",
                @"action.qr_code": @"显示二维码",
                @"action.cancel_login": @"取消登录",
                @"action.admin_console": @"打开管理控制台",
                @"action.route_check": @"检测并修复路由",
                @"action.start_daemon": @"启动服务",
                @"action.restart_daemon": @"重启服务",
                @"action.stop_daemon": @"停止服务",
                @"action.cancel": @"取消",
                @"action.confirm": @"确定",
                @"action.save": @"保存",
                @"action.add": @"添加",
                @"action.delete": @"删除",
                @"action.copy_all": @"复制全部",
                @"action.clear": @"清空",
                @"action.wrap": @"自动换行",
                @"action.refresh": @"刷新",
                @"section.status": @"状态",
                @"section.auth": @"登录认证",
                @"section.this_device": @"本机信息",
                @"section.health": @"健康警告",
                @"section.actions": @"快捷操作",
                @"section.routing": @"路由与网络",
                @"section.subnets": @"广播子网路由",
                @"section.daemon": @"守护进程",
                @"section.accounts": @"多账号管理",
                @"section.preferences": @"偏好与关于",
                @"section.peer_info": @"节点信息",
                @"section.peer_conn": @"连接与流量",
                @"section.peer_routes": @"路由与标签",
                @"section.ping": @"Disco Ping",
                @"field.tailnet": @"Tailnet",
                @"field.online": @"在线设备",
                @"field.exit_node": @"出口节点",
                @"field.version": @"版本",
                @"field.ipv4": @"IPv4",
                @"field.ipv6": @"IPv6",
                @"field.magicdns": @"MagicDNS",
                @"field.hostname": @"设备名",
                @"field.os": @"系统",
                @"field.owner": @"所属账号",
                @"field.conn_type": @"连接方式",
                @"field.last_seen": @"最近在线",
                @"field.rx_tx": @"收 / 发流量",
                @"field.key_expiry": @"密钥过期",
                @"field.routes": @"广播路由",
                @"field.tags": @"标签",
                @"field.self": @"本机",
                @"field.exit_badge": @"出口",
                @"field.direct": @"直连",
                @"field.relay": @"中继",
                @"field.idle": @"空闲",
                @"field.online_status": @"在线",
                @"field.offline_status": @"离线",
                @"setting.advertise_exit": @"作为出口节点共享网络",
                @"setting.accept_routes": @"接受子网路由",
                @"setting.shields_up": @"护盾模式 (屏蔽入站)",
                @"setting.add_subnet": @"添加子网 CIDR",
                @"setting.listen_port": @"UDP 监听端口",
                @"setting.port_random": @"0 (随机)",
                @"setting.add_account": @"添加新账号",
                @"setting.logout": @"退出当前账号",
                @"setting.language": @"语言",
                @"setting.theme": @"外观",
                @"setting.homepage": @"项目主页",
                @"setting.admin": @"Tailscale 控制台",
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
                @"alert.restart_needed": @"端口已保存，是否立即重启服务使其生效？",
                @"alert.invalid_cidr": @"请输入合法的 CIDR，例如 192.168.1.0/24",
                @"alert.invalid_port": @"端口必须为 0 或 1024-65535",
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
                @"state.daemon_off": @"Daemon Stopped",
                @"state.unknown": @"Unknown",
                @"action.connect": @"Connect",
                @"action.disconnect": @"Disconnect",
                @"action.login": @"Sign In",
                @"action.open_browser": @"Open in Safari",
                @"action.copy_link": @"Copy Link",
                @"action.qr_code": @"Show QR Code",
                @"action.cancel_login": @"Cancel Login",
                @"action.admin_console": @"Open Admin Console",
                @"action.route_check": @"Check & Repair Routes",
                @"action.start_daemon": @"Start Daemon",
                @"action.restart_daemon": @"Restart Daemon",
                @"action.stop_daemon": @"Stop Daemon",
                @"action.cancel": @"Cancel",
                @"action.confirm": @"Confirm",
                @"action.save": @"Save",
                @"action.add": @"Add",
                @"action.delete": @"Delete",
                @"action.copy_all": @"Copy All",
                @"action.clear": @"Clear",
                @"action.wrap": @"Wrap",
                @"action.refresh": @"Refresh",
                @"section.status": @"Status",
                @"section.auth": @"Authentication",
                @"section.this_device": @"This Device",
                @"section.health": @"Health Warnings",
                @"section.actions": @"Quick Actions",
                @"section.routing": @"Routing & Network",
                @"section.subnets": @"Advertised Subnets",
                @"section.daemon": @"Daemon",
                @"section.accounts": @"Accounts",
                @"section.preferences": @"Preferences & About",
                @"section.peer_info": @"Device Info",
                @"section.peer_conn": @"Connection & Traffic",
                @"section.peer_routes": @"Routes & Tags",
                @"section.ping": @"Disco Ping",
                @"field.tailnet": @"Tailnet",
                @"field.online": @"Online Devices",
                @"field.exit_node": @"Exit Node",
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
                @"field.routes": @"Routes",
                @"field.tags": @"Tags",
                @"field.self": @"This Device",
                @"field.exit_badge": @"Exit",
                @"field.direct": @"Direct",
                @"field.relay": @"Relay",
                @"field.idle": @"Idle",
                @"field.online_status": @"Online",
                @"field.offline_status": @"Offline",
                @"setting.advertise_exit": @"Advertise as Exit Node",
                @"setting.accept_routes": @"Accept Subnet Routes",
                @"setting.shields_up": @"Shields Up",
                @"setting.add_subnet": @"Add Subnet CIDR",
                @"setting.listen_port": @"UDP Listen Port",
                @"setting.port_random": @"0 (Random)",
                @"setting.add_account": @"Add Account",
                @"setting.logout": @"Log Out",
                @"setting.language": @"Language",
                @"setting.theme": @"Appearance",
                @"setting.homepage": @"Project Homepage",
                @"setting.admin": @"Tailscale Admin Console",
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
                @"alert.stop_daemon_title": @"Stop Daemon?",
                @"alert.stop_daemon_msg": @"Tailscale will disconnect completely.",
                @"alert.logout_title": @"Log Out?",
                @"alert.logout_msg": @"You will need to re-authenticate to reconnect.",
                @"alert.delete_profile_title": @"Delete Account Profile?",
                @"alert.clear_log_title": @"Clear Current Log?",
                @"alert.restart_needed": @"Port saved. Restart daemon now to apply?",
                @"alert.invalid_cidr": @"Enter a valid CIDR such as 192.168.1.0/24",
                @"alert.invalid_port": @"Port must be 0 or 1024-65535",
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
                @"state.daemon_off": @"サービス停止中",
                @"state.unknown": @"不明",
                @"action.connect": @"接続",
                @"action.disconnect": @"切断",
                @"action.login": @"ログイン",
                @"action.open_browser": @"Safariで開く",
                @"action.copy_link": @"リンクをコピー",
                @"action.qr_code": @"QRコードを表示",
                @"action.cancel_login": @"ログインをキャンセル",
                @"action.admin_console": @"管理コンソールを開く",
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
                @"section.routing": @"ルーティング",
                @"section.subnets": @"アドバタイズ済みサブネット",
                @"section.daemon": @"デーモン",
                @"section.accounts": @"アカウント",
                @"section.preferences": @"設定・情報",
                @"section.peer_info": @"デバイス情報",
                @"section.peer_conn": @"接続・トラフィック",
                @"section.peer_routes": @"ルート・タグ",
                @"section.ping": @"Disco Ping",
                @"field.tailnet": @"Tailnet",
                @"field.online": @"オンライン",
                @"field.exit_node": @"Exit Node",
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
                @"field.routes": @"ルート",
                @"field.tags": @"タグ",
                @"field.self": @"このデバイス",
                @"field.exit_badge": @"Exit",
                @"field.direct": @"直接",
                @"field.relay": @"リレー",
                @"field.idle": @"待機",
                @"field.online_status": @"オンライン",
                @"field.offline_status": @"オフライン",
                @"setting.advertise_exit": @"Exit Node として共有",
                @"setting.accept_routes": @"サブネットルートを受信",
                @"setting.shields_up": @"Shields Up",
                @"setting.add_subnet": @"サブネット CIDR を追加",
                @"setting.listen_port": @"UDP 待受ポート",
                @"setting.port_random": @"0 (ランダム)",
                @"setting.add_account": @"アカウントを追加",
                @"setting.logout": @"ログアウト",
                @"setting.language": @"言語",
                @"setting.theme": @"外観",
                @"setting.homepage": @"プロジェクトページ",
                @"setting.admin": @"Tailscale 管理コンソール",
                @"lang.system": @"システムに従う",
                @"lang.zh": @"简体中文",
                @"lang.en": @"English",
                @"lang.ja": @"日本語",
                @"theme.system": @"システム",
                @"theme.light": @"ライト",
                @"theme.dark": @"ダーク",
                @"log.daemon": @"Tailscaled",
                @"log.guard": @"Route Guard",
                @"log.empty": @"ログなし",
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
                @"alert.stop_daemon_title": @"デーモンを停止しますか？",
                @"alert.stop_daemon_msg": @"Tailscale は完全に切断されます。",
                @"alert.logout_title": @"ログアウトしますか？",
                @"alert.logout_msg": @"再接続には再認証が必要です。",
                @"alert.delete_profile_title": @"アカウントを削除しますか？",
                @"alert.clear_log_title": @"ログをクリアしますか？",
                @"alert.restart_needed": @"ポートを保存しました。今すぐ再起動しますか？",
                @"alert.invalid_cidr": @"有効な CIDR を入力してください (例: 192.168.1.0/24)",
                @"alert.invalid_port": @"ポートは 0 または 1024-65535 です",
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
    label.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.78];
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

@end

@implementation UIViewController (TDModalDismiss)
- (void)dismissModalIfPresented {
    [self dismissViewControllerAnimated:YES completion:nil];
}
@end
