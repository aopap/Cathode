// CxMiniList.h - Worker 1. Titles-only game list: a 320 pt left panel.
//  - Over the running game (CxMakeMiniListVC): transparent, a tap outside calls onClose. The player slides it itself.
//  - As the library's "mini" view (libraryMode): the panel slides in from the left over the blurred, darkened suspended game
//    (or black + the skin when nothing is suspended); a tap outside slides it out and then resumes the suspended game.
#import "Cathode.h"

// Overlay for the player (v0.4 style). Add it as a child view controller over the game; it is transparent.
FOUNDATION_EXPORT UIViewController *CxMakeMiniListVC(NSString *currentKey, void (^onPick)(CxGame *g), void (^onClose)(void));

@interface CxMiniListViewController : UIViewController
@property (nonatomic, copy) NSString *currentKey;              // highlighted blue (player mode); library mode follows the session
@property (nonatomic, copy) void (^onPick)(CxGame *g);
@property (nonatomic, copy) void (^onClose)(void);             // player mode: tap on the clear area
@property (nonatomic) BOOL libraryMode;
- (void)slideOutThen:(void (^)(void))done;     // slides the panel out, then calls done
@property (nonatomic, weak) UIViewController *resumePresenter; // library mode: presenter handed to CxResumeSuspended
@property (nonatomic, copy) void (^onViewButton)(void);        // library mode: the view button (cycles list, grid, mini)
- (void)slideIn;                                               // library mode: slides the panel in from the left (once)
@end
