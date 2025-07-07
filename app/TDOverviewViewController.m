#import "TDOverviewViewController.h"
#import "TDHelperClient.h"
#import "TDLocalAPIClient.h"
#import "TDLocalization.h"
#import "TDModels.h"

typedef NS_ENUM(NSInteger, TDOverviewSection) {
    TDOverviewSectionStatus = 0,
    TDOverviewSectionAuth,
    TDOverviewSectionThisDevice,
    TDOverviewSectionHealth,
    TDOverviewSectionActions,
};

@interface TDOverviewViewController ()
@property (nonatomic, strong, nullable) TDStatus *status;
@property (nonatomic, strong, nullable) TDPrefs *prefs;
@property (nonatomic, assign) BOOL daemonReachable;
@property (nonatomic, assign) BOOL busy;
@property (nonatomic, strong, nullable) NSTimer *pollTimer;
@property (nonatomic, copy, nullable) NSString *previousProfileID;
@end

@implementation TDOverviewViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationController.navigationBar.prefersLargeTitles = YES;
    self.title = @"TailDesk";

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
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshNow];
    [self startPolling];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self stopPolling];
}

- (void)onSettingsChanged {
    [self.tableView reloadData];
}

- (void)startPolling {
    [self stopPolling];
    __weak typeof(self) weakSelf = self;
    self.pollTimer = [NSTimer scheduledTimerWithTimeInterval:3.0 repeats:YES block:^(NSTimer * _Nonnull t) {
        [weakSelf refreshSilently];
    }];
}

- (void)stopPolling {
    [self.pollTimer invalidate];
    self.pollTimer = nil;
}

