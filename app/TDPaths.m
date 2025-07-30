#import "TDPaths.h"

static NSString * const kTDHelperRelPath = @"/usr/libexec/tailscale-ios/taildesk-helper";

@implementation TDPaths

+ (NSString *)normalizeRoot:(NSString *)root {
    if (root.length == 0 || [root isEqualToString:@"/"]) {
        return @"";
    }
    while ([root hasSuffix:@"/"] && root.length > 1) {
        root = [root substringToIndex:root.length - 1];
    }
    return [root isEqualToString:@"/"] ? @"" : root;
}

+ (NSString *)jbroot {
    static NSString *cached = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *bundlePath = [[[NSBundle mainBundle] bundlePath] stringByResolvingSymlinksInPath];
        /* <root>/Applications/TailDesk.app -> <root> */
        NSString *appsDir = [bundlePath stringByDeletingLastPathComponent];
        NSString *derivedRoot = nil;
        if ([[appsDir lastPathComponent] isEqualToString:@"Applications"]) {
            derivedRoot = [self normalizeRoot:[appsDir stringByDeletingLastPathComponent]];
            NSString *candidateHelper = derivedRoot.length > 0
                ? [derivedRoot stringByAppendingString:kTDHelperRelPath]
                : kTDHelperRelPath;
            if ([fm fileExistsAtPath:candidateHelper]) {
                cached = derivedRoot;
                return;
            }
        }

        /* Fallback: probe standard jailbreak roots for taildesk-helper */
        NSArray<NSString *> *fallbacks = @[@"/var/jb", @""];
        for (NSString *root in fallbacks) {
            NSString *candidateHelper = root.length > 0
                ? [root stringByAppendingString:kTDHelperRelPath]
                : kTDHelperRelPath;
            if ([fm fileExistsAtPath:candidateHelper]) {
                cached = root;
                return;
            }
        }

        cached = derivedRoot ?: @"";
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
    return [self pathUnderRoot:kTDHelperRelPath];
}

@end
