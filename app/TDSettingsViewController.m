#import "TDSettingsViewController.h"
#import "TDCIDRInputViewController.h"
#import "TDExitNodeViewController.h"
#import "TDHelperClient.h"
#import "TDLocalAPIClient.h"
#import "TDLocalization.h"
#import "TDLoginViewController.h"
#import "TDModels.h"
#import <mach/mach_time.h>
#import <sys/resource.h>
#import <unistd.h>

extern int proc_pid_rusage(int pid, int flavor, rusage_info_t *buffer);

static uint64_t TDMachTicksToNs(uint64_t ticks) {
    static mach_timebase_info_data_t tb = {0, 0};
    if (tb.denom == 0) mach_timebase_info(&tb);
    return (tb.denom > 0) ? (ticks * (uint64_t)tb.numer / (uint64_t)tb.denom) : ticks;
}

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
};

@interface TDSettingsViewController ()
@property (nonatomic, strong, nullable) TDPrefs *prefs;
@property (nonatomic, copy) NSArray<TDProfile *> *profiles;
@property (nonatomic, copy, nullable) NSString *currentProfileID;
@property (nonatomic, copy, nullable) NSString *switchingProfileID;
@property (nonatomic, assign) BOOL daemonRunning;
@property (nonatomic, assign) BOOL daemonBusy;
@property (nonatomic, assign) NSInteger configuredPort;
@property (nonatomic, assign) unsigned long long tailscaledMemBytes;
@property (nonatomic, assign) long tailscaledUptimeSec;
@property (nonatomic, assign) unsigned long long guardMemBytes;
@property (nonatomic, assign) unsigned long long appMemBytes;
@property (nonatomic, assign) BOOL hasCpuSample;
@property (nonatomic, assign) unsigned long long prevSampleNs;
@property (nonatomic, assign) unsigned long long prevTsCpuNs;
@property (nonatomic, assign) unsigned long long prevGuardCpuNs;
@property (nonatomic, assign) unsigned long long prevAppCpuNs;
@property (nonatomic, assign) double tsCpuPct;
@property (nonatomic, assign) double guardCpuPct;
@property (nonatomic, assign) double appCpuPct;
@property (nonatomic, assign) BOOL statsPollingInFlight;
@property (nonatomic, strong, nullable) NSTimer *statsTimer;
@property (nonatomic, copy) NSString *tailscaleVersion;
@property (nonatomic, copy) NSString *effectiveHostname;
@property (nonatomic, copy, nullable) NSString *activeExitNodeName;
@property (nonatomic, assign) BOOL checkingUpdate;
@end

@implementation TDSettingsViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = TDLoc(@"tab.settings");
    self.profiles = @[];
    self.tailscaleVersion = TDBundledTailscaleVersion;
    self.effectiveHostname = @"";

    UIRefreshControl *rc = [UIRefreshControl new];
    [rc addTarget:self action:@selector(refreshData) forControlEvents:UIControlEventValueChanged];
    self.refreshControl = rc;

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onSettingsChanged)
                                                 name:TDSettingsDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(stopStatsTimer)
                                                 name:UIApplicationDidEnterBackgroundNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(startStatsTimer)
                                                 name:UIApplicationWillEnterForegroundNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self stopStatsTimer];
}

- (void)onSettingsChanged {
    self.navigationItem.title = TDLoc(@"tab.settings");
    [self.tableView reloadData];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshData];
    [self startStatsTimer];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self stopStatsTimer];
}

- (void)startStatsTimer {
    [self stopStatsTimer];
    __weak typeof(self) weakSelf = self;
    self.statsTimer = [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES block:^(NSTimer * _Nonnull t) {
        [weakSelf pollResourceStats];
    }];
}

- (void)stopStatsTimer {
    [self.statsTimer invalidate];
    self.statsTimer = nil;
}

- (void)applyDaemonInfo:(TDDaemonInfo *)info {
    self.daemonRunning = info.running;
    self.configuredPort = info.port;
    self.tailscaledMemBytes = info.tailscaledMemBytes;
    self.tailscaledUptimeSec = info.tailscaledUptimeSec;
    self.guardMemBytes = info.guardMemBytes;

    unsigned long long appCpuNs = 0;
    struct rusage_info_v2 ri;
    memset(&ri, 0, sizeof(ri));
    if (proc_pid_rusage(getpid(), RUSAGE_INFO_V2, (rusage_info_t *)&ri) == 0) {
        self.appMemBytes = ri.ri_phys_footprint;
        appCpuNs = TDMachTicksToNs(ri.ri_user_time + ri.ri_system_time);
    }

    unsigned long long nowNs = info.sampleNs > 0 ? info.sampleNs : TDMachTicksToNs(mach_absolute_time());
    if (self.prevSampleNs > 0 && nowNs > self.prevSampleNs) {
        double dt = (double)(nowNs - self.prevSampleNs);
        self.tsCpuPct = (info.tailscaledCpuNs >= self.prevTsCpuNs)
            ? (100.0 * (double)(info.tailscaledCpuNs - self.prevTsCpuNs) / dt) : 0.0;
        self.guardCpuPct = (info.guardCpuNs >= self.prevGuardCpuNs)
            ? (100.0 * (double)(info.guardCpuNs - self.prevGuardCpuNs) / dt) : 0.0;
        self.appCpuPct = (appCpuNs >= self.prevAppCpuNs)
            ? (100.0 * (double)(appCpuNs - self.prevAppCpuNs) / dt) : 0.0;
        self.hasCpuSample = YES;
    }
    self.prevSampleNs = nowNs;
    self.prevTsCpuNs = info.tailscaledCpuNs;
    self.prevGuardCpuNs = info.guardCpuNs;
    self.prevAppCpuNs = appCpuNs;
}

