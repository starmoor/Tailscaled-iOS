#import "TDSettingsViewController.h"
#import "TDExitNodeViewController.h"
#import "TDHelperClient.h"
#import "TDLocalAPIClient.h"
#import "TDLocalization.h"
#import "TDLoginViewController.h"
#import "TDModels.h"
#import "TDResourceMonitor.h"
#import "TDSettingsDialogs.h"
#import "TDUpdateChecker.h"

typedef NS_ENUM(NSInteger, TDSettingsSection) {
    TDSettingsSectionRouting = 0,
    TDSettingsSectionSubnets,
    TDSettingsSectionDaemon,
    TDSettingsSectionAccounts,
    TDSettingsSectionPreferences,
    TDSettingsSectionCount,
};

typedef NS_ENUM(NSInteger, TDSwitchTag) {
    TDSwitchTagAdvertiseExit = 1,
    TDSwitchTagShieldsUp = 2,
    TDSwitchTagAcceptRoutes = 3,
    TDSwitchTagRunSSH = 4,
};

static UITableViewCell *TDValueCell(NSString *title, NSString *detail, BOOL enabled, BOOL disclosure) {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.textLabel.text = title;
    cell.textLabel.textColor = enabled ? [UIColor labelColor] : [UIColor tertiaryLabelColor];
    cell.detailTextLabel.text = detail;
    cell.accessoryType = (enabled && disclosure) ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
    cell.selectionStyle = enabled ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    return cell;
}

static UITableViewCell *TDActionCell(NSString *title, UIColor *color, BOOL enabled, NSString * _Nullable icon) {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.textLabel.text = title;
    cell.textLabel.textColor = enabled ? color : [UIColor tertiaryLabelColor];
    cell.selectionStyle = enabled ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    if (icon) {
        cell.imageView.image = [UIImage systemImageNamed:icon];
        cell.imageView.tintColor = enabled ? color : [UIColor tertiaryLabelColor];
    }
    return cell;
}

@interface TDSettingsViewController ()
@property (nonatomic, strong, nullable) TDPrefs *prefs;
@property (nonatomic, copy) NSArray<TDProfile *> *profiles;
@property (nonatomic, copy, nullable) NSString *currentProfileID;
@property (nonatomic, copy, nullable) NSString *switchingProfileID;
@property (nonatomic, assign) BOOL daemonRunning;
@property (nonatomic, assign) BOOL daemonBusy;
@property (nonatomic, assign) BOOL loggingOut;
@property (nonatomic, assign) BOOL prefsPatchInFlight;
@property (nonatomic, assign) BOOL refreshInFlight;
@property (nonatomic, assign) BOOL statsPollingInFlight;
@property (nonatomic, assign) BOOL checkingUpdate;
@property (nonatomic, assign) NSInteger pendingHighlightRoutingRow;
@property (nonatomic, assign) NSInteger configuredPort;
@property (nonatomic, assign) long tailscaledUptimeSec;
@property (nonatomic, strong) TDResourceMonitor *resourceMonitor;
@property (nonatomic, strong, nullable) NSTimer *statsTimer;
@property (nonatomic, strong, nullable) NSTimer *daemonActionTimer;
@property (nonatomic, assign) NSInteger daemonActionTicks;
@property (nonatomic, copy, nullable) NSString *pendingDaemonAction;
@property (nonatomic, copy) NSString *tailscaleVersion;
@property (nonatomic, copy) NSString *effectiveHostname;
@property (nonatomic, copy, nullable) NSString *activeExitNodeName;
@property (nonatomic, copy) NSSet<NSString *> *approvedSubnetRoutes;
@property (nonatomic, assign) BOOL hasStatus;
@property (nonatomic, assign) BOOL sshPolicyWarning;
@end

@implementation TDSettingsViewController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) _pendingHighlightRoutingRow = -1;
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = TDLoc(@"tab.settings");
    self.profiles = @[];
    self.tailscaleVersion = TDBundledTailscaleVersion;
    self.effectiveHostname = @"";
    self.resourceMonitor = [TDResourceMonitor new];
    [self.tableView registerClass:[TDResourceMonitorCell class] forCellReuseIdentifier:@"ResourceCell"];

    UIRefreshControl *rc = [UIRefreshControl new];
    [rc addTarget:self action:@selector(refreshData) forControlEvents:UIControlEventValueChanged];
    self.refreshControl = rc;

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(onSettingsChanged) name:TDSettingsDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(stopStatsTimer) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [nc addObserver:self selector:@selector(onWillEnterForeground) name:UIApplicationWillEnterForegroundNotification object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self stopStatsTimer];
    [self stopDaemonActionTimer];
}

