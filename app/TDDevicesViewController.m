#import "TDDevicesViewController.h"
#import "TDLocalAPIClient.h"
#import "TDLocalization.h"
#import "TDModels.h"
#import "TDTaildropViewController.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#pragma mark - TDPeerDetailViewController

@interface TDPeerDetailViewController : UITableViewController <UIDocumentPickerDelegate>
@property (nonatomic, strong) TDPeer *peer;
@property (nonatomic, strong) NSMutableArray<TDPingResult *> *pingHistory;
@property (nonatomic, assign) BOOL pinging;
@property (nonatomic, assign) BOOL pingInFlight;
@property (nonatomic, assign) BOOL sendingFile;
@property (nonatomic, strong, nullable) NSTimer *pingTimer;
- (instancetype)initWithPeer:(TDPeer *)peer;
@end

@implementation TDPeerDetailViewController

- (instancetype)initWithPeer:(TDPeer *)peer {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        _peer = peer;
        _pingHistory = [NSMutableArray array];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.peer.displayName;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self stopPing];
}

- (void)dealloc {
    [self stopPing];
}

- (void)startPing {
    if (self.pinging || (self.peer.ipv4.length == 0 && self.peer.ipv6.length == 0)) return;
    self.pinging = YES;
    [self sendOnePing];
    __weak typeof(self) weakSelf = self;
    self.pingTimer = [NSTimer scheduledTimerWithTimeInterval:1.2 repeats:YES block:^(NSTimer * _Nonnull t) {
        [weakSelf sendOnePing];
    }];
    [self.tableView reloadData];
}

- (void)stopPing {
    self.pinging = NO;
    [self.pingTimer invalidate];
    self.pingTimer = nil;
    [self.tableView reloadData];
}

- (void)sendOnePing {
    if (self.pingInFlight) return;
    NSString *targetIP = self.peer.ipv4.length > 0 ? self.peer.ipv4 : self.peer.ipv6;
    if (targetIP.length == 0) return;
    self.pingInFlight = YES;
    __weak typeof(self) weakSelf = self;
    [[TDLocalAPIClient shared] pingIP:targetIP completion:^(TDPingResult *result, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.pingInFlight = NO;
        TDPingResult *entry = result;
        if (!entry) {
            entry = [TDPingResult new];
            entry.ip = targetIP;
            entry.errorMessage = error.localizedDescription ?: @"error";
            entry.isTimeout = YES;
        } else if (entry.errorMessage.length == 0) {
            self.peer.active = YES;
            if (entry.endpoint.length > 0) {
                self.peer.curAddr = entry.endpoint;
            } else {
                self.peer.curAddr = @"";
                if (entry.derpRegionCode.length > 0) {
                    self.peer.relay = entry.derpRegionCode;
                }
            }
        }
        [self.pingHistory insertObject:entry atIndex:0];
        if (self.pingHistory.count > 30) {
            [self.pingHistory removeLastObject];
        }
        [self.tableView reloadData];
    }];
}

- (NSString *)pingSummaryText {
    if (self.pingHistory.count == 0) return TDLoc(@"ping.probing");
    NSInteger okCount = 0;
    double sum = 0.0, minMs = 1e9, latest = -1.0;
    for (TDPingResult *r in self.pingHistory) {
        if (r.errorMessage.length == 0) {
            okCount++;
            sum += r.latencyMs;
            if (r.latencyMs < minMs) minMs = r.latencyMs;
            if (latest < 0) latest = r.latencyMs;
        }
    }
    NSInteger total = (NSInteger)self.pingHistory.count;
    double loss = total > 0 ? (100.0 * (double)(total - okCount) / (double)total) : 0.0;
    if (okCount == 0) {
        return [NSString stringWithFormat:@"%@ %.0f%% (%ld)", TDLoc(@"ping.loss"), loss, (long)total];
    }
    return [NSString stringWithFormat:@"%@ %.1fms · %@ %.1fms · %@ %.1fms · %@ %.0f%%",
            TDLoc(@"ping.latest"), latest,
            TDLoc(@"ping.avg"), sum / (double)okCount,
            TDLoc(@"ping.min"), minMs,
            TDLoc(@"ping.loss"), loss];
}

