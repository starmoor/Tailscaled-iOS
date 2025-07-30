#import "TDTaildropViewController.h"
#import "TDLocalAPIClient.h"
#import "TDLocalization.h"
#import "TDModels.h"

@interface TDTaildropViewController ()
@property (nonatomic, copy) NSArray<TDWaitingFile *> *files;
@property (nonatomic, assign) BOOL busy;
@end

@implementation TDTaildropViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = TDLoc(@"taildrop.title");
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.files = @[];

    NSString *inboxDir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"taildrop-inbox"];
    [[NSFileManager defaultManager] removeItemAtPath:inboxDir error:nil];

    UIRefreshControl *rc = [UIRefreshControl new];
    [rc addTarget:self action:@selector(refreshFiles) forControlEvents:UIControlEventValueChanged];
    self.refreshControl = rc;

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.clockwise"]
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(refreshFiles)];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshFiles];
}

- (void)refreshFiles {
    __weak typeof(self) weakSelf = self;
    [[TDLocalAPIClient shared] fetchWaitingFiles:^(NSArray<TDWaitingFile *> *files, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        [self.refreshControl endRefreshing];
        if (error) {
            [TDUI presentError:error.localizedDescription from:self];
            return;
        }
        self.files = files ?: @[];
        [self.tableView reloadData];
    }];
}

- (BOOL)isPreviewableTextFile:(TDWaitingFile *)file {
    if (file.size > 64 * 1024) return NO;
    NSString *ext = file.name.pathExtension.lowercaseString;
    static NSSet<NSString *> *textExts = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        textExts = [NSSet setWithArray:@[@"txt", @"md", @"json", @"log", @"yaml", @"yml", @"conf", @"ini", @"sh", @"py", @"csv", @"xml", @"url"]];
    });
    return [textExts containsObject:ext];
}

- (NSString *)iconNameForFilename:(NSString *)name {
    NSString *ext = name.pathExtension.lowercaseString;
    static NSSet<NSString *> *imgExts = nil;
    static NSSet<NSString *> *vidExts = nil;
    static NSSet<NSString *> *audExts = nil;
    static NSSet<NSString *> *arcExts = nil;
    static NSSet<NSString *> *txtExts = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        imgExts = [NSSet setWithArray:@[@"jpg", @"jpeg", @"png", @"heic", @"gif", @"webp"]];
        vidExts = [NSSet setWithArray:@[@"mp4", @"mov", @"mkv", @"m4v"]];
        audExts = [NSSet setWithArray:@[@"mp3", @"m4a", @"wav", @"flac"]];
        arcExts = [NSSet setWithArray:@[@"zip", @"tar", @"gz", @"7z", @"rar"]];
        txtExts = [NSSet setWithArray:@[@"txt", @"md", @"json", @"log", @"yaml", @"yml"]];
    });
    if ([imgExts containsObject:ext]) return @"photo";
    if ([vidExts containsObject:ext]) return @"film";
    if ([audExts containsObject:ext]) return @"waveform";
    if ([arcExts containsObject:ext]) return @"doc.zipper";
    if ([ext isEqualToString:@"pdf"]) return @"doc.richtext";
    if ([txtExts containsObject:ext]) return @"doc.text";
    return @"doc";
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.files.count > 0 ? (NSInteger)self.files.count : 1;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.files.count == 0) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.textLabel.text = TDLoc(@"taildrop.empty");
        cell.textLabel.textColor = [UIColor secondaryLabelColor];
        cell.textLabel.font = [UIFont systemFontOfSize:14];
        cell.textLabel.numberOfLines = 0;
        cell.textLabel.textAlignment = NSTextAlignmentCenter;
        return cell;
    }

    TDWaitingFile *f = self.files[indexPath.row];
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"TaildropFileCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"TaildropFileCell"];
    }
    cell.textLabel.text = f.name;
    cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    cell.textLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    cell.detailTextLabel.text = [TDFormatters formatBytes:f.size];
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.imageView.image = [UIImage systemImageNamed:[self iconNameForFilename:f.name]];
    cell.imageView.tintColor = [UIColor systemBlueColor];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    return self.files.count > 0;
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.busy || editingStyle != UITableViewCellEditingStyleDelete || indexPath.row >= (NSInteger)self.files.count) return;
    TDWaitingFile *f = self.files[indexPath.row];
    self.busy = YES;
    __weak typeof(self) weakSelf = self;
    [[TDLocalAPIClient shared] deleteWaitingFile:f.name completion:^(NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.busy = NO;
        if (error) [TDUI presentError:error.localizedDescription from:self];
        else [self refreshFiles];
    }];
}

#pragma mark - Open / Preview / Share

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.busy || self.files.count == 0 || indexPath.row >= (NSInteger)self.files.count) return;

    TDWaitingFile *f = self.files[indexPath.row];
    self.busy = YES;
    [TDUI showToast:TDLoc(@"taildrop.downloading") inView:self.navigationController.view];

    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"taildrop-inbox"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *safeBase = [f.name.lastPathComponent stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (safeBase.length == 0 || [safeBase isEqualToString:@"."] || [safeBase isEqualToString:@".."] || [safeBase containsString:@"/"]) {
        safeBase = [NSString stringWithFormat:@"taildrop-%@.bin", [NSUUID UUID].UUIDString];
    }
    NSString *destPath = [dir stringByAppendingPathComponent:safeBase];
    [[NSFileManager defaultManager] removeItemAtPath:destPath error:nil];

    __weak typeof(self) weakSelf = self;
    [[TDLocalAPIClient shared] downloadWaitingFile:f.name toPath:destPath completion:^(NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.busy = NO;
        if (error) {
            [[NSFileManager defaultManager] removeItemAtPath:destPath error:nil];
            [TDUI presentError:error.localizedDescription from:self];
            return;
        }
        NSURL *fileURL = [NSURL fileURLWithPath:destPath];
        if ([self isPreviewableTextFile:f]) {
            NSString *text = [NSString stringWithContentsOfFile:destPath encoding:NSUTF8StringEncoding error:nil];
            if (text != nil) {
                [self presentTextPreview:text title:f.name fileURL:fileURL];
                return;
            }
        }
        [self presentShareSheetForURL:fileURL sourceIndexPath:indexPath];
    }];
}

