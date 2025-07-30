#import "TDLogsViewController.h"
#import "TDHelperClient.h"
#import "TDLocalization.h"
#import <ctype.h>

typedef NS_ENUM(NSInteger, TDLogSeverity) {
    TDLogSeverityNormal = 0,
    TDLogSeveritySuccess,
    TDLogSeverityWarning,
    TDLogSeverityError,
};

@interface TDLogEntry : NSObject
@property (nonatomic, copy) NSString *text;
@property (nonatomic, assign) TDLogSeverity severity;
@end

@implementation TDLogEntry
@end

static BOOL TDContainsNonNilErr(NSString *low) {
    NSRange searchRange = NSMakeRange(0, low.length);
    while (searchRange.location < low.length) {
        NSRange r = [low rangeOfString:@"err=" options:0 range:searchRange];
        if (r.location == NSNotFound) return NO;
        NSUInteger after = NSMaxRange(r);
        NSString *tail = [low substringFromIndex:after];
        BOOL isNil = [tail hasPrefix:@"<nil>"] ||
                     ([tail hasPrefix:@"nil"] && (tail.length == 3 || !isalnum((unsigned char)[tail characterAtIndex:3])));
        if (!isNil) return YES;
        searchRange = NSMakeRange(after, low.length - after);
    }
    return NO;
}

@interface TDLogsViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UISegmentedControl *segment;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, copy) NSString *rawLogText;
@property (nonatomic, copy) NSArray<TDLogEntry *> *allEntries;
@property (nonatomic, copy) NSArray<TDLogEntry *> *visibleEntries;
@property (nonatomic, assign) NSUInteger loadGeneration;
@property (nonatomic, assign) BOOL wrapLines;
@property (nonatomic, assign) BOOL filterErrorsOnly;
@property (nonatomic, strong) UIBarButtonItem *moreBtn;
@end

