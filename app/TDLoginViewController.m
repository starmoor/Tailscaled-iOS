#import "TDLoginViewController.h"
#import "TDLocalAPIClient.h"
#import "TDLocalization.h"
#import "TDModels.h"

typedef NS_ENUM(NSInteger, TDLoginPhase) {
    TDLoginPhaseSetup = 0,
    TDLoginPhaseCreatingProfile,
    TDLoginPhaseStartingAuth,
    TDLoginPhaseWaitingBrowser,
    TDLoginPhaseNeedsMachineAuth,
    TDLoginPhaseRestoring,
    TDLoginPhaseDone,
};

@interface TDLoginViewController () <UITextFieldDelegate>
@property (nonatomic, assign) TDLoginPhase phase;
@property (nonatomic, assign) BOOL showAdvanced;
@property (nonatomic, assign) BOOL didSwitchProfile;
@property (nonatomic, assign) BOOL isDismissing;
@property (nonatomic, assign) BOOL cancelRequested;
@property (nonatomic, assign) NSInteger pollTicks;
@property (nonatomic, copy) NSString *controlURLText;
@property (nonatomic, copy) NSString *authKeyText;
@property (nonatomic, copy, nullable) NSString *authURL;
@property (nonatomic, copy, nullable) NSString *loggedInLabel;
@property (nonatomic, copy, nullable) NSString *createdProfileID;
@property (nonatomic, strong, nullable) NSTimer *pollTimer;
@end

@implementation TDLoginViewController

+ (UINavigationController *)presentFrom:(UIViewController *)presenter
                       createNewProfile:(BOOL)createNewProfile
                      previousProfileID:(nullable NSString *)previousProfileID
                         initialAuthURL:(nullable NSString *)initialAuthURL
                             onFinished:(nullable void (^)(BOOL loggedIn))onFinished {
    TDLoginViewController *vc = [TDLoginViewController new];
    vc.createNewProfile = createNewProfile;
    vc.previousProfileID = previousProfileID;
    vc.initialAuthURL = initialAuthURL;
    vc.onFinished = onFinished;

    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    UISheetPresentationController *sheet = nav.sheetPresentationController;
    if (sheet) {
        sheet.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
        sheet.prefersGrabberVisible = YES;
    }
    [presenter presentViewController:nav animated:YES completion:nil];
    return nav;
}

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.controlURLText = @"";
    self.authKeyText = @"";
    self.navigationItem.title = self.createNewProfile ? TDLoc(@"setting.add_account") : TDLoc(@"action.login");
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;

    if (self.initialAuthURL.length > 0 && !self.createNewProfile) {
        self.authURL = self.initialAuthURL;
        self.phase = TDLoginPhaseWaitingBrowser;
        [self startPollingWithInterval:1.0];
    } else {
        self.phase = TDLoginPhaseSetup;
    }
    [self updateNavButtons];

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(onDidEnterBackground) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [nc addObserver:self selector:@selector(onWillEnterForeground) name:UIApplicationWillEnterForegroundNotification object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self stopPolling];
}

- (void)onDidEnterBackground {
    if (self.phase == TDLoginPhaseWaitingBrowser) [self stopPolling];
}

- (void)onWillEnterForeground {
    if (self.isDismissing) return;
    if (self.phase == TDLoginPhaseWaitingBrowser) {
        [self startPollingWithInterval:1.0];
        [self pollStatusOnce];
    } else if (self.phase == TDLoginPhaseStartingAuth) {
        [self pollStatusOnce];
    }
}

