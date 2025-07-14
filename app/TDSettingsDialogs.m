#import "TDSettingsDialogs.h"
#import "TDCIDRInputViewController.h"
#import "TDLocalization.h"

@implementation TDSettingsDialogs

+ (void)configurePopover:(UIAlertController *)ac inTableVC:(UITableViewController *)vc atIndexPath:(NSIndexPath *)indexPath {
    UIPopoverPresentationController *pop = ac.popoverPresentationController;
    if (!pop) return;
    UITableViewCell *cell = [vc.tableView cellForRowAtIndexPath:indexPath];
    pop.sourceView = cell ?: vc.view;
    pop.sourceRect = cell ? cell.bounds : CGRectMake(CGRectGetMidX(vc.view.bounds), CGRectGetMidY(vc.view.bounds), 1, 1);
}

+ (void)presentHostnameEditorFrom:(UIViewController *)vc
                  currentHostname:(nullable NSString *)currentHostname
                effectiveHostname:(NSString *)effectiveHostname
                           onSave:(void (^)(NSString *hostname))onSave {
    NSString *msg = effectiveHostname.length > 0
        ? [NSString stringWithFormat:TDLoc(@"hostname.default_hint"), effectiveHostname]
        : nil;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"field.hostname") message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = currentHostname;
        tf.placeholder = effectiveHostname;
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.save") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        NSString *val = [ac.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
        if (onSave) onSave(val);
    }]];
    [vc presentViewController:ac animated:YES completion:nil];
}

+ (void)presentSubnetPickerFrom:(UIViewController *)vc
                       onAddCIDR:(void (^)(NSString *cidr))onAddCIDR {
    TDCIDRInputViewController *cidrVC = [TDCIDRInputViewController new];
    cidrVC.onAddCIDR = onAddCIDR;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:cidrVC];
    UISheetPresentationController *sheet = nav.sheetPresentationController;
    if (sheet) {
        if (@available(iOS 16.0, *)) {
            UISheetPresentationControllerDetent *compact = [UISheetPresentationControllerDetent customDetentWithIdentifier:@"cidrCompact" resolver:^CGFloat(id<UISheetPresentationControllerDetentResolutionContext> ctx) {
                return 190.0;
            }];
            sheet.detents = @[compact];
        } else {
            sheet.detents = @[UISheetPresentationControllerDetent.mediumDetent];
        }
        sheet.prefersGrabberVisible = YES;
    }
    [vc presentViewController:nav animated:YES completion:nil];
}

+ (void)presentPortEditorFrom:(UIViewController *)vc
               configuredPort:(NSInteger)configuredPort
                       onSave:(void (^)(NSInteger port))onSave {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"setting.listen_port")
                                                                message:TDLoc(@"setting.port_info")
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = configuredPort > 0 ? [NSString stringWithFormat:@"%ld", (long)configuredPort] : @"";
        tf.placeholder = @"0 / 1024-65535";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:nil]];
    __weak UIViewController *weakVC = vc;
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.save") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        UIViewController *strongVC = weakVC;
        if (!strongVC) return;
        NSString *str = [ac.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
        NSInteger port = 0;
        if (str.length > 0) {
            NSScanner *sc = [NSScanner scannerWithString:str];
            if (![sc scanInteger:&port] || !sc.isAtEnd || (port != 0 && (port < 1024 || port > 65535))) {
                [TDUI presentError:TDLoc(@"alert.invalid_port") from:strongVC];
                return;
            }
        }
        if (onSave) onSave(port);
    }]];
    [vc presentViewController:ac animated:YES completion:nil];
}

+ (void)presentRestartPromptFrom:(UIViewController *)vc
                       onRestart:(void (^)(void))onRestart {
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:TDLoc(@"toast.saved")
                                                                 message:TDLoc(@"alert.restart_needed")
                                                          preferredStyle:UIAlertControllerStyleAlert];
    [ask addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [ask addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.restart_daemon") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
        if (onRestart) onRestart();
    }]];
    [vc presentViewController:ask animated:YES completion:nil];
}

+ (void)presentConfirmFrom:(UIViewController *)vc
                     title:(NSString *)title
                   message:(nullable NSString *)message
              confirmTitle:(NSString *)confirmTitle
                 onConfirm:(void (^)(void))onConfirm {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:confirmTitle style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull a) {
        if (onConfirm) onConfirm();
    }]];
    [vc presentViewController:ac animated:YES completion:nil];
}

+ (void)presentSSHInfoFrom:(UIViewController *)vc
                controlURL:(nullable NSString *)controlURL {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"setting.ssh")
                                                                message:TDLoc(@"setting.ssh_info")
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.admin_console") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [[UIApplication sharedApplication] openURL:[TDUI adminConsoleURLForControlURL:controlURL path:@"/admin/acls"] options:@{} completionHandler:nil];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.ok") style:UIAlertActionStyleCancel handler:nil]];
    [vc presentViewController:ac animated:YES completion:nil];
}

