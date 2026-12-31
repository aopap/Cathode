#import <UIKit/UIKit.h>
#import "Cathode.h"
#import "CxCards.h"
#import "CxControlsView.h"
#import "CxNav.h"

// A PS1 folder copied in from an older build is merged into Documents. Nothing is overwritten.
static void CxMergeFolder(NSString *from, NSString *to) {
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *n in [fm contentsOfDirectoryAtPath:from error:nil]) {
        NSString *a = [from stringByAppendingPathComponent:n], *b = [to stringByAppendingPathComponent:n];
        BOOL aDir = NO, bDir = NO;
        [fm fileExistsAtPath:a isDirectory:&aDir];
        if (![fm fileExistsAtPath:b isDirectory:&bDir]) [fm moveItemAtPath:a toPath:b error:nil];
        else if (aDir && bDir) CxMergeFolder(a, b);
    }
    if ([fm contentsOfDirectoryAtPath:from error:nil].count == 0) [fm removeItemAtPath:from error:nil];
}

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (strong, nonatomic) UIWindow *window;
@end

@implementation AppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    CxRegisterPrefDefaults();
    for (NSString *d in @[@"system", @"states", @"covers", @"cards", @"cheats", @"cache"]) CxDir(d);
    CxMergeFolder([CxRoot() stringByAppendingPathComponent:@"PS1"], CxRoot());
    CxInstallBundledSkins();   // bundled skin folders -> Documents/skins (an existing folder is never overwritten)
    CxMigrateSkinPref();       // old fight / platformer / novel values -> skin folder ids

    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:CxMakeLibraryVC()];
    nav.navigationBar.barStyle = UIBarStyleBlack;
    nav.navigationBar.translucent = NO;
    nav.navigationBar.tintColor = [UIColor whiteColor];

    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.backgroundColor = [UIColor blackColor];
    self.window.rootViewController = nav;
    [self.window makeKeyAndVisible];
    CxNavStart();
    return YES;
}
@end
