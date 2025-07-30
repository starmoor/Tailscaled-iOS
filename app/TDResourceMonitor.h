#import <UIKit/UIKit.h>

@class TDDaemonInfo;

NS_ASSUME_NONNULL_BEGIN

@interface TDResourceMonitor : NSObject

@property (nonatomic, assign, readonly) unsigned long long tailscaledMemBytes;
@property (nonatomic, assign, readonly) unsigned long long guardMemBytes;
@property (nonatomic, assign, readonly) unsigned long long appMemBytes;
@property (nonatomic, assign, readonly) double tsCpuPct;
@property (nonatomic, assign, readonly) double guardCpuPct;
@property (nonatomic, assign, readonly) double appCpuPct;
@property (nonatomic, assign, readonly) BOOL hasCpuSample;

- (void)updateWithDaemonInfo:(TDDaemonInfo *)info;

@end

@interface TDResourceMonitorCell : UITableViewCell

- (void)configureWithMonitor:(TDResourceMonitor *)monitor;

@end

NS_ASSUME_NONNULL_END
