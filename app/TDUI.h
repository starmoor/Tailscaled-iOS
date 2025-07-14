#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface TDUI : NSObject
+ (void)showToast:(NSString *)message inView:(UIView *)view;
+ (void)copyText:(NSString *)text inView:(UIView *)view;
+ (nullable UIImage *)qrImageForString:(NSString *)text size:(CGFloat)size;
+ (void)presentQRCodeForURL:(NSString *)urlString from:(UIViewController *)vc;
+ (NSString *)friendlyErrorMessage:(NSString *)raw;
+ (void)presentError:(NSString *)message from:(UIViewController *)vc;
+ (void)presentInfoTitle:(NSString *)title message:(NSString *)message from:(UIViewController *)vc;
+ (NSURL *)adminConsoleURLForControlURL:(nullable NSString *)controlURL path:(NSString *)path;

/* Reusable native accessory views */
+ (UIView *)copyAccessoryWithTarget:(id)target action:(SEL)action tag:(NSInteger)tag;
+ (UIView *)externalLinkAccessory;
+ (UIImageView *)statusDotViewOnline:(BOOL)online;
+ (UIActivityIndicatorView *)spinnerAccessory;
+ (UIView *)statusDotViewWithText:(NSString *)text color:(UIColor *)color;
+ (UIView *)pillBadgeWithText:(NSString *)text color:(UIColor *)color;
+ (UIView *)accessoryWithChevron:(UIView *)leadingView;
+ (UIView *)switchWithInfoAccessoryOn:(BOOL)isOn
                              enabled:(BOOL)enabled
                                  tag:(NSInteger)tag
                               target:(id)target
                         switchAction:(SEL)switchAction
                           infoAction:(SEL)infoAction;
@end

@interface UIViewController (TDModalDismiss)
- (void)dismissModalIfPresented;
@end

NS_ASSUME_NONNULL_END
