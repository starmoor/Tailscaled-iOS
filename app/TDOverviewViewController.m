#import "TDOverviewViewController.h"
#import "TDDevicesViewController.h"
#import "TDExitNodeViewController.h"
#import "TDHelperClient.h"
#import "TDLocalAPIClient.h"
#import "TDLocalization.h"
#import "TDLoginViewController.h"
#import "TDModels.h"
#import "TDNetcheckViewController.h"
#import "TDOverviewHeroCell.h"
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

static void TDConfigureActionCell(UITableViewCell *cell, NSString *title, NSString *icon, UIColor *textColor, UIColor *iconColor, BOOL disabled) {
    cell.textLabel.text = title;
    cell.textLabel.textColor = disabled ? [UIColor tertiaryLabelColor] : textColor;
    cell.imageView.image = [UIImage systemImageNamed:icon];
    cell.imageView.tintColor = disabled ? [UIColor tertiaryLabelColor] : iconColor;
    cell.selectionStyle = disabled ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
}

@interface TDOverviewViewController ()
@property (nonatomic, strong, nullable) TDStatus *status;
@property (nonatomic, strong, nullable) TDPrefs *prefs;
@property (nonatomic, assign) BOOL daemonReachable;
@property (nonatomic, assign) BOOL refreshInFlight;
@property (nonatomic, assign) TDPendingAction pendingAction;
@property (nonatomic, assign) NSInteger transitionTicks;
@property (nonatomic, assign) NSInteger waitingFilesCount;
@property (nonatomic, strong, nullable) NSTimer *pollTimer;
@property (nonatomic, strong, nullable) NSTimer *transitionTimer;
@end

@implementation TDOverviewViewController

- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = @"TailDesk";
    [self.tableView registerClass:[TDOverviewHeroCell class] forCellReuseIdentifier:@"HeroCell"];

    UIRefreshControl *rc = [UIRefreshControl new];
    [rc addTarget:self action:@selector(refreshNow) forControlEvents:UIControlEventValueChanged];
    self.refreshControl = rc;

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(onSettingsChanged) name:TDSettingsDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(stopPolling) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [nc addObserver:self selector:@selector(onWillEnterForeground) name:UIApplicationWillEnterForegroundNotification object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self stopPolling];
    [self stopTransitionPolling];
}

- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self refreshNow]; }
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; [self startPolling]; }

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self stopPolling];
    [self stopTransitionPolling];
    self.pendingAction = TDPendingNone;
    self.transitionTicks = 0;
}

- (void)onSettingsChanged { [self.tableView reloadData]; }

- (void)onWillEnterForeground {
    if (!self.view.window) return;
    [self refreshNow];
    [self startPolling];
}

- (void)startPolling {
    if (!self.view.window) return;
    [self stopPolling];
    __weak typeof(self) weakSelf = self;
    self.pollTimer = [NSTimer scheduledTimerWithTimeInterval:3.0 repeats:YES block:^(NSTimer * _Nonnull t) {
        if (weakSelf.pendingAction == TDPendingNone) [weakSelf refreshSilently];
    }];
}

- (void)stopPolling { [self.pollTimer invalidate]; self.pollTimer = nil; }
- (void)stopTransitionPolling { [self.transitionTimer invalidate]; self.transitionTimer = nil; }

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
    if (self.transitionTicks > 26) { [self endTransition]; return; }
    if (self.pendingAction == TDPendingRestartingDaemon && self.transitionTicks < 2) return;

    TDPendingAction expected = self.pendingAction;
    __weak typeof(self) weakSelf = self;
    [[TDLocalAPIClient shared] fetchStatus:^(TDStatus *status, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.pendingAction != expected) return;

        BOOL reachable = (!error && status != nil);
        NSString *state = status.backendState ?: @"";
        BOOL done = NO;
        if (expected == TDPendingConnecting) {
            done = reachable && ([state isEqualToString:@"Running"] || [state isEqualToString:@"NeedsLogin"] || [state isEqualToString:@"NeedsMachineAuth"]);
        } else if (expected == TDPendingDisconnecting) {
            done = reachable && [state isEqualToString:@"Stopped"];
        } else if (expected == TDPendingStartingDaemon || expected == TDPendingRestartingDaemon) {
            done = reachable && state.length > 0 && ![state isEqualToString:@"Starting"];
        } else if (expected == TDPendingStoppingDaemon) {
            done = !reachable;
        } else {
            done = YES;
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
    if (self.pendingAction != TDPendingNone) { [self.refreshControl endRefreshing]; return; }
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
    if (self.refreshInFlight || self.pendingAction != TDPendingNone) return;
    self.refreshInFlight = YES;
    __weak typeof(self) weakSelf = self;
    [[TDLocalAPIClient shared] fetchStatus:^(TDStatus *status, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        if (self.pendingAction != TDPendingNone) {
            self.refreshInFlight = NO;
            [self.refreshControl endRefreshing];
            return;
        }
        if (error || !status) {
            self.refreshInFlight = NO;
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
            __strong typeof(weakSelf) s2 = weakSelf;
            if (!s2) return;
            s2.refreshInFlight = NO;
            if (s2.pendingAction != TDPendingNone) { [s2.refreshControl endRefreshing]; return; }
            if (!pErr && prefs) s2.prefs = prefs;
            [s2.refreshControl endRefreshing];
            [s2.tableView reloadData];
        }];
    }];
}