- (void)onSettingsChanged { self.navigationItem.title = TDLoc(@"tab.settings"); [self.tableView reloadData]; }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self refreshData]; }
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; [self startStatsTimer]; [self performPendingExitNodeHighlightIfNeeded]; }

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self stopStatsTimer];
    [self stopDaemonActionTimer];
    self.daemonBusy = NO;
}

- (void)onWillEnterForeground { if (!self.view.window) return; [self refreshData]; [self startStatsTimer]; }

- (void)startStatsTimer {
    if (!self.view.window) return;
    [self stopStatsTimer];
    __weak typeof(self) weakSelf = self;
    self.statsTimer = [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES block:^(NSTimer * _Nonnull t) {
        [weakSelf pollResourceStats];
    }];
}

- (void)stopStatsTimer { [self.statsTimer invalidate]; self.statsTimer = nil; }

- (void)stopDaemonActionTimer {
    [self.daemonActionTimer invalidate];
    self.daemonActionTimer = nil;
    self.daemonActionTicks = 0;
    self.pendingDaemonAction = nil;
}

- (void)applyDaemonInfo:(TDDaemonInfo *)info {
    self.daemonRunning = info.running;
    self.configuredPort = info.port;
    self.tailscaledUptimeSec = info.tailscaledUptimeSec;
    [self.resourceMonitor updateWithDaemonInfo:info];
}

- (void)pollResourceStats {
    if (self.statsPollingInFlight || self.daemonBusy || self.refreshInFlight) return;
    self.statsPollingInFlight = YES;
    __weak typeof(self) weakSelf = self;
    [[TDHelperClient shared] getDaemonInfo:^(TDDaemonInfo *info) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.statsPollingInFlight = NO;
        [self applyDaemonInfo:info];
        NSIndexPath *ip0 = [NSIndexPath indexPathForRow:0 inSection:TDSettingsSectionDaemon];
        NSIndexPath *ip1 = [NSIndexPath indexPathForRow:1 inSection:TDSettingsSectionDaemon];
        if (self.tableView.window && [self.tableView numberOfSections] > TDSettingsSectionDaemon &&
            [self.tableView numberOfRowsInSection:TDSettingsSectionDaemon] > 1) {
            [UIView performWithoutAnimation:^{
                [self.tableView reloadRowsAtIndexPaths:@[ip0, ip1] withRowAnimation:UITableViewRowAnimationNone];
            }];
        }
    }];
}

- (void)scrollToAdvertiseExitNode {
    self.pendingHighlightRoutingRow = 1;
    if (self.isViewLoaded && self.view.window) [self performPendingExitNodeHighlightIfNeeded];
}

- (void)scrollToTailscaleSSH {
    self.pendingHighlightRoutingRow = 4;
    if (self.isViewLoaded && self.view.window) [self performPendingExitNodeHighlightIfNeeded];
}

- (void)performPendingExitNodeHighlightIfNeeded {
    if (self.pendingHighlightRoutingRow < 0 || !self.view.window) return;
    NSInteger row = self.pendingHighlightRoutingRow;
    self.pendingHighlightRoutingRow = -1;
    NSIndexPath *ip = [NSIndexPath indexPathForRow:row inSection:TDSettingsSectionRouting];
    [self.tableView scrollToRowAtIndexPath:ip atScrollPosition:UITableViewScrollPositionMiddle animated:YES];
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        UITableViewCell *cell = self ? [self.tableView cellForRowAtIndexPath:ip] : nil;
        if (!cell) return;
        UIView *flash = [[UIView alloc] initWithFrame:cell.bounds];
        flash.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        flash.backgroundColor = [[UIColor systemBlueColor] colorWithAlphaComponent:0.14];
        flash.userInteractionEnabled = NO;
        flash.alpha = 0.0;
        [cell addSubview:flash];
        [UIView animateWithDuration:0.2 animations:^{
            flash.alpha = 1.0;
        } completion:^(BOOL finished) {
            [UIView animateWithDuration:0.45 delay:0.35 options:0 animations:^{
                flash.alpha = 0.0;
            } completion:^(BOOL done) {
                [flash removeFromSuperview];
            }];
        }];
    });
}

