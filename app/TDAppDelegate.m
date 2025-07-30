#import "TDAppDelegate.h"
#import "TDDevicesViewController.h"
#import "TDLocalization.h"
#import "TDLogsViewController.h"
#import "TDOverviewViewController.h"
#import "TDSettingsViewController.h"

@interface TDAppDelegate ()
@property (nonatomic, strong) UITabBarController *tabController;
@property (nonatomic, copy) NSArray<NSArray *> *tabEntries;
@end

@implementation TDAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.overrideUserInterfaceStyle = [TDPreferences interfaceStyle];

    UINavigationController *overviewNav = [[UINavigationController alloc] initWithRootViewController:[TDOverviewViewController new]];
    UINavigationController *devicesNav = [[UINavigationController alloc] initWithRootViewController:[TDDevicesViewController new]];
    UINavigationController *settingsNav = [[UINavigationController alloc] initWithRootViewController:[TDSettingsViewController new]];
    UINavigationController *logsNav = [[UINavigationController alloc] initWithRootViewController:[TDLogsViewController new]];

    NSArray<NSArray *> *specs = @[
        @[overviewNav, @"tab.overview", @"network"],
        @[devicesNav,  @"tab.devices",  @"laptopcomputer.and.iphone"],
        @[settingsNav, @"tab.settings", @"slider.horizontal.3"],
        @[logsNav,     @"tab.logs",     @"doc.text.magnifyingglass"],
    ];

    NSMutableArray<UIViewController *> *vcs = [NSMutableArray arrayWithCapacity:specs.count];
    NSMutableArray<NSArray *> *entries = [NSMutableArray arrayWithCapacity:specs.count];
    [specs enumerateObjectsUsingBlock:^(NSArray *spec, NSUInteger idx, BOOL *stop) {
        UIViewController *vc = spec[0];
        NSString *titleKey = spec[1];
        NSString *iconName = spec[2];
        vc.tabBarItem = [[UITabBarItem alloc] initWithTitle:TDLoc(titleKey)
                                                      image:[UIImage systemImageNamed:iconName]
                                                        tag:(NSInteger)idx];
        [vcs addObject:vc];
        [entries addObject:@[vc, titleKey]];
    }];

    self.tabEntries = entries;
    self.tabController = [UITabBarController new];
    self.tabController.viewControllers = vcs;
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
    for (NSArray *entry in self.tabEntries) {
        UIViewController *vc = entry[0];
        NSString *titleKey = entry[1];
        vc.tabBarItem.title = TDLoc(titleKey);
    }
}

@end
