// CxPlayerViewController.m - GL video, controls, menu, mini game list, state saving, shutdown.
#import "CxPlayerViewController.h"
#import "CxEngine.h"
#import "CxHW.h"
#import "CxStates.h"
#import "CxPlayerMenu.h"
#import "CxOverlay.h"
#import "CxControlsView.h"
#import "CxMiniList.h"
#import "CxBlur.h"
#import "CxSettingsViewController.h"
#import "CxLibraryViewController.h"
#import <GLKit/GLKit.h>
#include <unistd.h>

UIViewController *CxMakePlayerVC(CxGame *gameOrNil, BOOL resumeAuto) {
    if (CxSuspendedGame()) CxEndSuspended();      // one core only: a still-suspended game is ended first
    CxPlayerViewController *vc = [[CxPlayerViewController alloc] initWithGame:gameOrNil resumeAuto:resumeAuto];
    vc.modalPresentationStyle = UIModalPresentationFullScreen;
    return vc;
}

@interface CxPlayerViewController () <GLKViewDelegate, CxPlayerMenuDelegate, CxStatePickerActions>
@end

NSString *CxPendingStatePath;

@implementation CxPlayerViewController {
    CxGame *_game; BOOL _resume;
    BOOL _started, _stopped, _menuOpen, _suspended, _resuming, _bgPaused, _playTimed, _savedIdle;
    __weak UIViewController *_rootPresenter;           // whoever presented the player first: Exit Game dismisses from there
    UIViewController *_miniVC;                         // mini game list overlay while suspended
    CxEngine *_eng;
    GLKView *_gl; EAGLContext *_ctx; CADisplayLink *_link;
    GLuint _prog, _tex; unsigned _tw, _th;
    CxControlsView *_controls; CxOverlay *_overlay;
    CxPlayerMenuView *_menu; UIImageView *_shade;      // _shade = the blurred still of game + skin
    BOOL _opacityHeld;
    volatile bool _running, _threadDone, _pauseReq, _paused;
}

- (instancetype)initWithGame:(CxGame *)gameOrNil resumeAuto:(BOOL)resumeAuto {
    self = [super initWithNibName:nil bundle:nil];
    if (!self) return nil;
    _game = gameOrNil;
    _resume = resumeAuto;
    _eng = [CxEngine shared];
    _threadDone = true;
    return self;
}
- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_link invalidate];
    [_overlay stop];
}

- (BOOL)prefersStatusBarHidden { return !_suspended; }       // visible while the game is paused behind the list
- (UIStatusBarStyle)preferredStatusBarStyle { return CxIsLight() ? UIStatusBarStyleDefault : UIStatusBarStyleLightContent; }
- (BOOL)shouldAutorotate { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskAll; }
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self fitMenu];
}
- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
}

#pragma mark View setup

- (GLuint)compile:(GLenum)type src:(const char *)src {
    GLuint s = glCreateShader(type); glShaderSource(s, 1, &src, NULL); glCompileShader(s); return s;
}

- (void)makeTexture {
    glGenTextures(1, &_tex); glBindTexture(GL_TEXTURE_2D, _tex);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    _tw = _th = 0;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];

    _ctx = [[EAGLContext alloc] initWithAPI:kEAGLRenderingAPIOpenGLES2 sharegroup:CxHWShareGroup()];
    _gl = [[GLKView alloc] initWithFrame:self.view.bounds context:_ctx];
    _gl.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _gl.delegate = self; _gl.enableSetNeedsDisplay = NO;
    [self.view addSubview:_gl];
    [EAGLContext setCurrentContext:_ctx];

    GLuint vs = [self compile:GL_VERTEX_SHADER src:
        "attribute vec4 a; varying vec2 t; void main(){ gl_Position=vec4(a.xy,0.0,1.0); t=a.zw; }"];
    GLuint fs = [self compile:GL_FRAGMENT_SHADER src:
        "precision mediump float; varying vec2 t; uniform sampler2D s; void main(){ gl_FragColor=vec4(texture2D(s,t).rgb,1.0); }"];
    _prog = glCreateProgram(); glAttachShader(_prog, vs); glAttachShader(_prog, fs);
    glBindAttribLocation(_prog, 0, "a"); glLinkProgram(_prog);
    [self makeTexture];

    _controls = [[CxControlsView alloc] initWithFrame:self.view.bounds];
    _controls.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_controls];

    _overlay = [[CxOverlay alloc] initWithFrame:self.view.bounds];
    [self.view addSubview:_overlay];

}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_started) return;
    _started = YES;
    _rootPresenter = self.presentingViewController;
    [self startEmulator];
}