+ (void)presentSSHEnableConfirmFrom:(UIViewController *)vc
                           onEnable:(void (^)(void))onEnable
                           onCancel:(void (^)(void))onCancel {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"setting.ssh_confirm_title")
                                                                message:TDLoc(@"setting.ssh_confirm_msg")
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        if (onCancel) onCancel();
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.enable") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        if (onEnable) onEnable();
    }]];
    [vc presentViewController:ac animated:YES completion:nil];
}

+ (void)presentPendingSubnetInfoFrom:(UIViewController *)vc
                                cidr:(NSString *)cidr
                          controlURL:(nullable NSString *)controlURL {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:cidr
                                                                message:TDLoc(@"subnet.pending_msg")
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.admin_console") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [[UIApplication sharedApplication] openURL:[TDUI adminConsoleURLForControlURL:controlURL path:@"/admin/machines"] options:@{} completionHandler:nil];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [vc presentViewController:ac animated:YES completion:nil];
}

+ (NSString *)currentLanguageTitle {
    switch ([TDPreferences language]) {
        case TDLanguageZhHans: return TDLoc(@"lang.zh");
        case TDLanguageEn: return TDLoc(@"lang.en");
        case TDLanguageRu: return TDLoc(@"lang.ru");
        default: return TDLoc(@"lang.system");
    }
}

+ (NSString *)currentThemeTitle {
    switch ([TDPreferences theme]) {
        case TDThemeLight: return TDLoc(@"theme.light");
        case TDThemeDark: return TDLoc(@"theme.dark");
        default: return TDLoc(@"theme.system");
    }
}

+ (NSString *)formattedUptime:(long)sec {
    if (sec < 60) return [NSString stringWithFormat:@"%lds", sec];
    if (sec < 3600) return [NSString stringWithFormat:@"%ldm", sec / 60];
    if (sec < 86400) return [NSString stringWithFormat:@"%ldh %ldm", sec / 3600, (sec % 3600) / 60];
    return [NSString stringWithFormat:@"%ldd %ldh", sec / 86400, (sec % 86400) / 3600];
}

+ (void)presentLanguagePickerFrom:(UITableViewController *)vc atIndexPath:(NSIndexPath *)indexPath {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"setting.language") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray<NSArray *> *items = @[
        @[TDLoc(@"lang.system"), @(TDLanguageSystem)],
        @[TDLoc(@"lang.zh"), @(TDLanguageZhHans)],
        @[TDLoc(@"lang.en"), @(TDLanguageEn)],
        @[TDLoc(@"lang.ru"), @(TDLanguageRu)],
    ];
    for (NSArray *pair in items) {
        [ac addAction:[UIAlertAction actionWithTitle:pair[0] style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
            [TDPreferences setLanguage:(TDLanguageOption)[pair[1] integerValue]];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [self configurePopover:ac inTableVC:vc atIndexPath:indexPath];
    [vc presentViewController:ac animated:YES completion:nil];
}

+ (void)presentThemePickerFrom:(UITableViewController *)vc atIndexPath:(NSIndexPath *)indexPath {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:TDLoc(@"setting.theme") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray<NSArray *> *items = @[
        @[TDLoc(@"theme.system"), @(TDThemeSystem)],
        @[TDLoc(@"theme.light"), @(TDThemeLight)],
        @[TDLoc(@"theme.dark"), @(TDThemeDark)],
    ];
    for (NSArray *pair in items) {
        [ac addAction:[UIAlertAction actionWithTitle:pair[0] style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
            [TDPreferences setTheme:(TDThemeOption)[pair[1] integerValue]];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [self configurePopover:ac inTableVC:vc atIndexPath:indexPath];
    [vc presentViewController:ac animated:YES completion:nil];
}

+ (void)presentUpdateResultFrom:(UIViewController *)vc
                          newer:(BOOL)newer
                      latestTag:(NSString *)latestTag
                   cleanCurrent:(NSString *)cleanCurrent
                        htmlURL:(nullable NSString *)htmlURL {
    NSString *msg = [NSString stringWithFormat:@"TailDesk: %@\nTailscale: v%@\nUpstream Latest: %@",
                     TDAppVersion, cleanCurrent, latestTag];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:(newer ? TDLoc(@"update.available") : TDLoc(@"update.up_to_date"))
                                                                message:msg
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"action.confirm") style:UIAlertActionStyleCancel handler:nil]];
    if (newer && htmlURL.length > 0) {
        [ac addAction:[UIAlertAction actionWithTitle:TDLoc(@"update.open_release") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
            NSURL *u = [NSURL URLWithString:htmlURL];
            if (u) [[UIApplication sharedApplication] openURL:u options:@{} completionHandler:nil];
        }]];
    }
    [vc presentViewController:ac animated:YES completion:nil];
}

@end
