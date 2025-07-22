#import "TDOverviewViewController.h"
#import "TDExitNodeViewController.h"
#import "TDHelperClient.h"
#import "TDLocalAPIClient.h"
#import "TDLocalization.h"
#import "TDModels.h"
#import "TDNetcheckViewController.h"
#import "TDSettingsViewController.h"
#import "TDTaildropViewController.h"

typedef NS_ENUM(NSInteger, TDOverviewSection) {
    TDOverviewSectionHero = 0,
    TDOverviewSectionAuth,
    TDOverviewSectionThisDevice,
    TDOverviewSectionHealth,
    TDOverviewSectionActions,
};

typedef NS_ENUM(NSInteger, TDPendingAction) {
    TDPendingNone = 0,
    TDPendingConnecting,
    TDPendingDisconnecting,
    TDPendingStartingDaemon,
    TDPendingRestartingDaemon,
    TDPendingStoppingDaemon,
};

@interface TDOverviewViewController ()
@property (nonatomic, strong, nullable) TDStatus *status;
@property (nonatomic, strong, nullable) TDPrefs *prefs;
@property (nonatomic, assign) BOOL daemonReachable;
@property (nonatomic, assign) TDPendingAction pendingAction;
@property (nonatomic, assign) NSInteger transitionTicks;
@property (nonatomic, assign) NSInteger waitingFilesCount;
@property (nonatomic, strong, nullable) NSTimer *pollTimer;
@property (nonatomic, strong, nullable) NSTimer *transitionTimer;
@end

@implementation TDOverviewViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = @"TailDesk";

    UIRefreshControl *rc = [UIRefreshControl new];
    [rc addTarget:self action:@selector(refreshNow) forControlEvents:UIControlEventValueChanged];
    self.refreshControl = rc;

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onSettingsChanged)
                                                 name:TDSettingsDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(stopPolling)
                                                 name:UIApplicationDidEnterBackgroundNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(startPolling)
                                                 name:UIApplicationWillEnterForegroundNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self stopPolling];
    [self stopTransitionPolling];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshNow];
    [self startPolling];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self stopPolling];
    [self stopTransitionPolling];
}

- (void)onSettingsChanged {
    [self.tableView reloadData];
}

- (void)startPolling {
    [self stopPolling];
    __weak typeof(self) weakSelf = self;
    self.pollTimer = [NSTimer scheduledTimerWithTimeInterval:3.0 repeats:YES block:^(NSTimer * _Nonnull t) {
        if (weakSelf.pendingAction == TDPendingNone) {
            [weakSelf refreshSilently];
        }
    }];
}

- (void)stopPolling {
    [self.pollTimer invalidate];
    self.pollTimer = nil;
}

- (void)stopTransitionPolling {
    [self.transitionTimer invalidate];
    self.transitionTimer = nil;
}

- (void)beginTransition:(TDPendingAction)action {
    self.pendingAction = action;
    self.transitionTicks = 0;
    [self stopTransitionPolling];
    [self.tableView reloadData];

    __weak typeof(self) weakSelf = self;
    self.transitionTimer = [NSTimer scheduledTimerWithTimeInterval:0.45 repeats:YES block:^(NSTimer * _Nonnull t) {
        [weakSelf pollTransitionStep];
    }];
}

- (void)endTransition {
    self.pendingAction = TDPendingNone;
    self.transitionTicks = 0;
    [self stopTransitionPolling];
    [self refreshNow];
}

- (void)pollTransitionStep {
    self.transitionTicks++;
    if (self.transitionTicks > 26) {
        [self endTransition];
        return;
    }
    /* For restart, wait ~0.9s before trusting a live socket so we don't match the dying instance */
    if (self.pendingAction == TDPendingRestartingDaemon && self.transitionTicks < 2) {
        return;
    }
    TDPendingAction expected = self.pendingAction;
    __weak typeof(self) weakSelf = self;
    [[TDLocalAPIClient shared] fetchStatus:^(TDStatus *status, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.pendingAction != expected) return;

        BOOL reachable = (!error && status != nil);
        NSString *state = status.backendState ?: @"";
        BOOL done = NO;
        switch (expected) {
            case TDPendingConnecting:
                done = reachable && ([state isEqualToString:@"Running"] ||
                                     [state isEqualToString:@"NeedsLogin"] ||
                                     [state isEqualToString:@"NeedsMachineAuth"]);
                break;
            case TDPendingDisconnecting:
                done = reachable && [state isEqualToString:@"Stopped"];
                break;
            case TDPendingStartingDaemon:
            case TDPendingRestartingDaemon:
                done = reachable && state.length > 0 && ![state isEqualToString:@"Starting"];
                break;
            case TDPendingStoppingDaemon:
                done = !reachable;
                break;
            default:
                done = YES;
                break;
        }
        if (done) {
            self.daemonReachable = reachable;
            self.status = reachable ? status : nil;
            if (!reachable) self.prefs = nil;
            [self endTransition];
        }
    }];
}