- (void)pollResourceStats {
    if (self.statsPollingInFlight || self.daemonBusy) return;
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
    if (!self.isViewLoaded) {
        [self loadViewIfNeeded];
    }
    NSIndexPath *ip = [NSIndexPath indexPathForRow:1 inSection:TDSettingsSectionRouting];
    [self.tableView scrollToRowAtIndexPath:ip atScrollPosition:UITableViewScrollPositionMiddle animated:YES];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:ip];
        if (!cell) return;
        UIColor *orig = cell.contentView.backgroundColor;
        [UIView animateWithDuration:0.2 animations:^{
            cell.contentView.backgroundColor = [[UIColor systemBlueColor] colorWithAlphaComponent:0.14];
        } completion:^(BOOL finished) {
            [UIView animateWithDuration:0.45 delay:0.35 options:0 animations:^{
                cell.contentView.backgroundColor = orig ?: [UIColor clearColor];
            } completion:nil];
        }];
    });
}

- (void)refreshData {
    dispatch_group_t grp = dispatch_group_create();

    dispatch_group_enter(grp);
    [[TDLocalAPIClient shared] fetchPrefs:^(TDPrefs *prefs, NSError *error) {
        self.prefs = prefs;
        dispatch_group_leave(grp);
    }];

    dispatch_group_enter(grp);
    [[TDLocalAPIClient shared] fetchStatus:^(TDStatus *status, NSError *error) {
        if (status.version.length > 0) {
            self.tailscaleVersion = [status.version componentsSeparatedByString:@"-"].firstObject;
        }
        if (status.selfPeer.hostName.length > 0) {
            self.effectiveHostname = status.selfPeer.hostName;
        } else if (status.selfPeer.displayName.length > 0) {
            self.effectiveHostname = status.selfPeer.displayName;
        }
        self.activeExitNodeName = status.activeExitNodeName;
        dispatch_group_leave(grp);
    }];

    dispatch_group_enter(grp);
    [[TDLocalAPIClient shared] fetchProfiles:^(NSArray<TDProfile *> *profiles, NSString *currentID, NSError *error) {
        self.profiles = profiles ?: @[];
        self.currentProfileID = currentID;
        dispatch_group_leave(grp);
    }];

    dispatch_group_enter(grp);
    [[TDHelperClient shared] getDaemonInfo:^(TDDaemonInfo *info) {
        [self applyDaemonInfo:info];
        dispatch_group_leave(grp);
    }];

    dispatch_group_notify(grp, dispatch_get_main_queue(), ^{
        [self.refreshControl endRefreshing];
        [self.tableView reloadData];
    });
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return TDSettingsSectionCount;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case TDSettingsSectionRouting: return TDLoc(@"section.routing");
        case TDSettingsSectionSubnets: return TDLoc(@"section.subnets");
        case TDSettingsSectionDaemon: return TDLoc(@"section.daemon");
        case TDSettingsSectionAccounts: return TDLoc(@"section.accounts");
        case TDSettingsSectionPreferences: return TDLoc(@"section.preferences");
        default: return nil;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == TDSettingsSectionRouting) return TDLoc(@"setting.dns_disabled_footer");
    if (section == TDSettingsSectionSubnets) return TDLoc(@"section.subnets_footer");
    return nil;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case TDSettingsSectionRouting: return 4; /* Global Exit Node, Offer Exit Node, Shields Up, Hostname */
        case TDSettingsSectionSubnets: return 1 + (NSInteger)[self.prefs subnetRoutesOnly].count + 1; /* Accept Routes + CIDRs + Add */
        case TDSettingsSectionDaemon: return 5;
        case TDSettingsSectionAccounts: return (NSInteger)self.profiles.count + 2;
        case TDSettingsSectionPreferences: return 5;
        default: return 0;
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == TDSettingsSectionRouting) {
        if (indexPath.row == 0) {
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
            cell.textLabel.text = TDLoc(@"exitnode.title");
            cell.detailTextLabel.text = self.activeExitNodeName.length > 0 ? self.activeExitNodeName : TDLoc(@"exitnode.none");
            if (self.activeExitNodeName.length > 0) {
                cell.detailTextLabel.textColor = [UIColor systemBlueColor];
            }
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            return cell;
        }
        if (indexPath.row == 1 || indexPath.row == 2) {
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
            cell.detailTextLabel.font = [UIFont systemFontOfSize:12];
            BOOL isOn = (indexPath.row == 1) ? self.prefs.isAdvertisingExitNode : self.prefs.shieldsUp;
            TDSwitchTag tag = (indexPath.row == 1) ? TDSwitchTagAdvertiseExit : TDSwitchTagShieldsUp;
            cell.textLabel.text = (indexPath.row == 1) ? TDLoc(@"setting.advertise_exit") : TDLoc(@"setting.shields_up");
            cell.detailTextLabel.text = (indexPath.row == 1) ? TDLoc(@"setting.advertise_exit_sub") : TDLoc(@"setting.shields_up_sub");
            cell.accessoryView = [TDUI switchWithInfoAccessoryOn:isOn
                                                         enabled:(self.prefs != nil)
                                                             tag:tag
                                                          target:self
                                                    switchAction:@selector(onRoutingSwitchChanged:)
                                                      infoAction:@selector(onRoutingInfoTapped:)];
            return cell;
        }
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
        cell.textLabel.text = TDLoc(@"field.hostname");
        NSString *shownHost = self.prefs.hostname.length > 0 ? self.prefs.hostname : self.effectiveHostname;
        cell.detailTextLabel.text = shownHost.length > 0 ? shownHost : @"—";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }

    if (indexPath.section == TDSettingsSectionSubnets) {
        if (indexPath.row == 0) {
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = TDLoc(@"setting.accept_routes");
            cell.detailTextLabel.text = TDLoc(@"setting.accept_routes_sub");
            cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
            cell.detailTextLabel.font = [UIFont systemFontOfSize:12];
            cell.accessoryView = [TDUI switchWithInfoAccessoryOn:self.prefs.routeAll
                                                         enabled:(self.prefs != nil)
                                                             tag:TDSwitchTagAcceptRoutes
                                                          target:self
                                                    switchAction:@selector(onRoutingSwitchChanged:)
                                                      infoAction:@selector(onRoutingInfoTapped:)];
            return cell;
        }
        NSArray<NSString *> *subnets = [self.prefs subnetRoutesOnly] ?: @[];
        NSInteger subnetIdx = indexPath.row - 1;
        if (subnetIdx < (NSInteger)subnets.count) {
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = subnets[subnetIdx];
            cell.textLabel.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightRegular];
            cell.imageView.image = [UIImage systemImageNamed:@"point.topleft.down.curvedto.point.bottomright.up"];
            cell.imageView.tintColor = [UIColor systemTealColor];
            return cell;
        }
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        cell.textLabel.text = TDLoc(@"setting.add_subnet");
        cell.textLabel.textColor = [UIColor systemBlueColor];
        cell.imageView.image = [UIImage systemImageNamed:@"plus.circle"];
        return cell;
    }

    if (indexPath.section == TDSettingsSectionDaemon) {
        if (indexPath.row == 0) {
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = TDLoc(@"field.daemon_status");
            if (self.daemonBusy) {
                UIActivityIndicatorView *sp = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
                [sp startAnimating];
                cell.accessoryView = sp;
            } else {
                NSString *statusText = self.daemonRunning ? TDLoc(@"state.daemon_on") : TDLoc(@"state.daemon_off");
                if (self.daemonRunning && self.tailscaledUptimeSec > 0) {
                    statusText = [NSString stringWithFormat:@"%@ · %@", statusText, [self formattedUptime:self.tailscaledUptimeSec]];
                }
                cell.accessoryView = [TDUI statusDotViewWithText:statusText
                                                           color:self.daemonRunning ? [UIColor systemGreenColor] : [UIColor systemGrayColor]];
            }
            return cell;
        }
        if (indexPath.row == 1) {
            return [self buildResourceCell];
        }
        if (indexPath.row == 2) {
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
            cell.textLabel.text = TDLoc(@"setting.listen_port");
            cell.detailTextLabel.text = self.configuredPort == 0
                ? TDLoc(@"setting.port_random")
                : [NSString stringWithFormat:@"%ld", (long)self.configuredPort];
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            return cell;
        }
        if (indexPath.row == 3) {
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
            cell.textLabel.text = self.daemonRunning ? TDLoc(@"action.restart_daemon") : TDLoc(@"action.start_daemon");
            cell.textLabel.textColor = self.daemonBusy ? [UIColor tertiaryLabelColor] : [UIColor systemBlueColor];
            cell.selectionStyle = self.daemonBusy ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
            return cell;
        }
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        cell.textLabel.text = TDLoc(@"action.stop_daemon");
        cell.textLabel.textColor = self.daemonBusy ? [UIColor tertiaryLabelColor] : [UIColor systemRedColor];
        cell.selectionStyle = self.daemonBusy ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
        return cell;
    }

    if (indexPath.section == TDSettingsSectionAccounts) {
        BOOL switching = (self.switchingProfileID.length > 0);
        if (indexPath.row < (NSInteger)self.profiles.count) {
            TDProfile *p = self.profiles[indexPath.row];
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
            cell.textLabel.text = p.displayName.length > 0 ? p.displayName : p.profileID;
            cell.detailTextLabel.text = p.tailnetName.length > 0 ? p.tailnetName : p.loginName;
            cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
            BOOL isCurrent = [p.profileID isEqualToString:self.currentProfileID];
            BOOL isTarget = switching && [p.profileID isEqualToString:self.switchingProfileID];
            if (isTarget) {
                UIActivityIndicatorView *sp = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
                [sp startAnimating];
                cell.accessoryView = sp;
                cell.selectionStyle = UITableViewCellSelectionStyleNone;
            } else if (switching) {
                cell.textLabel.textColor = [UIColor tertiaryLabelColor];
                cell.selectionStyle = UITableViewCellSelectionStyleNone;
                cell.accessoryType = isCurrent ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
            } else {
                cell.accessoryType = isCurrent ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
            }
            return cell;
        }
        if (indexPath.row == (NSInteger)self.profiles.count) {
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
            cell.textLabel.text = TDLoc(@"setting.add_account");
            cell.textLabel.textColor = switching ? [UIColor tertiaryLabelColor] : [UIColor systemBlueColor];
            cell.imageView.image = [UIImage systemImageNamed:@"person.badge.plus"];
            cell.imageView.tintColor = switching ? [UIColor tertiaryLabelColor] : [UIColor systemBlueColor];
            cell.selectionStyle = switching ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
            return cell;
        }
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        cell.textLabel.text = TDLoc(@"setting.logout");
        cell.textLabel.textColor = switching ? [UIColor tertiaryLabelColor] : [UIColor systemRedColor];
        cell.selectionStyle = switching ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
        return cell;
    }

    /* Preferences & About */
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    if (indexPath.row == 0) {
        cell.textLabel.text = TDLoc(@"setting.language");
        cell.detailTextLabel.text = [self currentLanguageTitle];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.row == 1) {
        cell.textLabel.text = TDLoc(@"setting.theme");
        cell.detailTextLabel.text = [self currentThemeTitle];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.row == 2) {
        cell.textLabel.text = TDLoc(@"setting.admin");
        cell.accessoryView = [TDUI externalLinkAccessory];
    } else if (indexPath.row == 3) {
        cell.textLabel.text = TDLoc(@"setting.homepage");
        cell.accessoryView = [TDUI externalLinkAccessory];
    } else {
        cell.textLabel.text = TDLoc(@"field.version");
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · v%@", TDAppVersion, self.tailscaleVersion];
        if (self.checkingUpdate) {
            UIActivityIndicatorView *sp = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
            [sp startAnimating];
            cell.accessoryView = sp;
        } else {
            UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightMedium];
            UIImageView *iv = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.triangle.2.circlepath" withConfiguration:cfg]];
            iv.tintColor = [UIColor systemBlueColor];
            iv.frame = CGRectMake(0, 0, 20, 20);
            cell.accessoryView = iv;
        }
    }
    return cell;
}