- (void)updateNavButtons {
    BOOL locked = (self.phase == TDLoginPhaseCreatingProfile ||
                   self.phase == TDLoginPhaseStartingAuth ||
                   self.phase == TDLoginPhaseWaitingBrowser ||
                   self.phase == TDLoginPhaseRestoring ||
                   self.didSwitchProfile);
    self.navigationController.modalInPresentation = locked;

    if (self.phase == TDLoginPhaseRestoring || self.phase == TDLoginPhaseDone) {
        self.navigationItem.leftBarButtonItem = nil;
        self.navigationItem.rightBarButtonItem = nil;
    } else if (self.phase == TDLoginPhaseNeedsMachineAuth) {
        self.navigationItem.leftBarButtonItem = nil;
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:TDLoc(@"action.done") style:UIBarButtonItemStyleDone target:self action:@selector(onDoneTapped)];
    } else {
        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:TDLoc(@"action.cancel") style:UIBarButtonItemStylePlain target:self action:@selector(onCancelTapped)];
        self.navigationItem.rightBarButtonItem = nil;
    }
}

- (void)setPhaseAndReload:(TDLoginPhase)phase {
    self.phase = phase;
    [self updateNavButtons];
    [self.tableView reloadData];
}

- (void)stopPolling {
    [self.pollTimer invalidate];
    self.pollTimer = nil;
}

- (void)startPollingWithInterval:(NSTimeInterval)interval {
    [self stopPolling];
    self.pollTicks = 0;
    __weak typeof(self) weakSelf = self;
    self.pollTimer = [NSTimer scheduledTimerWithTimeInterval:interval repeats:YES block:^(NSTimer * _Nonnull t) {
        [weakSelf pollStatusOnce];
    }];
}

#pragma mark - State Transitions

- (void)beginLoginFlow {
    [self.view endEditing:YES];
    NSString *ctrl = [self.controlURLText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *key = [self.authKeyText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

    if (ctrl.length > 0) {
        NSURL *u = [NSURL URLWithString:ctrl];
        BOOL okScheme = [u.scheme.lowercaseString isEqualToString:@"https"] || [u.scheme.lowercaseString isEqualToString:@"http"];
        if (!u || !okScheme || u.host.length == 0) {
            [TDUI presentError:TDLoc(@"login.invalid_control_url") from:self];
            return;
        }
    }

    self.controlURLText = ctrl;
    self.authKeyText = key;

    if (self.createNewProfile && !self.didSwitchProfile) {
        self.cancelRequested = NO;
        self.createdProfileID = nil;
        [self setPhaseAndReload:TDLoginPhaseCreatingProfile];
        __weak typeof(self) weakSelf = self;
        [[TDLocalAPIClient shared] createEmptyProfile:^(NSError *error) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self || self.isDismissing) return;
            if (error) {
                if (self.cancelRequested || self.phase == TDLoginPhaseRestoring) {
                    [self dismissWithLoggedIn:NO];
                    return;
                }
                [self setPhaseAndReload:TDLoginPhaseSetup];
                [TDUI presentError:error.localizedDescription from:self];
                return;
            }
            self.didSwitchProfile = YES;
            [[TDLocalAPIClient shared] fetchProfiles:^(NSArray<TDProfile *> *profiles, NSString *currentID, NSError *pErr) {
                __strong typeof(weakSelf) s2 = weakSelf;
                if (!s2 || s2.isDismissing) return;
                if (!pErr && currentID.length > 0 && ![currentID isEqualToString:s2.previousProfileID]) {
                    s2.createdProfileID = currentID;
                }
                if (s2.cancelRequested || s2.phase == TDLoginPhaseRestoring) {
                    [s2 rollbackAndDismiss];
                    return;
                }
                [s2 proceedToStartAndAuth];
            }];
        }];
    } else {
        [self proceedToStartAndAuth];
    }
}

