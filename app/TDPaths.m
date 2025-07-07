#import "TDPaths.h"

@implementation TDPaths

+ (NSString *)jbroot {
    static NSString *cached = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *bundlePath = [[NSBundle mainBundle] bundlePath];
        /* <root>/Applications/TailDesk.app -> <root> */
        NSString *appsDir = [bundlePath stringByDeletingLastPathComponent];
        NSString *root = [appsDir stringByDeletingLastPathComponent];
        if (root.length == 0 || [root isEqualToString:@"/"]) {
            cached = @"";
        } else {
            while ([root hasSuffix:@"/"] && root.length > 1) {
                root = [root substringToIndex:root.length - 1];
            }
            cached = [root isEqualToString:@"/"] ? @"" : root;
        }
    });
    return cached;
}

+ (NSString *)pathUnderRoot:(NSString *)rel {
    NSString *root = [self jbroot];
    if (root.length == 0) {
        return rel;
    }
    return [root stringByAppendingString:rel];
}

+ (NSString *)socketPath {
    return [self pathUnderRoot:@"/var/run/tailscaled.sock"];
}

+ (NSString *)helperPath {
    return [self pathUnderRoot:@"/usr/libexec/tailscale-ios/taildesk-helper"];
}

+ (NSString *)daemonLogPath {
    return [self pathUnderRoot:@"/var/log/tailscale-ios.log"];
}

+ (NSString *)guardLogPath {
    return [self pathUnderRoot:@"/var/log/tailscale-route-guard.log"];
}

+ (NSString *)envFilePath {
    return [self pathUnderRoot:@"/etc/tailscale-ios.env"];
}

@end