- (void)refreshData {
    if (self.refreshInFlight) return;
    self.refreshInFlight = YES;

    dispatch_group_t grp = dispatch_group_create();
    __block TDPrefs *fetchedPrefs = nil;      __block NSError *prefsErr = nil;
    __block TDStatus *fetchedStatus = nil;    __block NSError *statusErr = nil;
    __block NSArray<TDProfile *> *fetchedProfiles = nil;
    __block NSString *fetchedCurrentID = nil; __block NSError *profilesErr = nil;
    __block TDDaemonInfo *fetchedInfo = nil;

    dispatch_group_enter(grp);
    [[TDLocalAPIClient shared] fetchPrefs:^(TDPrefs *p, NSError *e) { fetchedPrefs = p; prefsErr = e; dispatch_group_leave(grp); }];
    dispatch_group_enter(grp);
    [[TDLocalAPIClient shared] fetchStatus:^(TDStatus *s, NSError *e) { fetchedStatus = s; statusErr = e; dispatch_group_leave(grp); }];
    dispatch_group_enter(grp);
    [[TDLocalAPIClient shared] fetchProfiles:^(NSArray<TDProfile *> *ps, NSString *cid, NSError *e) {
        fetchedProfiles = ps; fetchedCurrentID = cid; profilesErr = e; dispatch_group_leave(grp);
    }];
    if (!self.statsPollingInFlight) {
        dispatch_group_enter(grp);
        [[TDHelperClient shared] getDaemonInfo:^(TDDaemonInfo *info) { fetchedInfo = info; dispatch_group_leave(grp); }];
    }

    __weak typeof(self) weakSelf = self;
    dispatch_group_notify(grp, dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.refreshInFlight = NO;
        if (fetchedInfo && !self.statsPollingInFlight) [self applyDaemonInfo:fetchedInfo];

        if (!self.daemonRunning) {
            self.prefs = nil; self.profiles = @[]; self.currentProfileID = nil; self.activeExitNodeName = nil;
            self.approvedSubnetRoutes = [NSSet set]; self.hasStatus = NO; self.sshPolicyWarning = NO;
        } else {
            if (!prefsErr && fetchedPrefs) self.prefs = fetchedPrefs;
            if (!profilesErr) { self.profiles = fetchedProfiles ?: @[]; self.currentProfileID = fetchedCurrentID; }
            if (!statusErr && fetchedStatus) {
                if (fetchedStatus.version.length > 0) self.tailscaleVersion = [fetchedStatus.version componentsSeparatedByString:@"-"].firstObject;
                if (fetchedStatus.selfPeer.hostName.length > 0) self.effectiveHostname = fetchedStatus.selfPeer.hostName;
                else if (fetchedStatus.selfPeer.displayName.length > 0) self.effectiveHostname = fetchedStatus.selfPeer.displayName;
                self.activeExitNodeName = fetchedStatus.activeExitNodeName;
                NSMutableSet<NSString *> *approved = [NSMutableSet set];
                if (fetchedStatus.selfPeer.primaryRoutes) [approved addObjectsFromArray:fetchedStatus.selfPeer.primaryRoutes];
                if (fetchedStatus.selfPeer.allowedIPs) [approved addObjectsFromArray:fetchedStatus.selfPeer.allowedIPs];
                self.approvedSubnetRoutes = approved;
                self.hasStatus = (fetchedStatus.selfPeer != nil);
                self.sshPolicyWarning = [fetchedStatus hasSSHPolicyWarning];
            }
        }
        [self.refreshControl endRefreshing];
        [self.tableView reloadData];
        [self performPendingExitNodeHighlightIfNeeded];
    });
}

- (BOOL)canEditPrefs { return self.daemonRunning && self.prefs != nil && !self.prefsPatchInFlight; }

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return TDSettingsSectionCount; }

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    NSArray<NSString *> *keys = @[@"section.routing", @"section.subnets", @"section.daemon", @"section.accounts", @"section.preferences"];
    return (section >= 0 && section < (NSInteger)keys.count) ? TDLoc(keys[section]) : nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == TDSettingsSectionRouting) return TDLoc(@"setting.dns_disabled_footer");
    if (section == TDSettingsSectionSubnets) return TDLoc(@"setting.subnets_footer");
    return nil;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case TDSettingsSectionRouting: return 6;
        case TDSettingsSectionSubnets: return (NSInteger)[self.prefs subnetRoutesOnly].count + 1;
        case TDSettingsSectionDaemon: return 5;
        case TDSettingsSectionAccounts: return (NSInteger)self.profiles.count + 2;
        case TDSettingsSectionPreferences: return 5;
        default: return 0;
    }
}