#pragma mark - Dynamic Sections & Helpers

- (NSArray<NSNumber *> *)activeSections {
    NSMutableArray<NSNumber *> *secs = [NSMutableArray arrayWithObject:@(TDOverviewSectionHero)];
    if (self.daemonReachable && [self needsAuthBanner]) [secs addObject:@(TDOverviewSectionAuth)];
    if (self.daemonReachable && self.status.selfPeer) [secs addObject:@(TDOverviewSectionThisDevice)];
    if (self.daemonReachable && self.status.health.count > 0) [secs addObject:@(TDOverviewSectionHealth)];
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
    if ([s isEqualToString:@"NeedsLogin"] || [s isEqualToString:@"NeedsMachineAuth"] || [s isEqualToString:@"Starting"]) return [UIColor systemOrangeColor];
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

- (nullable UINavigationController *)selectTabWithRootClass:(Class)rootClass {
    NSArray<UIViewController *> *vcs = self.tabBarController.viewControllers;
    for (NSUInteger i = 0; i < vcs.count; i++) {
        UIViewController *vc = vcs[i];
        if ([vc isKindOfClass:[UINavigationController class]]) {
            UINavigationController *nav = (UINavigationController *)vc;
            if ([nav.viewControllers.firstObject isKindOfClass:rootClass]) {
                self.tabBarController.selectedIndex = i;
                return nav;
            }
        } else if ([vc isKindOfClass:rootClass]) {
            self.tabBarController.selectedIndex = i;
            return nil;
        }
    }
    return nil;
}

- (void)handleMetricTapped:(NSInteger)index {
    if (index == 0) {
        [self selectTabWithRootClass:[TDDevicesViewController class]];
    } else if (index == 1) {
        UINavigationController *nav = [self selectTabWithRootClass:[TDSettingsViewController class]];
        if (nav) {
            [nav popToRootViewControllerAnimated:NO];
            UIViewController *root = nav.viewControllers.firstObject;
            if ([root isKindOfClass:[TDSettingsViewController class]]) [(TDSettingsViewController *)root scrollToAdvertiseExitNode];
        }
    } else if (index == 2) {
        [self.navigationController pushViewController:[TDExitNodeViewController new] animated:YES];
    }
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return (NSInteger)[self activeSections].count; }

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch ((TDOverviewSection)[self activeSections][section].integerValue) {
        case TDOverviewSectionHero: return nil;
        case TDOverviewSectionAuth: return TDLoc(@"section.auth");
        case TDOverviewSectionThisDevice: return TDLoc(@"section.this_device");
        case TDOverviewSectionHealth: return TDLoc(@"section.health");
        case TDOverviewSectionActions: return TDLoc(@"section.actions");
    }
    return nil;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch ((TDOverviewSection)[self activeSections][section].integerValue) {
        case TDOverviewSectionHero: return 1;
        case TDOverviewSectionAuth: return 1;
        case TDOverviewSectionThisDevice: return self.prefs.runSSH ? 5 : 4;
        case TDOverviewSectionHealth: return (NSInteger)self.status.health.count;
        case TDOverviewSectionActions: return self.daemonReachable ? 5 : 1;
    }
    return 0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    TDOverviewSection s = (TDOverviewSection)[self activeSections][indexPath.section].integerValue;

    if (s == TDOverviewSectionHero) {
        TDOverviewHeroCell *cell = [tableView dequeueReusableCellWithIdentifier:@"HeroCell" forIndexPath:indexPath];
        [cell configureWithStatus:self.status prefs:self.prefs daemonReachable:self.daemonReachable
                          pending:(self.pendingAction != TDPendingNone) stateText:[self stateDisplayText] stateColor:[self stateColor]];
        __weak typeof(self) weakSelf = self;
        cell.onToggleConnect = ^(BOOL isOn) { [weakSelf setConnectionWantRunning:isOn]; };
        cell.onStartDaemon = ^{ [weakSelf runDaemonAction:@"start"]; };
        cell.onMetricTapped = ^(NSInteger idx) { [weakSelf handleMetricTapped:idx]; };
        return cell;
    }

    if (s == TDOverviewSectionAuth) {
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"AuthCell"]
            ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"AuthCell"];
        cell.accessoryView = nil;
        cell.accessoryType = UITableViewCellAccessoryNone;
        if ([self.status.backendState isEqualToString:@"NeedsMachineAuth"]) {
            TDConfigureActionCell(cell, TDLoc(@"action.admin_console"), @"safari", [UIColor systemBlueColor], [UIColor systemBlueColor], NO);
            cell.accessoryView = [TDUI externalLinkAccessory];
        } else {
            NSString *title = self.status.authURL.length > 0 ? TDLoc(@"login.continue") : TDLoc(@"action.login");
            TDConfigureActionCell(cell, title, @"person.badge.key", [UIColor systemBlueColor], [UIColor systemBlueColor], NO);
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        }
        return cell;
    }

    if (s == TDOverviewSectionThisDevice) {
        if (indexPath.row == 4) {
            UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"DeviceSSHCell"]
                ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"DeviceSSHCell"];
            cell.textLabel.text = TDLoc(@"setting.ssh");
            NSString *ip = self.status.selfPeer.ipv4;
            cell.detailTextLabel.text = ip.length > 0 ? [NSString stringWithFormat:@"%@:22", ip] : @"";
            cell.detailTextLabel.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
            cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
            BOOL noACL = [self.status hasSSHPolicyWarning];
            UIView *statusView = [TDUI statusDotViewWithText:TDLoc(noACL ? @"setting.ssh_no_acl" : @"state.enabled")
                                                       color:(noACL ? [UIColor systemOrangeColor] : [UIColor systemGreenColor])];
            UIImageSymbolConfiguration *chCfg = [UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold];
            UIImageView *chev = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:chCfg]];
            chev.tintColor = [UIColor tertiaryLabelColor];
            chev.frame = CGRectMake(CGRectGetWidth(statusView.frame) + 8, (CGRectGetHeight(statusView.frame) - 14) / 2.0, 9, 14);
            UIView *acc = [[UIView alloc] initWithFrame:CGRectMake(0, 0, CGRectGetMaxX(chev.frame), CGRectGetHeight(statusView.frame))];
            [acc addSubview:statusView];
            [acc addSubview:chev];
            cell.accessoryView = acc;
            cell.accessoryType = UITableViewCellAccessoryNone;
            return cell;
        }
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"DeviceCell"]
            ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"DeviceCell"];
        cell.detailTextLabel.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
        cell.detailTextLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        NSArray<NSString *> *titles = @[TDLoc(@"field.hostname"), TDLoc(@"field.ipv4"), TDLoc(@"field.ipv6"), TDLoc(@"field.magicdns")];
        cell.textLabel.text = titles[MIN(indexPath.row, 3)];
        NSString *val = [self deviceFieldValueAtRow:indexPath.row];
        cell.detailTextLabel.text = val.length > 0 ? val : @"—";
        cell.accessoryView = val.length > 0 ? [TDUI copyAccessoryWithTarget:self action:@selector(onCopyDeviceField:) tag:indexPath.row] : nil;
        return cell;
    }

    if (s == TDOverviewSectionHealth) {
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"HealthCell"]
            ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"HealthCell"];
        cell.textLabel.text = self.status.health[indexPath.row];
        cell.textLabel.numberOfLines = 0;
        cell.textLabel.font = [UIFont systemFontOfSize:13];
        cell.imageView.image = [UIImage systemImageNamed:@"exclamationmark.triangle.fill"];
        cell.imageView.tintColor = [UIColor systemOrangeColor];
        cell.accessoryView = [TDUI copyAccessoryWithTarget:self action:@selector(onCopyHealthWarning:) tag:indexPath.row];
        return cell;
    }

    /* Quick Actions */
    BOOL busyNow = (self.pendingAction != TDPendingNone);
    if (self.daemonReachable && (indexPath.row == 1 || indexPath.row == 2)) {
        UITableViewCell *sub = [tableView dequeueReusableCellWithIdentifier:@"ActionSubCell"]
            ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"ActionSubCell"];
        sub.detailTextLabel.textColor = [UIColor secondaryLabelColor];
        sub.detailTextLabel.font = [UIFont systemFontOfSize:12];
        sub.accessoryView = nil;
        sub.accessoryType = UITableViewCellAccessoryNone;
        if (indexPath.row == 1) {
            TDConfigureActionCell(sub, TDLoc(@"netcheck.title"), @"antenna.radiowaves.left.and.right", [UIColor labelColor], [UIColor systemBlueColor], NO);
            sub.detailTextLabel.text = TDLoc(@"netcheck.sub");
            sub.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else {
            TDConfigureActionCell(sub, TDLoc(@"action.route_check"), @"arrow.triangle.branch", [UIColor labelColor], [UIColor systemBlueColor], busyNow);
            sub.detailTextLabel.text = TDLoc(@"action.route_check_sub");
            UIButton *infoBtn = [UIButton buttonWithType:UIButtonTypeSystem];
            UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightRegular];
            [infoBtn setImage:[UIImage systemImageNamed:@"info.circle" withConfiguration:cfg] forState:UIControlStateNormal];
            infoBtn.tintColor = [UIColor secondaryLabelColor];
            infoBtn.frame = CGRectMake(0, 0, 28, 28);
            [infoBtn addTarget:self action:@selector(onRouteCheckInfoTapped) forControlEvents:UIControlEventTouchUpInside];
            sub.accessoryView = infoBtn;
        }
        return sub;
    }

    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ActionDefCell"]
        ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"ActionDefCell"];
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;

    if (!self.daemonReachable) {
        TDConfigureActionCell(cell, TDLoc(@"action.start_daemon"), @"play.circle", [UIColor systemBlueColor], [UIColor systemBlueColor], busyNow);
    } else if (indexPath.row == 0) {
        TDConfigureActionCell(cell, TDLoc(@"taildrop.title"), @"tray.and.arrow.down", [UIColor labelColor], [UIColor systemBlueColor], NO);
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
    } else if (indexPath.row == 3) {
        TDConfigureActionCell(cell, TDLoc(@"action.restart_daemon"), @"arrow.clockwise", [UIColor labelColor], [UIColor systemBlueColor], busyNow);
    } else {
        TDConfigureActionCell(cell, TDLoc(@"action.stop_daemon"), @"stop.circle", [UIColor systemRedColor], [UIColor systemRedColor], busyNow);
    }
    return cell;
}

