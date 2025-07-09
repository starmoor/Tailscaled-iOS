#import "TDLogsViewController.h"
#import "TDHelperClient.h"
#import "TDLocalization.h"

typedef NS_ENUM(NSInteger, TDLogSeverity) {
    TDLogSeverityNormal = 0,
    TDLogSeveritySuccess,
    TDLogSeverityWarning,
    TDLogSeverityError,
};

@interface TDLogsViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UISegmentedControl *segment;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, copy) NSString *rawLogText;
@property (nonatomic, copy) NSArray<NSString *> *allLines;
@property (nonatomic, copy) NSArray<NSString *> *visibleLines;
@property (nonatomic, assign) BOOL wrapLines;
@property (nonatomic, assign) BOOL filterErrorsOnly;
@property (nonatomic, strong) UIBarButtonItem *filterBtn;
@end

@implementation TDLogsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    self.wrapLines = YES;
    self.filterErrorsOnly = NO;
    self.rawLogText = @"";
    self.allLines = @[];
    self.visibleLines = @[];

    self.segment = [[UISegmentedControl alloc] initWithItems:@[TDLoc(@"log.daemon"), TDLoc(@"log.guard")]];
    self.segment.selectedSegmentIndex = 0;
    [self.segment addTarget:self action:@selector(reloadLog) forControlEvents:UIControlEventValueChanged];
    self.navigationItem.titleView = self.segment;

    UIBarButtonItem *refreshBtn = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.clockwise"]
                                                                   style:UIBarButtonItemStylePlain
                                                                  target:self
                                                                  action:@selector(reloadLog)];
    UIBarButtonItem *copyBtn = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"doc.on.doc"]
                                                                style:UIBarButtonItemStylePlain
                                                               target:self
                                                               action:@selector(copyLog)];
    UIBarButtonItem *clearBtn = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"trash"]
                                                                 style:UIBarButtonItemStylePlain
                                                                target:self
                                                                action:@selector(confirmClearLog)];
    self.navigationItem.rightBarButtonItems = @[refreshBtn, copyBtn, clearBtn];

    self.filterBtn = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"line.3.horizontal.decrease.circle"]
                                                      style:UIBarButtonItemStylePlain
                                                     target:self
                                                     action:@selector(toggleFilter)];
    UIBarButtonItem *wrapBtn = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"text.justify.left"]
                                                                style:UIBarButtonItemStylePlain
                                                               target:self
                                                               action:@selector(toggleWrap)];
    self.navigationItem.leftBarButtonItems = @[self.filterBtn, wrapBtn];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 34;
    self.tableView.separatorInset = UIEdgeInsetsZero;
    self.tableView.separatorColor = [[UIColor separatorColor] colorWithAlphaComponent:0.45];
    self.tableView.tableFooterView = [UIView new];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.tableView];

    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
    ]];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onSettingsChanged)
                                                 name:TDSettingsDidChangeNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)onSettingsChanged {
    [self.segment setTitle:TDLoc(@"log.daemon") forSegmentAtIndex:0];
    [self.segment setTitle:TDLoc(@"log.guard") forSegmentAtIndex:1];
    [self.tableView reloadData];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadLog];
}

- (NSString *)currentTarget {
    return self.segment.selectedSegmentIndex == 0 ? @"daemon" : @"guard";
}

- (TDLogSeverity)severityForLine:(NSString *)line {
    NSString *low = line.lowercaseString;
    if ([low containsString:@"error"] || [low containsString:@"err="] ||
        [low containsString:@"fail"] || [low containsString:@"fatal"] ||
        [low containsString:@"eof"] || [low containsString:@"denied"] ||
        [low containsString:@"timeout"] || [low containsString:@"missing"]) {
        return TDLogSeverityError;
    }
    if ([low containsString:@"warn"] || [low containsString:@"drifted"] ||
        [low containsString:@"retry"] || [low containsString:@"ratelimit"]) {
        return TDLogSeverityWarning;
    }
    if ([low containsString:@"successful"] || [low containsString:@"restored"] ||
        [low containsString:@"add net"] || [low containsString:@"connected"] ||
        [low containsString:@"running"]) {
        return TDLogSeveritySuccess;
    }
    return TDLogSeverityNormal;
}

- (void)applyFilterAndScroll:(BOOL)scrollBottom {
    if (!self.filterErrorsOnly) {
        self.visibleLines = self.allLines;
    } else {
        NSMutableArray<NSString *> *filtered = [NSMutableArray array];
        for (NSString *line in self.allLines) {
            TDLogSeverity sev = [self severityForLine:line];
            if (sev == TDLogSeverityError || sev == TDLogSeverityWarning) {
                [filtered addObject:line];
            }
        }
        self.visibleLines = filtered;
    }
    [self.tableView reloadData];
    if (scrollBottom && self.visibleLines.count > 0) {
        NSIndexPath *last = [NSIndexPath indexPathForRow:(NSInteger)self.visibleLines.count - 1 inSection:0];
        [self.tableView scrollToRowAtIndexPath:last atScrollPosition:UITableViewScrollPositionBottom animated:NO];
    }
}

