#import "TDUI.h"
#import "TDLocalization.h"
#import <CoreImage/CoreImage.h>

static UIViewController *TDTopPresenter(UIViewController *vc) {
    UIViewController *top = vc;
    while (top.presentedViewController && !top.presentedViewController.isBeingDismissed) {
        top = top.presentedViewController;
    }
    return top;
}

@implementation TDUI

+ (void)showToast:(NSString *)message inView:(UIView *)view {
    if (!view || message.length == 0) return;

    UIFont *font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    CGFloat maxWidth = MAX(96.0, view.bounds.size.width - 32.0);
    CGFloat horizPad = 14.0;
    CGFloat vertPad = 7.0;
    CGFloat textMaxWidth = MAX(68.0, maxWidth - horizPad * 2.0);
    CGFloat maxTextHeight = ceil(font.lineHeight * 2.0);

    CGRect textRect = [message boundingRectWithSize:CGSizeMake(textMaxWidth, CGFLOAT_MAX)
                                            options:(NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading)
                                         attributes:@{NSFontAttributeName: font}
                                            context:nil];
    CGFloat textW = MIN(textMaxWidth, ceil(textRect.size.width));
    CGFloat textH = MIN(maxTextHeight, ceil(textRect.size.height));
    CGFloat w = MIN(maxWidth, MAX(textW + horizPad * 2.0, 96.0));
    CGFloat h = MAX(textH + vertPad * 2.0, 34.0);

    UIView *container = [[UIView alloc] initWithFrame:CGRectMake((view.bounds.size.width - w) / 2.0,
                                                                 view.bounds.size.height - view.safeAreaInsets.bottom - h - 24.0,
                                                                 w, h)];
    container.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.80];
    container.layer.cornerRadius = 16.0;
    container.clipsToBounds = YES;
    container.alpha = 0.0;
    container.userInteractionEnabled = NO;
    container.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin;

    UILabel *label = [[UILabel alloc] initWithFrame:CGRectInset(container.bounds, horizPad, vertPad)];
    label.text = message;
    label.textColor = [UIColor whiteColor];
    label.font = font;
    label.textAlignment = NSTextAlignmentCenter;
    label.numberOfLines = 2;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    label.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [container addSubview:label];

    [view addSubview:container];

    [UIView animateWithDuration:0.18 animations:^{
        container.alpha = 1.0;
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.25 delay:1.4 options:0 animations:^{
            container.alpha = 0.0;
        } completion:^(BOOL done) {
            [container removeFromSuperview];
        }];
    }];
}

+ (void)copyText:(NSString *)text inView:(UIView *)view {
    if (text.length == 0) return;
    [UIPasteboard generalPasteboard].string = text;
    UISelectionFeedbackGenerator *fb = [UISelectionFeedbackGenerator new];
    [fb selectionChanged];
    [self showToast:[NSString stringWithFormat:@"%@: %@", TDLoc(@"toast.copied"), text] inView:view];
}

+ (nullable UIImage *)qrImageForString:(NSString *)text size:(CGFloat)size {
    if (text.length == 0 || size <= 0) return nil;
    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
    if (data.length == 0) return nil;
    CIFilter *filter = [CIFilter filterWithName:@"CIQRCodeGenerator"];
    if (!filter) return nil;
    [filter setValue:data forKey:@"inputMessage"];
    [filter setValue:@"M" forKey:@"inputCorrectionLevel"];
    CIImage *ciImg = filter.outputImage;
    if (!ciImg) return nil;

    CGFloat extentWidth = CGRectGetWidth(ciImg.extent);
    if (extentWidth <= 0) return nil;

    CGFloat scale = size / extentWidth;
    CIImage *scaled = [ciImg imageByApplyingTransform:CGAffineTransformMakeScale(scale, scale)];
    CIContext *ctx = [CIContext contextWithOptions:nil];
    CGImageRef cgImg = [ctx createCGImage:scaled fromRect:scaled.extent];
    if (!cgImg) return nil;
    UIImage *img = [UIImage imageWithCGImage:cgImg];
    CGImageRelease(cgImg);
    return img;
}