- (void)refreshNow {
    [self refreshSilently];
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
    NSMutableArray<NSNumber *> *secs = [NSMutableArray arrayWithObject:@(TDOverviewSectionStatus)];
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
    if (!self.daemonReachable) return [UIColor systemGrayColor];
    NSString *s = self.status.backendState;
    if ([s isEqualToString:@"Running"]) return [UIColor systemGreenColor];
    if ([s isEqualToString:@"NeedsLogin"] || [s isEqualToString:@"NeedsMachineAuth"] || [s isEqualToString:@"Starting"]) {
        return [UIColor systemOrangeColor];
    }
    return [UIColor systemRedColor];
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return (NSInteger)[self activeSections].count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    TDOverviewSection s = (TDOverviewSection)[self activeSections][section].integerValue;
    switch (s) {
        case TDOverviewSectionStatus: return TDLoc(@"section.status");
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
        case TDOverviewSectionStatus:
            return self.daemonReachable ? 5 : 2;
        case TDOverviewSectionAuth: {
            if ([self.status.backendState isEqualToString:@"NeedsMachineAuth"]) return 1;
            return self.status.authURL.length > 0 ? 4 : 1;
        }
        case TDOverviewSectionThisDevice:
            return 4;
        case TDOverviewSectionHealth:
            return (NSInteger)self.status.health.count;
        case TDOverviewSectionActions:
            return self.daemonReachable ? 3 : 1;
    }
    return 0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    TDOverviewSection s = (TDOverviewSection)[self activeSections][indexPath.section].integerValue;

    if (s == TDOverviewSectionStatus) {
        if (indexPath.row == 0) {
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = [self stateDisplayText];
            cell.textLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
            cell.imageView.image = [UIImage systemImageNamed:@"circle.fill"];
            cell.imageView.tintColor = [self stateColor];
            if (self.daemonReachable && ([self.status.backendState isEqualToString:@"Running"] || [self.status.backendState isEqualToString:@"Stopped"])) {
                UISwitch *sw = [UISwitch new];
                sw.on = [self.status.backendState isEqualToString:@"Running"];
                sw.enabled = !self.busy;
                [sw addTarget:self action:@selector(onToggleConnect:) forControlEvents:UIControlEventValueChanged];
                cell.accessoryView = sw;
            }
            return cell;
        }
        if (!self.daemonReachable) {
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
            cell.textLabel.text = TDLoc(@"action.start_daemon");
            cell.textLabel.textColor = [UIColor systemBlueColor];
            cell.imageView.image = [UIImage systemImageNamed:@"play.circle.fill"];
            return cell;
        }
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        if (indexPath.row == 1) {
            cell.textLabel.text = TDLoc(@"field.tailnet");
            cell.detailTextLabel.text = self.status.tailnetName.length > 0 ? self.status.tailnetName : @"—";
        } else if (indexPath.row == 2) {
            cell.textLabel.text = TDLoc(@"field.online");
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld / %ld", (long)self.status.onlineCount, (long)self.status.totalCount];
        } else if (indexPath.row == 3) {
            cell.textLabel.text = TDLoc(@"field.exit_node");
            if (self.prefs.isAdvertisingExitNode) {
                cell.detailTextLabel.text = TDLoc(@"setting.advertise_exit");
                cell.detailTextLabel.textColor = [UIColor systemGreenColor];
            } else {
                cell.detailTextLabel.text = self.status.activeExitNodeName ?: @"—";
            }
        } else {
            cell.textLabel.text = TDLoc(@"field.version");
            NSString *tsVer = self.status.version.length > 0 ? [self.status.version componentsSeparatedByString:@"-"].firstObject : @"—";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"TailDesk %@ · %@", TDAppVersion, tsVer];
        }
        return cell;
    }

    if (s == TDOverviewSectionAuth) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        if ([self.status.backendState isEqualToString:@"NeedsMachineAuth"]) {
            cell.textLabel.text = TDLoc(@"action.admin_console");
            cell.textLabel.textColor = [UIColor systemBlueColor];
            cell.imageView.image = [UIImage systemImageNamed:@"safari"];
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
        TDPeer *me = self.status.selfPeer;
        cell.detailTextLabel.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
        cell.detailTextLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        if (indexPath.row == 0) {
            cell.textLabel.text = TDLoc(@"field.hostname");
            cell.detailTextLabel.text = me.displayName;
        } else if (indexPath.row == 1) {
            cell.textLabel.text = TDLoc(@"field.ipv4");
            cell.detailTextLabel.text = me.ipv4.length > 0 ? me.ipv4 : @"—";
        } else if (indexPath.row == 2) {
            cell.textLabel.text = TDLoc(@"field.ipv6");
            cell.detailTextLabel.text = me.ipv6.length > 0 ? me.ipv6 : @"—";
        } else {
            cell.textLabel.text = TDLoc(@"field.magicdns");
            cell.detailTextLabel.text = me.dnsName.length > 0 ? me.dnsName : @"—";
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
    if (!self.daemonReachable) {
        cell.textLabel.text = TDLoc(@"action.start_daemon");
        cell.textLabel.textColor = [UIColor systemBlueColor];
        cell.imageView.image = [UIImage systemImageNamed:@"play.circle"];
    } else if (indexPath.row == 0) {
        cell.textLabel.text = TDLoc(@"action.route_check");
        cell.textLabel.textColor = [UIColor systemBlueColor];
        cell.imageView.image = [UIImage systemImageNamed:@"arrow.triangle.branch"];
    } else if (indexPath.row == 1) {
        cell.textLabel.text = TDLoc(@"action.restart_daemon");
        cell.imageView.image = [UIImage systemImageNamed:@"arrow.clockwise"];
    } else {
        cell.textLabel.text = TDLoc(@"action.stop_daemon");
        cell.textLabel.textColor = [UIColor systemRedColor];
        cell.imageView.image = [UIImage systemImageNamed:@"stop.circle"];
    }
    return cell;
}

#pragma mark - Actions

- (void)onToggleConnect:(UISwitch *)sender {
    BOOL target = sender.isOn;
    self.busy = YES;
    [[TDLocalAPIClient shared] setWantRunning:target completion:^(NSError *error) {
        self.busy = NO;
        if (error) {
            sender.on = !target;
            [TDUI presentError:error.localizedDescription from:self];
        } else {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self refreshNow];
            });
        }
    }];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    TDOverviewSection s = (TDOverviewSection)[self activeSections][indexPath.section].integerValue;

    if (s == TDOverviewSectionStatus && !self.daemonReachable && indexPath.row == 1) {
        [self runDaemonAction:@"start"];
        return;
    }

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
            [UIPasteboard generalPasteboard].string = self.status.authURL;
            [TDUI showToast:TDLoc(@"toast.copied") inView:self.navigationController.view];
        } else if (indexPath.row == 2) {
            [TDUI presentQRCodeForURL:self.status.authURL from:self];
        } else {
            [self cancelPendingLogin];
        }
        return;
    }

    if (s == TDOverviewSectionThisDevice) {
        TDPeer *me = self.status.selfPeer;
        NSString *val = nil;
        if (indexPath.row == 0) val = me.displayName;
        else if (indexPath.row == 1) val = me.ipv4;
        else if (indexPath.row == 2) val = me.ipv6;
        else val = me.dnsName;
        if (val.length > 0) {
            [UIPasteboard generalPasteboard].string = val;
            [TDUI showToast:TDLoc(@"toast.copied") inView:self.navigationController.view];
        }
        return;
    }

    if (s == TDOverviewSectionActions) {
        if (!self.daemonReachable) {
            [self runDaemonAction:@"start"];
        } else if (indexPath.row == 0) {
            [[TDHelperClient shared] routeCheck:^(BOOL ok, NSString *output) {
                if (ok) {
                    NSString *msg = output.length > 0 ? output : TDLoc(@"toast.routes_ok");
                    [TDUI showToast:msg inView:self.navigationController.view];
                } else {
                    [TDUI presentError:output.length > 0 ? output : @"route-check failed" from:self];
                }
            }];
        } else if (indexPath.row == 1) {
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
    [[TDHelperClient shared] daemonAction:action completion:^(BOOL ok, NSString *err) {
        if (!ok && err.length > 0) {
            [TDUI presentError:err from:self];
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self refreshNow];
        });
    }];
}

@end