- (NSString *)formattedUptime:(long)sec {
    if (sec < 60) return [NSString stringWithFormat:@"%lds", sec];
    if (sec < 3600) return [NSString stringWithFormat:@"%ldm", sec / 60];
    if (sec < 86400) return [NSString stringWithFormat:@"%ldh %ldm", sec / 3600, (sec % 3600) / 60];
    return [NSString stringWithFormat:@"%ldd %ldh", sec / 86400, (sec % 86400) / 3600];
}

- (UIView *)resourceRowWithName:(NSString *)name cpuPct:(double)cpuPct hasCpu:(BOOL)hasCpu memBytes:(unsigned long long)memBytes active:(BOOL)active {
    UIView *row = [UIView new];
    UILabel *nLbl = [UILabel new];
    nLbl.text = name;
    nLbl.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    nLbl.textColor = active ? [UIColor labelColor] : [UIColor tertiaryLabelColor];
    nLbl.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *cLbl = [UILabel new];
    if (!active) cLbl.text = @"—";
    else if (!hasCpu) cLbl.text = @"…";
    else cLbl.text = [NSString stringWithFormat:@"%.1f%%", cpuPct];
    cLbl.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightRegular];
    cLbl.textColor = [UIColor secondaryLabelColor];
    cLbl.textAlignment = NSTextAlignmentRight;
    cLbl.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *mLbl = [UILabel new];
    mLbl.text = (active && memBytes > 0) ? [TDFormatters formatBytes:(long long)memBytes] : @"—";
    mLbl.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightMedium];
    mLbl.textColor = active ? [UIColor labelColor] : [UIColor tertiaryLabelColor];
    mLbl.textAlignment = NSTextAlignmentRight;
    mLbl.translatesAutoresizingMaskIntoConstraints = NO;

    [row addSubview:nLbl];
    [row addSubview:cLbl];
    [row addSubview:mLbl];
    [NSLayoutConstraint activateConstraints:@[
        [nLbl.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
        [nLbl.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [mLbl.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
        [mLbl.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [mLbl.widthAnchor constraintEqualToConstant:72],
        [cLbl.trailingAnchor constraintEqualToAnchor:mLbl.leadingAnchor constant:-12],
        [cLbl.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [cLbl.widthAnchor constraintEqualToConstant:52],
        [nLbl.trailingAnchor constraintLessThanOrEqualToAnchor:cLbl.leadingAnchor constant:-8],
        [row.heightAnchor constraintEqualToConstant:21],
    ]];
    return row;
}

- (UITableViewCell *)buildResourceCell {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    UIView *cv = cell.contentView;

    UILabel *hProc = [UILabel new];
    hProc.text = TDLoc(@"field.proc_col");
    hProc.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    hProc.textColor = [UIColor secondaryLabelColor];
    hProc.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *hCpu = [UILabel new];
    hCpu.text = @"CPU";
    hCpu.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    hCpu.textColor = [UIColor secondaryLabelColor];
    hCpu.textAlignment = NSTextAlignmentRight;
    hCpu.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *hMem = [UILabel new];
    hMem.text = TDLoc(@"field.mem_col");
    hMem.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    hMem.textColor = [UIColor secondaryLabelColor];
    hMem.textAlignment = NSTextAlignmentRight;
    hMem.translatesAutoresizingMaskIntoConstraints = NO;

    [cv addSubview:hProc];
    [cv addSubview:hCpu];
    [cv addSubview:hMem];

    UIView *sep = [UIView new];
    sep.backgroundColor = [[UIColor separatorColor] colorWithAlphaComponent:0.35];
    sep.translatesAutoresizingMaskIntoConstraints = NO;
    [cv addSubview:sep];

    UIStackView *stack = [UIStackView new];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 4;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [stack addArrangedSubview:[self resourceRowWithName:@"tailscaled"
                                                 cpuPct:self.tsCpuPct
                                                 hasCpu:self.hasCpuSample
                                               memBytes:self.tailscaledMemBytes
                                                 active:(self.tailscaledMemBytes > 0)]];
    [stack addArrangedSubview:[self resourceRowWithName:TDLoc(@"field.route_guard_short")
                                                 cpuPct:self.guardCpuPct
                                                 hasCpu:self.hasCpuSample
                                               memBytes:self.guardMemBytes
                                                 active:(self.guardMemBytes > 0)]];
    [stack addArrangedSubview:[self resourceRowWithName:@"TailDesk App"
                                                 cpuPct:self.appCpuPct
                                                 hasCpu:self.hasCpuSample
                                               memBytes:self.appMemBytes
                                                 active:(self.appMemBytes > 0)]];
    [cv addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [hProc.topAnchor constraintEqualToAnchor:cv.topAnchor constant:10],
        [hProc.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:16],
        [hMem.centerYAnchor constraintEqualToAnchor:hProc.centerYAnchor],
        [hMem.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-16],
        [hMem.widthAnchor constraintEqualToConstant:72],
        [hCpu.centerYAnchor constraintEqualToAnchor:hProc.centerYAnchor],
        [hCpu.trailingAnchor constraintEqualToAnchor:hMem.leadingAnchor constant:-12],
        [hCpu.widthAnchor constraintEqualToConstant:52],
        [sep.topAnchor constraintEqualToAnchor:hProc.bottomAnchor constant:6],
        [sep.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:16],
        [sep.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-16],
        [sep.heightAnchor constraintEqualToConstant:0.5],
        [stack.topAnchor constraintEqualToAnchor:sep.bottomAnchor constant:7],
        [stack.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-16],
        [stack.bottomAnchor constraintEqualToAnchor:cv.bottomAnchor constant:-10],
    ]];
    return cell;
}

- (NSString *)currentLanguageTitle {
    switch ([TDPreferences language]) {
        case TDLanguageZhHans: return TDLoc(@"lang.zh");
        case TDLanguageEn: return TDLoc(@"lang.en");
        case TDLanguageRu: return TDLoc(@"lang.ru");
        default: return TDLoc(@"lang.system");
    }
}

- (NSString *)currentThemeTitle {
    switch ([TDPreferences theme]) {
        case TDThemeLight: return TDLoc(@"theme.light");
        case TDThemeDark: return TDLoc(@"theme.dark");
        default: return TDLoc(@"theme.system");
    }
}

#pragma mark - Swipe to Delete (Subnets & Inactive Profiles)

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == TDSettingsSectionSubnets) {
        NSInteger subnetCount = (NSInteger)[self.prefs subnetRoutesOnly].count;
        return indexPath.row >= 1 && indexPath.row <= subnetCount;
    }
    if (indexPath.section == TDSettingsSectionAccounts && indexPath.row < (NSInteger)self.profiles.count) {
        TDProfile *p = self.profiles[indexPath.row];
        return ![p.profileID isEqualToString:self.currentProfileID];
    }
    return NO;
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle != UITableViewCellEditingStyleDelete) return;
    if (indexPath.section == TDSettingsSectionSubnets) {
        NSMutableArray<NSString *> *subnets = [[self.prefs subnetRoutesOnly] mutableCopy];
        NSInteger subnetIdx = indexPath.row - 1;
        if (subnetIdx >= 0 && subnetIdx < (NSInteger)subnets.count) {
            [subnets removeObjectAtIndex:(NSUInteger)subnetIdx];
            [self updateAdvertiseRoutesWithExitNode:self.prefs.isAdvertisingExitNode subnets:subnets];
        }
    } else if (indexPath.section == TDSettingsSectionAccounts) {
        TDProfile *p = self.profiles[indexPath.row];
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"alert.delete_profile_title")
                                                                    message:p.displayName
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:nil]];
        [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.delete") style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
            [[TDLocalAPIClient shared] deleteProfile:p.profileID completion:^(NSError *error) {
                if (error) [TDUI presentError:error.localizedDescription from:self];
                else [self refreshData];
            }];
        }]];
        [self presentViewController:ac animated:YES completion:nil];
    }
}