- (void)proceedToStartAndAuth {
    if (self.isDismissing || self.phase == TDLoginPhaseRestoring) return;
    [self setPhaseAndReload:TDLoginPhaseStartingAuth];
    NSString *ctrl = self.controlURLText.length > 0 ? self.controlURLText : nil;
    NSString *key = self.authKeyText.length > 0 ? self.authKeyText : nil;

    __weak typeof(self) weakSelf = self;
    [[TDLocalAPIClient shared] startWithControlURL:ctrl authKey:key completion:^(NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.isDismissing || self.phase == TDLoginPhaseRestoring) return;
        if (error) { [self handleAuthFailure:error.localizedDescription]; return; }
        if (key.length > 0) {
            [self startPollingWithInterval:0.45];
            [self pollStatusOnce];
        } else {
            [[TDLocalAPIClient shared] startLoginInteractive:^(NSError *loginErr) {
                __strong typeof(weakSelf) s2 = weakSelf;
                if (!s2 || s2.isDismissing || s2.phase == TDLoginPhaseRestoring) return;
                if (loginErr) { [s2 handleAuthFailure:loginErr.localizedDescription]; return; }
                [s2 startPollingWithInterval:0.45];
                [s2 pollStatusOnce];
            }];
        }
    }];
}

- (void)pollStatusOnce {
    if (self.isDismissing || self.phase == TDLoginPhaseRestoring) return;
    self.pollTicks++;
    if (self.phase == TDLoginPhaseStartingAuth && self.pollTicks > 36) {
        [self stopPolling];
        [self handleAuthFailure:TDLoc(@"login.timeout")];
        return;
    }

    TDLoginPhase expectedPhase = self.phase;
    __weak typeof(self) weakSelf = self;
    [[TDLocalAPIClient shared] fetchStatus:^(TDStatus *status, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.isDismissing || self.phase == TDLoginPhaseRestoring || self.phase != expectedPhase) return;
        if (error || !status) return;

        NSString *state = status.backendState ?: @"";
        if ([state isEqualToString:@"Running"]) {
            [self stopPolling];
            [[TDLocalAPIClient shared] disableCorpDNS:nil];
            self.loggedInLabel = status.tailnetName.length > 0 ? status.tailnetName : status.selfPeer.displayName;
            [self setPhaseAndReload:TDLoginPhaseDone];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.85 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) s2 = weakSelf;
                if (!s2 || s2.isDismissing) return;
                [s2 dismissWithLoggedIn:YES];
            });
            return;
        }
        if ([state isEqualToString:@"NeedsMachineAuth"]) {
            [self stopPolling];
            [[TDLocalAPIClient shared] disableCorpDNS:nil];
            [self setPhaseAndReload:TDLoginPhaseNeedsMachineAuth];
            return;
        }
        if (self.phase == TDLoginPhaseStartingAuth && status.authURL.length > 0) {
            self.authURL = status.authURL;
            [self setPhaseAndReload:TDLoginPhaseWaitingBrowser];
            [self startPollingWithInterval:1.0];
        }
    }];
}

- (void)handleAuthFailure:(NSString *)message {
    if (self.isDismissing || self.phase == TDLoginPhaseRestoring) return;
    [self stopPolling];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"alert.error")
                                                                message:[TDUI friendlyErrorMessage:message]
                                                         preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"login.retry") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
        [weakSelf proceedToStartAndAuth];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"login.back_to_setup") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
        [weakSelf setPhaseAndReload:TDLoginPhaseSetup];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull a) {
        [weakSelf onCancelTapped];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)onDoneTapped { [self dismissWithLoggedIn:YES]; }

- (void)rollbackAndDismiss {
    if (self.isDismissing) return;
    [self stopPolling];
    if (self.previousProfileID.length == 0) { [self dismissWithLoggedIn:NO]; return; }
    [self setPhaseAndReload:TDLoginPhaseRestoring];
    __weak typeof(self) weakSelf = self;
    [[TDLocalAPIClient shared] switchProfile:self.previousProfileID completion:^(NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.isDismissing) return;
        if (error) {
            self.cancelRequested = NO;
            [self setPhaseAndReload:TDLoginPhaseSetup];
            [TDUI presentError:error.localizedDescription from:self];
            return;
        }
        [[TDLocalAPIClient shared] disableCorpDNS:nil];
        NSString *orphanID = self.createdProfileID;
        self.didSwitchProfile = NO;
        self.createdProfileID = nil;
        if (orphanID.length > 0 && ![orphanID isEqualToString:self.previousProfileID]) {
            [[TDLocalAPIClient shared] deleteProfile:orphanID completion:^(NSError *delErr) {
                __strong typeof(weakSelf) s2 = weakSelf;
                if (!s2 || s2.isDismissing) return;
                [s2 dismissWithLoggedIn:NO];
            }];
        } else {
            [self dismissWithLoggedIn:NO];
        }
    }];
}

