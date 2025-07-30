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
+ (NSString *)appVersion;
+ (TDLanguageOption)language;
+ (void)setLanguage:(TDLanguageOption)lang;
+ (TDThemeOption)theme;
+ (void)setTheme:(TDThemeOption)theme;
+ (UIUserInterfaceStyle)interfaceStyle;
+ (NSString *)effectiveLangCode;
+ (NSString *)localized:(NSString *)key;
@end

NS_ASSUME_NONNULL_END