- (NSString *)copyablePeerFieldAtTag:(NSInteger)tag {
    if (tag == 0) return self.peer.ipv4 ?: @"";
    if (tag == 1) return self.peer.ipv6 ?: @"";
    if (tag == 2) return self.peer.dnsName ?: @"";
    if (tag == 100) return [self.peer.primaryRoutes componentsJoinedByString:@", "] ?: @"";
    return @"";
}

- (void)onConnTypeInfoTapped {
    if (self.peer.isSelf) {
        [TDUI presentInfoTitle:TDLoc(@"field.home_derp") message:TDLoc(@"field.home_derp_info") from:self];
    } else {
        [TDUI presentInfoTitle:TDLoc(@"field.conn_type") message:TDLoc(@"field.conn_type_info") from:self];
    }
}

- (void)onCopyPeerField:(UIButton *)sender {
    NSString *val = [self copyablePeerFieldAtTag:sender.tag];
    if (val.length > 0) {
        [TDUI copyText:val inView:self.navigationController.view];
    }
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.peer.isSelf ? 3 : 5;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return TDLoc(@"section.peer_info");
    if (section == 1) return TDLoc(@"section.peer_conn");
    if (section == 2) return TDLoc(@"section.peer_routes");
    if (section == 3) return TDLoc(@"taildrop.section");
    return TDLoc(@"section.ping");
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 5;
    if (section == 1) return 4;
    if (section == 2) return 2;
    if (section == 3) return 2;
    if (self.pingHistory.count == 0 && !self.pinging) return 1;
    return 2 + (NSInteger)MIN(self.pingHistory.count, (NSUInteger)8);
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
        cell.detailTextLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        if (indexPath.row <= 2) {
            NSString *val = [self copyablePeerFieldAtTag:indexPath.row];
            cell.detailTextLabel.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
            cell.detailTextLabel.text = val.length > 0 ? val : @"—";
            if (indexPath.row == 0) cell.textLabel.text = TDLoc(@"field.ipv4");
            else if (indexPath.row == 1) cell.textLabel.text = TDLoc(@"field.ipv6");
            else cell.textLabel.text = TDLoc(@"field.magicdns");
            if (val.length > 0) {
                cell.accessoryView = [TDUI copyAccessoryWithTarget:self action:@selector(onCopyPeerField:) tag:indexPath.row];
            }
        } else if (indexPath.row == 3) {
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = TDLoc(@"field.os");
            cell.detailTextLabel.text = self.peer.os.length > 0 ? self.peer.os : @"—";
        } else {
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = TDLoc(@"field.owner");
            cell.detailTextLabel.text = self.peer.ownerName.length > 0 ? self.peer.ownerName : @"—";
        }
        return cell;
    }

    if (indexPath.section == 1) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        if (indexPath.row == 0) {
            if (self.peer.isSelf) {
                cell.textLabel.text = TDLoc(@"field.home_derp");
                if (self.peer.relay.length > 0) {
                    cell.detailTextLabel.text = [NSString stringWithFormat:@"DERP %@", [self.peer.relay uppercaseString]];
                    cell.detailTextLabel.textColor = [UIColor systemBlueColor];
                } else {
                    cell.detailTextLabel.text = TDLoc(@"field.none");
                }
            } else {
                cell.textLabel.text = TDLoc(@"field.conn_type");
                if (!self.peer.active) {
                    cell.detailTextLabel.text = TDLoc(@"field.idle");
                } else if (self.peer.curAddr.length > 0) {
                    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ (%@)", TDLoc(@"field.direct"), self.peer.curAddr];
                    cell.detailTextLabel.textColor = [UIColor systemGreenColor];
                } else if (self.peer.relay.length > 0) {
                    cell.detailTextLabel.text = [NSString stringWithFormat:@"DERP %@", [self.peer.relay uppercaseString]];
                    cell.detailTextLabel.textColor = [UIColor systemOrangeColor];
                } else {
                    cell.detailTextLabel.text = TDLoc(@"field.idle");
                }
            }
            UIButton *infoBtn = [UIButton buttonWithType:UIButtonTypeSystem];
            UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightRegular];
            [infoBtn setImage:[UIImage systemImageNamed:@"info.circle" withConfiguration:cfg] forState:UIControlStateNormal];
            infoBtn.tintColor = [UIColor secondaryLabelColor];
            infoBtn.frame = CGRectMake(0, 0, 28, 28);
            [infoBtn addTarget:self action:@selector(onConnTypeInfoTapped) forControlEvents:UIControlEventTouchUpInside];
            cell.accessoryView = infoBtn;
        } else if (indexPath.row == 1) {
            cell.textLabel.text = TDLoc(@"field.last_seen");
            if (self.peer.online) {
                cell.accessoryView = [TDUI statusDotViewWithText:TDLoc(@"field.online_status") color:[UIColor systemGreenColor]];
            } else {
                cell.detailTextLabel.text = [TDFormatters formatRelativeISO:self.peer.lastSeenISO];
            }
        } else if (indexPath.row == 2) {
            cell.textLabel.text = TDLoc(@"field.rx_tx");
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ / %@",
                                         [TDFormatters formatBytes:self.peer.rxBytes],
                                         [TDFormatters formatBytes:self.peer.txBytes]];
        } else {
            cell.textLabel.text = TDLoc(@"field.key_expiry");
            if (self.peer.keyExpiryISO.length == 0 || [self.peer.keyExpiryISO hasPrefix:@"0001-01-01"]) {
                cell.detailTextLabel.text = TDLoc(@"field.key_never");
            } else {
                cell.detailTextLabel.text = [TDFormatters formatRelativeISO:self.peer.keyExpiryISO];
            }
        }
        return cell;
    }

    if (indexPath.section == 2) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
        if (indexPath.row == 0) {
            cell.textLabel.text = TDLoc(@"field.routes");
            NSMutableArray *list = [self.peer.primaryRoutes mutableCopy];
            if (self.peer.exitNodeOption) [list insertObject:@"Exit Node" atIndex:0];
            if (list.count > 0) {
                cell.detailTextLabel.text = [list componentsJoinedByString:@", "];
            } else {
                cell.detailTextLabel.text = TDLoc(@"field.none");
                cell.detailTextLabel.textColor = [UIColor tertiaryLabelColor];
            }
            if (self.peer.primaryRoutes.count > 0) {
                cell.accessoryView = [TDUI copyAccessoryWithTarget:self action:@selector(onCopyPeerField:) tag:100];
            } else {
                cell.selectionStyle = UITableViewCellSelectionStyleNone;
            }
        } else {
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = TDLoc(@"field.tags");
            if (self.peer.tags.count > 0) {
                cell.detailTextLabel.text = [self.peer.tags componentsJoinedByString:@", "];
            } else {
                cell.detailTextLabel.text = TDLoc(@"field.none");
                cell.detailTextLabel.textColor = [UIColor tertiaryLabelColor];
            }
        }
        return cell;
    }

    if (indexPath.section == 3) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        if (indexPath.row == 0) {
            cell.textLabel.text = self.sendingFile ? TDLoc(@"taildrop.sending") : TDLoc(@"taildrop.send_file");
            cell.textLabel.textColor = [UIColor systemBlueColor];
            cell.imageView.image = [UIImage systemImageNamed:@"doc.badge.arrow.up"];
        } else {
            cell.textLabel.text = TDLoc(@"taildrop.send_text");
            cell.textLabel.textColor = [UIColor systemBlueColor];
            cell.imageView.image = [UIImage systemImageNamed:@"text.bubble"];
        }
        return cell;
    }

    /* Section 4: Live Disco Ping */
    if (indexPath.row == 0) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        cell.textLabel.text = self.pinging ? TDLoc(@"ping.pause") : TDLoc(@"ping.start");
        cell.textLabel.textColor = self.pinging ? [UIColor systemOrangeColor] : [UIColor systemBlueColor];
        cell.imageView.image = [UIImage systemImageNamed:self.pinging ? @"pause.circle.fill" : @"waveform.path.ecg"];
        return cell;
    }
    if (indexPath.row == 1) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.textLabel.text = [self pingSummaryText];
        cell.textLabel.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightMedium];
        cell.textLabel.numberOfLines = 0;
        return cell;
    }
    TDPingResult *r = self.pingHistory[indexPath.row - 2];
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.textLabel.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    cell.detailTextLabel.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    if (r.errorMessage.length > 0) {
        cell.textLabel.text = r.isTimeout ? TDLoc(@"ping.timeout") : r.errorMessage;
        cell.textLabel.textColor = [UIColor systemRedColor];
        cell.detailTextLabel.text = @"—";
    } else {
        NSString *via = r.endpoint.length > 0
            ? [NSString stringWithFormat:@"%@ %@", TDLoc(@"field.direct"), r.endpoint]
            : [NSString stringWithFormat:@"DERP %@", r.derpRegionCode.length > 0 ? [r.derpRegionCode uppercaseString] : @"?"];
        cell.textLabel.text = via;
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%.1f ms", r.latencyMs];
        cell.detailTextLabel.textColor = r.endpoint.length > 0 ? [UIColor systemGreenColor] : [UIColor systemOrangeColor];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0 && indexPath.row <= 2) {
        NSString *val = [self copyablePeerFieldAtTag:indexPath.row];
        if (val.length > 0) [TDUI copyText:val inView:self.navigationController.view];
    } else if (indexPath.section == 2 && indexPath.row == 0 && self.peer.primaryRoutes.count > 0) {
        [TDUI copyText:[self copyablePeerFieldAtTag:100] inView:self.navigationController.view];
    } else if (indexPath.section == 3) {
        if (self.sendingFile) return;
        if (indexPath.row == 0) [self pickFileToSend];
        else [self promptSendTextSnippet];
    } else if (indexPath.section == 4 && indexPath.row == 0) {
        if (self.pinging) [self stopPing];
        else [self startPing];
    }
}