#pragma mark Start / switch

- (void)failWithMessage:(NSString *)msg {
    [_overlay stop];
    [UIApplication sharedApplication].idleTimerDisabled = _savedIdle;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Can't start" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        [self dismissViewControllerAnimated:YES completion:nil];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)startEmulator {
    [_overlay start];   // before the engine starts, so its messages have somewhere to go
    _savedIdle = [UIApplication sharedApplication].idleTimerDisabled;
    [UIApplication sharedApplication].idleTimerDisabled = YES;
    if (![self bootCurrentGameResume:_resume]) return;

    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick)];
    [_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(willResign:) name:UIApplicationWillResignActiveNotification object:nil];
    [nc addObserver:self selector:@selector(didBecomeActive:) name:UIApplicationDidBecomeActiveNotification object:nil];
    [nc addObserver:self selector:@selector(prefsChanged:) name:CxPrefsDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(menuRequested:) name:CxControlsMenuRequestNotification object:nil];
}

// Loads _game into the engine and starts the emulation thread. Returns NO (after showing an alert) on failure.
- (BOOL)bootCurrentGameResume:(BOOL)resume {
    NSString *err = [_eng startGame:_game];
    if (err) { [self failWithMessage:err]; return NO; }
    if (resume) {    // one frame first so the core is fully initialised, then restore
        [_eng runFrame];
        NSDictionary *a = [CxStates latestAutoStateForKey:_game.key];
        if (a) [_eng loadStateFromPath:a[@"path"]];
    }
    if (CxPendingStatePath) {       // "Load" in the Save State Manager
        [_eng runFrame];
        [_eng loadStateFromPath:CxPendingStatePath];
        CxPendingStatePath = nil;
    }
    _running = true; _threadDone = false; _pauseReq = false;
    NSThread *t = [[NSThread alloc] initWithTarget:self selector:@selector(emuLoop) object:nil];
    t.stackSize = 8 << 20; t.name = @"emu"; [t start];
    [self beginPlayTiming];
    return YES;
}

- (void)haltEmulationThread {
    _pauseReq = false; _running = false;
    for (int i = 0; i < 300 && !_threadDone; i++) usleep(10000);
}

- (void)emuLoop {
    while (_running) {
        if (_pauseReq) {
            _paused = true;
            while (_pauseReq && _running) usleep(5000);
            _paused = false;
            continue;
        }
        [_eng runFrame];
        [_eng paceFrame];
    }
    _threadDone = true;
}

- (void)prefsChanged:(NSNotification *)n { [_controls applyPrefs]; }

#pragma mark Pause blur

- (UIImage *)makeBlur {
    return CxMakePauseBlur(self.view.bounds.size, [_eng frameImageMaxWidth:640], CxViewAspect([_eng aspect], CxGameRectForSize(self.view.bounds.size).size), _controls);
}

// The skin's own MENU button (CxControlsView) asks for the menu.
- (void)menuRequested:(NSNotification *)n {
    if (n.object != _controls || _suspended || !_running || self.presentedViewController) return;
    if ([n.userInfo isKindOfClass:[NSMutableDictionary class]]) ((NSMutableDictionary *)n.userInfo)[@"handled"] = @YES;
    [self toggleMenu];
}