- (void)refreshNow {
    [self refreshSilently];
    __weak typeof(self) weakSelf = self;
    [[TDLocalAPIClient shared] fetchWaitingFiles:^(NSArray<TDWaitingFile *> *files, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || error) return;
        NSInteger count = (NSInteger)files.count;
        if (count != self.waitingFilesCount) {
            self.waitingFilesCount = count;
            [self.tableView reloadData];
        }
    }];
}

- (void)refreshSilently {
    __weak typeof(self) weakSelf = self;
    [[TDLocalAPIClient shared] fetchStatus:^(TDStatus *status, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        if (error || !status) {
            self.daemonReachable = NO;
            self.status = nil;
            self.prefs = nil;
            [self.refreshControl endRefreshing];
            [self.tableView reloadData];
            return;
        }
        self.daemonReachable = YES;
        self.status = status;
        [[TDLocalAPIClient shared] fetchPrefs:^(TDPrefs *prefs, NSError *pErr) {
            self.prefs = prefs;
            [self.refreshControl endRefreshing];
            [self.tableView reloadData];
        }];
    }];
}

#pragma mark - Dynamic Sections

- (NSArray<NSNumber *> *)activeSections {
    NSMutableArray<NSNumber *> *secs = [NSMutableArray arrayWithObject:@(TDOverviewSectionHero)];
    if (self.daemonReachable && [self needsAuthBanner]) {
        [secs addObject:@(TDOverviewSectionAuth)];
    }
    if (self.daemonReachable && self.status.selfPeer) {
        [secs addObject:@(TDOverviewSectionThisDevice)];
    }
    if (self.daemonReachable && self.status.health.count > 0) {
        [secs addObject:@(TDOverviewSectionHealth)];
    }
    [secs addObject:@(TDOverviewSectionActions)];
    return secs;
}

- (BOOL)needsAuthBanner {
    NSString *s = self.status.backendState;
    return [s isEqualToString:@"NeedsLogin"] || [s isEqualToString:@"NeedsMachineAuth"] || self.status.authURL.length > 0;
}

- (NSString *)stateDisplayText {
    switch (self.pendingAction) {
        case TDPendingConnecting: return TDLoc(@"state.connecting");
        case TDPendingDisconnecting: return TDLoc(@"state.disconnecting");
        case TDPendingStartingDaemon: return TDLoc(@"state.starting_daemon");
        case TDPendingRestartingDaemon: return TDLoc(@"state.restarting_daemon");
        case TDPendingStoppingDaemon: return TDLoc(@"state.stopping_daemon");
        case TDPendingNone: break;
    }
    if (!self.daemonReachable) return TDLoc(@"state.daemon_off");
    NSString *s = self.status.backendState;
    if ([s isEqualToString:@"Running"]) return TDLoc(@"state.running");
    if ([s isEqualToString:@"Stopped"]) return TDLoc(@"state.stopped");
    if ([s isEqualToString:@"Starting"]) return TDLoc(@"state.starting");
    if ([s isEqualToString:@"NeedsLogin"]) return TDLoc(@"state.needs_login");
    if ([s isEqualToString:@"NeedsMachineAuth"]) return TDLoc(@"state.needs_auth");
    return s.length > 0 ? s : TDLoc(@"state.unknown");
}

- (UIColor *)stateColor {
    if (self.pendingAction != TDPendingNone) return [UIColor systemOrangeColor];
    if (!self.daemonReachable) return [UIColor systemGrayColor];
    NSString *s = self.status.backendState;
    if ([s isEqualToString:@"Running"]) return [UIColor systemGreenColor];
    if ([s isEqualToString:@"NeedsLogin"] || [s isEqualToString:@"NeedsMachineAuth"] || [s isEqualToString:@"Starting"]) {
        return [UIColor systemOrangeColor];
    }
    return [UIColor systemRedColor];
}

- (NSString *)deviceFieldValueAtRow:(NSInteger)row {
    TDPeer *me = self.status.selfPeer;
    if (!me) return @"";
    if (row == 0) return me.displayName ?: @"";
    if (row == 1) return me.ipv4 ?: @"";
    if (row == 2) return me.ipv6 ?: @"";
    return me.dnsName ?: @"";
}

#pragma mark - Hero Status Card Cell

