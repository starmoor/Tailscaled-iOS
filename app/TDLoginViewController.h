#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface TDLoginViewController : UITableViewController

@property (nonatomic, assign) BOOL createNewProfile;
@property (nonatomic, copy, nullable) NSString *previousProfileID;
@property (nonatomic, copy, nullable) NSString *initialAuthURL;
@property (nonatomic, copy, nullable) void (^onFinished)(BOOL loggedIn);

+ (UINavigationController *)presentFrom:(UIViewController *)presenter
                       createNewProfile:(BOOL)createNewProfile
                      previousProfileID:(nullable NSString *)previousProfileID
                         initialAuthURL:(nullable NSString *)initialAuthURL
                             onFinished:(nullable void (^)(BOOL loggedIn))onFinished;

@end

NS_ASSUME_NONNULL_END