#pragma mark - Actions

- (void)onRoutingInfoTapped:(UIButton *)sender {
    if (sender.tag == TDSwitchTagAdvertiseExit) {
        [TDUI presentInfoTitle:TDLoc(@"setting.advertise_exit") message:TDLoc(@"setting.advertise_exit_info") from:self];
    } else if (sender.tag == TDSwitchTagAcceptRoutes) {
        [TDUI presentInfoTitle:TDLoc(@"setting.accept_routes") message:TDLoc(@"setting.accept_routes_info") from:self];
    } else if (sender.tag == TDSwitchTagShieldsUp) {
        [TDUI presentInfoTitle:TDLoc(@"setting.shields_up") message:TDLoc(@"setting.shields_up_info") from:self];
    }
}

- (void)onRoutingSwitchChanged:(UISwitch *)sw {
    if (!self.prefs) return;
    if (sw.tag == TDSwitchTagAdvertiseExit) {
        [self updateAdvertiseRoutesWithExitNode:sw.isOn subnets:[self.prefs subnetRoutesOnly]];
    } else if (sw.tag == TDSwitchTagAcceptRoutes) {
        [self patchPrefs:@{@"RouteAll": @(sw.isOn), @"RouteAllSet": @YES}];
    } else if (sw.tag == TDSwitchTagShieldsUp) {
        [self patchPrefs:@{@"ShieldsUp": @(sw.isOn), @"ShieldsUpSet": @YES}];
    }
}

