#import "TDNetcheckViewController.h"
#import "TDHelperClient.h"
#import "TDLocalAPIClient.h"
#import "TDLocalization.h"

static NSNumber * _Nullable TDReportNumber(NSDictionary * _Nullable dict, NSString *key) {
    id val = dict[key];
    return [val isKindOfClass:[NSNumber class]] ? val : nil;
}

static BOOL TDReportBool(NSDictionary * _Nullable dict, NSString *key) {
    NSNumber *num = TDReportNumber(dict, key);
    return num ? num.boolValue : NO;
}

static NSInteger TDReportInt(NSDictionary * _Nullable dict, NSString *key) {
    NSNumber *num = TDReportNumber(dict, key);
    return num ? num.integerValue : 0;
}

@interface TDDERPLatencyRow : NSObject
@property (nonatomic, assign) NSInteger regionID;
@property (nonatomic, copy) NSString *code;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) double latencyMs;
@property (nonatomic, assign) BOOL isPreferred;
@end

@implementation TDDERPLatencyRow
@end

@interface TDNetcheckViewController ()
@property (nonatomic, strong, nullable) NSDictionary *report;
@property (nonatomic, copy) NSArray<TDDERPLatencyRow *> *derpRows;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, copy, nullable) NSString *lastErrorMessage;
@property (nonatomic, strong) UIBarButtonItem *refreshBarButtonItem;
@end

@implementation TDNetcheckViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = TDLoc(@"netcheck.title");
    self.derpRows = @[];

    self.refreshBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.clockwise"]
                                                                 style:UIBarButtonItemStylePlain
                                                                target:self
                                                                action:@selector(runProbe)];
    self.navigationItem.rightBarButtonItem = self.refreshBarButtonItem;
    [self runProbe];
}

- (void)updateLoadingBarButton {
    if (self.loading) {
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:[TDUI spinnerAccessory]];
    } else {
        self.navigationItem.rightBarButtonItem = self.refreshBarButtonItem;
    }
}

- (void)runProbe {
    if (self.loading) return;
    self.loading = YES;
    self.lastErrorMessage = nil;
    [self updateLoadingBarButton];
    [self.tableView reloadData];

    __block NSDictionary *netReport = nil;
    __block NSError *netErr = nil;
    __block NSDictionary *derpMap = nil;

    dispatch_group_t grp = dispatch_group_create();

    dispatch_group_enter(grp);
    [[TDHelperClient shared] runNetcheck:^(NSDictionary *report, NSError *error) {
        netReport = report;
        netErr = error;
        dispatch_group_leave(grp);
    }];

    dispatch_group_enter(grp);
    [[TDLocalAPIClient shared] fetchDERPMap:^(NSDictionary *map, NSError *error) {
        derpMap = map;
        dispatch_group_leave(grp);
    }];

    __weak typeof(self) weakSelf = self;
    dispatch_group_notify(grp, dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.loading = NO;
        [self updateLoadingBarButton];
        if (netErr || !netReport) {
            NSString *msg = netErr.localizedDescription ?: @"netcheck failed";
            self.lastErrorMessage = msg;
            [self.tableView reloadData];
            [TDUI presentError:msg from:self];
            return;
        }
        self.report = netReport;
        [self buildDERPRowsWithMap:derpMap];
        [self.tableView reloadData];
    });
}