#pragma mark Play time

- (void)beginPlayTiming {
    if (_playTimed || !_running) return;
    _playTimed = YES;
    [[CxLibrary shared] recordPlayStart:_game];
}
- (void)endPlayTiming {
    if (!_playTimed) return;
    _playTimed = NO;
    [[CxLibrary shared] recordPlayEnd:_game];
}

#pragma mark Pause

- (BOOL)pauseEmu {
    _pauseReq = true;
    for (int i = 0; i < 200 && !_paused; i++) usleep(5000);
    return _paused;
}
- (void)resumeEmu { _pauseReq = false; }

- (void)willResign:(NSNotification *)n {   // home button / lock / app switch
    if (!_running || _suspended) return;     // a suspended game is already paused and saved
    if (!_pauseReq) {
        if (![self pauseEmu]) { [self resumeEmu]; return; }
        _bgPaused = YES;
    }
    [_controls releaseAll];
    [self writeAutoState];
    [_eng saveCards];
    [self endPlayTiming];
}
- (void)didBecomeActive:(NSNotification *)n {
    if (!_running || _suspended) return;
    [_eng reactivateAudio];
    if (_bgPaused) { _bgPaused = NO; [self resumeEmu]; }
    [self beginPlayTiming];
}

#pragma mark States

// Emulation must be paused.
- (BOOL)writeStateKind:(NSString *)kind overwrite:(NSDictionary *)old {
    NSString *key = _game.key;
    NSString *sid = old[@"id"] ?: [CxStates newIDForKind:kind key:key];
    BOOL ok = [_eng saveStateToPath:[CxStates statePathForID:sid key:key]];
    if (!ok) return NO;
    [CxStates writeThumbnail:[_eng frameImageMaxWidth:320] forID:sid key:key];
    if ([kind isEqualToString:@"auto"]) [CxStates pruneAutoStatesForKey:key keep:3];
    [_eng saveCards];
    return YES;
}
- (void)writeAutoState {
    if (!CxBool(CxPrefAutoSave)) return;
    [self writeStateKind:@"auto" overwrite:nil];
}

- (BOOL)pickerSaveNew { return [self writeStateKind:@"general" overwrite:nil]; }
- (BOOL)pickerOverwrite:(NSDictionary *)st { return [self writeStateKind:st[@"kind"] overwrite:st]; }
- (BOOL)pickerLoad:(NSDictionary *)st { return [_eng loadStateFromPath:st[@"path"]]; }
- (void)pickerFinished:(NSString *)message {
    [self dismissViewControllerAnimated:YES completion:nil];
    [self menuClose];
    if (message.length) CxShowMessage(message);
}

#pragma mark Menu

- (void)toggleMenu {
    if (_suspended) return;
    if (_menuOpen) [self menuClose]; else [self openMenu];
}

- (void)openMenu {
    if (_menuOpen || _suspended || !_running) return;
    _menuOpen = YES; _opacityHeld = NO;
    [self pauseEmu];
    [_controls releaseAll];
    [_eng releaseHold];                       // opening the menu releases held buttons
    [_overlay setFastForwardBadge:[_eng fastForward]];

    _shade = [[UIImageView alloc] initWithFrame:self.view.bounds];
    _shade.backgroundColor = [UIColor blackColor];
    _shade.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _shade.image = [self makeBlur];
    _shade.alpha = 0;
    [self.view insertSubview:_shade belowSubview:_overlay];

    _menu = [[CxPlayerMenuView alloc] initWithFrame:self.view.bounds];
    _menu.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _menu.delegate = self;
    _menu.fastForwardOn = [_eng fastForward];
    _menu.alpha = 0;
    [self.view addSubview:_menu];
    [self fitMenu];
    [UIView animateWithDuration:0.18 animations:^{ self->_shade.alpha = 1; self->_menu.alpha = 1; }
                     completion:^(BOOL f) { if (self->_menuOpen) self->_link.paused = YES; }];   // the shade hides the game: stop drawing it
}