- (void)updateAdvertiseRoutesWithExitNode:(BOOL)exitNode subnets:(NSArray<NSString *> *)subnets {
    NSMutableArray<NSString *> *routes = [subnets mutableCopy] ?: [NSMutableArray array];
    if (exitNode) {
        [routes addObject:@"0.0.0.0/0"];
        [routes addObject:@"::/0"];
    }
    [self patchPrefs:@{@"AdvertiseRoutes": routes, @"AdvertiseRoutesSet": @YES}];
}

- (void)patchPrefs:(NSDictionary *)patch {
    [[TDLocalAPIClient shared] patchPrefs:patch completion:^(TDPrefs *prefs, NSError *error) {
        if (error) {
            [TDUI presentError:error.localizedDescription from:self];
        } else if (prefs) {
            self.prefs = prefs;
            [TDUI showToast:TDLoc(@"toast.saved") inView:self.navigationController.view];
        }
        [self.tableView reloadData];
    }];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];

    if (indexPath.section == TDSettingsSectionRouting) {
        if (indexPath.row == 0) {
            TDExitNodeViewController *vc = [TDExitNodeViewController new];
            [self.navigationController pushViewController:vc animated:YES];
        } else if (indexPath.row == 3) {
            [self promptEditHostname];
        }
        return;
    }
    if (indexPath.section == TDSettingsSectionSubnets && indexPath.row == 1 + (NSInteger)[self.prefs subnetRoutesOnly].count) {
        [self promptAddSubnet];
        return;
    }
    if (indexPath.section == TDSettingsSectionDaemon) {
        if (indexPath.row == 2) [self promptEditPort];
        else if (!self.daemonBusy && indexPath.row == 3) [self runDaemonAction:self.daemonRunning ? @"restart" : @"start"];
        else if (!self.daemonBusy && indexPath.row == 4) [self confirmStopDaemon];
        return;
    }
    if (indexPath.section == TDSettingsSectionAccounts) {
        if (self.switchingProfileID.length > 0) return;
        if (indexPath.row < (NSInteger)self.profiles.count) {
            TDProfile *p = self.profiles[indexPath.row];
            if (![p.profileID isEqualToString:self.currentProfileID]) {
                self.switchingProfileID = p.profileID;
                [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:TDSettingsSectionAccounts]
                              withRowAnimation:UITableViewRowAnimationNone];
                __weak typeof(self) weakSelf = self;
                [[TDLocalAPIClient shared] switchProfile:p.profileID completion:^(NSError *error) {
                    __strong typeof(weakSelf) self = weakSelf;
                    if (!self) return;
                    self.switchingProfileID = nil;
                    if (error) {
                        [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:TDSettingsSectionAccounts]
                                      withRowAnimation:UITableViewRowAnimationNone];
                        [TDUI presentError:error.localizedDescription from:self];
                    } else {
                        [[TDLocalAPIClient shared] disableCorpDNS:nil];
                        [TDUI showToast:TDLoc(@"toast.switched") inView:self.navigationController.view];
                        [self refreshData];
                    }
                }];
            }
        } else if (indexPath.row == (NSInteger)self.profiles.count) {
            __weak typeof(self) weakSelf = self;
            BOOL hasCurrent = (self.currentProfileID.length > 0);
            [TDLoginViewController presentFrom:self
                              createNewProfile:hasCurrent
                             previousProfileID:hasCurrent ? self.currentProfileID : nil
                                initialAuthURL:nil
                                    onFinished:^(BOOL loggedIn) {
                [weakSelf refreshData];
            }];
        } else {
            [self confirmLogout];
        }
        return;
    }
    if (indexPath.section == TDSettingsSectionPreferences) {
        if (indexPath.row == 0) [self pickLanguage];
        else if (indexPath.row == 1) [self pickTheme];
        else if (indexPath.row == 2) {
            [[UIApplication sharedApplication] openURL:[NSURL URLWithString:@"https://login.tailscale.com/admin"] options:@{} completionHandler:nil];
        } else if (indexPath.row == 3) {
            [[UIApplication sharedApplication] openURL:[NSURL URLWithString:@"https://github.com/starmoor/tailscaled-ios"] options:@{} completionHandler:nil];
        } else if (indexPath.row == 4) {
            [self checkForUpdates];
        }
    }
}