#pragma mark - Taildrop Send (File & Text Snippet)

- (void)pickFileToSend {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeItem] asCopy:YES];
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url) return;
    [self sendLocalFileAtPath:url.path filename:url.lastPathComponent removeAfter:YES];
}

- (void)promptSendTextSnippet {
    UIViewController *sheet = [UIViewController new];
    sheet.view.backgroundColor = [UIColor systemBackgroundColor];
    sheet.title = TDLoc(@"taildrop.send_text");

    UITextView *tv = [UITextView new];
    tv.font = [UIFont systemFontOfSize:16];
    tv.layer.cornerRadius = 10;
    tv.layer.borderWidth = 0.5;
    tv.layer.borderColor = [UIColor separatorColor].CGColor;
    tv.backgroundColor = [UIColor secondarySystemBackgroundColor];
    tv.textContainerInset = UIEdgeInsetsMake(12, 10, 12, 10);
    tv.translatesAutoresizingMaskIntoConstraints = NO;
    [sheet.view addSubview:tv];

    UIButton *pasteBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *pCfg = [UIButtonConfiguration tintedButtonConfiguration];
    pCfg.title = TDLoc(@"taildrop.paste_clipboard");
    pCfg.image = [UIImage systemImageNamed:@"doc.on.clipboard"];
    pCfg.imagePadding = 6;
    pasteBtn.configuration = pCfg;
    pasteBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [sheet.view addSubview:pasteBtn];

    [NSLayoutConstraint activateConstraints:@[
        [tv.topAnchor constraintEqualToAnchor:sheet.view.safeAreaLayoutGuide.topAnchor constant:16],
        [tv.leadingAnchor constraintEqualToAnchor:sheet.view.leadingAnchor constant:16],
        [tv.trailingAnchor constraintEqualToAnchor:sheet.view.trailingAnchor constant:-16],
        [tv.heightAnchor constraintEqualToConstant:180],
        [pasteBtn.topAnchor constraintEqualToAnchor:tv.bottomAnchor constant:12],
        [pasteBtn.leadingAnchor constraintEqualToAnchor:tv.leadingAnchor],
    ]];

    [pasteBtn addAction:[UIAction actionWithHandler:^(__kindof UIAction * _Nonnull a) {
        NSString *clip = [UIPasteboard generalPasteboard].string;
        if (clip.length > 0) tv.text = clip;
    }] forControlEvents:UIControlEventTouchUpInside];

    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:sheet];
    __weak typeof(self) weakSelf = self;
    __weak UIViewController *weakNav = nav;
    sheet.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
                                                                                           target:self
                                                                                           action:@selector(dismissModalIfPresented)];
    sheet.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:TDLoc(@"taildrop.send")
                                                                               style:UIBarButtonItemStyleDone
                                                                              target:nil
                                                                              action:nil];
    sheet.navigationItem.rightBarButtonItem.primaryAction = [UIAction actionWithTitle:TDLoc(@"taildrop.send")
                                                                                image:nil
                                                                           identifier:nil
                                                                              handler:^(__kindof UIAction * _Nonnull a) {
        NSString *text = tv.text ?: @"";
        if (text.length == 0) return;
        [weakNav dismissViewControllerAnimated:YES completion:^{
            NSDateFormatter *df = [NSDateFormatter new];
            df.dateFormat = @"HHmmss";
            NSString *fname = [NSString stringWithFormat:@"snippet-%@.txt", [df stringFromDate:[NSDate date]]];
            NSString *tmpPath = [NSTemporaryDirectory() stringByAppendingPathComponent:fname];
            NSError *wErr = nil;
            [text writeToFile:tmpPath atomically:YES encoding:NSUTF8StringEncoding error:&wErr];
            if (wErr) {
                [TDUI presentError:wErr.localizedDescription from:weakSelf];
            } else {
                [weakSelf sendLocalFileAtPath:tmpPath filename:fname removeAfter:YES];
            }
        }];
    }];

    [self presentViewController:nav animated:YES completion:^{
        [tv becomeFirstResponder];
    }];
}