// Phones: the menu is laid out on a larger canvas and scaled down to the screen.
- (void)fitMenu {
    if (!CxIsPhone() || !_menu) return;
    CGSize v = self.view.bounds.size;
    CGSize need = [_menu phoneDesignSize:v.width > v.height];
    CGFloat s = MIN(1, MIN(v.width / need.width, v.height / need.height));
    _menu.autoresizingMask = UIViewAutoresizingNone;
    _menu.transform = CGAffineTransformIdentity;
    _menu.bounds = CGRectMake(0, 0, v.width / s, v.height / s);
    _menu.center = CGPointMake(v.width / 2, v.height / 2);
    _menu.transform = CGAffineTransformMakeScale(s, s);
    [_menu setNeedsLayout];
}

// Removes menu and shade. Does not touch the emulation.
- (void)tearDownPausedUIAnimated:(BOOL)animated {
    _menuOpen = NO;
    _link.paused = NO;
    UIView *m = _menu, *sh = _shade; _menu = nil; _shade = nil;
    if (animated) {
        [UIView animateWithDuration:0.15 animations:^{ m.alpha = 0; sh.alpha = 0; }
                         completion:^(BOOL f) { [m removeFromSuperview]; [sh removeFromSuperview]; }];
    } else { [m removeFromSuperview]; [sh removeFromSuperview]; }
}

- (void)menuClose {            // resume the game
    if (!_menuOpen) return;
    [self tearDownPausedUIAnimated:YES];
    [self resumeEmu];
}

- (void)menuOpenStates:(BOOL)saving {
    [self presentViewController:CxMakeStatePickerNav(_game, saving, self) animated:YES completion:nil];
}
- (void)menuOpenSkins { CxPresentSkinsPage(self); }
- (void)menuOpenScreen { CxPresentScreenPage(self); }
- (void)menuChangeDisc {
    NSArray<NSString *> *discs = [_eng discTitles];
    NSInteger cur = [_eng discIndex];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Change Disc" message:@"Choose the disc when the game asks for it." preferredStyle:UIAlertControllerStyleAlert];
    __weak CxPlayerViewController *w = self;
    for (NSInteger i = 0; i < (NSInteger)discs.count; i++) {
        NSString *title = i == cur ? [discs[i] stringByAppendingString:@"  (inserted)"] : discs[i];
        UIAlertAction *act = [UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            CxPlayerViewController *s = w; if (!s) return;
            BOOL ok = [s->_eng insertDisc:i];
            CxShowMessage(ok ? [NSString stringWithFormat:@"%@ inserted", discs[i]] : @"That disc could not be read");
            [s menuClose];
        }];
        act.enabled = (i != cur);
        [a addAction:act];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)menuOpenCheats {
    __weak CxPlayerViewController *w = self;
    CxPresentCheatsPage(self, _game, ^{
        CxPlayerViewController *s = w; if (!s) return;
        [s->_eng applyCheats:CxCheatsActive(s->_game.key)];    // the emulation is paused while the menu is open
    });
}
- (void)menuFastForwardChanged:(BOOL)on {
    [_eng setFastForward:on];
    [_overlay setFastForwardBadge:on];
}
- (void)menuHoldArm {
    [_eng armHold];
    CxShowMessage(@"Press the button to hold");
}

- (void)menuScreenshot {
    UIImage *img = [_eng frameImageMaxWidth:0];
    [self menuClose];
    if (!img) { CxShowMessage(@"No picture to capture yet"); return; }
    UIImageWriteToSavedPhotosAlbum(img, self, @selector(screenshot:didFinishSavingWithError:contextInfo:), NULL);
}
- (void)screenshot:(UIImage *)img didFinishSavingWithError:(NSError *)err contextInfo:(void *)ctx {
    CxShowMessage(err ? @"Screenshot failed (allow Photos access in Settings)" : @"Screenshot saved");
}