+ (void)presentQRCodeForURL:(NSString *)urlString from:(UIViewController *)vc {
    if (!vc) return;
    UIViewController *sheet = [UIViewController new];
    sheet.view.backgroundColor = [UIColor systemBackgroundColor];
    sheet.title = TDLoc(@"action.qr_code");

    UIImage *qr = [self qrImageForString:urlString size:240];
    UIImageView *iv = [[UIImageView alloc] initWithImage:qr];
    iv.contentMode = UIViewContentModeScaleAspectFit;
    iv.layer.magnificationFilter = kCAFilterNearest;
    iv.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *lbl = [UILabel new];
    lbl.text = urlString;
    lbl.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    lbl.textColor = [UIColor secondaryLabelColor];
    lbl.numberOfLines = 0;
    lbl.textAlignment = NSTextAlignmentCenter;
    lbl.translatesAutoresizingMaskIntoConstraints = NO;

    [sheet.view addSubview:iv];
    [sheet.view addSubview:lbl];
    [NSLayoutConstraint activateConstraints:@[
        [iv.centerXAnchor constraintEqualToAnchor:sheet.view.centerXAnchor],
        [iv.centerYAnchor constraintEqualToAnchor:sheet.view.centerYAnchor constant:-36],
        [iv.widthAnchor constraintEqualToConstant:240],
        [iv.heightAnchor constraintEqualToConstant:240],
        [lbl.topAnchor constraintEqualToAnchor:iv.bottomAnchor constant:20],
        [lbl.leadingAnchor constraintEqualToAnchor:sheet.view.leadingAnchor constant:24],
        [lbl.trailingAnchor constraintEqualToAnchor:sheet.view.trailingAnchor constant:-24],
    ]];

    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:sheet];
    sheet.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                                            target:nav
                                                                                            action:@selector(dismissModalIfPresented)];
    UIViewController *top = TDTopPresenter(vc);
    [top presentViewController:nav animated:YES completion:nil];
}

+ (NSString *)friendlyErrorMessage:(NSString *)raw {
    if (raw.length == 0) return @"";
    NSString *low = raw.lowercaseString;
    NSString *hint = nil;
    if ([low containsString:@"no such file"] || [low containsString:@"connection refused"] ||
        [low containsString:@"connect failed"] || [low containsString:@"socket"]) {
        hint = TDLoc(@"err.daemon_unreachable");
    } else if ([low containsString:@"timed out"] || [low containsString:@"timeout"]) {
        hint = TDLoc(@"err.timeout");
    } else if ([low containsString:@"cannot advertise"] && [low containsString:@"exit node"]) {
        hint = TDLoc(@"err.exit_conflict");
    } else if ([low containsString:@"not logged in"] || [low containsString:@"needslogin"]) {
        hint = TDLoc(@"err.not_logged_in");
    } else if ([low containsString:@"route-check failed"]) {
        hint = TDLoc(@"err.route_check_failed");
    }
    if (hint.length > 0) {
        return [NSString stringWithFormat:@"%@\n\n%@", hint, raw];
    }
    return raw;
}

+ (void)presentError:(NSString *)message from:(UIViewController *)vc {
    if (!vc) return;
    NSString *display = [self friendlyErrorMessage:message];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"alert.error")
                                                                message:display
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.confirm") style:UIAlertActionStyleDefault handler:nil]];
    UIViewController *top = TDTopPresenter(vc);
    [top presentViewController:ac animated:YES completion:nil];
}

+ (void)presentInfoTitle:(NSString *)title message:(NSString *)message from:(UIViewController *)vc {
    if (!vc) return;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                                message:message
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.confirm") style:UIAlertActionStyleDefault handler:nil]];
    UIViewController *top = TDTopPresenter(vc);
    [top presentViewController:ac animated:YES completion:nil];
}

+ (NSURL *)adminConsoleURLForControlURL:(nullable NSString *)controlURL path:(NSString *)path {
    NSString *base = @"https://login.tailscale.com";
    NSString *trimmed = [controlURL stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length > 0) {
        NSURLComponents *comp = [NSURLComponents componentsWithString:trimmed];
        NSString *scheme = comp.scheme.lowercaseString;
        NSString *host = comp.host.lowercaseString;
        BOOL isValidScheme = [scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"];
        BOOL isTailscaleSaaS = [host isEqualToString:@"tailscale.com"] || [host hasSuffix:@".tailscale.com"];
        if (isValidScheme && host.length > 0 && !isTailscaleSaaS) {
            if (comp.port) {
                base = [NSString stringWithFormat:@"%@://%@:%@", scheme, host, comp.port];
            } else {
                base = [NSString stringWithFormat:@"%@://%@", scheme, host];
            }
        }
    }

    NSString *normPath = path ?: @"";
    if (normPath.length > 0 && ![normPath hasPrefix:@"/"]) {
        normPath = [@"/" stringByAppendingString:normPath];
    }
    NSURL *url = [NSURL URLWithString:[base stringByAppendingString:normPath]];
    return url ?: [NSURL URLWithString:@"https://login.tailscale.com/admin/machines"];
}

+ (UIView *)copyAccessoryWithTarget:(id)target action:(SEL)action tag:(NSInteger)tag {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.tag = tag;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightMedium];
    [btn setImage:[UIImage systemImageNamed:@"doc.on.doc" withConfiguration:cfg] forState:UIControlStateNormal];
    btn.tintColor = [UIColor secondaryLabelColor];
    btn.frame = CGRectMake(0, 0, 32, 32);
    [btn addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

+ (UIView *)externalLinkAccessory {
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold];
    UIImageView *iv = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.up.right.square" withConfiguration:cfg]];
    iv.tintColor = [UIColor tertiaryLabelColor];
    iv.contentMode = UIViewContentModeScaleAspectFit;
    iv.frame = CGRectMake(0, 0, 20, 20);
    return iv;
}

+ (UIImageView *)statusDotViewOnline:(BOOL)online {
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:9 weight:UIImageSymbolWeightRegular];
    UIImageView *iv = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"circle.fill" withConfiguration:cfg]];
    iv.tintColor = online ? [UIColor systemGreenColor] : [UIColor tertiaryLabelColor];
    iv.contentMode = UIViewContentModeScaleAspectFit;
    iv.frame = CGRectMake(0, 0, 12, 12);
    return iv;
}

