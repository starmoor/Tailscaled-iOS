#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface TDUpdateChecker : NSObject

+ (void)checkLatestTailscaleReleaseWithCurrentVersion:(NSString *)currentVersion
                                           completion:(void (^)(BOOL newer,
                                                                NSString * _Nullable latestTag,
                                                                NSString * _Nullable cleanCurrent,
                                                                NSString * _Nullable htmlURL,
                                                                NSString * _Nullable errorMessage))completion;

@end

NS_ASSUME_NONNULL_END
