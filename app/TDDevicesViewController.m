#import "TDDevicesViewController.h"
#import "TDLocalAPIClient.h"
#import "TDLocalization.h"
#import "TDModels.h"
#import "TDPeerDetailViewController.h"
#import "TDTaildropViewController.h"

@interface TDDevicesViewController () <UISearchResultsUpdating>
@property (nonatomic, strong, nullable) TDPeer *selfPeer;
@property (nonatomic, strong, nullable) TDPeer *filteredSelfPeer;
@property (nonatomic, copy) NSArray<TDPeer *> *allPeers;
@property (nonatomic, copy) NSArray<TDPeer *> *filteredPeers;
@property (nonatomic, strong) UISearchController *searchController;
@end

@implementation TDDevicesViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = TDLoc(@"tab.devices");
    self.allPeers = @[];
    self.filteredPeers = @[];

    self.searchController = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.searchController.searchResultsUpdater = self;
    self.searchController.obscuresBackgroundDuringPresentation = NO;
    self.searchController.searchBar.placeholder = TDLoc(@"search.placeholder");
    self.navigationItem.searchController = self.searchController;
    self.definesPresentationContext = YES;

    UIRefreshControl *rc = [UIRefreshControl new];
    [rc addTarget:self action:@selector(refreshData) forControlEvents:UIControlEventValueChanged];
    self.refreshControl = rc;

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"tray.and.arrow.down"]
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(openTaildropInbox)];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onSettingsChanged)
                                                 name:TDSettingsDidChangeNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)openTaildropInbox {
    TDTaildropViewController *inbox = [TDTaildropViewController new];
    [self.navigationController pushViewController:inbox animated:YES];
}

- (void)onSettingsChanged {
    self.navigationItem.title = TDLoc(@"tab.devices");
    self.searchController.searchBar.placeholder = TDLoc(@"search.placeholder");
    [self.tableView reloadData];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshData];
}

- (void)refreshData {
    __weak typeof(self) weakSelf = self;
    [[TDLocalAPIClient shared] fetchStatus:^(TDStatus *status, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        [self.refreshControl endRefreshing];
        if (!error && status) {
            self.selfPeer = status.selfPeer;
            self.allPeers = status.peers ?: @[];
        }
        [self applyFilter];
    }];
}

- (BOOL)peer:(TDPeer *)p matchesQuery:(NSString *)q {
    return [p.displayName.lowercaseString containsString:q] ||
           [p.dnsName.lowercaseString containsString:q] ||
           [p.ipv4.lowercaseString containsString:q] ||
           [p.ipv6.lowercaseString containsString:q] ||
           [p.os.lowercaseString containsString:q] ||
           [p.ownerName.lowercaseString containsString:q];
}

- (void)applyFilter {
    NSString *q = [self.searchController.searchBar.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].lowercaseString;
    if (q.length == 0) {
        self.filteredSelfPeer = self.selfPeer;
        self.filteredPeers = self.allPeers;
    } else {
        self.filteredSelfPeer = (self.selfPeer && [self peer:self.selfPeer matchesQuery:q]) ? self.selfPeer : nil;
        NSMutableArray<TDPeer *> *out = [NSMutableArray array];
        for (TDPeer *p in self.allPeers) {
            if ([self peer:p matchesQuery:q]) {
                [out addObject:p];
            }
        }
        self.filteredPeers = out;
    }
    [self.tableView reloadData];
}

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    [self applyFilter];
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.filteredSelfPeer ? 2 : 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (self.filteredSelfPeer && section == 0) return TDLoc(@"field.self");
    return [NSString stringWithFormat:@"%@ (%lu)", TDLoc(@"tab.devices"), (unsigned long)self.filteredPeers.count];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (self.filteredSelfPeer && section == 0) return 1;
    return (NSInteger)self.filteredPeers.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    TDPeer *peer = (self.filteredSelfPeer && indexPath.section == 0) ? self.filteredSelfPeer : self.filteredPeers[indexPath.row];
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"PeerCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"PeerCell"];
    }

    cell.textLabel.text = peer.displayName;
    cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];

    NSString *conn = @"";
    if (!peer.isSelf && peer.active) {
        conn = peer.curAddr.length > 0 ? TDLoc(@"field.direct")
             : (peer.relay.length > 0 ? [NSString stringWithFormat:@"DERP %@", [peer.relay uppercaseString]] : @"");
    }
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (peer.ipv4.length > 0) [parts addObject:peer.ipv4];
    if (peer.os.length > 0) [parts addObject:peer.os];
    if (conn.length > 0) [parts addObject:conn];
    else if (!peer.online && peer.lastSeenISO.length > 0) [parts addObject:[TDFormatters formatRelativeISO:peer.lastSeenISO]];
    cell.detailTextLabel.text = [parts componentsJoinedByString:@" · "];
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];

    UIImageView *dot = [TDUI statusDotViewOnline:peer.online];
    cell.imageView.image = dot.image;
    cell.imageView.tintColor = dot.tintColor;

    if (peer.exitNodeOption) {
        UIView *pill = [TDUI pillBadgeWithText:TDLoc(@"field.exit_badge") color:[UIColor systemTealColor]];
        UIImageSymbolConfiguration *chCfg = [UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold];
        UIImageView *chev = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:chCfg]];
        chev.tintColor = [UIColor tertiaryLabelColor];
        chev.frame = CGRectMake(CGRectGetWidth(pill.frame) + 8, (CGRectGetHeight(pill.frame) - 14) / 2.0, 9, 14);
        UIView *acc = [[UIView alloc] initWithFrame:CGRectMake(0, 0, CGRectGetMaxX(chev.frame), CGRectGetHeight(pill.frame))];
        [acc addSubview:pill];
        [acc addSubview:chev];
        cell.accessoryView = acc;
        cell.accessoryType = UITableViewCellAccessoryNone;
    } else {
        cell.accessoryView = nil;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    TDPeer *peer = (self.filteredSelfPeer && indexPath.section == 0) ? self.filteredSelfPeer : self.filteredPeers[indexPath.row];
    TDPeerDetailViewController *detail = [[TDPeerDetailViewController alloc] initWithPeer:peer];
    [self.navigationController pushViewController:detail animated:YES];
}

@end
