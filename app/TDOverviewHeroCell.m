#import "TDOverviewHeroCell.h"
#import "TDLocalization.h"
#import "TDModels.h"

@interface TDMetricColumnView : UIControl
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *valueLabel;
@property (nonatomic, strong) UIView *dotView;
- (void)configureWithTitle:(NSString *)title value:(NSString *)value dotColor:(nullable UIColor *)dotColor;
@end

@implementation TDMetricColumnView

- (instancetype)initWithTag:(NSInteger)tag {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    self.tag = tag;
    self.layer.cornerRadius = 8;

    UILabel *tLbl = [UILabel new];
    tLbl.font = [UIFont systemFontOfSize:11 weight:UIFontWeightRegular];
    tLbl.textColor = [UIColor secondaryLabelColor];
    tLbl.lineBreakMode = NSLineBreakByTruncatingTail;
    tLbl.adjustsFontSizeToFitWidth = YES;
    tLbl.minimumScaleFactor = 0.82;
    tLbl.userInteractionEnabled = NO;
    self.titleLabel = tLbl;

    UIImageSymbolConfiguration *chCfg = [UIImageSymbolConfiguration configurationWithPointSize:9 weight:UIImageSymbolWeightSemibold];
    UIImageView *chev = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:chCfg]];
    chev.tintColor = [UIColor tertiaryLabelColor];
    chev.userInteractionEnabled = NO;
    [chev setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *topRow = [[UIStackView alloc] initWithArrangedSubviews:@[tLbl, chev]];
    topRow.axis = UILayoutConstraintAxisHorizontal;
    topRow.alignment = UIStackViewAlignmentCenter;
    topRow.spacing = 2;
    topRow.userInteractionEnabled = NO;
    topRow.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:topRow];

    UIView *dot = [UIView new];
    dot.layer.cornerRadius = 3.5;
    dot.userInteractionEnabled = NO;
    dot.translatesAutoresizingMaskIntoConstraints = NO;
    dot.hidden = YES;
    self.dotView = dot;

    UILabel *vLbl = [UILabel new];
    vLbl.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    vLbl.textColor = [UIColor labelColor];
    vLbl.lineBreakMode = NSLineBreakByTruncatingTail;
    vLbl.userInteractionEnabled = NO;
    self.valueLabel = vLbl;

    UIStackView *botRow = [[UIStackView alloc] initWithArrangedSubviews:@[dot, vLbl]];
    botRow.axis = UILayoutConstraintAxisHorizontal;
    botRow.alignment = UIStackViewAlignmentCenter;
    botRow.spacing = 5;
    botRow.userInteractionEnabled = NO;
    botRow.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:botRow];

    [NSLayoutConstraint activateConstraints:@[
        [dot.widthAnchor constraintEqualToConstant:7],
        [dot.heightAnchor constraintEqualToConstant:7],
        [topRow.topAnchor constraintEqualToAnchor:self.topAnchor constant:2],
        [topRow.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
        [topRow.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.leadingAnchor constant:2],
        [topRow.trailingAnchor constraintLessThanOrEqualToAnchor:self.trailingAnchor constant:-2],
        [botRow.topAnchor constraintEqualToAnchor:topRow.bottomAnchor constant:4],
        [botRow.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
        [botRow.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.leadingAnchor constant:2],
        [botRow.trailingAnchor constraintLessThanOrEqualToAnchor:self.trailingAnchor constant:-2],
        [botRow.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-2],
    ]];
    return self;
}

- (void)configureWithTitle:(NSString *)title value:(NSString *)value dotColor:(nullable UIColor *)dotColor {
    self.titleLabel.text = title;
    self.valueLabel.text = value;
    self.dotView.hidden = (dotColor == nil);
    if (dotColor) self.dotView.backgroundColor = dotColor;
}

@end

@interface TDOverviewHeroCell ()
@property (nonatomic, strong) UIView *dotView;
@property (nonatomic, strong) UILabel *stateLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UISwitch *connectSwitch;
@property (nonatomic, strong) UIButton *startButton;
@property (nonatomic, strong) UIView *metricsContainer;
@property (nonatomic, strong) TDMetricColumnView *col0;
@property (nonatomic, strong) TDMetricColumnView *col1;
@property (nonatomic, strong) TDMetricColumnView *col2;
@end

@implementation TDOverviewHeroCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(nullable NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (!self) return nil;
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    [self setupViews];
    return self;
}

- (void)setupViews {
    UIView *cv = self.contentView;
    UIView *headerRow = [UIView new];
    headerRow.translatesAutoresizingMaskIntoConstraints = NO;

    self.dotView = [UIView new];
    self.dotView.layer.cornerRadius = 5;
    self.dotView.translatesAutoresizingMaskIntoConstraints = NO;

    self.stateLabel = [UILabel new];
    self.stateLabel.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
    self.stateLabel.translatesAutoresizingMaskIntoConstraints = NO;

    self.subtitleLabel = [UILabel new];
    self.subtitleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    self.subtitleLabel.textColor = [UIColor secondaryLabelColor];
    self.subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.hidden = YES;

    self.connectSwitch = [UISwitch new];
    [self.connectSwitch addTarget:self action:@selector(handleSwitchChanged:) forControlEvents:UIControlEventValueChanged];
    self.connectSwitch.hidden = YES;

    UIButtonConfiguration *cfg = [UIButtonConfiguration tintedButtonConfiguration];
    cfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    cfg.contentInsets = NSDirectionalEdgeInsetsMake(6, 12, 6, 12);
    self.startButton = [UIButton buttonWithConfiguration:cfg primaryAction:nil];
    [self.startButton addTarget:self action:@selector(handleStartTapped) forControlEvents:UIControlEventTouchUpInside];
    self.startButton.hidden = YES;

    UIStackView *rightStack = [[UIStackView alloc] initWithArrangedSubviews:@[self.spinner, self.connectSwitch, self.startButton]];
    rightStack.axis = UILayoutConstraintAxisHorizontal;
    rightStack.alignment = UIStackViewAlignmentCenter;
    rightStack.translatesAutoresizingMaskIntoConstraints = NO;
    [rightStack setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [rightStack setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    [headerRow addSubview:self.dotView];
    [headerRow addSubview:self.stateLabel];
    [headerRow addSubview:self.subtitleLabel];
    [headerRow addSubview:rightStack];

    [NSLayoutConstraint activateConstraints:@[
        [self.dotView.leadingAnchor constraintEqualToAnchor:headerRow.leadingAnchor],
        [self.dotView.centerYAnchor constraintEqualToAnchor:self.stateLabel.centerYAnchor],
        [self.dotView.widthAnchor constraintEqualToConstant:10],
        [self.dotView.heightAnchor constraintEqualToConstant:10],
        [self.stateLabel.topAnchor constraintEqualToAnchor:headerRow.topAnchor],
        [self.stateLabel.leadingAnchor constraintEqualToAnchor:self.dotView.trailingAnchor constant:9],
        [self.subtitleLabel.topAnchor constraintEqualToAnchor:self.stateLabel.bottomAnchor constant:3],
        [self.subtitleLabel.leadingAnchor constraintEqualToAnchor:self.dotView.leadingAnchor],
        [self.subtitleLabel.bottomAnchor constraintEqualToAnchor:headerRow.bottomAnchor],
        [rightStack.trailingAnchor constraintEqualToAnchor:headerRow.trailingAnchor],
        [rightStack.centerYAnchor constraintEqualToAnchor:self.stateLabel.bottomAnchor constant:-2],
        [self.stateLabel.trailingAnchor constraintLessThanOrEqualToAnchor:rightStack.leadingAnchor constant:-12],
        [self.subtitleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:rightStack.leadingAnchor constant:-12],
    ]];

    UIView *metricsBox = [UIView new];
    metricsBox.translatesAutoresizingMaskIntoConstraints = NO;
    self.metricsContainer = metricsBox;

    UIView *sep = [UIView new];
    sep.backgroundColor = [[UIColor separatorColor] colorWithAlphaComponent:0.4];
    sep.translatesAutoresizingMaskIntoConstraints = NO;
    [metricsBox addSubview:sep];

    self.col0 = [self makeMetricColumnWithTag:0];
    self.col1 = [self makeMetricColumnWithTag:1];
    self.col2 = [self makeMetricColumnWithTag:2];

    UIView *div1 = [UIView new];
    div1.backgroundColor = [[UIColor separatorColor] colorWithAlphaComponent:0.4];
    div1.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *div2 = [UIView new];
    div2.backgroundColor = [[UIColor separatorColor] colorWithAlphaComponent:0.4];
    div2.translatesAutoresizingMaskIntoConstraints = NO;

    UIStackView *metrics = [[UIStackView alloc] initWithArrangedSubviews:@[self.col0, div1, self.col1, div2, self.col2]];
    metrics.axis = UILayoutConstraintAxisHorizontal;
    metrics.alignment = UIStackViewAlignmentCenter;
    metrics.distribution = UIStackViewDistributionFill;
    metrics.spacing = 4;
    metrics.translatesAutoresizingMaskIntoConstraints = NO;
    [metricsBox addSubview:metrics];

    [NSLayoutConstraint activateConstraints:@[
        [sep.topAnchor constraintEqualToAnchor:metricsBox.topAnchor constant:14],
        [sep.leadingAnchor constraintEqualToAnchor:metricsBox.leadingAnchor],
        [sep.trailingAnchor constraintEqualToAnchor:metricsBox.trailingAnchor],
        [sep.heightAnchor constraintEqualToConstant:0.5],
        [metrics.topAnchor constraintEqualToAnchor:sep.bottomAnchor constant:12],
        [metrics.leadingAnchor constraintEqualToAnchor:metricsBox.leadingAnchor],
        [metrics.trailingAnchor constraintEqualToAnchor:metricsBox.trailingAnchor],
        [metrics.bottomAnchor constraintEqualToAnchor:metricsBox.bottomAnchor],
        [div1.widthAnchor constraintEqualToConstant:0.5],
        [div1.heightAnchor constraintEqualToConstant:28],
        [div2.widthAnchor constraintEqualToConstant:0.5],
        [div2.heightAnchor constraintEqualToConstant:28],
        [self.col1.widthAnchor constraintEqualToAnchor:self.col0.widthAnchor multiplier:1.35],
        [self.col2.widthAnchor constraintEqualToAnchor:self.col1.widthAnchor],
    ]];

    UIStackView *rootStack = [[UIStackView alloc] initWithArrangedSubviews:@[headerRow, metricsBox]];
    rootStack.axis = UILayoutConstraintAxisVertical;
    rootStack.spacing = 0;
    rootStack.translatesAutoresizingMaskIntoConstraints = NO;
    [cv addSubview:rootStack];

    [NSLayoutConstraint activateConstraints:@[
        [rootStack.topAnchor constraintEqualToAnchor:cv.topAnchor constant:16],
        [rootStack.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:16],
        [rootStack.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-16],
        [rootStack.bottomAnchor constraintEqualToAnchor:cv.bottomAnchor constant:-14],
    ]];
}

- (TDMetricColumnView *)makeMetricColumnWithTag:(NSInteger)tag {
    TDMetricColumnView *col = [[TDMetricColumnView alloc] initWithTag:tag];
    [col addTarget:self action:@selector(onMetricTouchDown:) forControlEvents:UIControlEventTouchDown];
    [col addTarget:self action:@selector(onMetricTouchUp:) forControlEvents:(UIControlEventTouchUpOutside | UIControlEventTouchCancel)];
    [col addTarget:self action:@selector(onMetricTappedAction:) forControlEvents:UIControlEventTouchUpInside];
    return col;
}

- (void)configureWithStatus:(nullable TDStatus *)status
                      prefs:(nullable TDPrefs *)prefs
            daemonReachable:(BOOL)daemonReachable
                    pending:(BOOL)pending
                  stateText:(NSString *)stateText
                 stateColor:(UIColor *)stateColor {
    self.dotView.backgroundColor = stateColor;
    self.stateLabel.text = stateText;

    NSString *tsVer = status.version.length > 0
        ? [status.version componentsSeparatedByString:@"-"].firstObject
        : TDBundledTailscaleVersion;
    if (daemonReachable) {
        NSString *tn = status.tailnetName.length > 0 ? status.tailnetName : @"Tailnet";
        self.subtitleLabel.text = [NSString stringWithFormat:@"%@ · v%@", tn, tsVer];
    } else {
        self.subtitleLabel.text = [NSString stringWithFormat:@"TailDesk %@ · v%@", TDAppVersion, TDBundledTailscaleVersion];
    }

    NSString *bs = status.backendState ?: @"";
    BOOL showSpinner = (pending || [bs isEqualToString:@"Starting"]);
    BOOL showSwitch = (!showSpinner && daemonReachable && ([bs isEqualToString:@"Running"] || [bs isEqualToString:@"Stopped"]));
    BOOL showStart = (!showSpinner && !daemonReachable);

    self.spinner.hidden = !showSpinner;
    if (showSpinner) [self.spinner startAnimating];
    else [self.spinner stopAnimating];

    self.connectSwitch.hidden = !showSwitch;
    if (showSwitch) self.connectSwitch.on = [bs isEqualToString:@"Running"];

    self.startButton.hidden = !showStart;
    if (showStart) {
        UIButtonConfiguration *cfg = self.startButton.configuration;
        cfg.title = TDLoc(@"action.start_daemon");
        self.startButton.configuration = cfg;
    }

    self.metricsContainer.hidden = !daemonReachable;
    if (daemonReachable) {
        NSString *onlineVal = [NSString stringWithFormat:@"%ld / %ld", (long)status.onlineCount, (long)status.totalCount];
        BOOL offering = prefs.isAdvertisingExitNode;
        BOOL usingExit = (status.activeExitNodeName.length > 0);
        [self.col0 configureWithTitle:TDLoc(@"field.online") value:onlineVal dotColor:nil];
        [self.col1 configureWithTitle:TDLoc(@"field.offer_exit_node")
                                value:offering ? TDLoc(@"state.active") : TDLoc(@"state.inactive")
                             dotColor:offering ? [UIColor systemGreenColor] : [UIColor systemGray3Color]];
        [self.col2 configureWithTitle:TDLoc(@"field.use_exit_node")
                                value:usingExit ? status.activeExitNodeName : TDLoc(@"state.unused")
                             dotColor:usingExit ? [UIColor systemBlueColor] : [UIColor systemGray3Color]];
    }
}

- (void)handleSwitchChanged:(UISwitch *)sender {
    if (self.onToggleConnect) self.onToggleConnect(sender.isOn);
}

- (void)handleStartTapped {
    if (self.onStartDaemon) self.onStartDaemon();
}

- (void)onMetricTouchDown:(UIControl *)sender {
    sender.alpha = 0.45;
}

- (void)onMetricTouchUp:(UIControl *)sender {
    [UIView animateWithDuration:0.15 animations:^{ sender.alpha = 1.0; }];
}

- (void)onMetricTappedAction:(UIControl *)sender {
    [self onMetricTouchUp:sender];
    if (self.onMetricTapped) self.onMetricTapped(sender.tag);
}

@end
