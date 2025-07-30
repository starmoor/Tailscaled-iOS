#import "TDCIDRInputViewController.h"
#import "TDLocalization.h"
#import "TDModels.h"
#import <arpa/inet.h>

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

@interface TDCIDRInputViewController () <UITextFieldDelegate> {
    NSUInteger _prevV4Lengths[5];
}
@property (nonatomic, strong) UISegmentedControl *modeSegment;
@property (nonatomic, strong) UIView *v4Pill;
@property (nonatomic, strong) NSArray<TDNumericSegmentField *> *v4Fields; /* 4 octets + 1 prefix */
@property (nonatomic, strong) UITextField *v6Field;
@property (nonatomic, strong) UILabel *hintLabel;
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

    /* Single sleek unified IPv4 CIDR input bar: [ 192 . 168 . 1 . 0 / 24 ] */
    self.v4Pill = [UIView new];
    self.v4Pill.backgroundColor = [UIColor secondarySystemBackgroundColor];
    self.v4Pill.layer.cornerRadius = 10;
    self.v4Pill.layer.borderWidth = 0.75;
    self.v4Pill.layer.borderColor = [UIColor separatorColor].CGColor;
    self.v4Pill.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.v4Pill];

    UIStackView *row = [UIStackView new];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 2;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [self.v4Pill addSubview:row];

    NSMutableArray<TDNumericSegmentField *> *fields = [NSMutableArray arrayWithCapacity:5];
    NSArray<NSString *> *placeholders = @[@"192", @"168", @"1", @"0", @"24"];
    for (NSInteger i = 0; i < 5; i++) {
        TDNumericSegmentField *tf = [TDNumericSegmentField new];
        tf.tag = i;
        tf.delegate = self;
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.textAlignment = NSTextAlignmentCenter;
        tf.font = [UIFont monospacedSystemFontOfSize:16 weight:UIFontWeightMedium];
        tf.placeholder = placeholders[i];
        if (i == 4) {
            tf.text = @"24";
            _prevV4Lengths[i] = 2;
        } else {
            _prevV4Lengths[i] = 0;
        }
        tf.translatesAutoresizingMaskIntoConstraints = NO;
        [tf.heightAnchor constraintEqualToConstant:40].active = YES;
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
            dot.font = [UIFont monospacedSystemFontOfSize:17 weight:UIFontWeightSemibold];
            dot.textColor = [UIColor tertiaryLabelColor];
            [dot setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            [row addArrangedSubview:dot];
        } else if (i == 3) {
            UILabel *slash = [UILabel new];
            slash.text = @"/";
            slash.font = [UIFont monospacedSystemFontOfSize:17 weight:UIFontWeightSemibold];
            slash.textColor = [UIColor tertiaryLabelColor];
            [slash setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            [row addArrangedSubview:slash];
        }
    }
    self.v4Fields = fields;

    for (NSInteger i = 1; i < 4; i++) {
        [fields[i].widthAnchor constraintEqualToAnchor:fields[0].widthAnchor].active = YES;
    }
    [fields[4].widthAnchor constraintEqualToAnchor:fields[0].widthAnchor multiplier:0.75].active = YES;

    [NSLayoutConstraint activateConstraints:@[
        [row.topAnchor constraintEqualToAnchor:self.v4Pill.topAnchor constant:2],
        [row.bottomAnchor constraintEqualToAnchor:self.v4Pill.bottomAnchor constant:-2],
        [row.leadingAnchor constraintEqualToAnchor:self.v4Pill.leadingAnchor constant:8],
        [row.trailingAnchor constraintEqualToAnchor:self.v4Pill.trailingAnchor constant:-8],
    ]];

    /* IPv6 text field */
    self.v6Field = [UITextField new];
    self.v6Field.hidden = YES;
    self.v6Field.placeholder = @"fd00::/8";
    self.v6Field.keyboardType = UIKeyboardTypeASCIICapable;
    self.v6Field.autocorrectionType = UITextAutocorrectionTypeNo;
    self.v6Field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.v6Field.font = [UIFont monospacedSystemFontOfSize:15 weight:UIFontWeightMedium];
    self.v6Field.backgroundColor = [UIColor secondarySystemBackgroundColor];
    self.v6Field.layer.cornerRadius = 10;
    self.v6Field.layer.borderWidth = 0.75;
    self.v6Field.layer.borderColor = [UIColor separatorColor].CGColor;
    self.v6Field.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 12, 1)];
    self.v6Field.leftViewMode = UITextFieldViewModeAlways;
    self.v6Field.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.v6Field.translatesAutoresizingMaskIntoConstraints = NO;
    [self.v6Field addTarget:self action:@selector(validateState) forControlEvents:UIControlEventEditingChanged];
    [self.view addSubview:self.v6Field];

    self.hintLabel = [UILabel new];
    self.hintLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
    self.hintLabel.textColor = [UIColor secondaryLabelColor];
    self.hintLabel.textAlignment = NSTextAlignmentCenter;
    self.hintLabel.numberOfLines = 0;
    self.hintLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.hintLabel];

    [NSLayoutConstraint activateConstraints:@[
        [self.modeSegment.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:10],
        [self.modeSegment.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [self.modeSegment.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],

        [self.v4Pill.topAnchor constraintEqualToAnchor:self.modeSegment.bottomAnchor constant:14],
        [self.v4Pill.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [self.v4Pill.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],

        [self.v6Field.topAnchor constraintEqualToAnchor:self.modeSegment.bottomAnchor constant:14],
        [self.v6Field.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [self.v6Field.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [self.v6Field.heightAnchor constraintEqualToConstant:44],

        [self.hintLabel.topAnchor constraintEqualToAnchor:self.v4Pill.bottomAnchor constant:10],
        [self.hintLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [self.hintLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
    ]];

    [self validateState];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.modeSegment.selectedSegmentIndex == 0) {
        [self.v4Fields[0] becomeFirstResponder];
    } else {
        [self.v6Field becomeFirstResponder];
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self validateState];
    }
}

- (void)onModeChanged {
    BOOL isV4 = (self.modeSegment.selectedSegmentIndex == 0);
    self.v4Pill.hidden = !isV4;
    self.v6Field.hidden = isV4;
    if (isV4) [self.v4Fields[0] becomeFirstResponder];
    else [self.v6Field becomeFirstResponder];
    [self validateState];
}

- (BOOL)textField:(UITextField *)textField shouldChangeCharactersInRange:(NSRange)range replacementString:(NSString *)string {
    if (string.length == 0) return YES;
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
    NSUInteger prevLen = (idx >= 0 && idx < 5) ? _prevV4Lengths[idx] : 0;
    BOOL inserted = (t.length > prevLen);
    if (idx >= 0 && idx < 5) {
        _prevV4Lengths[idx] = t.length;
    }

    if (inserted && idx < 4 && t.length > 0) {
        NSInteger val = [t integerValue];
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

- (BOOL)isDefaultRouteCIDR:(NSString *)cidr {
    NSArray<NSString *> *parts = [cidr componentsSeparatedByString:@"/"];
    if (parts.count != 2 || ![parts[1] isEqualToString:@"0"]) return NO;
    NSString *ip = parts[0];
    struct in_addr a4;
    if (inet_pton(AF_INET, ip.UTF8String, &a4) == 1) {
        return a4.s_addr == 0;
    }
    struct in6_addr a6;
    if (inet_pton(AF_INET6, ip.UTF8String, &a6) == 1) {
        return IN6_IS_ADDR_UNSPECIFIED(&a6) != 0;
    }
    return NO;
}

- (void)validateState {
    BOOL isV4 = (self.modeSegment.selectedSegmentIndex == 0);
    BOOL anyFieldBad = NO;
    if (isV4) {
        for (NSInteger i = 0; i < 5; i++) {
            UITextField *tf = self.v4Fields[i];
            NSString *t = tf.text ?: @"";
            if (t.length == 0) {
                tf.textColor = [UIColor labelColor];
                continue;
            }
            BOOL leadingZero = (t.length > 1 && [t characterAtIndex:0] == '0');
            NSInteger val = [t integerValue];
            NSInteger maxVal = (i == 4) ? 32 : 255;
            BOOL bad = leadingZero || (val < 0 || val > maxVal);
            tf.textColor = bad ? [UIColor systemRedColor] : [UIColor labelColor];
            if (bad) anyFieldBad = YES;
        }
    }

    NSString *cidr = [self assembledCIDR];
    BOOL formatValid = (cidr.length > 0 && [TDFormatters isValidCIDR:cidr]);
    BOOL isDefaultRoute = (formatValid && [self isDefaultRouteCIDR:cidr]);
    BOOL valid = (formatValid && !isDefaultRoute);
    self.addBtn.enabled = valid;

    BOOL v4ShowError = isV4 && (anyFieldBad || (cidr.length > 0 && !valid));
    BOOL v6ShowError = !isV4 && (cidr.length > 0 && !valid);
    self.v4Pill.layer.borderColor = v4ShowError ? [UIColor systemRedColor].CGColor : [UIColor separatorColor].CGColor;
    self.v6Field.layer.borderColor = v6ShowError ? [UIColor systemRedColor].CGColor : [UIColor separatorColor].CGColor;

    if (isDefaultRoute) {
        self.hintLabel.text = TDLoc(@"cidr.exit_node_hint");
        self.hintLabel.textColor = [UIColor systemOrangeColor];
    } else if (anyFieldBad || (cidr.length > 0 && !valid)) {
        self.hintLabel.text = TDLoc(@"alert.invalid_cidr");
        self.hintLabel.textColor = [UIColor systemRedColor];
    } else {
        self.hintLabel.text = @"";
    }
}

- (void)onCancel {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)onConfirm {
    NSString *cidr = [self assembledCIDR];
    if (!cidr || ![TDFormatters isValidCIDR:cidr] || [self isDefaultRouteCIDR:cidr]) return;
    void (^cb)(NSString *) = self.onAddCIDR;
    [self dismissViewControllerAnimated:YES completion:^{
        if (cb) cb(cidr);
    }];
}

@end
