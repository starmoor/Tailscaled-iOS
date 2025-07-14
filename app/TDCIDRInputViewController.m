#import "TDCIDRInputViewController.h"
#import "TDLocalization.h"
#import "TDModels.h"

@interface TDNumericSegmentField : UITextField
@property (nonatomic, copy, nullable) void (^onBackspaceWhenEmpty)(void);
@end

@implementation TDNumericSegmentField
- (void)deleteBackward {
    BOOL wasEmpty = (self.text.length == 0);
    [super deleteBackward];
    if (wasEmpty && self.onBackspaceWhenEmpty) {
        self.onBackspaceWhenEmpty();
    }
}
@end

@interface TDCIDRInputViewController () <UITextFieldDelegate>
@property (nonatomic, strong) UISegmentedControl *modeSegment;
@property (nonatomic, strong) UIView *v4Container;
@property (nonatomic, strong) NSArray<TDNumericSegmentField *> *v4Fields; /* 4 octets + 1 prefix */
@property (nonatomic, strong) UITextField *v6Field;
@property (nonatomic, strong) UILabel *previewLabel;
@property (nonatomic, strong) UIBarButtonItem *addBtn;
@end

@implementation TDCIDRInputViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    self.navigationItem.title = TDLoc(@"setting.add_subnet");

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
                                                                                          target:self
                                                                                          action:@selector(onCancel)];
    self.addBtn = [[UIBarButtonItem alloc] initWithTitle:TDLoc(@"action.add")
                                                   style:UIBarButtonItemStyleDone
                                                  target:self
                                                  action:@selector(onConfirm)];
    self.addBtn.enabled = NO;
    self.navigationItem.rightBarButtonItem = self.addBtn;

    self.modeSegment = [[UISegmentedControl alloc] initWithItems:@[@"IPv4", @"IPv6"]];
    self.modeSegment.selectedSegmentIndex = 0;
    self.modeSegment.translatesAutoresizingMaskIntoConstraints = NO;
    [self.modeSegment addTarget:self action:@selector(onModeChanged) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:self.modeSegment];

    /* IPv4 fixed-dot input row: [ ] . [ ] . [ ] . [ ] / [24] */
    self.v4Container = [UIView new];
    self.v4Container.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.v4Container];

    UIStackView *row = [UIStackView new];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 4;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [self.v4Container addSubview:row];

    NSMutableArray<TDNumericSegmentField *> *fields = [NSMutableArray arrayWithCapacity:5];
    NSArray<NSString *> *placeholders = @[@"192", @"168", @"1", @"0", @"24"];
    for (NSInteger i = 0; i < 5; i++) {
        TDNumericSegmentField *tf = [TDNumericSegmentField new];
        tf.tag = i;
        tf.delegate = self;
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.textAlignment = NSTextAlignmentCenter;
        tf.font = [UIFont monospacedSystemFontOfSize:17 weight:UIFontWeightSemibold];
        tf.placeholder = placeholders[i];
        if (i == 4) tf.text = @"24";
        tf.backgroundColor = [UIColor secondarySystemBackgroundColor];
        tf.layer.cornerRadius = 10;
        tf.layer.borderWidth = 1.0;
        tf.layer.borderColor = [UIColor separatorColor].CGColor;
        tf.translatesAutoresizingMaskIntoConstraints = NO;
        [tf.heightAnchor constraintEqualToConstant:46].active = YES;
        [tf addTarget:self action:@selector(onFieldEdited:) forControlEvents:UIControlEventEditingChanged];

        __weak typeof(self) weakSelf = self;
        tf.onBackspaceWhenEmpty = ^{
            if (i > 0) {
                [weakSelf.v4Fields[i - 1] becomeFirstResponder];
            }
        };

        [fields addObject:tf];
        [row addArrangedSubview:tf];

        if (i < 3) {
            UILabel *dot = [UILabel new];
            dot.text = @".";
            dot.font = [UIFont monospacedSystemFontOfSize:20 weight:UIFontWeightBold];
            dot.textColor = [UIColor secondaryLabelColor];
            dot.textAlignment = NSTextAlignmentCenter;
            [dot setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            [row addArrangedSubview:dot];
        } else if (i == 3) {
            UILabel *slash = [UILabel new];
            slash.text = @"/";
            slash.font = [UIFont monospacedSystemFontOfSize:20 weight:UIFontWeightBold];
            slash.textColor = [UIColor secondaryLabelColor];
            slash.textAlignment = NSTextAlignmentCenter;
            [slash setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            [row addArrangedSubview:slash];
        }
    }
    self.v4Fields = fields;

    /* Equal widths for all 4 octets, slightly narrower for prefix */
    for (NSInteger i = 1; i < 4; i++) {
        [fields[i].widthAnchor constraintEqualToAnchor:fields[0].widthAnchor].active = YES;
    }
    [fields[4].widthAnchor constraintEqualToAnchor:fields[0].widthAnchor multiplier:0.82].active = YES;

    /* Common preset chips for 1-tap LAN selection */
    UILabel *presetTitle = [UILabel new];
    presetTitle.text = TDLoc(@"cidr.presets");
    presetTitle.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    presetTitle.textColor = [UIColor secondaryLabelColor];
    presetTitle.translatesAutoresizingMaskIntoConstraints = NO;
    [self.v4Container addSubview:presetTitle];

    UIStackView *presets = [UIStackView new];
    presets.axis = UILayoutConstraintAxisHorizontal;
    presets.spacing = 8;
    presets.distribution = UIStackViewDistributionFillProportionally;
    presets.translatesAutoresizingMaskIntoConstraints = NO;
    [self.v4Container addSubview:presets];

    NSArray<NSArray<NSString *> *> *presetVals = @[
        @[@"192", @"168", @"1", @"0", @"24"],
        @[@"192", @"168", @"0", @"0", @"24"],
        @[@"10", @"0", @"0", @"0", @"8"],
        @[@"172", @"16", @"0", @"0", @"12"],
    ];
    for (NSArray<NSString *> *vals in presetVals) {
        NSString *title = [NSString stringWithFormat:@"%@.%@.%@.%@/%@", vals[0], vals[1], vals[2], vals[3], vals[4]];
        UIButtonConfiguration *cfg = [UIButtonConfiguration tintedButtonConfiguration];
        cfg.title = title;
        cfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        cfg.contentInsets = NSDirectionalEdgeInsetsMake(5, 8, 5, 8);
        cfg.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *inAttr) {
            NSMutableDictionary *d = [inAttr mutableCopy];
            d[NSFontAttributeName] = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightMedium];
            return d;
        };
        __weak typeof(self) weakSelf = self;
        UIButton *chip = [UIButton buttonWithConfiguration:cfg primaryAction:[UIAction actionWithHandler:^(__kindof UIAction * _Nonnull a) {
            for (NSInteger j = 0; j < 5; j++) {
                weakSelf.v4Fields[j].text = vals[j];
            }
            [weakSelf validateState];
        }]];
        [presets addArrangedSubview:chip];
    }

    [NSLayoutConstraint activateConstraints:@[
        [row.topAnchor constraintEqualToAnchor:self.v4Container.topAnchor],
        [row.leadingAnchor constraintEqualToAnchor:self.v4Container.leadingAnchor],
        [row.trailingAnchor constraintEqualToAnchor:self.v4Container.trailingAnchor],

        [presetTitle.topAnchor constraintEqualToAnchor:row.bottomAnchor constant:16],
        [presetTitle.leadingAnchor constraintEqualToAnchor:self.v4Container.leadingAnchor constant:2],

        [presets.topAnchor constraintEqualToAnchor:presetTitle.bottomAnchor constant:8],
        [presets.leadingAnchor constraintEqualToAnchor:self.v4Container.leadingAnchor],
        [presets.trailingAnchor constraintEqualToAnchor:self.v4Container.trailingAnchor],
        [presets.bottomAnchor constraintEqualToAnchor:self.v4Container.bottomAnchor],
    ]];

    /* IPv6 text field */
    self.v6Field = [UITextField new];
    self.v6Field.hidden = YES;
    self.v6Field.placeholder = @"fd00::/8";
    self.v6Field.keyboardType = UIKeyboardTypeASCIICapable;
    self.v6Field.autocorrectionType = UITextAutocorrectionTypeNo;
    self.v6Field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.v6Field.font = [UIFont monospacedSystemFontOfSize:16 weight:UIFontWeightMedium];
    self.v6Field.backgroundColor = [UIColor secondarySystemBackgroundColor];
    self.v6Field.layer.cornerRadius = 10;
    self.v6Field.layer.borderWidth = 1.0;
    self.v6Field.layer.borderColor = [UIColor separatorColor].CGColor;
    self.v6Field.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 12, 1)];
    self.v6Field.leftViewMode = UITextFieldViewModeAlways;
    self.v6Field.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.v6Field.translatesAutoresizingMaskIntoConstraints = NO;
    [self.v6Field addTarget:self action:@selector(validateState) forControlEvents:UIControlEventEditingChanged];
    [self.view addSubview:self.v6Field];

    self.previewLabel = [UILabel new];
    self.previewLabel.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightMedium];
    self.previewLabel.textColor = [UIColor secondaryLabelColor];
    self.previewLabel.textAlignment = NSTextAlignmentCenter;
    self.previewLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.previewLabel];

    [NSLayoutConstraint activateConstraints:@[
        [self.modeSegment.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:12],
        [self.modeSegment.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [self.modeSegment.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],

        [self.v4Container.topAnchor constraintEqualToAnchor:self.modeSegment.bottomAnchor constant:20],
        [self.v4Container.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [self.v4Container.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],

        [self.v6Field.topAnchor constraintEqualToAnchor:self.modeSegment.bottomAnchor constant:20],
        [self.v6Field.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [self.v6Field.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [self.v6Field.heightAnchor constraintEqualToConstant:46],

        [self.previewLabel.topAnchor constraintEqualToAnchor:self.v4Container.bottomAnchor constant:16],
        [self.previewLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [self.previewLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
    ]];

    [self validateState];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self.v4Fields[0] becomeFirstResponder];
}

- (void)onModeChanged {
    BOOL isV4 = (self.modeSegment.selectedSegmentIndex == 0);
    self.v4Container.hidden = !isV4;
    self.v6Field.hidden = isV4;
    if (isV4) [self.v4Fields[0] becomeFirstResponder];
    else [self.v6Field becomeFirstResponder];
    [self validateState];
}

- (BOOL)textField:(UITextField *)textField shouldChangeCharactersInRange:(NSRange)range replacementString:(NSString *)string {
    if (string.length == 0) return YES;
    /* Only allow ASCII digits in IPv4 boxes */
    NSCharacterSet *nonDigits = [[NSCharacterSet decimalDigitCharacterSet] invertedSet];
    if ([string rangeOfCharacterFromSet:nonDigits].location != NSNotFound) {
        return NO;
    }
    NSString *next = [textField.text stringByReplacingCharactersInRange:range withString:string];
    NSUInteger maxLen = (textField.tag == 4) ? 2 : 3;
    return next.length <= maxLen;
}

- (void)onFieldEdited:(UITextField *)tf {
    NSInteger idx = tf.tag;
    NSString *t = tf.text ?: @"";
    if (idx < 4 && t.length > 0) {
        NSInteger val = [t integerValue];
        /* Auto-advance when 3 digits entered or 2 digits > 25 (cannot accept a 3rd digit <= 255) */
        if (t.length == 3 || (t.length == 2 && val > 25)) {
            [self.v4Fields[idx + 1] becomeFirstResponder];
        }
    }
    [self validateState];
}

- (nullable NSString *)assembledCIDR {
    if (self.modeSegment.selectedSegmentIndex == 0) {
        for (UITextField *tf in self.v4Fields) {
            if (tf.text.length == 0) return nil;
        }
        return [NSString stringWithFormat:@"%@.%@.%@.%@/%@",
                self.v4Fields[0].text,
                self.v4Fields[1].text,
                self.v4Fields[2].text,
                self.v4Fields[3].text,
                self.v4Fields[4].text];
    }
    NSString *v6 = [self.v6Field.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return v6.length > 0 ? v6 : nil;
}

- (void)validateState {
    if (self.modeSegment.selectedSegmentIndex == 0) {
        for (NSInteger i = 0; i < 5; i++) {
            UITextField *tf = self.v4Fields[i];
            if (tf.text.length == 0) {
                tf.layer.borderColor = [UIColor separatorColor].CGColor;
                continue;
            }
            NSInteger val = [tf.text integerValue];
            NSInteger maxVal = (i == 4) ? 32 : 255;
            BOOL bad = (val < 0 || val > maxVal);
            tf.layer.borderColor = bad ? [UIColor systemRedColor].CGColor : [UIColor separatorColor].CGColor;
        }
    }
    NSString *cidr = [self assembledCIDR];
    BOOL valid = (cidr.length > 0 && [TDFormatters isValidCIDR:cidr]);
    self.addBtn.enabled = valid;
    if (valid) {
        self.previewLabel.text = cidr;
        self.previewLabel.textColor = [UIColor systemGreenColor];
    } else if (cidr.length > 0) {
        self.previewLabel.text = TDLoc(@"alert.invalid_cidr");
        self.previewLabel.textColor = [UIColor systemRedColor];
    } else {
        self.previewLabel.text = @"";
    }
}

- (void)onCancel {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)onConfirm {
    NSString *cidr = [self assembledCIDR];
    if (!cidr || ![TDFormatters isValidCIDR:cidr]) return;
    void (^cb)(NSString *) = self.onAddCIDR;
    [self dismissViewControllerAnimated:YES completion:^{
        if (cb) cb(cidr);
    }];
}

@end