- (UITableViewCell *)buildHeroCell {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;

    UIView *dot = [UIView new];
    dot.backgroundColor = [self stateColor];
    dot.layer.cornerRadius = 5;
    dot.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *stateLbl = [UILabel new];
    stateLbl.text = [self stateDisplayText];
    stateLbl.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
    stateLbl.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *subLbl = [UILabel new];
    NSString *tsVer = self.status.version.length > 0
        ? [self.status.version componentsSeparatedByString:@"-"].firstObject
        : TDBundledTailscaleVersion;
    if (self.daemonReachable) {
        NSString *tn = self.status.tailnetName.length > 0 ? self.status.tailnetName : @"Tailnet";
        subLbl.text = [NSString stringWithFormat:@"%@ · v%@", tn, tsVer];
    } else {
        subLbl.text = [NSString stringWithFormat:@"TailDesk %@ · v%@", TDAppVersion, TDBundledTailscaleVersion];
    }
    subLbl.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    subLbl.textColor = [UIColor secondaryLabelColor];
    subLbl.translatesAutoresizingMaskIntoConstraints = NO;

    UIView *rightCtrl = nil;
    if (self.pendingAction != TDPendingNone || [self.status.backendState isEqualToString:@"Starting"]) {
        UIActivityIndicatorView *sp = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        [sp startAnimating];
        rightCtrl = sp;
    } else if (self.daemonReachable && ([self.status.backendState isEqualToString:@"Running"] || [self.status.backendState isEqualToString:@"Stopped"])) {
        UISwitch *sw = [UISwitch new];
        sw.on = [self.status.backendState isEqualToString:@"Running"];
        [sw addTarget:self action:@selector(onToggleConnect:) forControlEvents:UIControlEventValueChanged];
        rightCtrl = sw;
    } else if (!self.daemonReachable) {
        UIButtonConfiguration *cfg = [UIButtonConfiguration tintedButtonConfiguration];
        cfg.title = TDLoc(@"action.start_daemon");
        cfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        cfg.contentInsets = NSDirectionalEdgeInsetsMake(6, 12, 6, 12);
        UIButton *btn = [UIButton buttonWithConfiguration:cfg primaryAction:nil];
        [btn addTarget:self action:@selector(onStartDaemonTapped) forControlEvents:UIControlEventTouchUpInside];
        rightCtrl = btn;
    }

    UIView *cv = cell.contentView;
    [cv addSubview:dot];
    [cv addSubview:stateLbl];
    [cv addSubview:subLbl];

    NSMutableArray<NSLayoutConstraint *> *cs = [NSMutableArray arrayWithArray:@[
        [dot.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:16],
        [dot.centerYAnchor constraintEqualToAnchor:stateLbl.centerYAnchor],
        [dot.widthAnchor constraintEqualToConstant:10],
        [dot.heightAnchor constraintEqualToConstant:10],
        [stateLbl.topAnchor constraintEqualToAnchor:cv.topAnchor constant:16],
        [stateLbl.leadingAnchor constraintEqualToAnchor:dot.trailingAnchor constant:9],
        [subLbl.topAnchor constraintEqualToAnchor:stateLbl.bottomAnchor constant:3],
        [subLbl.leadingAnchor constraintEqualToAnchor:dot.leadingAnchor],
    ]];

    if (rightCtrl) {
        rightCtrl.translatesAutoresizingMaskIntoConstraints = NO;
        [cv addSubview:rightCtrl];
        [cs addObjectsFromArray:@[
            [rightCtrl.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-16],
            [rightCtrl.centerYAnchor constraintEqualToAnchor:stateLbl.bottomAnchor constant:-2],
            [stateLbl.trailingAnchor constraintLessThanOrEqualToAnchor:rightCtrl.leadingAnchor constant:-12],
            [subLbl.trailingAnchor constraintLessThanOrEqualToAnchor:rightCtrl.leadingAnchor constant:-12],
        ]];
    } else {
        [cs addObjectsFromArray:@[
            [stateLbl.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-16],
            [subLbl.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-16],
        ]];
    }

    if (self.daemonReachable) {
        UIView *sep = [UIView new];
        sep.backgroundColor = [[UIColor separatorColor] colorWithAlphaComponent:0.4];
        sep.translatesAutoresizingMaskIntoConstraints = NO;
        [cv addSubview:sep];

        UIStackView *metrics = [UIStackView new];
        metrics.axis = UILayoutConstraintAxisHorizontal;
        metrics.distribution = UIStackViewDistributionFillEqually;
        metrics.spacing = 8;
        metrics.translatesAutoresizingMaskIntoConstraints = NO;
        [cv addSubview:metrics];

        NSString *onlineVal = [NSString stringWithFormat:@"%ld / %ld", (long)self.status.onlineCount, (long)self.status.totalCount];
        [metrics addArrangedSubview:[self metricColumnWithTitle:TDLoc(@"field.online")
                                                          value:onlineVal
                                                       dotColor:nil
                                                            tag:0]];

        BOOL offering = self.prefs.isAdvertisingExitNode;
        BOOL usingExit = (self.status.activeExitNodeName.length > 0);
        NSString *exitVal = TDLoc(@"state.inactive");
        UIColor *exitDot = [UIColor systemGray3Color];
        if (offering) {
            exitVal = TDLoc(@"state.offering_exit");
            exitDot = [UIColor systemGreenColor];
        } else if (usingExit) {
            exitVal = self.status.activeExitNodeName;
            exitDot = [UIColor systemBlueColor];
        }
        [metrics addArrangedSubview:[self metricColumnWithTitle:@"Exit Node"
                                                          value:exitVal
                                                       dotColor:exitDot
                                                            tag:1]];

        [cs addObjectsFromArray:@[
            [sep.topAnchor constraintEqualToAnchor:subLbl.bottomAnchor constant:14],
            [sep.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:16],
            [sep.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-16],
            [sep.heightAnchor constraintEqualToConstant:0.5],
            [metrics.topAnchor constraintEqualToAnchor:sep.bottomAnchor constant:12],
            [metrics.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:16],
            [metrics.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-16],
            [metrics.bottomAnchor constraintEqualToAnchor:cv.bottomAnchor constant:-14],
        ]];
    } else {
        [cs addObject:[subLbl.bottomAnchor constraintEqualToAnchor:cv.bottomAnchor constant:-16]];
    }

    [NSLayoutConstraint activateConstraints:cs];
    return cell;
}