- (void)checkForUpdates {
    if (self.checkingUpdate) return;
    self.checkingUpdate = YES;
    [self.tableView reloadData];

    NSURL *url = [NSURL URLWithString:@"https://api.github.com/repos/tailscale/tailscale/releases/latest"];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:10];
    [req setValue:@"TailDesk-iOS" forHTTPHeaderField:@"User-Agent"];

    __weak typeof(self) weakSelf = self;
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            self.checkingUpdate = NO;
            [self.tableView reloadData];

            if (err || !data) {
                [TDUI presentError:err.localizedDescription ?: @"Network error" from:self];
                return;
            }
            NSDictionary *obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            NSString *tag = [obj[@"tag_name"] isKindOfClass:[NSString class]] ? obj[@"tag_name"] : @"";
            NSString *htmlURL = [obj[@"html_url"] isKindOfClass:[NSString class]] ? obj[@"html_url"] : @"https://github.com/tailscale/tailscale/releases";
            if (tag.length == 0) {
                [TDUI presentError:@"Failed to parse release info" from:self];
                return;
            }
            NSString *cleanLatest = [tag hasPrefix:@"v"] ? [tag substringFromIndex:1] : tag;
            NSString *cleanCur = [self.tailscaleVersion hasPrefix:@"v"] ? [self.tailscaleVersion substringFromIndex:1] : self.tailscaleVersion;
            BOOL newer = ([cleanLatest compare:cleanCur options:NSNumericSearch] == NSOrderedDescending);

            NSString *msg = [NSString stringWithFormat:@"TailDesk: %@\nTailscale: v%@\nUpstream Latest: %@",
                             TDAppVersion, cleanCur, tag];
            UIAlertController *ac = [UIAlertController alertControllerWithTitle:(newer ? TDLoc(@"update.available") : TDLoc(@"update.up_to_date"))
                                                                        message:msg
                                                                 preferredStyle:UIAlertControllerStyleAlert];
            [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.confirm") style:UIAlertActionStyleCancel handler:nil]];
            if (newer && htmlURL.length > 0) {
                [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"update.open_release") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
                    [[UIApplication sharedApplication] openURL:[NSURL URLWithString:htmlURL] options:@{} completionHandler:nil];
                }]];
            }
            [self presentViewController:ac animated:YES completion:nil];
        });
    }] resume];
}