+ (UIActivityIndicatorView *)spinnerAccessory {
    UIActivityIndicatorView *sp = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    [sp sizeToFit];
    [sp startAnimating];
    return sp;
}

+ (UIView *)statusDotViewWithText:(NSString *)text color:(UIColor *)color {
    UIView *container = [UIView new];
    UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 8)];
    dot.backgroundColor = color;
    dot.layer.cornerRadius = 4;

    UILabel *lbl = [UILabel new];
    lbl.text = text;
    lbl.font = [UIFont systemFontOfSize:15 weight:UIFontWeightRegular];
    lbl.textColor = [UIColor secondaryLabelColor];
    [lbl sizeToFit];

    CGFloat h = MAX(20, lbl.bounds.size.height);
    dot.frame = CGRectMake(0, (h - 8) / 2.0, 8, 8);
    lbl.frame = CGRectMake(14, (h - lbl.bounds.size.height) / 2.0, lbl.bounds.size.width, lbl.bounds.size.height);
    container.frame = CGRectMake(0, 0, CGRectGetMaxX(lbl.frame), h);
    [container addSubview:dot];
    [container addSubview:lbl];
    return container;
}

+ (UIView *)pillBadgeWithText:(NSString *)text color:(UIColor *)color {
    UILabel *lbl = [UILabel new];
    lbl.text = text;
    lbl.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    lbl.textColor = color;
    lbl.backgroundColor = [color colorWithAlphaComponent:0.14];
    lbl.textAlignment = NSTextAlignmentCenter;
    lbl.layer.cornerRadius = 6;
    lbl.clipsToBounds = YES;
    CGSize sz = [lbl sizeThatFits:CGSizeMake(120, 22)];
    lbl.frame = CGRectMake(0, 0, sz.width + 12, 20);
    return lbl;
}

+ (UIView *)accessoryWithChevron:(UIView *)leadingView {
    UIImageSymbolConfiguration *chCfg = [UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold];
    UIImageView *chev = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:chCfg]];
    chev.tintColor = [UIColor tertiaryLabelColor];
    CGFloat h = MAX(CGRectGetHeight(leadingView.frame), 14.0);
    leadingView.frame = CGRectMake(0, (h - CGRectGetHeight(leadingView.frame)) / 2.0, CGRectGetWidth(leadingView.frame), CGRectGetHeight(leadingView.frame));
    chev.frame = CGRectMake(CGRectGetWidth(leadingView.frame) + 8, (h - 14.0) / 2.0, 9.0, 14.0);
    UIView *acc = [[UIView alloc] initWithFrame:CGRectMake(0, 0, CGRectGetMaxX(chev.frame), h)];
    [acc addSubview:leadingView];
    [acc addSubview:chev];
    return acc;
}

+ (UIView *)switchWithInfoAccessoryOn:(BOOL)isOn
                              enabled:(BOOL)enabled
                                  tag:(NSInteger)tag
                               target:(id)target
                         switchAction:(SEL)switchAction
                           infoAction:(SEL)infoAction {
    UIButton *infoBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    infoBtn.tag = tag;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightRegular];
    [infoBtn setImage:[UIImage systemImageNamed:@"info.circle" withConfiguration:cfg] forState:UIControlStateNormal];
    infoBtn.tintColor = [UIColor secondaryLabelColor];
    infoBtn.frame = CGRectMake(0, 0, 30, 31);
    [infoBtn addTarget:target action:infoAction forControlEvents:UIControlEventTouchUpInside];

    UISwitch *sw = [UISwitch new];
    sw.tag = tag;
    sw.on = isOn;
    sw.enabled = enabled;
    [sw addTarget:target action:switchAction forControlEvents:UIControlEventValueChanged];
    sw.frame = CGRectMake(36, 0, sw.bounds.size.width, sw.bounds.size.height);

    CGFloat h = MAX(31, sw.bounds.size.height);
    UIView *box = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 36 + sw.bounds.size.width, h)];
    infoBtn.center = CGPointMake(15, h / 2.0);
    [box addSubview:infoBtn];
    [box addSubview:sw];
    return box;
}

@end

@implementation UIViewController (TDModalDismiss)
- (void)dismissModalIfPresented {
    [self dismissViewControllerAnimated:YES completion:nil];
}
@end