- (void)presentShareSheetForURL:(NSURL *)fileURL sourceIndexPath:(nullable NSIndexPath *)indexPath {
    UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:@[fileURL] applicationActivities:nil];
    avc.completionWithItemsHandler = ^(UIActivityType _Nullable activityType, BOOL completed, NSArray * _Nullable returnedItems, NSError * _Nullable activityError) {
        [[NSFileManager defaultManager] removeItemAtURL:fileURL error:nil];
    };
    if (indexPath) {
        UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:indexPath];
        avc.popoverPresentationController.sourceView = cell ?: self.view;
        avc.popoverPresentationController.sourceRect = cell ? cell.bounds : self.view.bounds;
    } else {
        avc.popoverPresentationController.sourceView = self.view;
    }
    [self presentViewController:avc animated:YES completion:nil];
}

- (void)presentTextPreview:(NSString *)text title:(NSString *)title fileURL:(NSURL *)fileURL {
    UIViewController *sheet = [UIViewController new];
    sheet.view.backgroundColor = [UIColor systemBackgroundColor];
    sheet.title = title;

    UITextView *tv = [UITextView new];
    tv.text = text;
    tv.editable = NO;
    tv.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightRegular];
    tv.textContainerInset = UIEdgeInsetsMake(16, 14, 16, 14);
    tv.translatesAutoresizingMaskIntoConstraints = NO;
    [sheet.view addSubview:tv];

    UIButton *copyBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *copyCfg = [UIButtonConfiguration filledButtonConfiguration];
    copyCfg.title = TDLoc(@"taildrop.copy_text");
    copyCfg.image = [UIImage systemImageNamed:@"doc.on.doc"];
    copyCfg.imagePadding = 6;
    copyBtn.configuration = copyCfg;
    copyBtn.translatesAutoresizingMaskIntoConstraints = NO;

    UIButton *shareBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *shareCfg = [UIButtonConfiguration tintedButtonConfiguration];
    shareCfg.title = TDLoc(@"taildrop.share_save");
    shareCfg.image = [UIImage systemImageNamed:@"square.and.arrow.up"];
    shareCfg.imagePadding = 6;
    shareBtn.configuration = shareCfg;
    shareBtn.translatesAutoresizingMaskIntoConstraints = NO;

    UIStackView *bar = [[UIStackView alloc] initWithArrangedSubviews:@[copyBtn, shareBtn]];
    bar.axis = UILayoutConstraintAxisHorizontal;
    bar.distribution = UIStackViewDistributionFillEqually;
    bar.spacing = 12;
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    [sheet.view addSubview:bar];

    [NSLayoutConstraint activateConstraints:@[
        [tv.topAnchor constraintEqualToAnchor:sheet.view.safeAreaLayoutGuide.topAnchor],
        [tv.leadingAnchor constraintEqualToAnchor:sheet.view.leadingAnchor],
        [tv.trailingAnchor constraintEqualToAnchor:sheet.view.trailingAnchor],
        [tv.bottomAnchor constraintEqualToAnchor:bar.topAnchor constant:-12],
        [bar.leadingAnchor constraintEqualToAnchor:sheet.view.leadingAnchor constant:16],
        [bar.trailingAnchor constraintEqualToAnchor:sheet.view.trailingAnchor constant:-16],
        [bar.bottomAnchor constraintEqualToAnchor:sheet.view.safeAreaLayoutGuide.bottomAnchor constant:-12],
        [bar.heightAnchor constraintEqualToConstant:44],
    ]];

    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:sheet];
    __weak UIViewController *weakNav = nav;
    [copyBtn addAction:[UIAction actionWithHandler:^(__kindof UIAction * _Nonnull action) {
        [UIPasteboard generalPasteboard].string = text;
        UISelectionFeedbackGenerator *fb = [UISelectionFeedbackGenerator new];
        [fb selectionChanged];
        [TDUI showToast:TDLoc(@"toast.copied") inView:weakNav.view];
    }] forControlEvents:UIControlEventTouchUpInside];

    __weak UIButton *weakShareBtn = shareBtn;
    [shareBtn addAction:[UIAction actionWithHandler:^(__kindof UIAction * _Nonnull action) {
        UIButton *btn = weakShareBtn;
        UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:@[fileURL] applicationActivities:nil];
        avc.popoverPresentationController.sourceView = btn ?: weakNav.view;
        avc.popoverPresentationController.sourceRect = btn ? btn.bounds : weakNav.view.bounds;
        [weakNav presentViewController:avc animated:YES completion:nil];
    }] forControlEvents:UIControlEventTouchUpInside];

    sheet.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                                            target:self
                                                                                            action:@selector(dismissModalIfPresented)];
    [self presentViewController:nav animated:YES completion:nil];
}

@end
