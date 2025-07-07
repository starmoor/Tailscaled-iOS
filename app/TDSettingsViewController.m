#import "TDSettingsViewController.h"
#import "TDHelperClient.h"
#import "TDLocalAPIClient.h"
#import "TDLocalization.h"
#import "TDModels.h"

typedef NS_ENUM(NSInteger, TDSettingsSection) {
    TDSettingsSectionRouting = 0,
    TDSettingsSectionSubnets,
    TDSettingsSectionDaemon,
    TDSettingsSectionAccounts,
    TDSettingsSectionPreferences,
    TDSettingsSectionCount,
};

@interface TDSettingsViewController ()
@property (nonatomic, strong, nullable) TDPrefs *prefs;
@property (nonatomic, copy) NSArray<TDProfile *> *profiles;
@property (nonatomic, copy, nullable) NSString *currentProfileID;
@property (nonatomic, assign) BOOL daemonRunning;
@property (nonatomic, assign) NSInteger configuredPort;
@property (nonatomic, copy) NSString *tailscaleVersion;
@end

@implementation TDSettingsViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationController.navigationBar.prefersLargeTitles = YES;
    self.title = TDLoc(@"tab.settings");
    self.profiles = @[];
    self.tailscaleVersion = @"—";

    UIRefreshControl *rc = [UIRefreshControl new];
    [rc addTarget:self action:@selector(refreshData) forControlEvents:UIControlEventValueChanged];
    self.refreshControl = rc;

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onSettingsChanged)
                                                 name:TDSettingsDidChangeNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)onSettingsChanged {
    self.title = TDLoc(@"tab.settings");
    [self.tableView reloadData];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshData];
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
        dispatch_group_leave(grp);
    }];

    dispatch_group_enter(grp);
    [[TDLocalAPIClient shared] fetchProfiles:^(NSArray<TDProfile *> *profiles, NSString *currentID, NSError *error) {
        self.profiles = profiles ?: @[];
        self.currentProfileID = currentID;
        dispatch_group_leave(grp);
    }];

    dispatch_group_enter(grp);
    [[TDHelperClient shared] getDaemonInfo:^(BOOL running, NSInteger port) {
        self.daemonRunning = running;
        self.configuredPort = port;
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

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case TDSettingsSectionRouting: return 4;
        case TDSettingsSectionSubnets: return (NSInteger)[self.prefs subnetRoutesOnly].count + 1;
        case TDSettingsSectionDaemon: return 3;
        case TDSettingsSectionAccounts: return (NSInteger)self.profiles.count + 2;
        case TDSettingsSectionPreferences: return 5;
        default: return 0;
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == TDSettingsSectionRouting) {
        if (indexPath.row < 3) {
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            UISwitch *sw = [UISwitch new];
            sw.tag = indexPath.row;
            sw.enabled = (self.prefs != nil);
            [sw addTarget:self action:@selector(onRoutingSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            if (indexPath.row == 0) {
                cell.textLabel.text = TDLoc(@"setting.advertise_exit");
                sw.on = self.prefs.isAdvertisingExitNode;
            } else if (indexPath.row == 1) {
                cell.textLabel.text = TDLoc(@"setting.accept_routes");
                sw.on = self.prefs.routeAll;
            } else {
                cell.textLabel.text = TDLoc(@"setting.shields_up");
                sw.on = self.prefs.shieldsUp;
            }
            cell.accessoryView = sw;
            return cell;
        }
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
        cell.textLabel.text = TDLoc(@"field.hostname");
        cell.detailTextLabel.text = self.prefs.hostname.length > 0 ? self.prefs.hostname : @"—";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }

    if (indexPath.section == TDSettingsSectionSubnets) {
        NSArray<NSString *> *subnets = [self.prefs subnetRoutesOnly] ?: @[];
        if (indexPath.row < (NSInteger)subnets.count) {
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = subnets[indexPath.row];
            cell.textLabel.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightRegular];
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
            cell.textLabel.text = TDLoc(@"setting.listen_port");
            cell.detailTextLabel.text = self.configuredPort == 0
                ? TDLoc(@"setting.port_random")
                : [NSString stringWithFormat:@"%ld", (long)self.configuredPort];
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            return cell;
        }
        if (indexPath.row == 1) {
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
            cell.textLabel.text = self.daemonRunning ? TDLoc(@"action.restart_daemon") : TDLoc(@"action.start_daemon");
            cell.textLabel.textColor = [UIColor systemBlueColor];
            return cell;
        }
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        cell.textLabel.text = TDLoc(@"action.stop_daemon");
        cell.textLabel.textColor = [UIColor systemRedColor];
        return cell;
    }

    if (indexPath.section == TDSettingsSectionAccounts) {
        if (indexPath.row < (NSInteger)self.profiles.count) {
            TDProfile *p = self.profiles[indexPath.row];
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
            cell.textLabel.text = p.displayName.length > 0 ? p.displayName : p.profileID;
            cell.detailTextLabel.text = p.tailnetName.length > 0 ? p.tailnetName : p.loginName;
            cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
            BOOL isCurrent = [p.profileID isEqualToString:self.currentProfileID];
            cell.accessoryType = isCurrent ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
            return cell;
        }
        if (indexPath.row == (NSInteger)self.profiles.count) {
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
            cell.textLabel.text = TDLoc(@"setting.add_account");
            cell.textLabel.textColor = [UIColor systemBlueColor];
            cell.imageView.image = [UIImage systemImageNamed:@"person.badge.plus"];
            return cell;
        }
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        cell.textLabel.text = TDLoc(@"setting.logout");
        cell.textLabel.textColor = [UIColor systemRedColor];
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
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.row == 3) {
        cell.textLabel.text = TDLoc(@"setting.homepage");
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else {
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.textLabel.text = TDLoc(@"field.version");
        cell.detailTextLabel.text = [NSString stringWithFormat:@"TailDesk %@ · %@", TDAppVersion, self.tailscaleVersion];
    }
    return cell;
}

- (NSString *)currentLanguageTitle {
    switch ([TDPreferences language]) {
        case TDLanguageZhHans: return TDLoc(@"lang.zh");
        case TDLanguageEn: return TDLoc(@"lang.en");
        case TDLanguageJa: return TDLoc(@"lang.ja");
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
        return indexPath.row < (NSInteger)[self.prefs subnetRoutesOnly].count;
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
        if (indexPath.row < (NSInteger)subnets.count) {
            [subnets removeObjectAtIndex:indexPath.row];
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

- (void)onRoutingSwitchChanged:(UISwitch *)sw {
    if (!self.prefs) return;
    if (sw.tag == 0) {
        [self updateAdvertiseRoutesWithExitNode:sw.isOn subnets:[self.prefs subnetRoutesOnly]];
    } else if (sw.tag == 1) {
        [self patchPrefs:@{@"RouteAll": @(sw.isOn), @"RouteAllSet": @YES}];
    } else if (sw.tag == 2) {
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

    if (indexPath.section == TDSettingsSectionRouting && indexPath.row == 3) {
        [self promptEditHostname];
        return;
    }
    if (indexPath.section == TDSettingsSectionSubnets && indexPath.row == (NSInteger)[self.prefs subnetRoutesOnly].count) {
        [self promptAddSubnet];
        return;
    }
    if (indexPath.section == TDSettingsSectionDaemon) {
        if (indexPath.row == 0) [self promptEditPort];
        else if (indexPath.row == 1) [self runDaemonAction:self.daemonRunning ? @"restart" : @"start"];
        else [self confirmStopDaemon];
        return;
    }
    if (indexPath.section == TDSettingsSectionAccounts) {
        if (indexPath.row < (NSInteger)self.profiles.count) {
            TDProfile *p = self.profiles[indexPath.row];
            if (![p.profileID isEqualToString:self.currentProfileID]) {
                [[TDLocalAPIClient shared] switchProfile:p.profileID completion:^(NSError *error) {
                    if (error) [TDUI presentError:error.localizedDescription from:self];
                    else [self refreshData];
                }];
            }
        } else if (indexPath.row == (NSInteger)self.profiles.count) {
            [[TDLocalAPIClient shared] addProfile:^(NSError *error) {
                if (error) [TDUI presentError:error.localizedDescription from:self];
                else {
                    self.tabBarController.selectedIndex = 0;
                    [self refreshData];
                }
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
            [[UIApplication sharedApplication] openURL:[NSURL URLWithString:@"https://github.com/starmoor/taildesk"] options:@{} completionHandler:nil];
        }
    }
}

- (void)promptEditHostname {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"field.hostname") message:nil preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = self.prefs.hostname;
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
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"setting.add_subnet") message:nil preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"192.168.1.0/24";
        tf.keyboardType = UIKeyboardTypeASCIICapable;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.add") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        NSString *cidr = [ac.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
        if (![TDFormatters isValidCIDR:cidr]) {
            [TDUI presentError:TDLoc(@"alert.invalid_cidr") from:self];
            return;
        }
        NSMutableArray<NSString *> *subnets = [[self.prefs subnetRoutesOnly] mutableCopy] ?: [NSMutableArray array];
        if (![subnets containsObject:cidr]) [subnets addObject:cidr];
        [self updateAdvertiseRoutesWithExitNode:self.prefs.isAdvertisingExitNode subnets:subnets];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)promptEditPort {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"setting.listen_port") message:nil preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = [NSString stringWithFormat:@"%ld", (long)self.configuredPort];
        tf.keyboardType = UIKeyboardTypeNumberPad;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.save") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        NSString *str = [ac.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSInteger port = [str integerValue];
        if (str.length == 0 || (port != 0 && (port < 1024 || port > 65535))) {
            [TDUI presentError:TDLoc(@"alert.invalid_port") from:self];
            return;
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
    [[TDHelperClient shared] daemonAction:action completion:^(BOOL ok, NSString *err) {
        if (!ok && err.length > 0) [TDUI presentError:err from:self];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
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
        @[TDLoc(@"lang.ja"), @(TDLanguageJa)],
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
