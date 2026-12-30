// CxBlur.h - the pause blur, following GBA4iOS: a still picture of the game and the skin, blurred once.
#import <UIKit/UIKit.h>

// Game frame (aspect-fitted on black) with the on-screen controls on top, at half resolution, then blurred and
// darkened. controls may be nil. Main thread only.
FOUNDATION_EXPORT UIImage *CxMakePauseBlur(CGSize size, UIImage *frame, float aspect, UIView *controls);