- (UIView *)metricColumnWithTitle:(NSString *)title value:(NSString *)value dotColor:(nullable UIColor *)dotColor tag:(NSInteger)tag {
    UIControl *col = [UIControl new];
    col.tag = tag;
    col.layer.cornerRadius = 8;
    [col addTarget:self action:@selector(onMetricTouchDown:) forControlEvents:UIControlEventTouchDown];
    [col addTarget:self action:@selector(onMetricTouchUp:) forControlEvents:(UIControlEventTouchUpOutside | UIControlEventTouchCancel)];
    [col addTarget:self action:@selector(onMetricTapped:) forControlEvents:UIControlEventTouchUpInside];

    UILabel *tLbl = [UILabel new];
    tLbl.text = title;
    tLbl.font = [UIFont systemFontOfSize:11 weight:UIFontWeightRegular];
    tLbl.textColor = [UIColor secondaryLabelColor];
    tLbl.lineBreakMode = NSLineBreakByTruncatingTail;
    tLbl.userInteractionEnabled = NO;
    tLbl.translatesAutoresizingMaskIntoConstraints = NO;
    [col addSubview:tLbl];

    UIImageSymbolConfiguration *chCfg = [UIImageSymbolConfiguration configurationWithPointSize:9 weight:UIImageSymbolWeightSemibold];
    UIImageView *chev = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:chCfg]];
    chev.tintColor = [UIColor tertiaryLabelColor];
    chev.userInteractionEnabled = NO;
    chev.translatesAutoresizingMaskIntoConstraints = NO;
    [col addSubview:chev];

    UILabel *vLbl = [UILabel new];
    vLbl.text = value;
    vLbl.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    vLbl.textColor = [UIColor labelColor];
    vLbl.lineBreakMode = NSLineBreakByTruncatingTail;
    vLbl.userInteractionEnabled = NO;
    vLbl.translatesAutoresizingMaskIntoConstraints = NO;
    [col addSubview:vLbl];

    [tLbl setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [chev setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    if (dotColor) {
        UIView *d = [UIView new];
        d.backgroundColor = dotColor;
        d.layer.cornerRadius = 3.5;
        d.userInteractionEnabled = NO;
        d.translatesAutoresizingMaskIntoConstraints = NO;
        [col addSubview:d];
        [NSLayoutConstraint activateConstraints:@[
            [tLbl.topAnchor constraintEqualToAnchor:col.topAnchor constant:2],
            [tLbl.leadingAnchor constraintEqualToAnchor:col.leadingAnchor],
            [chev.leadingAnchor constraintEqualToAnchor:tLbl.trailingAnchor constant:2],
            [chev.centerYAnchor constraintEqualToAnchor:tLbl.centerYAnchor],
            [chev.trailingAnchor constraintLessThanOrEqualToAnchor:col.trailingAnchor],
            [d.leadingAnchor constraintEqualToAnchor:col.leadingAnchor],
            [d.centerYAnchor constraintEqualToAnchor:vLbl.centerYAnchor],
            [d.widthAnchor constraintEqualToConstant:7],
            [d.heightAnchor constraintEqualToConstant:7],
            [vLbl.topAnchor constraintEqualToAnchor:tLbl.bottomAnchor constant:4],
            [vLbl.leadingAnchor constraintEqualToAnchor:d.trailingAnchor constant:5],
            [vLbl.trailingAnchor constraintEqualToAnchor:col.trailingAnchor],
            [vLbl.bottomAnchor constraintEqualToAnchor:col.bottomAnchor constant:-2],
        ]];
    } else {
        [NSLayoutConstraint activateConstraints:@[
            [tLbl.topAnchor constraintEqualToAnchor:col.topAnchor constant:2],
            [tLbl.leadingAnchor constraintEqualToAnchor:col.leadingAnchor],
            [chev.leadingAnchor constraintEqualToAnchor:tLbl.trailingAnchor constant:2],
            [chev.centerYAnchor constraintEqualToAnchor:tLbl.centerYAnchor],
            [chev.trailingAnchor constraintLessThanOrEqualToAnchor:col.trailingAnchor],
            [vLbl.topAnchor constraintEqualToAnchor:tLbl.bottomAnchor constant:4],
            [vLbl.leadingAnchor constraintEqualToAnchor:col.leadingAnchor],
            [vLbl.trailingAnchor constraintEqualToAnchor:col.trailingAnchor],
            [vLbl.bottomAnchor constraintEqualToAnchor:col.bottomAnchor constant:-2],
        ]];
    }
    return col;
}

- (void)onMetricTouchDown:(UIControl *)sender {
    sender.alpha = 0.45;
}

- (void)onMetricTouchUp:(UIControl *)sender {
    [UIView animateWithDuration:0.15 animations:^{
        sender.alpha = 1.0;
    }];
}

- (void)openAdvertiseExitSetting {
    self.tabBarController.selectedIndex = 2;
    if (self.tabBarController.viewControllers.count > 2) {
        UIViewController *vc = self.tabBarController.viewControllers[2];
        if ([vc isKindOfClass:[UINavigationController class]]) {
            UINavigationController *nav = (UINavigationController *)vc;
            [nav popToRootViewControllerAnimated:NO];
            UIViewController *root = nav.viewControllers.firstObject;
            if ([root isKindOfClass:[TDSettingsViewController class]]) {
                [(TDSettingsViewController *)root scrollToAdvertiseExitNode];
            }
        }
    }
}

- (void)openGlobalExitPicker {
    TDExitNodeViewController *exitVC = [TDExitNodeViewController new];
    [self.navigationController pushViewController:exitVC animated:YES];
}

- (void)onMetricTapped:(UIControl *)sender {
    [self onMetricTouchUp:sender];
    if (sender.tag == 0) {
        self.tabBarController.selectedIndex = 1;
    } else if (sender.tag == 1) {
        NSString *globalTitle = TDLoc(@"exitnode.title");
        if (self.status.activeExitNodeName.length > 0) {
            globalTitle = [NSString stringWithFormat:@"%@ · %@", globalTitle, self.status.activeExitNodeName];
        }
        NSString *offerTitle = TDLoc(@"setting.advertise_exit");
        if (self.prefs.isAdvertisingExitNode) {
            offerTitle = [NSString stringWithFormat:@"%@ · %@", offerTitle, TDLoc(@"state.active")];
        }
        UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Exit Node"
                                                                       message:TDLoc(@"exitnode.sheet_msg")
                                                                preferredStyle:UIAlertControllerStyleActionSheet];
        [sheet addAction:[UIAlertAction actionWithTitle:globalTitle
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction * _Nonnull action) {
            [self openGlobalExitPicker];
        }]];
        [sheet addAction:[UIAlertAction actionWithTitle:offerTitle
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction * _Nonnull action) {
            [self openAdvertiseExitSetting];
        }]];
        [sheet addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel")
                                                  style:UIAlertActionStyleCancel
                                                handler:nil]];
        [self presentViewController:sheet animated:YES completion:nil];
    }
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return (NSInteger)[self activeSections].count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    TDOverviewSection s = (TDOverviewSection)[self activeSections][section].integerValue;
    switch (s) {
        case TDOverviewSectionHero: return nil;
        case TDOverviewSectionAuth: return TDLoc(@"section.auth");
        case TDOverviewSectionThisDevice: return TDLoc(@"section.this_device");
        case TDOverviewSectionHealth: return TDLoc(@"section.health");
        case TDOverviewSectionActions: return TDLoc(@"section.actions");
    }
    return nil;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    TDOverviewSection s = (TDOverviewSection)[self activeSections][section].integerValue;
    switch (s) {
        case TDOverviewSectionHero:
            return 1;
        case TDOverviewSectionAuth: {
            if ([self.status.backendState isEqualToString:@"NeedsMachineAuth"]) return 1;
            return self.status.authURL.length > 0 ? 4 : 1;
        }
        case TDOverviewSectionThisDevice:
            return 4;
        case TDOverviewSectionHealth:
            return (NSInteger)self.status.health.count;
        case TDOverviewSectionActions:
            return self.daemonReachable ? 5 : 1;
    }
    return 0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    TDOverviewSection s = (TDOverviewSection)[self activeSections][indexPath.section].integerValue;

    if (s == TDOverviewSectionHero) {
        return [self buildHeroCell];
    }

    if (s == TDOverviewSectionAuth) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        if ([self.status.backendState isEqualToString:@"NeedsMachineAuth"]) {
            cell.textLabel.text = TDLoc(@"action.admin_console");
            cell.textLabel.textColor = [UIColor systemBlueColor];
            cell.imageView.image = [UIImage systemImageNamed:@"safari"];
            cell.accessoryView = [TDUI externalLinkAccessory];
            return cell;
        }
        if (self.status.authURL.length == 0) {
            cell.textLabel.text = TDLoc(@"action.login");
            cell.textLabel.textColor = [UIColor systemBlueColor];
            cell.imageView.image = [UIImage systemImageNamed:@"person.badge.key"];
            return cell;
        }
        if (indexPath.row == 0) {
            cell.textLabel.text = TDLoc(@"action.open_browser");
            cell.textLabel.textColor = [UIColor systemBlueColor];
            cell.imageView.image = [UIImage systemImageNamed:@"safari"];
            cell.accessoryView = [TDUI externalLinkAccessory];
        } else if (indexPath.row == 1) {
            cell.textLabel.text = TDLoc(@"action.copy_link");
            cell.imageView.image = [UIImage systemImageNamed:@"doc.on.doc"];
        } else if (indexPath.row == 2) {
            cell.textLabel.text = TDLoc(@"action.qr_code");
            cell.imageView.image = [UIImage systemImageNamed:@"qrcode"];
        } else {
            cell.textLabel.text = TDLoc(@"action.cancel_login");
            cell.textLabel.textColor = [UIColor systemRedColor];
            cell.imageView.image = [UIImage systemImageNamed:@"xmark.circle"];
        }
        return cell;
    }

    if (s == TDOverviewSectionThisDevice) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
        cell.detailTextLabel.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
        cell.detailTextLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        NSString *val = [self deviceFieldValueAtRow:indexPath.row];
        if (indexPath.row == 0) cell.textLabel.text = TDLoc(@"field.hostname");
        else if (indexPath.row == 1) cell.textLabel.text = TDLoc(@"field.ipv4");
        else if (indexPath.row == 2) cell.textLabel.text = TDLoc(@"field.ipv6");
        else cell.textLabel.text = TDLoc(@"field.magicdns");

        cell.detailTextLabel.text = val.length > 0 ? val : @"—";
        if (val.length > 0) {
            cell.accessoryView = [TDUI copyAccessoryWithTarget:self action:@selector(onCopyDeviceField:) tag:indexPath.row];
        }
        return cell;
    }

    if (s == TDOverviewSectionHealth) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.textLabel.text = self.status.health[indexPath.row];
        cell.textLabel.numberOfLines = 0;
        cell.textLabel.font = [UIFont systemFontOfSize:13];
        cell.imageView.image = [UIImage systemImageNamed:@"exclamationmark.triangle.fill"];
        cell.imageView.tintColor = [UIColor systemOrangeColor];
        return cell;
    }

    /* Quick Actions */
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    BOOL busyNow = (self.pendingAction != TDPendingNone);
    if (!self.daemonReachable) {
        cell.textLabel.text = TDLoc(@"action.start_daemon");
        cell.textLabel.textColor = busyNow ? [UIColor tertiaryLabelColor] : [UIColor systemBlueColor];
        cell.imageView.image = [UIImage systemImageNamed:@"play.circle"];
        cell.imageView.tintColor = busyNow ? [UIColor tertiaryLabelColor] : [UIColor systemBlueColor];
        cell.selectionStyle = busyNow ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
    } else if (indexPath.row == 0) {
        cell.textLabel.text = TDLoc(@"taildrop.title");
        cell.imageView.image = [UIImage systemImageNamed:@"tray.and.arrow.down"];
        cell.imageView.tintColor = [UIColor systemBlueColor];
        if (self.waitingFilesCount > 0) {
            NSString *badgeText = [NSString stringWithFormat:TDLoc(@"taildrop.inbox_count"), (long)self.waitingFilesCount];
            UIView *pill = [TDUI pillBadgeWithText:badgeText color:[UIColor systemBlueColor]];
            UIImageSymbolConfiguration *chCfg = [UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold];
            UIImageView *chev = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:chCfg]];
            chev.tintColor = [UIColor tertiaryLabelColor];
            chev.frame = CGRectMake(CGRectGetWidth(pill.frame) + 8, (CGRectGetHeight(pill.frame) - 14) / 2.0, 9, 14);
            UIView *acc = [[UIView alloc] initWithFrame:CGRectMake(0, 0, CGRectGetMaxX(chev.frame), CGRectGetHeight(pill.frame))];
            [acc addSubview:pill];
            [acc addSubview:chev];
            cell.accessoryView = acc;
        } else {
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        }
    } else if (indexPath.row == 1) {
        UITableViewCell *sub = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        sub.textLabel.text = TDLoc(@"netcheck.title");
        sub.detailTextLabel.text = TDLoc(@"netcheck.sub");
        sub.detailTextLabel.textColor = [UIColor secondaryLabelColor];
        sub.detailTextLabel.font = [UIFont systemFontOfSize:12];
        sub.imageView.image = [UIImage systemImageNamed:@"antenna.radiowaves.left.and.right"];
        sub.imageView.tintColor = [UIColor systemBlueColor];
        sub.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return sub;
    } else if (indexPath.row == 2) {
        UITableViewCell *sub = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        sub.textLabel.text = TDLoc(@"action.route_check");
        sub.textLabel.textColor = busyNow ? [UIColor tertiaryLabelColor] : [UIColor labelColor];
        sub.detailTextLabel.text = TDLoc(@"action.route_check_sub");
        sub.detailTextLabel.textColor = [UIColor secondaryLabelColor];
        sub.detailTextLabel.font = [UIFont systemFontOfSize:12];
        sub.imageView.image = [UIImage systemImageNamed:@"arrow.triangle.branch"];
        sub.imageView.tintColor = busyNow ? [UIColor tertiaryLabelColor] : [UIColor systemBlueColor];
        sub.selectionStyle = busyNow ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
        UIButton *infoBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightRegular];
        [infoBtn setImage:[UIImage systemImageNamed:@"info.circle" withConfiguration:cfg] forState:UIControlStateNormal];
        infoBtn.tintColor = [UIColor secondaryLabelColor];
        infoBtn.frame = CGRectMake(0, 0, 28, 28);
        [infoBtn addTarget:self action:@selector(onRouteCheckInfoTapped) forControlEvents:UIControlEventTouchUpInside];
        sub.accessoryView = infoBtn;
        return sub;
    } else if (indexPath.row == 3) {
        cell.textLabel.text = TDLoc(@"action.restart_daemon");
        cell.textLabel.textColor = busyNow ? [UIColor tertiaryLabelColor] : [UIColor labelColor];
        cell.imageView.image = [UIImage systemImageNamed:@"arrow.clockwise"];
        cell.selectionStyle = busyNow ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
    } else {
        cell.textLabel.text = TDLoc(@"action.stop_daemon");
        cell.textLabel.textColor = busyNow ? [UIColor tertiaryLabelColor] : [UIColor systemRedColor];
        cell.imageView.image = [UIImage systemImageNamed:@"stop.circle"];
        cell.imageView.tintColor = busyNow ? [UIColor tertiaryLabelColor] : [UIColor systemRedColor];
        cell.selectionStyle = busyNow ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
    }
    return cell;
}

