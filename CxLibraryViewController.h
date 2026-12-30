// CxLibraryViewController.h - Worker 1. Root screen. Create the root one with CxMakeLibraryVC() (declared in Cathode.h).
#import <UIKit/UIKit.h>
#import "Cathode.h"

// The Resume State / Resume Game, Fresh Boot, Cancel prompt, also used by the mini list over the paused game.
FOUNDATION_EXPORT void CxPresentLaunchPrompt(UIViewController *from, CxGame *g, NSString *resumeTitle, void (^onResume)(void), void (^onFresh)(void));

@interface CxLibraryViewController : UIViewController
- (instancetype)initWithFolder:(NSString *)absoluteFolderOrNil;   // nil = Documents/PS1
@end

// A ready-made navigation controller around a new library screen, themed. Use it when presenting the library on top of
// the suspended player (list and grid views); the app's root does the same.
FOUNDATION_EXPORT UINavigationController *CxMakeLibraryNavigation(void);