- (UITableViewCell *)switchCellWithTitle:(NSString *)title subtitle:(nullable NSString *)sub isOn:(BOOL)isOn enabled:(BOOL)enabled tag:(TDSwitchTag)tag {
    UITableViewCellStyle style = sub.length > 0 ? UITableViewCellStyleSubtitle : UITableViewCellStyleDefault;
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:style reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.textLabel.text = title;
    if (sub.length > 0) {
        cell.detailTextLabel.text = sub;
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
        cell.detailTextLabel.font = [UIFont systemFontOfSize:12];
    }
    cell.accessoryView = [TDUI switchWithInfoAccessoryOn:isOn enabled:enabled tag:tag target:self
                                            switchAction:@selector(onRoutingSwitchChanged:)
                                              infoAction:@selector(onRoutingInfoTapped:)];
    return cell;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    BOOL editable = [self canEditPrefs];

    if (indexPath.section == TDSettingsSectionRouting) {
        if (indexPath.row == 0) {
            UITableViewCell *cell = TDValueCell(TDLoc(@"exitnode.title"), self.activeExitNodeName.length > 0 ? self.activeExitNodeName : TDLoc(@"exitnode.none"), YES, YES);
            if (self.activeExitNodeName.length > 0) cell.detailTextLabel.textColor = [UIColor systemBlueColor];
            return cell;
        }
        if (indexPath.row == 1) {
            return [self switchCellWithTitle:TDLoc(@"setting.advertise_exit") subtitle:nil
                                        isOn:self.prefs.isAdvertisingExitNode enabled:editable tag:TDSwitchTagAdvertiseExit];
        }
        if (indexPath.row == 2) {
            return [self switchCellWithTitle:TDLoc(@"setting.accept_routes") subtitle:nil
                                        isOn:self.prefs.routeAll enabled:editable tag:TDSwitchTagAcceptRoutes];
        }
        if (indexPath.row == 3) {
            return [self switchCellWithTitle:TDLoc(@"setting.shields_up") subtitle:nil
                                        isOn:self.prefs.shieldsUp enabled:editable tag:TDSwitchTagShieldsUp];
        }
        if (indexPath.row == 4) {
            BOOL noACL = (self.prefs.runSSH && self.sshPolicyWarning);
            UITableViewCell *cell = [self switchCellWithTitle:TDLoc(@"setting.ssh")
                                                     subtitle:(noACL ? TDLoc(@"setting.ssh_no_acl_sub") : nil)
                                                         isOn:self.prefs.runSSH enabled:editable tag:TDSwitchTagRunSSH];
            if (noACL) cell.detailTextLabel.textColor = [UIColor systemOrangeColor];
            return cell;
        }
        NSString *shownHost = self.prefs.hostname.length > 0 ? self.prefs.hostname : self.effectiveHostname;
        return TDValueCell(TDLoc(@"field.hostname"), shownHost.length > 0 ? shownHost : @"—", editable, YES);
    }

    if (indexPath.section == TDSettingsSectionSubnets) {
        NSArray<NSString *> *subnets = [self.prefs subnetRoutesOnly] ?: @[];
        if (indexPath.row < (NSInteger)subnets.count) {
            NSString *cidr = subnets[indexPath.row];
            BOOL pending = self.hasStatus && ![self.approvedSubnetRoutes containsObject:cidr];
            UITableViewCell *cell = TDValueCell(cidr, pending ? TDLoc(@"subnet.pending") : @"", YES, pending);
            if (!pending) cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightRegular];
            cell.detailTextLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
            cell.detailTextLabel.textColor = [UIColor systemOrangeColor];
            cell.imageView.image = [UIImage systemImageNamed:@"point.topleft.down.curvedto.point.bottomright.up"];
            cell.imageView.tintColor = pending ? [UIColor systemOrangeColor] : [UIColor systemTealColor];
            return cell;
        }
        return TDActionCell(TDLoc(@"setting.add_subnet"), [UIColor systemBlueColor], editable, @"plus.circle");
    }

    if (indexPath.section == TDSettingsSectionDaemon) {
        if (indexPath.row == 0) {
            UITableViewCell *cell = TDValueCell(TDLoc(@"field.daemon_status"), @"", YES, NO);
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            if (self.daemonBusy) {
                cell.accessoryView = [TDUI spinnerAccessory];
            } else {
                NSString *st = self.daemonRunning ? TDLoc(@"state.daemon_on") : TDLoc(@"state.daemon_off");
                if (self.daemonRunning && self.tailscaledUptimeSec > 0) st = [NSString stringWithFormat:@"%@ · %@", st, [TDSettingsDialogs formattedUptime:self.tailscaledUptimeSec]];
                cell.accessoryView = [TDUI statusDotViewWithText:st color:(self.daemonRunning ? [UIColor systemGreenColor] : [UIColor systemGrayColor])];
            }
            return cell;
        }
        if (indexPath.row == 1) {
            TDResourceMonitorCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ResourceCell" forIndexPath:indexPath];
            [cell configureWithMonitor:self.resourceMonitor];
            return cell;
        }
        if (indexPath.row == 2) {
            NSString *portStr = self.configuredPort == 0 ? TDLoc(@"setting.port_random") : [NSString stringWithFormat:@"%ld", (long)self.configuredPort];
            return TDValueCell(TDLoc(@"setting.listen_port"), portStr, YES, YES);
        }
        if (indexPath.row == 3) {
            return TDActionCell(self.daemonRunning ? TDLoc(@"action.restart_daemon") : TDLoc(@"action.start_daemon"), [UIColor systemBlueColor], !self.daemonBusy, nil);
        }
        return TDActionCell(TDLoc(@"action.stop_daemon"), [UIColor systemRedColor], (!self.daemonBusy && self.daemonRunning), nil);
    }

    if (indexPath.section == TDSettingsSectionAccounts) {
        BOOL acctBusy = (self.switchingProfileID.length > 0 || self.loggingOut);
        if (indexPath.row < (NSInteger)self.profiles.count) {
            TDProfile *p = self.profiles[indexPath.row];
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
            cell.textLabel.text = p.displayName.length > 0 ? p.displayName : p.profileID;
            cell.detailTextLabel.text = p.tailnetName.length > 0 ? p.tailnetName : p.loginName;
            cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
            BOOL isCurrent = [p.profileID isEqualToString:self.currentProfileID];
            if (self.switchingProfileID.length > 0 && [p.profileID isEqualToString:self.switchingProfileID]) {
                cell.accessoryView = [TDUI spinnerAccessory];
                cell.selectionStyle = UITableViewCellSelectionStyleNone;
            } else {
                if (acctBusy) { cell.textLabel.textColor = [UIColor tertiaryLabelColor]; cell.selectionStyle = UITableViewCellSelectionStyleNone; }
                cell.accessoryType = isCurrent ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
            }
            return cell;
        }
        if (indexPath.row == (NSInteger)self.profiles.count) {
            return TDActionCell(TDLoc(@"setting.add_account"), [UIColor systemBlueColor], (!acctBusy && self.daemonRunning), @"person.badge.plus");
        }
        UITableViewCell *cell = TDActionCell(TDLoc(@"setting.logout"), [UIColor systemRedColor], (!acctBusy && self.daemonRunning && self.profiles.count > 0), nil);
        if (self.loggingOut) cell.accessoryView = [TDUI spinnerAccessory];
        return cell;
    }

    if (indexPath.row == 0) return TDValueCell(TDLoc(@"setting.language"), [TDSettingsDialogs currentLanguageTitle], YES, YES);
    if (indexPath.row == 1) return TDValueCell(TDLoc(@"setting.theme"), [TDSettingsDialogs currentThemeTitle], YES, YES);
    if (indexPath.row == 2 || indexPath.row == 3) {
        UITableViewCell *cell = TDValueCell(TDLoc(indexPath.row == 2 ? @"setting.admin" : @"setting.homepage"), @"", YES, NO);
        cell.accessoryView = [TDUI externalLinkAccessory];
        return cell;
    }
    UITableViewCell *cell = TDValueCell(TDLoc(@"field.version"), [NSString stringWithFormat:@"%@ · v%@", TDAppVersion, self.tailscaleVersion], YES, NO);
    if (self.checkingUpdate) {
        cell.accessoryView = [TDUI spinnerAccessory];
    } else {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightMedium];
        UIImageView *iv = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.triangle.2.circlepath" withConfiguration:cfg]];
        iv.tintColor = [UIColor systemBlueColor];
        iv.frame = CGRectMake(0, 0, 20, 20);
        cell.accessoryView = iv;
    }
    return cell;
}