#pragma mark - Actions

- (void)onRouteCheckInfoTapped {
    [TDUI presentInfoTitle:TDLoc(@"action.route_check")
                   message:TDLoc(@"action.route_check_info")
                      from:self];
}

- (void)onStartDaemonTapped {
    [self runDaemonAction:@"start"];
}

- (void)onCopyDeviceField:(UIButton *)sender {
    NSString *val = [self deviceFieldValueAtRow:sender.tag];
    if (val.length > 0) {
        [TDUI copyText:val inView:self.navigationController.view];
    }
}

- (void)onToggleConnect:(UISwitch *)sender {
    if (self.pendingAction != TDPendingNone) return;
    BOOL target = sender.isOn;
    [self beginTransition:(target ? TDPendingConnecting : TDPendingDisconnecting)];
    [[TDLocalAPIClient shared] setWantRunning:target completion:^(NSError *error) {
        if (error) {
            [self endTransition];
            [TDUI presentError:error.localizedDescription from:self];
        }
    }];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    TDOverviewSection s = (TDOverviewSection)[self activeSections][indexPath.section].integerValue;

    if (s == TDOverviewSectionAuth) {
        if ([self.status.backendState isEqualToString:@"NeedsMachineAuth"]) {
            [[UIApplication sharedApplication] openURL:[NSURL URLWithString:@"https://login.tailscale.com/admin/machines"] options:@{} completionHandler:nil];
            return;
        }
        if (self.status.authURL.length == 0) {
            [[TDLocalAPIClient shared] startLoginInteractive:^(NSError *error) {
                if (error) [TDUI presentError:error.localizedDescription from:self];
                else [self refreshNow];
            }];
            return;
        }
        if (indexPath.row == 0) {
            NSURL *url = [NSURL URLWithString:self.status.authURL];
            if (url) [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
        } else if (indexPath.row == 1) {
            [TDUI copyText:self.status.authURL inView:self.navigationController.view];
        } else if (indexPath.row == 2) {
            [TDUI presentQRCodeForURL:self.status.authURL from:self];
        } else {
            [self cancelPendingLogin];
        }
        return;
    }

    if (s == TDOverviewSectionThisDevice) {
        NSString *val = [self deviceFieldValueAtRow:indexPath.row];
        if (val.length > 0) {
            [TDUI copyText:val inView:self.navigationController.view];
        }
        return;
    }

    if (s == TDOverviewSectionActions) {
        if (self.daemonReachable && indexPath.row == 0) {
            TDTaildropViewController *inbox = [TDTaildropViewController new];
            [self.navigationController pushViewController:inbox animated:YES];
            return;
        }
        if (self.daemonReachable && indexPath.row == 1) {
            TDNetcheckViewController *nc = [TDNetcheckViewController new];
            [self.navigationController pushViewController:nc animated:YES];
            return;
        }
        if (self.pendingAction != TDPendingNone) return;
        if (!self.daemonReachable) {
            [self runDaemonAction:@"start"];
        } else if (indexPath.row == 2) {
            [[TDHelperClient shared] routeCheck:^(BOOL ok, NSString *output) {
                if (ok) {
                    NSString *msg = output.length > 0 ? output : TDLoc(@"toast.routes_ok");
                    [TDUI showToast:msg inView:self.navigationController.view];
                } else {
                    [TDUI presentError:output.length > 0 ? output : @"route-check failed" from:self];
                }
            }];
        } else if (indexPath.row == 3) {
            [self runDaemonAction:@"restart"];
        } else {
            UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"alert.stop_daemon_title")
                                                                        message:TDLoc(@"alert.stop_daemon_msg")
                                                                 preferredStyle:UIAlertControllerStyleAlert];
            [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:nil]];
            [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.stop_daemon") style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
                [self runDaemonAction:@"stop"];
            }]];
            [self presentViewController:ac animated:YES completion:nil];
        }
    }
}