- (void)promptEditHostname {
    NSString *msg = self.effectiveHostname.length > 0
        ? [NSString stringWithFormat:TDLoc(@"hostname.default_hint"), self.effectiveHostname]
        : nil;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"field.hostname") message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = self.prefs.hostname;
        tf.placeholder = self.effectiveHostname;
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.save") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        NSString *val = [ac.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
        [self patchPrefs:@{@"Hostname": val, @"HostnameSet": @YES}];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)promptAddSubnet {
    TDCIDRInputViewController *vc = [TDCIDRInputViewController new];
    __weak typeof(self) weakSelf = self;
    vc.onAddCIDR = ^(NSString *cidr) {
        NSMutableArray<NSString *> *subnets = [[weakSelf.prefs subnetRoutesOnly] mutableCopy] ?: [NSMutableArray array];
        if (![subnets containsObject:cidr]) [subnets addObject:cidr];
        [weakSelf updateAdvertiseRoutesWithExitNode:weakSelf.prefs.isAdvertisingExitNode subnets:subnets];
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    UISheetPresentationController *sheet = nav.sheetPresentationController;
    if (sheet) {
        if (@available(iOS 16.0, *)) {
            UISheetPresentationControllerDetent *compact = [UISheetPresentationControllerDetent customDetentWithIdentifier:@"cidrCompact" resolver:^CGFloat(id<UISheetPresentationControllerDetentResolutionContext> ctx) {
                return 190.0;
            }];
            sheet.detents = @[compact];
        } else {
            sheet.detents = @[UISheetPresentationControllerDetent.mediumDetent];
        }
        sheet.prefersGrabberVisible = YES;
    }
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)promptEditPort {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"setting.listen_port")
                                                                message:TDLoc(@"setting.port_info")
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = self.configuredPort > 0 ? [NSString stringWithFormat:@"%ld", (long)self.configuredPort] : @"";
        tf.placeholder = @"0 / 1024-65535";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.save") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        NSString *str = [ac.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
        NSInteger port = 0;
        if (str.length > 0) {
            NSScanner *sc = [NSScanner scannerWithString:str];
            if (![sc scanInteger:&port] || !sc.isAtEnd || (port != 0 && (port < 1024 || port > 65535))) {
                [TDUI presentError:TDLoc(@"alert.invalid_port") from:self];
                return;
            }
        }
        [[TDHelperClient shared] setPort:port completion:^(BOOL ok, NSString *err) {
            if (!ok) {
                [TDUI presentError:err ?: @"Failed" from:self];
                return;
            }
            self.configuredPort = port;
            [self.tableView reloadData];
            UIAlertController *ask = [UIAlertController alertControllerWithTitle:TDLoc(@"toast.saved")
                                                                         message:TDLoc(@"alert.restart_needed")
                                                                  preferredStyle:UIAlertControllerStyleAlert];
            [ask addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:nil]];
            [ask addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.restart_daemon") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
                [self runDaemonAction:@"restart"];
            }]];
            [self presentViewController:ask animated:YES completion:nil];
        }];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)confirmStopDaemon {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"alert.stop_daemon_title")
                                                                message:TDLoc(@"alert.stop_daemon_msg")
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.stop_daemon") style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull a) {
        [self runDaemonAction:@"stop"];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)confirmLogout {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"alert.logout_title")
                                                                message:TDLoc(@"alert.logout_msg")
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"setting.logout") style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull a) {
        [[TDLocalAPIClient shared] logout:^(NSError *error) {
            if (error) [TDUI presentError:error.localizedDescription from:self];
            else [self refreshData];
        }];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)runDaemonAction:(NSString *)action {
    if (self.daemonBusy) return;
    self.daemonBusy = YES;
    [self.tableView reloadData];
    [[TDHelperClient shared] daemonAction:action completion:^(BOOL ok, NSString *err) {
        if (!ok && err.length > 0) {
            self.daemonBusy = NO;
            [self.tableView reloadData];
            [TDUI presentError:err from:self];
            return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            self.daemonBusy = NO;
            [self refreshData];
        });
    }];
}

- (void)pickLanguage {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"setting.language") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray<NSArray *> *items = @[
        @[TDLoc(@"lang.system"), @(TDLanguageSystem)],
        @[TDLoc(@"lang.zh"), @(TDLanguageZhHans)],
        @[TDLoc(@"lang.en"), @(TDLanguageEn)],
        @[TDLoc(@"lang.ru"), @(TDLanguageRu)],
    ];
    for (NSArray *pair in items) {
        [ac addAction:[UIAlertAction actionWithTitle:pair[0] style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
            [TDPreferences setLanguage:(TDLanguageOption)[pair[1] integerValue]];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)pickTheme {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"setting.theme") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray<NSArray *> *items = @[
        @[TDLoc(@"theme.system"), @(TDThemeSystem)],
        @[TDLoc(@"theme.light"), @(TDThemeLight)],
        @[TDLoc(@"theme.dark"), @(TDThemeDark)],
    ];
    for (NSArray *pair in items) {
        [ac addAction:[UIAlertAction actionWithTitle:pair[0] style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
            [TDPreferences setTheme:(TDThemeOption)[pair[1] integerValue]];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end
