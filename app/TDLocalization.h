#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString * const TDAppVersion;
extern NSString * const TDBundledTailscaleVersion;
extern NSString * const TDSettingsDidChangeNotification;

typedef NS_ENUM(NSInteger, TDLanguageOption) {
    TDLanguageSystem = 0,
    TDLanguageZhHans = 1,
    TDLanguageEn = 2,
    TDLanguageRu = 3,
};

typedef NS_ENUM(NSInteger, TDThemeOption) {
    TDThemeSystem = 0,
    TDThemeLight = 1,
    TDThemeDark = 2,
};

@interface TDPreferences : NSObject
+ (TDLanguageOption)language;
+ (void)setLanguage:(TDLanguageOption)lang;
+ (TDThemeOption)theme;
+ (void)setTheme:(TDThemeOption)theme;
+ (UIUserInterfaceStyle)interfaceStyle;
+ (NSString *)localized:(NSString *)key;
@end

static inline NSString *TDLoc(NSString *key) {
    return [TDPreferences localized:key];
}

@interface TDUI : NSObject
+ (void)showToast:(NSString *)message inView:(UIView *)view;
+ (void)copyText:(NSString *)text inView:(UIView *)view;
+ (nullable UIImage *)qrImageForString:(NSString *)text size:(CGFloat)size;
+ (void)presentQRCodeForURL:(NSString *)urlString from:(UIViewController *)vc;
+ (NSString *)friendlyErrorMessage:(NSString *)raw;
+ (void)presentError:(NSString *)message from:(UIViewController *)vc;
+ (void)presentInfoTitle:(NSString *)title message:(NSString *)message from:(UIViewController *)vc;

/* Reusable native accessory views */
+ (UIView *)copyAccessoryWithTarget:(id)target action:(SEL)action tag:(NSInteger)tag;
+ (UIView *)externalLinkAccessory;
+ (UIView *)statusDotViewWithText:(NSString *)text color:(UIColor *)color;
+ (UIView *)pillBadgeWithText:(NSString *)text color:(UIColor *)color;
+ (UIView *)switchWithInfoAccessoryOn:(BOOL)isOn
                              enabled:(BOOL)enabled
                                  tag:(NSInteger)tag
                               target:(id)target
                         switchAction:(SEL)switchAction
                           infoAction:(SEL)infoAction;
@end

NS_ASSUME_NONNULL_END