- (void)cancelPendingLogin {
    [[TDLocalAPIClient shared] fetchProfiles:^(NSArray<TDProfile *> *profiles, NSString *currentID, NSError *error) {
        TDProfile *fallback = nil;
        for (TDProfile *p in profiles) {
            if (![p.profileID isEqualToString:currentID]) {
                fallback = p;
                break;
            }
        }
        if (fallback) {
            [[TDLocalAPIClient shared] switchProfile:fallback.profileID completion:^(NSError *e) {
                if (e) [TDUI presentError:e.localizedDescription from:self];
                else [self refreshNow];
            }];
        } else {
            [[TDLocalAPIClient shared] setWantRunning:NO completion:^(NSError *e) {
                [self refreshNow];
            }];
        }
    }];
}

- (void)runDaemonAction:(NSString *)action {
    if (self.pendingAction != TDPendingNone) return;
    TDPendingAction pending = TDPendingRestartingDaemon;
    if ([action isEqualToString:@"start"]) pending = TDPendingStartingDaemon;
    else if ([action isEqualToString:@"stop"]) pending = TDPendingStoppingDaemon;

    [self beginTransition:pending];
    [[TDHelperClient shared] daemonAction:action completion:^(BOOL ok, NSString *err) {
        if (!ok && err.length > 0) {
            [self endTransition];
            [TDUI presentError:err from:self];
        }
    }];
}

@end