- (void)onCancelTapped {
    if (self.isDismissing || self.phase == TDLoginPhaseRestoring) return;
    [self stopPolling];
    if (self.phase == TDLoginPhaseDone) { [self dismissWithLoggedIn:NO]; return; }
    if (self.phase == TDLoginPhaseCreatingProfile) {
        self.cancelRequested = YES;
        [self setPhaseAndReload:TDLoginPhaseRestoring];
        return;
    }
    if (self.didSwitchProfile && self.previousProfileID.length > 0) {
        [self rollbackAndDismiss];
        return;
    }
    [self dismissWithLoggedIn:NO];
}

- (void)dismissWithLoggedIn:(BOOL)loggedIn {
    if (self.isDismissing) return;
    self.isDismissing = YES;
    [self stopPolling];
    void (^cb)(BOOL) = self.onFinished;
    self.onFinished = nil;
    [self dismissViewControllerAnimated:YES completion:^{ if (cb) cb(loggedIn); }];
}

#pragma mark - UITextField

- (void)onControlURLChanged:(UITextField *)tf { self.controlURLText = tf.text ?: @""; }
- (void)onAuthKeyChanged:(UITextField *)tf { self.authKeyText = tf.text ?: @""; }
- (BOOL)textFieldShouldReturn:(UITextField *)textField { [textField resignFirstResponder]; return YES; }

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    switch (self.phase) {
        case TDLoginPhaseSetup:
        case TDLoginPhaseWaitingBrowser:
        case TDLoginPhaseNeedsMachineAuth:
            return 2;
        default:
            return 1;
    }
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (self.phase == TDLoginPhaseSetup) return section == 0 ? 1 : (self.showAdvanced ? 3 : 1);
    if (self.phase == TDLoginPhaseWaitingBrowser) return section == 0 ? 1 : 3;
    return 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (self.phase == TDLoginPhaseSetup) {
        if (section == 0 && self.createNewProfile && self.previousProfileID.length > 0) return TDLoc(@"login.switch_notice");
        if (section == 1 && self.showAdvanced) return TDLoc(@"login.advanced_footer");
    }
    if (self.phase == TDLoginPhaseWaitingBrowser && section == 0) return TDLoc(@"login.browser_hint");
    return nil;
}

- (UITableViewCell *)statusCardCellWithSpinner:(BOOL)spinning
                                    symbolName:(nullable NSString *)symbolName
                                   symbolColor:(nullable UIColor *)symbolColor
                                         title:(NSString *)title
                                      subtitle:(nullable NSString *)subtitle {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    UIView *cv = cell.contentView;

    UIView *iconView = nil;
    if (spinning) {
        iconView = [TDUI spinnerAccessory];
    } else if (symbolName.length > 0) {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightMedium];
        UIImageView *iv = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbolName withConfiguration:cfg]];
        iv.tintColor = symbolColor ?: [UIColor systemBlueColor];
        iv.contentMode = UIViewContentModeScaleAspectFit;
        iconView = iv;
    }

    UILabel *tLbl = [UILabel new];
    tLbl.text = title;
    tLbl.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    tLbl.numberOfLines = 0;

    UIStackView *textStack = [[UIStackView alloc] initWithArrangedSubviews:@[tLbl]];
    textStack.axis = UILayoutConstraintAxisVertical;
    textStack.spacing = 3;
    if (subtitle.length > 0) {
        UILabel *sLbl = [UILabel new];
        sLbl.text = subtitle;
        sLbl.font = [UIFont systemFontOfSize:13];
        sLbl.textColor = [UIColor secondaryLabelColor];
        sLbl.numberOfLines = 0;
        [textStack addArrangedSubview:sLbl];
    }

    UIStackView *row = [UIStackView new];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 12;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    if (iconView) [row addArrangedSubview:iconView];
    [row addArrangedSubview:textStack];
    [cv addSubview:row];

    [NSLayoutConstraint activateConstraints:@[
        [row.topAnchor constraintEqualToAnchor:cv.topAnchor constant:16],
        [row.bottomAnchor constraintEqualToAnchor:cv.bottomAnchor constant:-16],
        [row.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:16],
        [row.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-16],
    ]];
    return cell;
}