#pragma mark - Swipe to Delete

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == TDSettingsSectionSubnets) {
        return [self canEditPrefs] && indexPath.row < (NSInteger)[self.prefs subnetRoutesOnly].count;
    }
    if (indexPath.section == TDSettingsSectionAccounts && indexPath.row < (NSInteger)self.profiles.count) {
        return ![self.profiles[indexPath.row].profileID isEqualToString:self.currentProfileID];
    }
    return NO;
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle != UITableViewCellEditingStyleDelete) return;
    if (indexPath.section == TDSettingsSectionSubnets) {
        if (![self canEditPrefs]) return;
        NSMutableArray<NSString *> *subnets = [[self.prefs subnetRoutesOnly] mutableCopy];
        if (indexPath.row >= 0 && indexPath.row < (NSInteger)subnets.count) {
            [subnets removeObjectAtIndex:(NSUInteger)indexPath.row];
            [self updateAdvertiseRoutesWithExitNode:self.prefs.isAdvertisingExitNode subnets:subnets];
        }
    } else if (indexPath.section == TDSettingsSectionAccounts) {
        if (indexPath.row < 0 || indexPath.row >= (NSInteger)self.profiles.count) return;
        TDProfile *p = self.profiles[indexPath.row];
        __weak typeof(self) weakSelf = self;
        [TDSettingsDialogs presentConfirmFrom:self title:TDLoc(@"alert.delete_profile_title") message:p.displayName confirmTitle:TDLoc(@"action.delete") onConfirm:^{
            [[TDLocalAPIClient shared] deleteProfile:p.profileID completion:^(NSError *error) {
                __strong typeof(weakSelf) self = weakSelf;
                if (!self) return;
                if (error) [TDUI presentError:error.localizedDescription from:self];
                else [self refreshData];
            }];
        }];
    }
}

