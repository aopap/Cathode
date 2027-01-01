// CxNav.h - controller and keyboard navigation of the app's own screens (not of the game).
// It works on whatever view controller is in front: it moves a focus ring between controls and list items.
#import <UIKit/UIKit.h>
#import <GameController/GameController.h>

void CxNavStart(void);
BOOL CxNavKey(int hidCode, BOOL down);       // YES = used for navigation: do not pass it to the game pads
void CxNavTouched(void);                     // a finger was used: hide the ring
BOOL CxNavPause(GCController *controller);   // the Pause button. NO = a game is being played and should get it

// Optional methods a view (focus item) or a view controller implements when the generic behaviour is not enough.
// Each BOOL one returns NO for "do the generic thing".
@interface NSObject (CxNav)
- (BOOL)cxNavFocusable;                      // views
- (BOOL)cxNavActivate;                       // views
- (BOOL)cxNavAdjust:(int)step;               // views: left / right, -1 or +1
- (BOOL)cxNavDelete:(UIView *)focused;       // views and view controllers
- (BOOL)cxNavOptions:(UIView *)focused;      // views and view controllers
- (BOOL)cxNavBack;                           // view controllers
- (void)cxNavSearch;                         // view controllers
@end