- (void)reloadLog {
    NSString *target = [self currentTarget];
    [[TDHelperClient shared] readLog:target lines:500 completion:^(NSString *content) {
        self.rawLogText = content ?: @"";
        NSMutableArray<NSString *> *lines = [NSMutableArray array];
        for (NSString *raw in [self.rawLogText componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
            if (raw.length > 0) [lines addObject:raw];
        }
        self.allLines = lines;
        [self applyFilterAndScroll:YES];
    }];
}

- (void)toggleFilter {
    self.filterErrorsOnly = !self.filterErrorsOnly;
    self.filterBtn.image = [UIImage systemImageNamed:self.filterErrorsOnly
                            ? @"line.3.horizontal.decrease.circle.fill"
                            : @"line.3.horizontal.decrease.circle"];
    self.filterBtn.tintColor = self.filterErrorsOnly ? [UIColor systemOrangeColor] : nil;
    [self applyFilterAndScroll:YES];
    [TDUI showToast:(self.filterErrorsOnly ? TDLoc(@"log.filter_err") : TDLoc(@"log.filter_all"))
             inView:self.navigationController.view];
}

- (void)toggleWrap {
    self.wrapLines = !self.wrapLines;
    [self.tableView reloadData];
    [TDUI showToast:[NSString stringWithFormat:@"%@: %@", TDLoc(@"action.wrap"), self.wrapLines ? @"ON" : @"OFF"]
             inView:self.navigationController.view];
}

- (void)copyLog {
    NSString *text = self.filterErrorsOnly ? [self.visibleLines componentsJoinedByString:@"\n"] : self.rawLogText;
    if (text.length > 0) {
        [UIPasteboard generalPasteboard].string = text;
        [TDUI showToast:TDLoc(@"toast.copied") inView:self.navigationController.view];
    }
}

- (void)confirmClearLog {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"alert.clear_log_title")
                                                                message:nil
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.clear") style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        [[TDHelperClient shared] clearLog:[self currentTarget] completion:^(BOOL ok, NSString *err) {
            if (!ok && err.length > 0) [TDUI presentError:err from:self];
            else [self reloadLog];
        }];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma mark - Styled Log Line

- (NSAttributedString *)attributedLogLine:(NSString *)line severity:(TDLogSeverity)sev {
    UIFont *font = [UIFont monospacedSystemFontOfSize:11.5 weight:UIFontWeightRegular];
    UIColor *bodyColor = [UIColor labelColor];
    if (sev == TDLogSeverityError) bodyColor = [UIColor systemRedColor];
    else if (sev == TDLogSeverityWarning) bodyColor = [UIColor systemOrangeColor];
    else if (sev == TDLogSeveritySuccess) bodyColor = [UIColor systemGreenColor];

    NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:line
                                                                             attributes:@{
        NSFontAttributeName: font,
        NSForegroundColorAttributeName: bodyColor,
    }];

    /* Dim leading timestamp (YYYY/MM/DD HH:MM:SS) or [route-guard] prefix */
    if (line.length >= 19 &&
        [line characterAtIndex:4] == '/' && [line characterAtIndex:7] == '/' &&
        [line characterAtIndex:13] == ':' && [line characterAtIndex:16] == ':') {
        [attr addAttribute:NSForegroundColorAttributeName
                     value:[UIColor secondaryLabelColor]
                     range:NSMakeRange(0, 19)];
    } else if ([line hasPrefix:@"[route-guard]"]) {
        [attr addAttribute:NSForegroundColorAttributeName
                     value:[UIColor systemTealColor]
                     range:NSMakeRange(0, 13)];
    }
    return attr;
}

#pragma mark - UITableViewDataSource & Delegate

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.visibleLines.count > 0 ? (NSInteger)self.visibleLines.count : 1;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.visibleLines.count == 0) {
        UITableViewCell *empty = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        empty.selectionStyle = UITableViewCellSelectionStyleNone;
        empty.textLabel.text = TDLoc(@"log.empty");
        empty.textLabel.textColor = [UIColor secondaryLabelColor];
        empty.textLabel.textAlignment = NSTextAlignmentCenter;
        return empty;
    }

    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"LogLineCell"];
    UILabel *lbl = nil;
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"LogLineCell"];
        lbl = [UILabel new];
        lbl.tag = 1001;
        lbl.translatesAutoresizingMaskIntoConstraints = NO;
        [cell.contentView addSubview:lbl];
        [NSLayoutConstraint activateConstraints:@[
            [lbl.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:6],
            [lbl.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-6],
            [lbl.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:12],
            [lbl.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-12],
        ]];
    } else {
        lbl = [cell.contentView viewWithTag:1001];
    }

    NSString *line = self.visibleLines[indexPath.row];
    TDLogSeverity sev = [self severityForLine:line];
    lbl.numberOfLines = self.wrapLines ? 0 : 1;
    lbl.lineBreakMode = self.wrapLines ? NSLineBreakByCharWrapping : NSLineBreakByTruncatingTail;
    lbl.attributedText = [self attributedLogLine:line severity:sev];

    /* Subtle zebra striping + severity tint so wrapped lines are clearly separated */
    if (sev == TDLogSeverityError) {
        cell.backgroundColor = [[UIColor systemRedColor] colorWithAlphaComponent:0.08];
    } else if (sev == TDLogSeverityWarning) {
        cell.backgroundColor = [[UIColor systemOrangeColor] colorWithAlphaComponent:0.08];
    } else {
        cell.backgroundColor = (indexPath.row % 2 == 0)
            ? [UIColor systemBackgroundColor]
            : [UIColor secondarySystemBackgroundColor];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row < (NSInteger)self.visibleLines.count) {
        [TDUI copyText:self.visibleLines[indexPath.row] inView:self.navigationController.view];
    }
}

@end