#pragma mark - Actions

- (void)onRoutingInfoTapped:(UIButton *)sender {
    if (sender.tag == TDSwitchTagAdvertiseExit) [TDUI presentInfoTitle:TDLoc(@"setting.advertise_exit") message:TDLoc(@"setting.advertise_exit_info") from:self];
    else if (sender.tag == TDSwitchTagAcceptRoutes) [TDUI presentInfoTitle:TDLoc(@"setting.accept_routes") message:TDLoc(@"setting.accept_routes_info") from:self];
    else if (sender.tag == TDSwitchTagShieldsUp) [TDUI presentInfoTitle:TDLoc(@"setting.shields_up") message:TDLoc(@"setting.shields_up_info") from:self];
    else if (sender.tag == TDSwitchTagRunSSH) {
        __weak typeof(self) weakSelf = self;
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"setting.ssh")
                                                                    message:TDLoc(@"setting.ssh_info")
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.admin_console") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [[UIApplication sharedApplication] openURL:[TDUI adminConsoleURLForControlURL:weakSelf.prefs.controlURL path:@"/admin/acls"] options:@{} completionHandler:nil];
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.ok") style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
    }
}

- (void)onRoutingSwitchChanged:(UISwitch *)sw {
    if (![self canEditPrefs]) { [self.tableView reloadData]; return; }
    if (sw.tag == TDSwitchTagAdvertiseExit) [self updateAdvertiseRoutesWithExitNode:sw.isOn subnets:[self.prefs subnetRoutesOnly]];
    else if (sw.tag == TDSwitchTagAcceptRoutes) [self patchPrefs:@{@"RouteAll": @(sw.isOn), @"RouteAllSet": @YES}];
    else if (sw.tag == TDSwitchTagShieldsUp) [self patchPrefs:@{@"ShieldsUp": @(sw.isOn), @"ShieldsUpSet": @YES}];
    else if (sw.tag == TDSwitchTagRunSSH) {
        if (!sw.isOn) {
            [self patchPrefs:@{@"RunSSH": @NO, @"RunSSHSet": @YES}];
            return;
        }
        __weak typeof(self) weakSelf = self;
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"setting.ssh_confirm_title")
                                                                    message:TDLoc(@"setting.ssh_confirm_msg")
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
            [weakSelf.tableView reloadData];
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.enable") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [weakSelf patchPrefs:@{@"RunSSH": @YES, @"RunSSHSet": @YES}];
        }]];
        [self presentViewController:ac animated:YES completion:nil];
    }
}

- (void)updateAdvertiseRoutesWithExitNode:(BOOL)exitNode subnets:(NSArray<NSString *> *)subnets {
    NSMutableArray<NSString *> *routes = [subnets mutableCopy] ?: [NSMutableArray array];
    if (exitNode) { [routes addObject:@"0.0.0.0/0"]; [routes addObject:@"::/0"]; }
    [self patchPrefs:@{@"AdvertiseRoutes": routes, @"AdvertiseRoutesSet": @YES}];
}