#pragma mark - Actions

- (void)onRouteCheckInfoTapped {
    [TDUI presentInfoTitle:TDLoc(@"action.route_check") message:TDLoc(@"action.route_check_info") from:self];
}

- (void)onCopyDeviceField:(UIButton *)sender {
    NSString *val = [self deviceFieldValueAtRow:sender.tag];
    if (val.length > 0) [TDUI copyText:val inView:self.navigationController.view];
}

- (void)onCopyHealthWarning:(UIButton *)sender {
    if (sender.tag >= 0 && sender.tag < (NSInteger)self.status.health.count) {
        [TDUI copyText:self.status.health[sender.tag] inView:self.navigationController.view];
    }
}

- (void)setConnectionWantRunning:(BOOL)target {
    if (self.pendingAction != TDPendingNone) return;
    [self beginTransition:(target ? TDPendingConnecting : TDPendingDisconnecting)];
    __weak typeof(self) weakSelf = self;
    [[TDLocalAPIClient shared] setWantRunning:target completion:^(NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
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
            [[UIApplication sharedApplication] openURL:[TDUI adminConsoleURLForControlURL:self.prefs.controlURL path:@"/admin/machines"] options:@{} completionHandler:nil];
            return;
        }
        __weak typeof(self) weakSelf = self;
        [TDLoginViewController presentFrom:self createNewProfile:NO previousProfileID:nil initialAuthURL:self.status.authURL onFinished:^(BOOL loggedIn) {
            [weakSelf refreshNow];
        }];
        return;
    }
    if (s == TDOverviewSectionThisDevice) {
        if (indexPath.row == 4) {
            if ([self.status hasSSHPolicyWarning]) {
                __weak typeof(self) weakSelf = self;
                UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"setting.ssh")
                                                                            message:TDLoc(@"setting.ssh_no_acl_msg")
                                                                     preferredStyle:UIAlertControllerStyleAlert];
                [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.admin_console") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                    [[UIApplication sharedApplication] openURL:[TDUI adminConsoleURLForControlURL:weakSelf.prefs.controlURL path:@"/admin/acls"] options:@{} completionHandler:nil];
                }]];
                [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.open_settings") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                    UINavigationController *nav = [weakSelf selectTabWithRootClass:[TDSettingsViewController class]];
                    if (nav) {
                        [nav popToRootViewControllerAnimated:NO];
                        UIViewController *root = nav.viewControllers.firstObject;
                        if ([root isKindOfClass:[TDSettingsViewController class]]) [(TDSettingsViewController *)root scrollToTailscaleSSH];
                    }
                }]];
                [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:nil]];
                [self presentViewController:ac animated:YES completion:nil];
                return;
            }
            UINavigationController *nav = [self selectTabWithRootClass:[TDSettingsViewController class]];
            if (nav) {
                [nav popToRootViewControllerAnimated:NO];
                UIViewController *root = nav.viewControllers.firstObject;
                if ([root isKindOfClass:[TDSettingsViewController class]]) [(TDSettingsViewController *)root scrollToTailscaleSSH];
            }
            return;
        }
        NSString *val = [self deviceFieldValueAtRow:indexPath.row];
        if (val.length > 0) [TDUI copyText:val inView:self.navigationController.view];
        return;
    }
    if (s == TDOverviewSectionHealth) {
        if (indexPath.row < (NSInteger)self.status.health.count) {
            [TDUI copyText:self.status.health[indexPath.row] inView:self.navigationController.view];
        }
        return;
    }
    if (s == TDOverviewSectionActions) {
        if (self.daemonReachable && indexPath.row == 0) {
            [self.navigationController pushViewController:[TDTaildropViewController new] animated:YES];
            return;
        }
        if (self.daemonReachable && indexPath.row == 1) {
            [self.navigationController pushViewController:[TDNetcheckViewController new] animated:YES];
            return;
        }
        if (self.pendingAction != TDPendingNone) return;
        if (!self.daemonReachable) {
            [self runDaemonAction:@"start"];
        } else if (indexPath.row == 2) {
            __weak typeof(self) weakSelf = self;
            [[TDHelperClient shared] routeCheck:^(BOOL ok, NSString *output) {
                __strong typeof(weakSelf) self = weakSelf;
                if (!self) return;
                if (ok) [TDUI showToast:(output.length > 0 ? output : TDLoc(@"toast.routes_ok")) inView:self.navigationController.view];
                else [TDUI presentError:(output.length > 0 ? output : @"route-check failed") from:self];
            }];
        } else if (indexPath.row == 3) {
            [self runDaemonAction:@"restart"];
        } else {
            UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"alert.stop_daemon_title")
                                                                        message:TDLoc(@"alert.stop_daemon_msg")
                                                                 preferredStyle:UIAlertControllerStyleAlert];
            [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:nil]];
            __weak typeof(self) weakSelf = self;
            [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.stop_daemon") style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
                [weakSelf runDaemonAction:@"stop"];
            }]];
            [self presentViewController:ac animated:YES completion:nil];
        }
    }
}

- (void)runDaemonAction:(NSString *)action {
    if (self.pendingAction != TDPendingNone) return;
    TDPendingAction pending = [action isEqualToString:@"start"] ? TDPendingStartingDaemon
                            : ([action isEqualToString:@"stop"] ? TDPendingStoppingDaemon : TDPendingRestartingDaemon);
    [self beginTransition:pending];
    __weak typeof(self) weakSelf = self;
    [[TDHelperClient shared] daemonAction:action completion:^(BOOL ok, NSString *err) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        if (!ok) {
            [self endTransition];
            [TDUI presentError:(err.length > 0 ? err : TDLoc(@"alert.error")) from:self];
        }
    }];
}

@end
