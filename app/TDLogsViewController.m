#import "TDLogsViewController.h"
#import "TDHelperClient.h"
#import "TDLocalization.h"

@interface TDLogsViewController ()
@property (nonatomic, strong) UISegmentedControl *segment;
@property (nonatomic, strong) UITextView *textView;
@property (nonatomic, assign) BOOL wrapLines;
@end

@implementation TDLogsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    self.wrapLines = YES;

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

    UIBarButtonItem *wrapBtn = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"text.justify.left"]
                                                                style:UIBarButtonItemStylePlain
                                                               target:self
                                                               action:@selector(toggleWrap)];
    self.navigationItem.leftBarButtonItem = wrapBtn;

    self.textView = [UITextView new];
    self.textView.editable = NO;
    self.textView.selectable = YES;
    self.textView.font = [UIFont monospacedSystemFontOfSize:11.5 weight:UIFontWeightRegular];
    self.textView.backgroundColor = [UIColor secondarySystemBackgroundColor];
    self.textView.textColor = [UIColor labelColor];
    self.textView.textContainerInset = UIEdgeInsetsMake(10, 10, 10, 10);
    self.textView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.textView];

    [NSLayoutConstraint activateConstraints:@[
        [self.textView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.textView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.textView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.textView.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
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
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadLog];
}

- (NSString *)currentTarget {
    return self.segment.selectedSegmentIndex == 0 ? @"daemon" : @"guard";
}

- (void)reloadLog {
    NSString *target = [self currentTarget];
    [[TDHelperClient shared] readLog:target lines:500 completion:^(NSString *content) {
        if (content.length == 0) {
            self.textView.text = TDLoc(@"log.empty");
        } else {
            self.textView.text = content;
            NSRange bottom = NSMakeRange(content.length > 0 ? content.length - 1 : 0, 1);
            [self.textView scrollRangeToVisible:bottom];
        }
    }];
}

- (void)toggleWrap {
    self.wrapLines = !self.wrapLines;
    self.textView.textContainer.lineBreakMode = self.wrapLines ? NSLineBreakByCharWrapping : NSLineBreakByClipping;
    self.textView.textContainer.widthTracksTextView = self.wrapLines;
    if (!self.wrapLines) {
        self.textView.textContainer.size = CGSizeMake(4000, CGFLOAT_MAX);
    }
    [self.textView setNeedsLayout];
    [TDUI showToast:[NSString stringWithFormat:@"%@: %@", TDLoc(@"action.wrap"), self.wrapLines ? @"ON" : @"OFF"]
             inView:self.navigationController.view];
}

- (void)copyLog {
    if (self.textView.text.length > 0) {
        [UIPasteboard generalPasteboard].string = self.textView.text;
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

@end