#pragma mark Suspend (Show Game List) and session

// The player is never dismissed or torn down here: it only pauses. The game list is shown on top of it (the mini
// list as an overlay, list and grid as the library presented over the player) and Resume Game just fades the
// blur out. No save state is ever loaded for this.
#define CX_LIST_WIDTH 320.0

- (void)menuShowGameList {
    if (!_menuOpen || _suspended) return;     // the menu is open, so the emulation is already paused
    [self writeAutoState];                    // per CxPrefAutoSave; also protects the game if the app is killed meanwhile
    [_eng saveCards];
    [_controls releaseAll];
    [_eng releaseHold];
    [self endPlayTiming];
    [_eng suspendAudio];
    _suspended = YES; _menuOpen = NO;
    [self setNeedsStatusBarAppearanceUpdate];
    [UIApplication sharedApplication].idleTimerDisabled = _savedIdle;
    UIView *m = _menu; _menu = nil;           // the shade stays: it is the blurred, darkened game
    [UIView animateWithDuration:0.12 animations:^{ m.alpha = 0; } completion:^(BOOL f) { [m removeFromSuperview]; }];
    CxSessionStore(self, _shade.image);
    [self showListUI];
}

- (void)showListUI {
    if ([CxString(CxPrefViewMode) isEqualToString:@"mini"]) [self showMiniOverlay]; else [self presentLibraryView];
}

- (void)presentLibraryView {
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:CxMakeLibraryVC()];
    nav.navigationBar.barStyle = UIBarStyleBlack; nav.navigationBar.translucent = NO; nav.navigationBar.tintColor = [UIColor whiteColor];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    nav.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;        // no slide-up modal
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)showMiniOverlay {
    __weak CxPlayerViewController *w = self;
    CxMiniListViewController *l = [CxMiniListViewController new];
    l.currentKey = _game.key;
    l.onPick = ^(CxGame *g) { [w listPicked:g]; };
    l.onClose = ^{ CxResumeSuspended(w); };                                // tap outside: slide out, then resume
    l.onViewButton = ^{ [w leaveMiniForLibrary]; };                        // shown by the panel if it supports it
    _miniVC = l;
    [self addChildViewController:l];
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;
    l.view.frame = CGRectMake(-CX_LIST_WIDTH, 0, W, H);
    l.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:l.view];
    [l didMoveToParentViewController:self];
    [UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        l.view.frame = CGRectMake(0, 0, W, H);
    } completion:nil];
}

- (void)removeMiniImmediately {
    UIViewController *l = _miniVC; _miniVC = nil;
    if (!l) return;
    [l willMoveToParentViewController:nil]; [l.view removeFromSuperview]; [l removeFromParentViewController];
}
- (void)slideOutMiniThen:(void (^)(void))done {
    UIViewController *l = _miniVC;
    if (!l) { if (done) done(); return; }
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;
    [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
        l.view.frame = CGRectMake(-CX_LIST_WIDTH, 0, W, H);
    } completion:^(BOOL f) { if (done) done(); }];
}

// The view button of the mini overlay: continue with the list view (the library presented on top).
- (void)leaveMiniForLibrary {
    if (!_suspended || _resuming || self.presentedViewController) return;
    CxSet(CxPrefViewMode, @"list");
    [self slideOutMiniThen:^{ [self removeMiniImmediately]; [self presentLibraryView]; }];
}

// Called by CxResumeSuspended. Dismisses whatever is on top of the player (cross-dissolve) or slides the mini
// list out, then the blur fades to the sharp frame with the skin on top.
- (void)resumeFromSuspend {
    if (!_suspended || _resuming) return;
    _resuming = YES;
    if (self.presentedViewController) [self dismissViewControllerAnimated:NO completion:^{ [self completeResume]; }];   // as fast as the mini list
    else if (_miniVC) [self slideOutMiniThen:^{ [self completeResume]; }];
    else [self completeResume];
}

