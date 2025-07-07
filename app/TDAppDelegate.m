#import "TDAppDelegate.h"
#import "TDDevicesViewController.h"
#import "TDLocalization.h"
#import "TDLogsViewController.h"
#import "TDOverviewViewController.h"
#import "TDSettingsViewController.h"

@interface TDAppDelegate ()
@property (nonatomic, strong) UITabBarController *tabController;
@end

@implementation TDAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.overrideUserInterfaceStyle = [TDPreferences interfaceStyle];

    UINavigationController *overviewNav = [[UINavigationController alloc] initWithRootViewController:[TDOverviewViewController new]];
    UINavigationController *devicesNav = [[UINavigationController alloc] initWithRootViewController:[TDDevicesViewController new]];
    UINavigationController *settingsNav = [[UINavigationController alloc] initWithRootViewController:[TDSettingsViewController new]];
    UINavigationController *logsNav = [[UINavigationController alloc] initWithRootViewController:[TDLogsViewController new]];

    overviewNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:TDLoc(@"tab.overview")
                                                           image:[UIImage systemImageNamed:@"network"]
                                                             tag:0];
    devicesNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:TDLoc(@"tab.devices")
                                                          image:[UIImage systemImageNamed:@"laptopcomputer.and.iphone"]
                                                            tag:1];
    settingsNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:TDLoc(@"tab.settings")
                                                           image:[UIImage systemImageNamed:@"slider.horizontal.3"]
                                                             tag:2];
    logsNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:TDLoc(@"tab.logs")
                                                       image:[UIImage systemImageNamed:@"doc.text.magnifyingglass"]
                                                         tag:3];

    self.tabController = [UITabBarController new];
    self.tabController.viewControllers = @[overviewNav, devicesNav, settingsNav, logsNav];
    self.window.rootViewController = self.tabController;
    [self.window makeKeyAndVisible];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onSettingsChanged)
                                                 name:TDSettingsDidChangeNotification
                                               object:nil];
    return YES;
}

- (void)onSettingsChanged {
    self.window.overrideUserInterfaceStyle = [TDPreferences interfaceStyle];
    NSArray<UIViewController *> *vcs = self.tabController.viewControllers;
    if (vcs.count == 4) {
        vcs[0].tabBarItem.title = TDLoc(@"tab.overview");
        vcs[1].tabBarItem.title = TDLoc(@"tab.devices");
        vcs[2].tabBarItem.title = TDLoc(@"tab.settings");
        vcs[3].tabBarItem.title = TDLoc(@"tab.logs");
    }
}

@end
