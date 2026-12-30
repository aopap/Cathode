// CxPlayerViewController.h - full-screen player. Create it with CxMakePlayerVC() from Cathode.h.
// The session functions (CxSession.m) keep a suspended player alive; the extra methods below are theirs to call.
#import "Cathode.h"

@interface CxPlayerViewController : UIViewController
- (instancetype)initWithGame:(CxGame *)game resumeAuto:(BOOL)resumeAuto;
- (CxGame *)game;
- (void)resumeFromSuspend;       // dismiss what is on top (or slide the mini list out), fade the blur, resume audio / GL / emulation
- (void)endSession;              // stop the core without touching any screen (cards are saved by the engine)
- (void)handleMemoryWarning;     // only acts while suspended: frees the GL texture and video buffer
@end

// CxSession.m
FOUNDATION_EXPORT void CxSessionStore(CxPlayerViewController *player, UIImage *backdrop);   // the player is now suspended
FOUNDATION_EXPORT void CxSessionClear(CxPlayerViewController *player);                       // it is running again or was replaced

// A save state the player loads as soon as it runs (or resumes).
FOUNDATION_EXPORT NSString *CxPendingStatePath;
// Posted by Settings to start a game from the library; userInfo @{ @"game": CxGame }.
#define CxPlayGameNotification @"CxPlayGameNotification"