- (void)patchPrefs:(NSDictionary *)patch {
    if (self.prefsPatchInFlight) return;
    self.prefsPatchInFlight = YES;
    __weak typeof(self) weakSelf = self;
    [[TDLocalAPIClient shared] patchPrefs:patch completion:^(TDPrefs *prefs, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.prefsPatchInFlight = NO;
        if (error) [TDUI presentError:error.localizedDescription from:self];
        else if (prefs) { self.prefs = prefs; [TDUI showToast:TDLoc(@"toast.saved") inView:self.navigationController.view]; }
        [self.tableView reloadData];
    }];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    __weak typeof(self) weakSelf = self;

    if (indexPath.section == TDSettingsSectionRouting) {
        if (indexPath.row == 0) [self.navigationController pushViewController:[TDExitNodeViewController new] animated:YES];
        else if (indexPath.row == 5 && [self canEditPrefs]) {
            [TDSettingsDialogs presentHostnameEditorFrom:self currentHostname:self.prefs.hostname effectiveHostname:self.effectiveHostname onSave:^(NSString *hostname) {
                [weakSelf patchPrefs:@{@"Hostname": hostname, @"HostnameSet": @YES}];
            }];
        }
        return;
    }
    if (indexPath.section == TDSettingsSectionSubnets) {
        NSArray<NSString *> *subnets = [self.prefs subnetRoutesOnly] ?: @[];
        if (indexPath.row < (NSInteger)subnets.count) {
            NSString *cidr = subnets[indexPath.row];
            if (self.hasStatus && ![self.approvedSubnetRoutes containsObject:cidr]) {
                UIAlertController *ac = [UIAlertController alertControllerWithTitle:cidr
                                                                            message:TDLoc(@"subnet.pending_msg")
                                                                     preferredStyle:UIAlertControllerStyleAlert];
                [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.admin_console") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                    [[UIApplication sharedApplication] openURL:[TDUI adminConsoleURLForControlURL:weakSelf.prefs.controlURL path:@"/admin/machines"] options:@{} completionHandler:nil];
                }]];
                [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:nil]];
                [self presentViewController:ac animated:YES completion:nil];
            }
            return;
        }
        if (indexPath.row == (NSInteger)subnets.count) {
            if (![self canEditPrefs]) return;
            [TDSettingsDialogs presentSubnetPickerFrom:self onAddCIDR:^(NSString *cidr) {
                __strong typeof(weakSelf) self = weakSelf;
                if (!self || ![self canEditPrefs]) return;
                NSMutableArray<NSString *> *cur = [[self.prefs subnetRoutesOnly] mutableCopy] ?: [NSMutableArray array];
                if (![cur containsObject:cidr]) [cur addObject:cidr];
                [self updateAdvertiseRoutesWithExitNode:self.prefs.isAdvertisingExitNode subnets:cur];
            }];
        }
        return;
    }
    if (indexPath.section == TDSettingsSectionDaemon) {
        if (indexPath.row == 2) [self editPort];
        else if (!self.daemonBusy && indexPath.row == 3) [self runDaemonAction:(self.daemonRunning ? @"restart" : @"start")];
        else if (!self.daemonBusy && self.daemonRunning && indexPath.row == 4) {
            [TDSettingsDialogs presentConfirmFrom:self title:TDLoc(@"alert.stop_daemon_title") message:TDLoc(@"alert.stop_daemon_msg") confirmTitle:TDLoc(@"action.stop_daemon") onConfirm:^{
                [weakSelf runDaemonAction:@"stop"];
            }];
        }
        return;
    }
    if (indexPath.section == TDSettingsSectionAccounts) {
        if (self.switchingProfileID.length > 0 || self.loggingOut) return;
        if (indexPath.row < (NSInteger)self.profiles.count) {
            [self switchToProfile:self.profiles[indexPath.row]];
        } else if (indexPath.row == (NSInteger)self.profiles.count && self.daemonRunning) {
            BOOL hasCurrent = (self.currentProfileID.length > 0);
            [TDLoginViewController presentFrom:self createNewProfile:hasCurrent previousProfileID:(hasCurrent ? self.currentProfileID : nil) initialAuthURL:nil onFinished:^(BOOL loggedIn) {
                [weakSelf refreshData];
            }];
        } else if (indexPath.row > (NSInteger)self.profiles.count && self.daemonRunning && self.profiles.count > 0) {
            [self confirmLogout];
        }
        return;
    }
    if (indexPath.section == TDSettingsSectionPreferences) {
        if (indexPath.row == 0) [TDSettingsDialogs presentLanguagePickerFrom:self atIndexPath:indexPath];
        else if (indexPath.row == 1) [TDSettingsDialogs presentThemePickerFrom:self atIndexPath:indexPath];
        else if (indexPath.row == 2) [[UIApplication sharedApplication] openURL:[TDUI adminConsoleURLForControlURL:self.prefs.controlURL path:@"/admin/machines"] options:@{} completionHandler:nil];
        else if (indexPath.row == 3) [[UIApplication sharedApplication] openURL:[NSURL URLWithString:@"https://github.com/starmoor/tailscaled-ios"] options:@{} completionHandler:nil];
        else if (indexPath.row == 4) [self checkForUpdates];
    }
}

- (void)switchToProfile:(TDProfile *)p {
    if ([p.profileID isEqualToString:self.currentProfileID]) return;
    self.switchingProfileID = p.profileID;
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:TDSettingsSectionAccounts] withRowAnimation:UITableViewRowAnimationNone];
    __weak typeof(self) weakSelf = self;
    [[TDLocalAPIClient shared] switchProfile:p.profileID completion:^(NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.switchingProfileID = nil;
        if (error) {
            [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:TDSettingsSectionAccounts] withRowAnimation:UITableViewRowAnimationNone];
            [TDUI presentError:error.localizedDescription from:self];
        } else {
            [[TDLocalAPIClient shared] disableCorpDNS:nil];
            [TDUI showToast:TDLoc(@"toast.switched") inView:self.navigationController.view];
            [self refreshData];
        }
    }];
}

