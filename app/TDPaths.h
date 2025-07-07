#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface TDPaths : NSObject

+ (NSString *)jbroot;
+ (NSString *)socketPath;
+ (NSString *)helperPath;
+ (NSString *)daemonLogPath;
+ (NSString *)guardLogPath;
+ (NSString *)envFilePath;

@end

NS_ASSUME_NONNULL_END
