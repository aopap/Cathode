// CxOverlay.h - diagnostics (FPS, speed, resolution) and transient messages, drawn above the player.
#import "Cathode.h"

@interface CxOverlay : UIView            // transparent, never takes touches
+ (CxOverlay *)activeOverlay;            // the overlay of the open player, nil if none
- (void)start;                           // becomes the active overlay and starts the 1 s statistics timer
- (void)stop;                            // call when the player closes
- (void)showMessage:(NSString *)text;    // main thread
- (void)setFastForwardBadge:(BOOL)on;    // small ">>" badge
@end
