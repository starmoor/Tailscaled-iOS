#import "TDPreferences.h"
#import "TDLocalization.h"

NSString * const TDAppVersion = @"0.2.0";
NSString * const TDBundledTailscaleVersion = @"1.106.5";
NSString * const TDSettingsDidChangeNotification = @"TDSettingsDidChangeNotification";

static NSString * const kLangKey = @"TDLanguageOption";
static NSString * const kThemeKey = @"TDThemeOption";

@implementation TDPreferences

+ (NSString *)appVersion {
    NSString *ver = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    return ([ver isKindOfClass:[NSString class]] && ver.length > 0) ? ver : TDAppVersion;
}

+ (TDLanguageOption)language {
    return (TDLanguageOption)[[NSUserDefaults standardUserDefaults] integerForKey:kLangKey];
}

+ (void)setLanguage:(TDLanguageOption)lang {
    [[NSUserDefaults standardUserDefaults] setInteger:lang forKey:kLangKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:TDSettingsDidChangeNotification object:nil];
}

+ (TDThemeOption)theme {
    return (TDThemeOption)[[NSUserDefaults standardUserDefaults] integerForKey:kThemeKey];
}

+ (void)setTheme:(TDThemeOption)theme {
    [[NSUserDefaults standardUserDefaults] setInteger:theme forKey:kThemeKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:TDSettingsDidChangeNotification object:nil];
}

+ (UIUserInterfaceStyle)interfaceStyle {
    switch ([self theme]) {
        case TDThemeLight: return UIUserInterfaceStyleLight;
        case TDThemeDark: return UIUserInterfaceStyleDark;
        default: return UIUserInterfaceStyleUnspecified;
    }
}

+ (NSString *)effectiveLangCode {
    switch ([self language]) {
        case TDLanguageZhHans: return @"zh";
        case TDLanguageEn: return @"en";
        case TDLanguageRu: return @"ru";
        case TDLanguageSystem:
        default: {
            NSString *preferred = [[NSLocale preferredLanguages] firstObject] ?: @"en";
            if ([preferred hasPrefix:@"zh"]) return @"zh";
            if ([preferred hasPrefix:@"ru"]) return @"ru";
            return @"en";
        }
    }
}

+ (NSString *)localized:(NSString *)key {
    return TDLoc(key);
}

@end