@implementation TDLogsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    self.navigationItem.title = TDLoc(@"tab.logs");
    self.wrapLines = YES;
    self.filterErrorsOnly = NO;
    self.rawLogText = @"";
    self.allEntries = @[];
    self.visibleEntries = @[];

    UIBarButtonItem *refreshBtn = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.clockwise"]
                                                                   style:UIBarButtonItemStylePlain
                                                                  target:self
                                                                  action:@selector(reloadLog)];
    self.moreBtn = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"ellipsis.circle"]
                                                     menu:[self buildActionMenu]];
    self.navigationItem.rightBarButtonItems = @[self.moreBtn, refreshBtn];

    /* Dedicated full-width header bar for the segmented control so labels never truncate */
    UIView *header = [UIView new];
    header.backgroundColor = [UIColor systemBackgroundColor];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:header];

    self.segment = [[UISegmentedControl alloc] initWithItems:@[TDLoc(@"log.daemon"), TDLoc(@"log.guard")]];
    self.segment.selectedSegmentIndex = 0;
    self.segment.translatesAutoresizingMaskIntoConstraints = NO;
    [self.segment addTarget:self action:@selector(reloadLog) forControlEvents:UIControlEventValueChanged];
    [header addSubview:self.segment];

    UIView *divider = [UIView new];
    divider.backgroundColor = [[UIColor separatorColor] colorWithAlphaComponent:0.5];
    divider.translatesAutoresizingMaskIntoConstraints = NO;
    [header addSubview:divider];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 36;
    self.tableView.separatorInset = UIEdgeInsetsZero;
    self.tableView.separatorColor = [[UIColor separatorColor] colorWithAlphaComponent:0.4];
    self.tableView.tableFooterView = [UIView new];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.tableView];

    [NSLayoutConstraint activateConstraints:@[
        [header.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [header.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [header.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],

        [self.segment.topAnchor constraintEqualToAnchor:header.topAnchor constant:8],
        [self.segment.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:16],
        [self.segment.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-16],
        [self.segment.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:-10],

        [divider.leadingAnchor constraintEqualToAnchor:header.leadingAnchor],
        [divider.trailingAnchor constraintEqualToAnchor:header.trailingAnchor],
        [divider.bottomAnchor constraintEqualToAnchor:header.bottomAnchor],
        [divider.heightAnchor constraintEqualToConstant:0.5],

        [self.tableView.topAnchor constraintEqualToAnchor:header.bottomAnchor],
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

- (UIMenu *)buildActionMenu {
    __weak typeof(self) weakSelf = self;

    UIAction *filterAct = [UIAction actionWithTitle:TDLoc(@"log.filter_err")
                                              image:[UIImage systemImageNamed:@"line.3.horizontal.decrease.circle"]
                                         identifier:nil
                                            handler:^(__kindof UIAction * _Nonnull a) {
        [weakSelf toggleFilter];
    }];
    filterAct.state = self.filterErrorsOnly ? UIMenuElementStateOn : UIMenuElementStateOff;

    UIAction *wrapAct = [UIAction actionWithTitle:TDLoc(@"action.wrap")
                                            image:[UIImage systemImageNamed:@"text.justify.left"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull a) {
        [weakSelf toggleWrap];
    }];
    wrapAct.state = self.wrapLines ? UIMenuElementStateOn : UIMenuElementStateOff;

    UIAction *copyAct = [UIAction actionWithTitle:TDLoc(@"action.copy_all")
                                            image:[UIImage systemImageNamed:@"doc.on.doc"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull a) {
        [weakSelf copyLog];
    }];

    UIAction *clearAct = [UIAction actionWithTitle:TDLoc(@"action.clear")
                                             image:[UIImage systemImageNamed:@"trash"]
                                        identifier:nil
                                           handler:^(__kindof UIAction * _Nonnull a) {
        [weakSelf confirmClearLog];
    }];
    clearAct.attributes = UIMenuElementAttributesDestructive;

    return [UIMenu menuWithTitle:@"" children:@[filterAct, wrapAct, copyAct, clearAct]];
}

- (void)onSettingsChanged {
    self.navigationItem.title = TDLoc(@"tab.logs");
    [self.segment setTitle:TDLoc(@"log.daemon") forSegmentAtIndex:0];
    [self.segment setTitle:TDLoc(@"log.guard") forSegmentAtIndex:1];
    self.moreBtn.menu = [self buildActionMenu];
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
    if ([low containsString:@"error"] || TDContainsNonNilErr(low) ||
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
        self.visibleEntries = self.allEntries;
    } else {
        NSMutableArray<TDLogEntry *> *filtered = [NSMutableArray array];
        for (TDLogEntry *entry in self.allEntries) {
            if (entry.severity == TDLogSeverityError || entry.severity == TDLogSeverityWarning) {
                [filtered addObject:entry];
            }
        }
        self.visibleEntries = filtered;
    }
    [self.tableView reloadData];
    if (scrollBottom && self.visibleEntries.count > 0) {
        NSUInteger gen = self.loadGeneration;
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self || gen != self.loadGeneration || self.visibleEntries.count == 0) return;
            [self.tableView layoutIfNeeded];
            NSIndexPath *last = [NSIndexPath indexPathForRow:(NSInteger)self.visibleEntries.count - 1 inSection:0];
            [self.tableView scrollToRowAtIndexPath:last atScrollPosition:UITableViewScrollPositionBottom animated:NO];
        });
    }
}

- (void)reloadLog {
    NSUInteger gen = ++self.loadGeneration;
    NSString *target = [self currentTarget];
    __weak typeof(self) weakSelf = self;
    [[TDHelperClient shared] readLog:target lines:500 completion:^(NSString *content) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || gen != self.loadGeneration) return;
        self.rawLogText = content ?: @"";
        NSMutableArray<TDLogEntry *> *entries = [NSMutableArray array];
        for (NSString *raw in [self.rawLogText componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
            if (raw.length == 0) continue;
            TDLogEntry *e = [TDLogEntry new];
            e.text = raw;
            e.severity = [self severityForLine:raw];
            [entries addObject:e];
        }
        self.allEntries = entries;
        [self applyFilterAndScroll:YES];
    }];
}

- (void)toggleFilter {
    self.filterErrorsOnly = !self.filterErrorsOnly;
    self.moreBtn.menu = [self buildActionMenu];
    [self applyFilterAndScroll:YES];
}

- (void)toggleWrap {
    self.wrapLines = !self.wrapLines;
    self.moreBtn.menu = [self buildActionMenu];
    [self.tableView reloadData];
}

- (void)copyLog {
    NSString *text = self.rawLogText;
    if (self.filterErrorsOnly) {
        NSMutableArray<NSString *> *lines = [NSMutableArray arrayWithCapacity:self.visibleEntries.count];
        for (TDLogEntry *e in self.visibleEntries) {
            [lines addObject:e.text];
        }
        text = [lines componentsJoinedByString:@"\n"];
    }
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
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.clear") style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        [[TDHelperClient shared] clearLog:[self currentTarget] completion:^(BOOL ok, NSString *err) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            if (!ok && err.length > 0) [TDUI presentError:err from:strongSelf];
            else [strongSelf reloadLog];
        }];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma mark - Compact Styled Log Line

