#import <UIKit/UIKit.h>

@class TDStatus;
@class TDPrefs;

NS_ASSUME_NONNULL_BEGIN

@interface TDOverviewHeroCell : UITableViewCell

@property (nonatomic, copy, nullable) void (^onToggleConnect)(BOOL isOn);
@property (nonatomic, copy, nullable) void (^onStartDaemon)(void);
@property (nonatomic, copy, nullable) void (^onMetricTapped)(NSInteger index);

- (void)configureWithStatus:(nullable TDStatus *)status
                      prefs:(nullable TDPrefs *)prefs
            daemonReachable:(BOOL)daemonReachable
                    pending:(BOOL)pending
                  stateText:(NSString *)stateText
                 stateColor:(UIColor *)stateColor;

@end

NS_ASSUME_NONNULL_END