- (void)sendLocalFileAtPath:(NSString *)localPath filename:(NSString *)filename removeAfter:(BOOL)removeAfter {
    self.sendingFile = YES;
    [self.tableView reloadData];
    [TDUI showToast:TDLoc(@"taildrop.sending") inView:self.navigationController.view];

    __weak typeof(self) weakSelf = self;
    [[TDLocalAPIClient shared] sendFileAtPath:localPath filename:filename toPeerID:self.peer.nodeID completion:^(NSError *error) {
        if (removeAfter) {
            [[NSFileManager defaultManager] removeItemAtPath:localPath error:nil];
        }
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.sendingFile = NO;
        [self.tableView reloadData];
        if (error) {
            [TDUI presentError:error.localizedDescription from:self];
        } else {
            [TDUI showToast:[NSString stringWithFormat:@"%@: %@", TDLoc(@"taildrop.sent"), filename]
                     inView:self.navigationController.view];
        }
    }];
}

@end

#pragma mark - TDDevicesViewController

@interface TDDevicesViewController () <UISearchResultsUpdating>
@property (nonatomic, strong, nullable) TDPeer *selfPeer;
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
        } else {
            self.selfPeer = nil;
            self.allPeers = @[];
        }
        [self applyFilter];
    }];
}

- (void)applyFilter {
    NSString *q = [self.searchController.searchBar.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].lowercaseString;
    if (q.length == 0) {
        self.filteredPeers = self.allPeers;
    } else {
        NSMutableArray<TDPeer *> *out = [NSMutableArray array];
        for (TDPeer *p in self.allPeers) {
            if ([p.displayName.lowercaseString containsString:q] ||
                [p.dnsName.lowercaseString containsString:q] ||
                [p.ipv4.lowercaseString containsString:q] ||
                [p.os.lowercaseString containsString:q] ||
                [p.ownerName.lowercaseString containsString:q]) {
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

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.selfPeer ? 2 : 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (self.selfPeer && section == 0) return TDLoc(@"field.self");
    return [NSString stringWithFormat:@"%@ (%lu)", TDLoc(@"tab.devices"), (unsigned long)self.filteredPeers.count];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (self.selfPeer && section == 0) return 1;
    return (NSInteger)self.filteredPeers.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    TDPeer *peer = (self.selfPeer && indexPath.section == 0) ? self.selfPeer : self.filteredPeers[indexPath.row];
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

    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:9 weight:UIImageSymbolWeightBold];
    cell.imageView.image = [UIImage systemImageNamed:@"circle.fill" withConfiguration:cfg];
    cell.imageView.tintColor = peer.online ? [UIColor systemGreenColor] : [UIColor systemGray3Color];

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
    TDPeer *peer = (self.selfPeer && indexPath.section == 0) ? self.selfPeer : self.filteredPeers[indexPath.row];
    TDPeerDetailViewController *detail = [[TDPeerDetailViewController alloc] initWithPeer:peer];
    [self.navigationController pushViewController:detail animated:YES];
}

@end