- (void)completeResume {
    [self removeMiniImmediately];
    _suspended = NO; _resuming = NO;
    if (CxPendingStatePath) { [_eng loadStateFromPath:CxPendingStatePath]; CxPendingStatePath = nil; }
    [self setNeedsStatusBarAppearanceUpdate];
    _savedIdle = [UIApplication sharedApplication].idleTimerDisabled;
    [UIApplication sharedApplication].idleTimerDisabled = YES;
    [_controls applyPrefs];                   // skin or control changes made while away
    [_eng resumeAudio];
    _link.paused = NO;
    [self beginPlayTiming];
    UIView *sh = _shade; _shade = nil;
    [UIView animateWithDuration:0.3 animations:^{ sh.alpha = 0; } completion:^(BOOL f) { [sh removeFromSuperview]; }];
    [self resumeEmu];
}

// The mini list picked a game. The same game just resumes; another game replaces this one in the same player.
- (void)listPicked:(CxGame *)g {
    if (!_suspended || _resuming || !g || self.presentedViewController) return;
    BOOL same = [g.key isEqualToString:_game.key];
    BOOL hasState = CxBool(CxPrefAutoSave) && [CxStates latestAutoStateForKey:g.key] != nil;
    __weak CxPlayerViewController *w = self;
    if (!same && !hasState) { [self slideOutMiniThen:^{ [w switchToGame:g resumeState:NO]; }]; return; }
    CxPresentLaunchPrompt(self, g, same ? @"Resume Game" : @"Resume State", ^{
        if (same) CxResumeSuspended(w); else [w slideOutMiniThen:^{ [w switchToGame:g resumeState:YES]; }];
    }, ^{ [w slideOutMiniThen:^{ [w switchToGame:g resumeState:NO]; }]; });
}

// Replaces the paused game by g (the same game too, for a Fresh Boot), after the mini list has slid out.
- (void)switchToGame:(CxGame *)g resumeState:(BOOL)resume {
    if (!_suspended || _resuming || !g) return;
    _resuming = YES;
    CxSessionClear(self);
    [_eng saveCards];
    [self haltEmulationThread];
    [_eng stopGame];
    [self removeMiniImmediately];
    _game = g; _suspended = NO; _bgPaused = NO;
    [self setNeedsStatusBarAppearanceUpdate];
    CxSet(CxPrefLastGameKey, g.key);
    [_overlay setFastForwardBadge:NO];
    _savedIdle = [UIApplication sharedApplication].idleTimerDisabled;
    [UIApplication sharedApplication].idleTimerDisabled = YES;
    _resuming = NO;
    if (![self bootCurrentGameResume:resume]) return;
    [_controls applyPrefs];
    _link.paused = NO;
    UIView *sh = _shade; _shade = nil;
    [UIView animateWithDuration:0.3 animations:^{ sh.alpha = 0; } completion:^(BOOL f) { [sh removeFromSuperview]; }];
}

// Exit Game: auto-save per CxPrefAutoSave, end the session, back to the list underneath the player.
- (void)menuExitGame {
    if (!_menuOpen || _suspended) return;
    [self writeAutoState];
    UIViewController *root = _rootPresenter ?: self.presentingViewController;
    [self endSession];
    [root dismissViewControllerAnimated:YES completion:nil];
}

- (void)menuOpacityTracking:(BOOL)on {       // hold the Opacity slider: hide the shade so the skin can be judged
    _opacityHeld = on;
    UIView *sh = _shade;
    [UIView animateWithDuration:0.15 animations:^{ sh.alpha = on ? 0.0 : 1.0; }];
}