- (void)buildDERPRowsWithMap:(nullable NSDictionary *)derpMap {
    NSDictionary *regions = [derpMap[@"Regions"] isKindOfClass:[NSDictionary class]] ? derpMap[@"Regions"] : @{};
    NSDictionary *latMap = [self.report[@"RegionLatency"] isKindOfClass:[NSDictionary class]] ? self.report[@"RegionLatency"] : @{};
    NSInteger preferredID = TDReportInt(self.report, @"PreferredDERP");

    NSMutableArray<TDDERPLatencyRow *> *rows = [NSMutableArray array];
    for (NSString *ridStr in latMap) {
        id nsVal = latMap[ridStr];
        if (![nsVal isKindOfClass:[NSNumber class]]) continue;
        double ms = [nsVal doubleValue] / 1e6;
        if (ms <= 0) continue;

        TDDERPLatencyRow *r = [TDDERPLatencyRow new];
        r.regionID = [ridStr integerValue];
        r.latencyMs = ms;
        r.isPreferred = (r.regionID == preferredID);

        NSDictionary *meta = [regions[ridStr] isKindOfClass:[NSDictionary class]] ? regions[ridStr] : nil;
        NSString *code = [meta[@"RegionCode"] isKindOfClass:[NSString class]] ? [meta[@"RegionCode"] uppercaseString] : @"";
        NSString *name = [meta[@"RegionName"] isKindOfClass:[NSString class]] ? meta[@"RegionName"] : @"";
        r.code = code.length > 0 ? code : [NSString stringWithFormat:@"#%@", ridStr];
        r.name = name;
        [rows addObject:r];
    }

    [rows sortUsingComparator:^NSComparisonResult(TDDERPLatencyRow *a, TDDERPLatencyRow *b) {
        if (a.latencyMs < b.latencyMs) return NSOrderedAscending;
        if (a.latencyMs > b.latencyMs) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    self.derpRows = rows;
}

- (NSString *)portmapSummary {
    NSMutableArray<NSString *> *m = [NSMutableArray array];
    if (TDReportBool(self.report, @"UPnP")) [m addObject:@"UPnP"];
    if (TDReportBool(self.report, @"PMP")) [m addObject:@"NAT-PMP"];
    if (TDReportBool(self.report, @"PCP")) [m addObject:@"PCP"];
    return m.count > 0 ? [m componentsJoinedByString:@", "] : TDLoc(@"field.none");
}

- (NSString *)preferredDERPSummary {
    for (TDDERPLatencyRow *r in self.derpRows) {
        if (r.isPreferred) {
            if (r.name.length > 0) {
                return [NSString stringWithFormat:@"%@ · %@ (%.0f ms)", r.code, r.name, r.latencyMs];
            }
            return [NSString stringWithFormat:@"%@ (%.0f ms)", r.code, r.latencyMs];
        }
    }
    NSInteger pid = TDReportInt(self.report, @"PreferredDERP");
    return pid > 0 ? [NSString stringWithFormat:@"#%ld", (long)pid] : TDLoc(@"field.none");
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.report ? 2 : 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (!self.report) return nil;
    return section == 0 ? TDLoc(@"netcheck.summary") : TDLoc(@"netcheck.derp_list");
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (!self.report) return 1;
    if (section == 0) return 6;
    return (NSInteger)self.derpRows.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (!self.report) {
        if (self.loading) {
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = TDLoc(@"netcheck.running");
            cell.textLabel.textColor = [UIColor secondaryLabelColor];
            cell.accessoryView = [TDUI spinnerAccessory];
            return cell;
        }
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.textLabel.text = TDLoc(@"alert.error");
        cell.textLabel.textColor = [UIColor systemRedColor];
        cell.detailTextLabel.text = self.lastErrorMessage ?: @"netcheck failed";
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
        cell.detailTextLabel.numberOfLines = 0;
        UIImageView *retryIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.clockwise"]];
        retryIcon.tintColor = [UIColor systemBlueColor];
        cell.accessoryView = retryIcon;
        return cell;
    }

    if (indexPath.section == 0) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.detailTextLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;

        if (indexPath.row == 0) {
            BOOL udp = TDReportBool(self.report, @"UDP");
            cell.textLabel.text = TDLoc(@"netcheck.udp");
            cell.accessoryView = [TDUI statusDotViewWithText:udp ? TDLoc(@"netcheck.yes") : TDLoc(@"netcheck.no")
                                                       color:udp ? [UIColor systemGreenColor] : [UIColor systemRedColor]];
        } else if (indexPath.row == 1) {
            NSNumber *varies = TDReportNumber(self.report, @"MappingVariesByDestIP");
            cell.textLabel.text = TDLoc(@"netcheck.nat_type");
            if (!varies) {
                cell.detailTextLabel.text = TDLoc(@"netcheck.unknown");
                cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
            } else if (varies.boolValue) {
                cell.detailTextLabel.text = TDLoc(@"netcheck.nat_hard");
                cell.detailTextLabel.textColor = [UIColor systemOrangeColor];
            } else {
                cell.detailTextLabel.text = TDLoc(@"netcheck.nat_easy");
                cell.detailTextLabel.textColor = [UIColor systemGreenColor];
            }
        } else if (indexPath.row == 2) {
            NSString *v4 = [self.report[@"GlobalV4"] isKindOfClass:[NSString class]] ? self.report[@"GlobalV4"] : @"";
            cell.textLabel.text = TDLoc(@"netcheck.ipv4");
            cell.detailTextLabel.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
            cell.detailTextLabel.text = v4.length > 0 ? v4 : TDLoc(@"field.none");
        } else if (indexPath.row == 3) {
            NSString *v6 = [self.report[@"GlobalV6"] isKindOfClass:[NSString class]] ? self.report[@"GlobalV6"] : @"";
            cell.textLabel.text = TDLoc(@"netcheck.ipv6");
            cell.detailTextLabel.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
            cell.detailTextLabel.text = v6.length > 0 ? v6 : TDLoc(@"field.none");
        } else if (indexPath.row == 4) {
            cell.textLabel.text = TDLoc(@"netcheck.portmap");
            cell.detailTextLabel.text = [self portmapSummary];
        } else {
            cell.textLabel.text = TDLoc(@"netcheck.preferred_derp");
            cell.detailTextLabel.text = [self preferredDERPSummary];
            cell.detailTextLabel.textColor = [UIColor systemBlueColor];
        }
        return cell;
    }

    TDDERPLatencyRow *r = self.derpRows[indexPath.row];
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"DERPCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"DERPCell"];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    cell.textLabel.text = r.name.length > 0 ? [NSString stringWithFormat:@"%@ · %@", r.code, r.name] : r.code;
    cell.textLabel.font = [UIFont systemFontOfSize:14 weight:(r.isPreferred ? UIFontWeightSemibold : UIFontWeightRegular)];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%.0f ms", r.latencyMs];
    cell.detailTextLabel.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightMedium];
    if (r.latencyMs < 100.0) cell.detailTextLabel.textColor = [UIColor systemGreenColor];
    else if (r.latencyMs < 200.0) cell.detailTextLabel.textColor = [UIColor systemOrangeColor];
    else cell.detailTextLabel.textColor = [UIColor systemRedColor];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (!self.report && !self.loading) {
        [self runProbe];
    }
}

@end