- (NSAttributedString *)attributedLogLine:(NSString *)line severity:(TDLogSeverity)sev {
    UIFont *bodyFont = [UIFont monospacedSystemFontOfSize:11.5 weight:UIFontWeightRegular];
    UIFont *timeFont = [UIFont monospacedSystemFontOfSize:10.5 weight:UIFontWeightMedium];

    UIColor *bodyColor = [UIColor labelColor];
    if (sev == TDLogSeverityError) bodyColor = [UIColor systemRedColor];
    else if (sev == TDLogSeverityWarning) bodyColor = [UIColor systemOrangeColor];
    else if (sev == TDLogSeveritySuccess) bodyColor = [UIColor systemGreenColor];

    /* Show full YYYY/MM/DD HH:MM:SS when wrapping is ON; compact to HH:MM:SS when single-line */
    if (line.length >= 20 &&
        [line characterAtIndex:4] == '/' && [line characterAtIndex:7] == '/' &&
        [line characterAtIndex:13] == ':' && [line characterAtIndex:16] == ':') {
        NSString *ts = self.wrapLines
            ? [line substringWithRange:NSMakeRange(0, 19)]
            : [line substringWithRange:NSMakeRange(11, 8)];
        NSString *rest = [line substringFromIndex:19];
        NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:ts
                                                                                 attributes:@{
            NSFontAttributeName: timeFont,
            NSForegroundColorAttributeName: [UIColor secondaryLabelColor],
        }];
        NSMutableAttributedString *restAttr = [[NSMutableAttributedString alloc] initWithString:rest
                                                                                     attributes:@{
            NSFontAttributeName: bodyFont,
            NSForegroundColorAttributeName: bodyColor,
        }];
        NSRange guardRange = [rest rangeOfString:@"[route-guard]"];
        if (guardRange.location != NSNotFound) {
            [restAttr addAttribute:NSForegroundColorAttributeName
                             value:[UIColor systemTealColor]
                             range:guardRange];
        }
        [attr appendAttributedString:restAttr];
        return attr;
    }

    NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:line
                                                                             attributes:@{
        NSFontAttributeName: bodyFont,
        NSForegroundColorAttributeName: bodyColor,
    }];
    if ([line hasPrefix:@"[route-guard]"]) {
        [attr addAttribute:NSForegroundColorAttributeName
                     value:[UIColor systemTealColor]
                     range:NSMakeRange(0, 13)];
    }
    return attr;
}

#pragma mark - UITableViewDataSource & Delegate

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.visibleEntries.count > 0 ? (NSInteger)self.visibleEntries.count : 1;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.visibleEntries.count == 0) {
        UITableViewCell *empty = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        empty.selectionStyle = UITableViewCellSelectionStyleNone;
        empty.textLabel.text = TDLoc(@"log.empty");
        empty.textLabel.textColor = [UIColor secondaryLabelColor];
        empty.textLabel.textAlignment = NSTextAlignmentCenter;
        return empty;
    }

    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"LogLineCell"];
    UILabel *lbl = nil;
    UIView *bar = nil;
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"LogLineCell"];
        bar = [UIView new];
        bar.tag = 1002;
        bar.translatesAutoresizingMaskIntoConstraints = NO;
        [cell.contentView addSubview:bar];

        lbl = [UILabel new];
        lbl.tag = 1001;
        lbl.translatesAutoresizingMaskIntoConstraints = NO;
        [cell.contentView addSubview:lbl];

        [NSLayoutConstraint activateConstraints:@[
            [bar.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor],
            [bar.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor],
            [bar.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor],
            [bar.widthAnchor constraintEqualToConstant:3],

            [lbl.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:7],
            [lbl.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-7],
            [lbl.leadingAnchor constraintEqualToAnchor:bar.trailingAnchor constant:9],
            [lbl.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-12],
        ]];
    } else {
        lbl = [cell.contentView viewWithTag:1001];
        bar = [cell.contentView viewWithTag:1002];
    }

    TDLogEntry *entry = self.visibleEntries[indexPath.row];
    TDLogSeverity sev = entry.severity;
    lbl.numberOfLines = self.wrapLines ? 0 : 1;
    lbl.lineBreakMode = self.wrapLines ? NSLineBreakByCharWrapping : NSLineBreakByTruncatingTail;
    lbl.attributedText = [self attributedLogLine:entry.text severity:sev];

    if (sev == TDLogSeverityError) {
        bar.backgroundColor = [UIColor systemRedColor];
        cell.backgroundColor = [[UIColor systemRedColor] colorWithAlphaComponent:0.07];
    } else if (sev == TDLogSeverityWarning) {
        bar.backgroundColor = [UIColor systemOrangeColor];
        cell.backgroundColor = [[UIColor systemOrangeColor] colorWithAlphaComponent:0.07];
    } else if (sev == TDLogSeveritySuccess) {
        bar.backgroundColor = [UIColor systemGreenColor];
        cell.backgroundColor = (indexPath.row % 2 == 0)
            ? [UIColor systemBackgroundColor]
            : [UIColor secondarySystemBackgroundColor];
    } else {
        bar.backgroundColor = [UIColor clearColor];
        cell.backgroundColor = (indexPath.row % 2 == 0)
            ? [UIColor systemBackgroundColor]
            : [UIColor secondarySystemBackgroundColor];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row < (NSInteger)self.visibleEntries.count) {
        [TDUI copyText:self.visibleEntries[indexPath.row].text inView:self.navigationController.view];
    }
}

@end
