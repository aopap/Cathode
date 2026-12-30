// CxSession.m - the suspended game ("Show Game List"). Main thread only.
// The player (CxPlayerViewController) pauses itself, keeps the core loaded and dismisses; this file keeps it alive
// so that Resume Game just presents it again.
#import "CxPlayerViewController.h"
#import "CxEngine.h"

static CxPlayerViewController *gPlayer;   // suspended player, nil when none
static UIImage *gBackdrop;

static void CxSessionChanged(void) {
    [[NSNotificationCenter defaultCenter] postNotificationName:CxSessionDidChangeNotification object:nil];
}

@interface CxSessionObserver : NSObject
@end
@implementation CxSessionObserver
- (void)memoryWarning:(NSNotification *)n {
    [gPlayer handleMemoryWarning];            // texture and video buffer only; the session is never ended by a warning
}
@end

void CxSessionStore(CxPlayerViewController *player, UIImage *backdrop) {
    static CxSessionObserver *obs; static dispatch_once_t once;
    dispatch_once(&once, ^{
        obs = [CxSessionObserver new];
        [[NSNotificationCenter defaultCenter] addObserver:obs selector:@selector(memoryWarning:)
                                                     name:UIApplicationDidReceiveMemoryWarningNotification object:nil];
    });
    gPlayer = player; gBackdrop = backdrop;
    CxSessionChanged();
}
void CxSessionClear(CxPlayerViewController *player) {
    if (gPlayer != player) return;
    gPlayer = nil; gBackdrop = nil;
    CxSessionChanged();
}

CxGame *CxSuspendedGame(void) { return gPlayer ? [gPlayer game] : nil; }
UIImage *CxSuspendedBackdrop(void) { return gPlayer ? gBackdrop : nil; }

// The player was never dismissed, so the presenter argument is not needed: whatever is shown on top of the
// player (library views, Settings, the mini list) is removed and the blur fades out.
void CxResumeSuspended(UIViewController *presenter) {
    CxPlayerViewController *p = gPlayer;
    if (!p) return;
    gPlayer = nil; gBackdrop = nil;            // it is running again, not suspended
    CxSessionChanged();
    [p resumeFromSuspend];
}

void CxEndSuspended(void) {
    CxPlayerViewController *p = gPlayer;
    if (!p) return;
    gPlayer = nil; gBackdrop = nil;
    [p endSession];
    CxSessionChanged();
}