- (UITableViewCell *)textFieldCellWithTitle:(NSString *)title
                                placeholder:(NSString *)placeholder
                                      value:(NSString *)value
                               keyboardType:(UIKeyboardType)kbType
                                     action:(SEL)action {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    UIView *cv = cell.contentView;

    UILabel *lbl = [UILabel new];
    lbl.text = title;
    lbl.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    lbl.textColor = [UIColor secondaryLabelColor];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;

    UITextField *tf = [UITextField new];
    tf.text = value;
    tf.placeholder = placeholder;
    tf.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightRegular];
    tf.keyboardType = kbType;
    tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
    tf.autocorrectionType = UITextAutocorrectionTypeNo;
    tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    tf.returnKeyType = UIReturnKeyDone;
    tf.delegate = self;
    tf.translatesAutoresizingMaskIntoConstraints = NO;
    [tf addTarget:self action:action forControlEvents:UIControlEventEditingChanged];

    [cv addSubview:lbl];
    [cv addSubview:tf];
    [NSLayoutConstraint activateConstraints:@[
        [lbl.topAnchor constraintEqualToAnchor:cv.topAnchor constant:10],
        [lbl.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:16],
        [lbl.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-16],
        [tf.topAnchor constraintEqualToAnchor:lbl.bottomAnchor constant:4],
        [tf.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:16],
        [tf.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-16],
        [tf.bottomAnchor constraintEqualToAnchor:cv.bottomAnchor constant:-10],
        [tf.heightAnchor constraintGreaterThanOrEqualToConstant:28],
    ]];
    return cell;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.phase == TDLoginPhaseSetup) {
        if (indexPath.section == 0) {
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
            cell.textLabel.text = TDLoc(@"login.continue");
            cell.textLabel.textColor = [UIColor systemBlueColor];
            cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
            cell.imageView.image = [UIImage systemImageNamed:@"person.badge.key"];
            cell.imageView.tintColor = [UIColor systemBlueColor];
            return cell;
        }
        if (indexPath.row == 0) {
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
            cell.textLabel.text = TDLoc(@"login.advanced");
            cell.detailTextLabel.text = self.showAdvanced ? @"" : @"Headscale / Auth Key";
            UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold];
            UIImageView *iv = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:(self.showAdvanced ? @"chevron.down" : @"chevron.right") withConfiguration:cfg]];
            iv.tintColor = [UIColor tertiaryLabelColor];
            cell.accessoryView = iv;
            return cell;
        }
        if (indexPath.row == 1) {
            return [self textFieldCellWithTitle:TDLoc(@"login.control_url") placeholder:@"https://controlplane.tailscale.com" value:self.controlURLText keyboardType:UIKeyboardTypeURL action:@selector(onControlURLChanged:)];
        }
        return [self textFieldCellWithTitle:@"Auth Key" placeholder:@"tskey-auth-..." value:self.authKeyText keyboardType:UIKeyboardTypeASCIICapable action:@selector(onAuthKeyChanged:)];
    }

    if (self.phase == TDLoginPhaseCreatingProfile) {
        return [self statusCardCellWithSpinner:YES symbolName:nil symbolColor:nil title:TDLoc(@"login.creating_profile") subtitle:nil];
    }
    if (self.phase == TDLoginPhaseStartingAuth) {
        NSString *title = self.authKeyText.length > 0 ? TDLoc(@"login.auth_with_key") : TDLoc(@"login.fetching_url");
        return [self statusCardCellWithSpinner:YES symbolName:nil symbolColor:nil title:title subtitle:(self.controlURLText.length > 0 ? self.controlURLText : nil)];
    }
    if (self.phase == TDLoginPhaseWaitingBrowser) {
        if (indexPath.section == 0) {
            return [self statusCardCellWithSpinner:YES symbolName:nil symbolColor:nil title:TDLoc(@"login.waiting_auth") subtitle:self.authURL];
        }
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        if (indexPath.row == 0) {
            cell.textLabel.text = TDLoc(@"action.open_browser");
            cell.textLabel.textColor = [UIColor systemBlueColor];
            cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
            cell.imageView.image = [UIImage systemImageNamed:@"safari"];
            cell.imageView.tintColor = [UIColor systemBlueColor];
            cell.accessoryView = [TDUI externalLinkAccessory];
        } else if (indexPath.row == 1) {
            cell.textLabel.text = TDLoc(@"action.copy_link");
            cell.imageView.image = [UIImage systemImageNamed:@"doc.on.doc"];
        } else {
            cell.textLabel.text = TDLoc(@"action.qr_code");
            cell.imageView.image = [UIImage systemImageNamed:@"qrcode"];
        }
        return cell;
    }
    if (self.phase == TDLoginPhaseNeedsMachineAuth) {
        if (indexPath.section == 0) {
            return [self statusCardCellWithSpinner:NO symbolName:@"clock.badge.exclamationmark" symbolColor:[UIColor systemOrangeColor] title:TDLoc(@"state.needs_auth") subtitle:TDLoc(@"login.machine_auth_hint")];
        }
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        cell.textLabel.text = TDLoc(@"action.admin_console");
        cell.textLabel.textColor = [UIColor systemBlueColor];
        cell.imageView.image = [UIImage systemImageNamed:@"safari"];
        cell.accessoryView = [TDUI externalLinkAccessory];
        return cell;
    }
    if (self.phase == TDLoginPhaseRestoring) {
        return [self statusCardCellWithSpinner:YES symbolName:nil symbolColor:nil title:TDLoc(@"login.restoring_prev") subtitle:nil];
    }
    return [self statusCardCellWithSpinner:NO symbolName:@"checkmark.circle.fill" symbolColor:[UIColor systemGreenColor] title:TDLoc(@"login.success") subtitle:self.loggedInLabel];
}