// Ends the game without touching the screens above or below (CxEndSuspended, Exit Game). Cards are saved by the
// engine. The auto state was written when the game was suspended or when Exit Game was chosen.
- (void)endSession {
    if (_stopped) return;
    _stopped = YES;
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_link invalidate]; _link = nil;
    [_controls releaseAll];
    [self removeMiniImmediately];
    [self haltEmulationThread];
    [self endPlayTiming];
    [_eng stopGame];
    [_overlay stop];
    if (!_suspended) [UIApplication sharedApplication].idleTimerDisabled = _savedIdle;
    if (_ctx) {                                // a hidden, finished player keeps no GPU memory
        [EAGLContext setCurrentContext:_ctx];
        if (_tex) { glDeleteTextures(1, &_tex); _tex = 0; }
        [_gl deleteDrawable];
    }
}

// Memory warning while suspended: only the cheap things go, the session itself is kept.
- (void)handleMemoryWarning {
    if (!_suspended || !_tex) return;
    [EAGLContext setCurrentContext:_ctx];
    glDeleteTextures(1, &_tex); _tex = 0; _tw = _th = 0;
    [_eng releaseVideoBuffers];
}

- (CxGame *)game { return _game; }

#pragma mark Drawing

- (void)tick { [_gl display]; }

- (void)glkView:(GLKView *)view drawInRect:(CGRect)rect {
    glClearColor(0, 0, 0, 1); glClear(GL_COLOR_BUFFER_BIT);
    if (!_tex) [self makeTexture];               // recreated after a memory warning
    glBindTexture(GL_TEXTURE_2D, _tex);
    unsigned w = 0, h = 0; BOOL fresh = NO;
    float hu = 1, hv = 1;
    GLuint hw = CxHWFrame(&w, &h, &hu, &hv);          // hardware cores hand over a finished texture
    if (hw) glBindTexture(GL_TEXTURE_2D, hw);
    else if (CxHWActive()) return;
    const uint16_t *px = hw ? NULL : CxEngineLockFrame(&w, &h, &fresh);
    if (px) {
        if (fresh) {
            glPixelStorei(GL_UNPACK_ALIGNMENT, 2);
            if (w != _tw || h != _th) {
                glTexImage2D(GL_TEXTURE_2D, 0, GL_RGB, w, h, 0, GL_RGB, GL_UNSIGNED_SHORT_5_6_5, px);
                _tw = w; _th = h;
            } else {
                glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, w, h, GL_RGB, GL_UNSIGNED_SHORT_5_6_5, px);
            }
        }
        CxEngineUnlockFrame(fresh);
    }
    if (!hw && !_tw) return;

    float dw = (float)view.drawableWidth, dh = (float)view.drawableHeight, vw, vh;
    CGSize bs = view.bounds.size;
    CGRect g = CxGameRectForSize(bs);                       // portrait: above the controls
    float sc = bs.width > 0 ? dw / (float)bs.width : 1;
    float gw = (float)g.size.width * sc, gh = (float)g.size.height * sc;
    float aspect = CxViewAspect([_eng aspect], g.size);
    if (gw / gh > aspect) { vh = gh; vw = gh * aspect; } else { vw = gw; vh = gw / aspect; }
    float vx = (float)g.origin.x * sc + (gw - vw) / 2, vyTop = (float)g.origin.y * sc + (gh - vh) / 2;
    glViewport((GLint)vx, (GLint)(dh - vyTop - vh), (GLsizei)vw, (GLsizei)vh);

    float ct, cb, cl, cr;
    CxCropInsets(&ct, &cb, &cl, &cr);
    const GLfloat quad[] = { -1,-1, cl,1-cb,   1,-1, 1-cr,1-cb,   -1,1, cl,ct,   1,1, 1-cr,ct };
    GLfloat q[16]; memcpy(q, quad, sizeof q);
    if (hw) for (int i = 0; i < 4; i++) {           // only part of the texture is used, and it is bottom-up
        q[i * 4 + 2] = quad[i * 4 + 2] * hu;
        q[i * 4 + 3] = (1 - quad[i * 4 + 3]) * hv;
    }
    glUseProgram(_prog);
    glVertexAttribPointer(0, 4, GL_FLOAT, GL_FALSE, 0, q); glEnableVertexAttribArray(0);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
}

@end
