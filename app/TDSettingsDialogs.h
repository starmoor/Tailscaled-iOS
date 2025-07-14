#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface TDSettingsDialogs : NSObject

+ (void)presentHostnameEditorFrom:(UIViewController *)vc
                  currentHostname:(nullable NSString *)currentHostname
                effectiveHostname:(NSString *)effectiveHostname
                           onSave:(void (^)(NSString *hostname))onSave;

+ (void)presentSubnetPickerFrom:(UIViewController *)vc
                       onAddCIDR:(void (^)(NSString *cidr))onAddCIDR;

+ (void)presentPortEditorFrom:(UIViewController *)vc
               configuredPort:(NSInteger)configuredPort
                       onSave:(void (^)(NSInteger port))onSave;

+ (void)presentRestartPromptFrom:(UIViewController *)vc
                       onRestart:(void (^)(void))onRestart;

+ (void)presentConfirmFrom:(UIViewController *)vc
                     title:(NSString *)title
                   message:(nullable NSString *)message
              confirmTitle:(NSString *)confirmTitle
                 onConfirm:(void (^)(void))onConfirm;

+ (void)presentSSHInfoFrom:(UIViewController *)vc
                controlURL:(nullable NSString *)controlURL;

+ (void)presentSSHEnableConfirmFrom:(UIViewController *)vc
                           onEnable:(void (^)(void))onEnable
                           onCancel:(void (^)(void))onCancel;

+ (void)presentPendingSubnetInfoFrom:(UIViewController *)vc
                                cidr:(NSString *)cidr
                          controlURL:(nullable NSString *)controlURL;

+ (NSString *)currentLanguageTitle;
+ (NSString *)currentThemeTitle;
+ (NSString *)formattedUptime:(long)sec;

+ (void)presentLanguagePickerFrom:(UITableViewController *)vc
                      atIndexPath:(NSIndexPath *)indexPath;

+ (void)presentThemePickerFrom:(UITableViewController *)vc
                   atIndexPath:(NSIndexPath *)indexPath;

+ (void)presentUpdateResultFrom:(UIViewController *)vc
                          newer:(BOOL)newer
                      latestTag:(NSString *)latestTag
                   cleanCurrent:(NSString *)cleanCurrent
                        htmlURL:(nullable NSString *)htmlURL;

@end

NS_ASSUME_NONNULL_END