#pragma mark - UITableViewDelegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.phase == TDLoginPhaseSetup) {
        if (indexPath.section == 0) {
            [self beginLoginFlow];
        } else if (indexPath.section == 1 && indexPath.row == 0) {
            self.showAdvanced = !self.showAdvanced;
            [tableView reloadSections:[NSIndexSet indexSetWithIndex:1] withRowAnimation:UITableViewRowAnimationAutomatic];
            if (self.showAdvanced) {
                UISheetPresentationController *sheet = self.navigationController.sheetPresentationController;
                if (sheet) [sheet animateChanges:^{ sheet.selectedDetentIdentifier = UISheetPresentationControllerDetentIdentifierLarge; }];
            }
        }
        return;
    }
    if (self.phase == TDLoginPhaseWaitingBrowser && indexPath.section == 1) {
        if (indexPath.row == 0) {
            NSURL *url = [NSURL URLWithString:self.authURL ?: @""];
            if (url) [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
        } else if (indexPath.row == 1 && self.authURL.length > 0) {
            [TDUI copyText:self.authURL inView:self.navigationController.view];
        } else if (indexPath.row == 2 && self.authURL.length > 0) {
            [TDUI presentQRCodeForURL:self.authURL from:self];
        }
        return;
    }
    if (self.phase == TDLoginPhaseNeedsMachineAuth && indexPath.section == 1) {
        NSURL *adminURL = [TDUI adminConsoleURLForControlURL:self.controlURLText path:@"/admin/machines"];
        [[UIApplication sharedApplication] openURL:adminURL options:@{} completionHandler:nil];
    }
}

@end
