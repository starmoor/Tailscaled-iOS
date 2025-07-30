#import "TDExitNodeViewController.h"
#import "TDLocalAPIClient.h"
#import "TDLocalization.h"
#import "TDModels.h"

@interface TDExitNodeViewController ()
@property (nonatomic, copy) NSArray<TDPeer *> *exitPeers;
@property (nonatomic, strong, nullable) TDPrefs *prefs;
@property (nonatomic, copy, nullable) NSString *pendingExitNodeID;
@property (nonatomic, assign) BOOL savingLAN;
@property (nonatomic, assign) BOOL pollInFlight;
@property (nonatomic, assign) NSInteger transitionTicks;
@property (nonatomic, strong, nullable) NSTimer *transitionTimer;
@end

@implementation TDExitNodeViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = TDLoc(@"exitnode.title");
    self.exitPeers = @[];

    UIRefreshControl *rc = [UIRefreshControl new];
    [rc addTarget:self action:@selector(refreshData) forControlEvents:UIControlEventValueChanged];
    self.refreshControl = rc;
}

- (void)dealloc {
    [_transitionTimer invalidate];
    _transitionTimer = nil;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshData];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self stopTransitionPolling];
    self.pendingExitNodeID = nil;
    self.transitionTicks = 0;
    self.pollInFlight = NO;
}

- (BOOL)isBusy {
    return self.pendingExitNodeID != nil || self.savingLAN;
}

- (void)stopTransitionPolling {
    [self.transitionTimer invalidate];
    self.transitionTimer = nil;
}

- (void)beginExitTransitionTo:(NSString *)targetID {
    self.pendingExitNodeID = targetID;
    self.transitionTicks = 0;
    self.pollInFlight = NO;
    [self stopTransitionPolling];
    [self.tableView reloadData];
}

- (void)startTransitionVerify {
    [self stopTransitionPolling];
    __weak typeof(self) weakSelf = self;
    self.transitionTimer = [NSTimer scheduledTimerWithTimeInterval:0.45 repeats:YES block:^(NSTimer * _Nonnull t) {
        [weakSelf pollTransitionStep];
    }];
}

- (void)finishTransitionWithToast:(nullable NSString *)toast {
    self.pendingExitNodeID = nil;
    self.transitionTicks = 0;
    self.pollInFlight = NO;
    [self stopTransitionPolling];
    if (toast.length > 0) {
        [TDUI showToast:toast inView:self.navigationController.view];
    }
    [self refreshData];
}

- (void)pollTransitionStep {
    NSString *expected = self.pendingExitNodeID;
    if (expected == nil) {
        [self stopTransitionPolling];
        return;
    }
    if (self.pollInFlight) return;

    self.transitionTicks++;
    if (self.transitionTicks > 18) {
        [self finishTransitionWithToast:nil];
        return;
    }

    self.pollInFlight = YES;
    __weak typeof(self) weakSelf = self;
    [[TDLocalAPIClient shared] fetchStatus:^(TDStatus *status, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.pollInFlight = NO;
        if (self.pendingExitNodeID == nil || ![self.pendingExitNodeID isEqualToString:expected]) return;
        if (error || !status) return;

        NSString *currentActive = status.activeExitNodeID ?: @"";
        BOOL matched = (expected.length == 0)
            ? (currentActive.length == 0)
            : [currentActive isEqualToString:expected];
        if (matched) {
            NSString *msg = expected.length > 0 ? TDLoc(@"exitnode.switched") : TDLoc(@"exitnode.cleared");
            [self finishTransitionWithToast:msg];
        }
    }];
}

