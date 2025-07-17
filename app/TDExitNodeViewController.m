#import "TDExitNodeViewController.h"
#import "TDLocalAPIClient.h"
#import "TDLocalization.h"
#import "TDModels.h"

@interface TDExitNodeViewController ()
@property (nonatomic, copy) NSArray<TDPeer *> *exitPeers;
@property (nonatomic, strong, nullable) TDPrefs *prefs;
@property (nonatomic, assign) BOOL saving;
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

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshData];
}

- (void)refreshData {
    dispatch_group_t grp = dispatch_group_create();
    __block NSArray<TDPeer *> *candidates = @[];
    __block TDPrefs *fetchedPrefs = nil;

    dispatch_group_enter(grp);
    [[TDLocalAPIClient shared] fetchStatus:^(TDStatus *status, NSError *error) {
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
        if (!error) fetchedPrefs = prefs;
        dispatch_group_leave(grp);
    }];

    __weak typeof(self) weakSelf = self;
    dispatch_group_notify(grp, dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        [self.refreshControl endRefreshing];
        self.exitPeers = candidates;
        self.prefs = fetchedPrefs;
        [self.tableView reloadData];
    });
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.prefs.exitNodeID.length > 0 ? 2 : 1;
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
    if (indexPath.section == 1) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.textLabel.text = TDLoc(@"exitnode.allow_lan");
        cell.detailTextLabel.text = TDLoc(@"exitnode.allow_lan_sub");
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
        cell.detailTextLabel.font = [UIFont systemFontOfSize:12];
        UISwitch *sw = [UISwitch new];
        sw.on = self.prefs.exitNodeAllowLANAccess;
        sw.enabled = !self.saving;
        [sw addTarget:self action:@selector(onToggleAllowLAN:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        return cell;
    }

    if (indexPath.row == 0) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        cell.textLabel.text = TDLoc(@"exitnode.none");
        BOOL isSelected = (self.prefs.exitNodeID.length == 0);
        cell.accessoryType = isSelected ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        return cell;
    }

    TDPeer *peer = self.exitPeers[indexPath.row - 1];
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.text = peer.displayName;
    cell.textLabel.textColor = peer.online ? [UIColor labelColor] : [UIColor secondaryLabelColor];
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (peer.ipv4.length > 0) [parts addObject:peer.ipv4];
    if (peer.os.length > 0) [parts addObject:peer.os];
    if (!peer.online) [parts addObject:TDLoc(@"field.offline_status")];
    cell.detailTextLabel.text = [parts componentsJoinedByString:@" · "];
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];

    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:9 weight:UIImageSymbolWeightBold];
    cell.imageView.image = [UIImage systemImageNamed:@"circle.fill" withConfiguration:cfg];
    cell.imageView.tintColor = peer.online ? [UIColor systemGreenColor] : [UIColor systemGray3Color];

    BOOL isSelected = [peer.nodeID isEqualToString:self.prefs.exitNodeID];
    cell.accessoryType = isSelected ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section != 0 || self.saving) return;

    NSString *targetID = @"";
    if (indexPath.row > 0) {
        TDPeer *peer = self.exitPeers[indexPath.row - 1];
        targetID = peer.nodeID ?: @"";
    }
    if ([targetID isEqualToString:(self.prefs.exitNodeID ?: @"")]) return;

    self.saving = YES;
    NSDictionary *patch = @{
        @"ExitNodeID": targetID,
        @"ExitNodeIDSet": @YES,
        @"ExitNodeIP": @"",
        @"ExitNodeIPSet": @YES,
    };
    [[TDLocalAPIClient shared] patchPrefs:patch completion:^(TDPrefs *prefs, NSError *error) {
        self.saving = NO;
        if (error) {
            [TDUI presentError:error.localizedDescription from:self];
        } else {
            self.prefs = prefs;
            [TDUI showToast:TDLoc(@"toast.saved") inView:self.navigationController.view];
        }
        [self.tableView reloadData];
    }];
}

- (void)onToggleAllowLAN:(UISwitch *)sw {
    if (self.saving) return;
    self.saving = YES;
    NSDictionary *patch = @{
        @"ExitNodeAllowLANAccess": @(sw.isOn),
        @"ExitNodeAllowLANAccessSet": @YES,
    };
    [[TDLocalAPIClient shared] patchPrefs:patch completion:^(TDPrefs *prefs, NSError *error) {
        self.saving = NO;
        if (error) {
            sw.on = !sw.isOn;
            [TDUI presentError:error.localizedDescription from:self];
        } else {
            self.prefs = prefs;
            [TDUI showToast:TDLoc(@"toast.saved") inView:self.navigationController.view];
        }
    }];
}

@end
