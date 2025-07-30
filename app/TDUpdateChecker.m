#import "TDUpdateChecker.h"

@implementation TDUpdateChecker

+ (void)checkLatestTailscaleReleaseWithCurrentVersion:(NSString *)currentVersion
                                           completion:(void (^)(BOOL newer,
                                                                NSString * _Nullable latestTag,
                                                                NSString * _Nullable cleanCurrent,
                                                                NSString * _Nullable htmlURL,
                                                                NSString * _Nullable errorMessage))completion {
    NSURL *url = [NSURL URLWithString:@"https://api.github.com/repos/tailscale/tailscale/releases/latest"];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url
                                                       cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                   timeoutInterval:10];
    [req setValue:@"TailDesk-iOS" forHTTPHeaderField:@"User-Agent"];

    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        void (^finish)(BOOL, NSString *, NSString *, NSString *, NSString *) = ^(BOOL newer, NSString *tag, NSString *cur, NSString *html, NSString *errMsg) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(newer, tag, cur, html, errMsg);
            });
        };

        if (err || !data) {
            finish(NO, nil, nil, nil, err.localizedDescription ?: @"Network error");
            return;
        }

        if ([resp isKindOfClass:[NSHTTPURLResponse class]]) {
            NSInteger status = ((NSHTTPURLResponse *)resp).statusCode;
            if (status != 200) {
                NSString *msg = (status == 403)
                    ? @"GitHub API rate limit exceeded (HTTP 403)"
                    : [NSString stringWithFormat:@"GitHub API error (HTTP %ld)", (long)status];
                finish(NO, nil, nil, nil, msg);
                return;
            }
        }

        id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        NSDictionary *obj = [parsed isKindOfClass:[NSDictionary class]] ? (NSDictionary *)parsed : nil;
        NSString *tag = [obj[@"tag_name"] isKindOfClass:[NSString class]] ? obj[@"tag_name"] : @"";
        NSString *htmlURL = [obj[@"html_url"] isKindOfClass:[NSString class]]
            ? obj[@"html_url"]
            : @"https://github.com/tailscale/tailscale/releases";
        if (tag.length == 0) {
            finish(NO, nil, nil, nil, @"Failed to parse release info");
            return;
        }

        NSString *cleanLatest = [tag hasPrefix:@"v"] ? [tag substringFromIndex:1] : tag;
        NSString *cur = currentVersion ?: @"";
        NSString *cleanCur = [cur hasPrefix:@"v"] ? [cur substringFromIndex:1] : cur;
        BOOL newer = ([cleanLatest compare:cleanCur options:NSNumericSearch] == NSOrderedDescending);
        finish(newer, tag, cleanCur, htmlURL, nil);
    }] resume];
}

@end