- (void)refreshData {
    if ([self isBusy]) {
        [self.refreshControl endRefreshing];
        return;
    }

    dispatch_group_t grp = dispatch_group_create();
    __block NSArray<TDPeer *> *candidates = nil;
    __block NSError *statusErr = nil;
    __block TDPrefs *fetchedPrefs = nil;
    __block NSError *prefsErr = nil;

    dispatch_group_enter(grp);
    [[TDLocalAPIClient shared] fetchStatus:^(TDStatus *status, NSError *error) {
        statusErr = error;
        if (!error && status) {
            NSMutableArray<TDPeer *> *arr = [NSMutableArray array];
            for (TDPeer *p in status.peers) {
                if (p.exitNodeOption) [arr addObject:p];
            }
            candidates = arr;
        }
        dispatch_group_leave(grp);
    }];

    dispatch_group_enter(grp);
    [[TDLocalAPIClient shared] fetchPrefs:^(TDPrefs *prefs, NSError *error) {
        prefsErr = error;
        if (!error) fetchedPrefs = prefs;
        dispatch_group_leave(grp);
    }];

    __weak typeof(self) weakSelf = self;
    dispatch_group_notify(grp, dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        [self.refreshControl endRefreshing];
        if ([self isBusy]) return;

        if (!statusErr && candidates) {
            self.exitPeers = candidates;
        }
        if (!prefsErr && fetchedPrefs) {
            self.prefs = fetchedPrefs;
        }
        if (statusErr && prefsErr && !self.prefs && self.exitPeers.count == 0) {
            NSString *raw = statusErr.localizedDescription ?: prefsErr.localizedDescription;
            [TDUI showToast:[TDUI friendlyErrorMessage:raw] inView:self.navigationController.view];
        }
        [self.tableView reloadData];
    });
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return (self.prefs.exitNodeID.length > 0 || self.pendingExitNodeID.length > 0) ? 2 : 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return TDLoc(@"exitnode.footer");
    return nil;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) {
        return 1 + (NSInteger)self.exitPeers.count;
    }
    return 1;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    BOOL busy = [self isBusy];

    if (indexPath.section == 1) {
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ExitAllowLANCell"];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"ExitAllowLANCell"];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
            cell.detailTextLabel.font = [UIFont systemFontOfSize:12];
        }
        cell.textLabel.text = TDLoc(@"exitnode.allow_lan");
        cell.detailTextLabel.text = TDLoc(@"exitnode.allow_lan_sub");
        cell.accessoryType = UITableViewCellAccessoryNone;
        if (self.savingLAN) {
            cell.accessoryView = [TDUI spinnerAccessory];
        } else {
            UISwitch *sw = [UISwitch new];
            sw.on = self.prefs.exitNodeAllowLANAccess;
            sw.enabled = !busy;
            [sw addTarget:self action:@selector(onToggleAllowLAN:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        }
        return cell;
    }

    if (indexPath.row == 0) {
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ExitNoneCell"];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"ExitNoneCell"];
        }
        cell.textLabel.text = TDLoc(@"exitnode.none");
        BOOL isPending = (self.pendingExitNodeID != nil && self.pendingExitNodeID.length == 0);
        BOOL isSelected = (self.pendingExitNodeID == nil && self.prefs.exitNodeID.length == 0);
        cell.selectionStyle = busy ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
        cell.textLabel.textColor = (busy && !isPending) ? [UIColor secondaryLabelColor] : [UIColor labelColor];
        if (isPending) {
            cell.accessoryView = [TDUI spinnerAccessory];
            cell.accessoryType = UITableViewCellAccessoryNone;
        } else {
            cell.accessoryView = nil;
            cell.accessoryType = isSelected ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        }
        return cell;
    }

    TDPeer *peer = self.exitPeers[indexPath.row - 1];
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ExitPeerCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"ExitPeerCell"];
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    }
    BOOL isPending = (self.pendingExitNodeID != nil && [self.pendingExitNodeID isEqualToString:peer.nodeID]);
    BOOL isSelected = (self.pendingExitNodeID == nil && [peer.nodeID isEqualToString:self.prefs.exitNodeID]);

    cell.textLabel.text = peer.displayName;
    cell.textLabel.textColor = (peer.online && (!busy || isPending)) ? [UIColor labelColor] : [UIColor secondaryLabelColor];
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (peer.ipv4.length > 0) [parts addObject:peer.ipv4];
    if (peer.os.length > 0) [parts addObject:peer.os];
    if (!peer.online) [parts addObject:TDLoc(@"field.offline_status")];
    cell.detailTextLabel.text = [parts componentsJoinedByString:@" · "];
    cell.selectionStyle = busy ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;

    UIImageView *dot = [TDUI statusDotViewOnline:peer.online];
    cell.imageView.image = dot.image;
    cell.imageView.tintColor = dot.tintColor;

    if (isPending) {
        cell.accessoryView = [TDUI spinnerAccessory];
        cell.accessoryType = UITableViewCellAccessoryNone;
    } else {
        cell.accessoryView = nil;
        cell.accessoryType = isSelected ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section != 0 || [self isBusy]) return;

    NSString *targetID = @"";
    if (indexPath.row > 0) {
        TDPeer *peer = self.exitPeers[indexPath.row - 1];
        targetID = peer.nodeID ?: @"";
    }
    if ([targetID isEqualToString:(self.prefs.exitNodeID ?: @"")]) return;

    [self beginExitTransitionTo:targetID];
    NSDictionary *patch = @{
        @"ExitNodeID": targetID,
        @"ExitNodeIDSet": @YES,
        @"ExitNodeIP": @"",
        @"ExitNodeIPSet": @YES,
    };
    __weak typeof(self) weakSelf = self;
    [[TDLocalAPIClient shared] patchPrefs:patch completion:^(TDPrefs *prefs, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || !self.view.window) return;
        if (error) {
            self.pendingExitNodeID = nil;
            self.transitionTicks = 0;
            self.pollInFlight = NO;
            [self stopTransitionPolling];
            [TDUI presentError:error.localizedDescription from:self];
            [self.tableView reloadData];
            return;
        }
        self.prefs = prefs;
        [self startTransitionVerify];
    }];
}

- (void)onToggleAllowLAN:(UISwitch *)sw {
    if ([self isBusy]) return;
    self.savingLAN = YES;
    [self.tableView reloadData];
    NSDictionary *patch = @{
        @"ExitNodeAllowLANAccess": @(sw.isOn),
        @"ExitNodeAllowLANAccessSet": @YES,
    };
    __weak typeof(self) weakSelf = self;
    [[TDLocalAPIClient shared] patchPrefs:patch completion:^(TDPrefs *prefs, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.savingLAN = NO;
        if (error) {
            [TDUI presentError:error.localizedDescription from:self];
        } else {
            self.prefs = prefs;
            [TDUI showToast:TDLoc(@"toast.saved") inView:self.navigationController.view];
        }
        [self.tableView reloadData];
    }];
}

@end