- (void)editPort {
    __weak typeof(self) weakSelf = self;
    [TDSettingsDialogs presentPortEditorFrom:self configuredPort:self.configuredPort onSave:^(NSInteger port) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || port == self.configuredPort) return;
        [[TDHelperClient shared] setPort:port completion:^(BOOL ok, NSString *err) {
            __strong typeof(weakSelf) s2 = weakSelf;
            if (!s2) return;
            if (!ok) { [TDUI presentError:(err.length > 0 ? err : TDLoc(@"alert.error")) from:s2]; return; }
            s2.configuredPort = port;
            [s2.tableView reloadData];
            if (!s2.daemonRunning) [TDUI showToast:TDLoc(@"toast.saved") inView:s2.navigationController.view];
            else [TDSettingsDialogs presentRestartPromptFrom:s2 onRestart:^{ [weakSelf runDaemonAction:@"restart"]; }];
        }];
    }];
}

- (void)confirmLogout {
    __weak typeof(self) weakSelf = self;
    [TDSettingsDialogs presentConfirmFrom:self title:TDLoc(@"alert.logout_title") message:TDLoc(@"alert.logout_msg") confirmTitle:TDLoc(@"setting.logout") onConfirm:^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.loggingOut) return;
        self.loggingOut = YES;
        [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:TDSettingsSectionAccounts] withRowAnimation:UITableViewRowAnimationNone];
        [[TDLocalAPIClient shared] logout:^(NSError *error) {
            __strong typeof(weakSelf) s2 = weakSelf;
            if (!s2) return;
            s2.loggingOut = NO;
            if (error) {
                [s2.tableView reloadSections:[NSIndexSet indexSetWithIndex:TDSettingsSectionAccounts] withRowAnimation:UITableViewRowAnimationNone];
                [TDUI presentError:error.localizedDescription from:s2];
            } else {
                [s2 refreshData];
            }
        }];
    }];
}

- (void)checkForUpdates {
    if (self.checkingUpdate) return;
    self.checkingUpdate = YES;
    [self.tableView reloadData];
    __weak typeof(self) weakSelf = self;
    [TDUpdateChecker checkLatestTailscaleReleaseWithCurrentVersion:self.tailscaleVersion completion:^(BOOL newer, NSString *latestTag, NSString *cleanCur, NSString *htmlURL, NSString *errMsg) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.checkingUpdate = NO;
        [self.tableView reloadData];
        if (errMsg.length > 0) [TDUI presentError:errMsg from:self];
        else [TDSettingsDialogs presentUpdateResultFrom:self newer:newer latestTag:latestTag cleanCurrent:cleanCur htmlURL:htmlURL];
    }];
}

- (void)runDaemonAction:(NSString *)action {
    if (self.daemonBusy) return;
    self.daemonBusy = YES;
    self.pendingDaemonAction = action;
    self.daemonActionTicks = 0;
    [self.tableView reloadData];

    __weak typeof(self) weakSelf = self;
    [[TDHelperClient shared] daemonAction:action completion:^(BOOL ok, NSString *err) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        if (!ok) {
            [self stopDaemonActionTimer];
            self.daemonBusy = NO;
            [self.tableView reloadData];
            [TDUI presentError:(err.length > 0 ? err : TDLoc(@"alert.error")) from:self];
            return;
        }
        [self stopDaemonActionTimer];
        self.pendingDaemonAction = action;
        self.daemonActionTicks = 0;
        self.daemonActionTimer = [NSTimer scheduledTimerWithTimeInterval:0.45 repeats:YES block:^(NSTimer * _Nonnull t) {
            [weakSelf pollDaemonActionStep];
        }];
    }];
}

- (void)pollDaemonActionStep {
    self.daemonActionTicks++;
    NSString *action = self.pendingDaemonAction;
    if (!action || self.daemonActionTicks > 22) {
        [self stopDaemonActionTimer];
        self.daemonBusy = NO;
        [self refreshData];
        return;
    }
    if ([action isEqualToString:@"restart"] && self.daemonActionTicks < 2) return;

    __weak typeof(self) weakSelf = self;
    [[TDHelperClient shared] getDaemonInfo:^(TDDaemonInfo *info) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || !self.daemonBusy || ![self.pendingDaemonAction isEqualToString:action]) return;
        BOOL expectRunning = ![action isEqualToString:@"stop"];
        if (info.running == expectRunning) {
            [self applyDaemonInfo:info];
            [self stopDaemonActionTimer];
            self.daemonBusy = NO;
            [self refreshData];
        }
    }];
}

@end
