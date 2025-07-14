#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface TDCIDRInputViewController : UIViewController
@property (nonatomic, copy, nullable) void (^onAddCIDR)(NSString *cidr);
@end

NS_ASSUME_NONNULL_END
