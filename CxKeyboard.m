#import "CxKeyboard.h"
#import "CxNav.h"
#import "CxCards.h"
#import "CxControlsView.h"

#define CX_PAD_L2 12
#define CX_PAD_R2 13
#define CX_PAD_L3 14
#define CX_PAD_R3 15

#pragma mark - Actions and key names

static NSArray<NSString *> *CxActionList(void) {
    return @[@"up", @"down", @"left", @"right",
             @"lsUp", @"lsDown", @"lsLeft", @"lsRight", @"l3",
             @"rsUp", @"rsDown", @"rsLeft", @"rsRight", @"r3",
             @"triangle", @"square", @"circle", @"cross",
             @"l1", @"l2", @"r1", @"r2", @"select", @"start"];
}
static int CxActionBit(NSString *a) {   // -1 for stick directions
    static NSDictionary *t; static dispatch_once_t once;
    dispatch_once(&once, ^{
        t = @{ @"up": @(RETRO_PAD_UP), @"down": @(RETRO_PAD_DOWN), @"left": @(RETRO_PAD_LEFT), @"right": @(RETRO_PAD_RIGHT),
               @"triangle": @(RETRO_PAD_X), @"square": @(RETRO_PAD_Y), @"circle": @(RETRO_PAD_A), @"cross": @(RETRO_PAD_B),
               @"l1": @(RETRO_PAD_L), @"r1": @(RETRO_PAD_R), @"l2": @(CX_PAD_L2), @"r2": @(CX_PAD_R2),
               @"l3": @(CX_PAD_L3), @"r3": @(CX_PAD_R3), @"select": @(RETRO_PAD_SELECT), @"start": @(RETRO_PAD_START) };
    });
    NSNumber *n = t[a];
    return n ? n.intValue : -1;
}

@implementation CxKeyboard {
    NSMutableSet<NSNumber *> *_down;
    NSDictionary *_maps[4];          // per port: action -> keycode, nil when that player is not a keyboard player
    BOOL _wasKeyboard[4];
}

+ (instancetype)shared {
    static CxKeyboard *k; static dispatch_once_t once;
    dispatch_once(&once, ^{ k = [CxKeyboard new]; });
    return k;
}
- (instancetype)init {
    self = [super init];
    _down = [NSMutableSet set];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(prefsChanged:) name:CxPrefsDidChangeNotification object:nil];
    [self reloadMapping];
    return self;
}
- (void)prefsChanged:(NSNotification *)n { [self reloadMapping]; }

+ (NSArray<NSString *> *)actionIDs { return CxActionList(); }
+ (NSString *)titleForAction:(NSString *)a {
    static NSDictionary *t; static dispatch_once_t once;
    dispatch_once(&once, ^{
        t = @{ @"up": @"Up", @"down": @"Down", @"left": @"Left", @"right": @"Right",
               @"lsUp": @"Up", @"lsDown": @"Down", @"lsLeft": @"Left", @"lsRight": @"Right",
               @"rsUp": @"Up", @"rsDown": @"Down", @"rsLeft": @"Left", @"rsRight": @"Right",
               @"triangle": @"Triangle", @"square": @"Square", @"circle": @"Circle", @"cross": @"Cross",
               @"l1": @"L1", @"l2": @"L2", @"l3": @"L3", @"r1": @"R1", @"r2": @"R2", @"r3": @"R3", @"select": @"Select", @"start": @"Start" };
    });
    return t[a] ?: a;
}

+ (NSString *)nameForKeyCode:(int)c {
    if (c <= 0) return @"—";
    if (c >= 4 && c <= 29) return [NSString stringWithFormat:@"%c", 'A' + (c - 4)];
    if (c >= 30 && c <= 38) return [NSString stringWithFormat:@"%d", c - 29];
    if (c == 39) return @"0";
    if (c >= 58 && c <= 69) return [NSString stringWithFormat:@"F%d", c - 57];
    if (c >= 89 && c <= 97) return [NSString stringWithFormat:@"Pad %d", c - 88];
    static NSDictionary *t; static dispatch_once_t once;
    dispatch_once(&once, ^{
        t = @{ @40: @"Return", @41: @"Esc", @42: @"Backspace", @43: @"Tab", @44: @"Space", @45: @"-", @46: @"=", @47: @"[", @48: @"]",
               @49: @"\\", @51: @";", @52: @"'", @53: @"`", @54: @",", @55: @".", @56: @"/", @57: @"Caps Lock",
               @73: @"Insert", @74: @"Home", @75: @"Page Up", @76: @"Delete", @77: @"End", @78: @"Page Down",
               @79: @"Right Arrow", @80: @"Left Arrow", @81: @"Down Arrow", @82: @"Up Arrow",
               @84: @"Pad /", @85: @"Pad *", @86: @"Pad -", @87: @"Pad +", @88: @"Pad Enter", @98: @"Pad 0", @99: @"Pad .",
               @224: @"L Ctrl", @225: @"L Shift", @226: @"L Alt", @227: @"L Cmd", @228: @"R Ctrl", @229: @"R Shift", @230: @"R Alt", @231: @"R Cmd" };
    });
    return t[@(c)] ?: [NSString stringWithFormat:@"Key %d", c];
}

+ (NSDictionary<NSString *, NSNumber *> *)defaultMapping {
    return @{ @"up": @82, @"down": @81, @"left": @80, @"right": @79,
              @"lsUp": @26, @"lsDown": @22, @"lsLeft": @4, @"lsRight": @7, @"l3": @9,        // W S A D, F
              @"rsUp": @12, @"rsDown": @14, @"rsLeft": @13, @"rsRight": @15, @"r3": @10,     // I K J L, G
              @"triangle": @25, @"square": @29, @"circle": @6, @"cross": @27,                // V Z C X
              @"l1": @20, @"l2": @30, @"r1": @8, @"r2": @32, @"select": @42, @"start": @40 }; // Q 1 E 3 Backspace Return
}

+ (int)bitForAction:(NSString *)a { return CxActionBit(a); }

#pragma mark Controller elements

+ (NSArray<NSString *> *)elementIDs {
    return @[@"a", @"b", @"x", @"y", @"l1", @"r1", @"l2", @"r2", @"dUp", @"dDown", @"dLeft", @"dRight",
             @"lsUp", @"lsDown", @"lsLeft", @"lsRight", @"rsUp", @"rsDown", @"rsLeft", @"rsRight"];
}
+ (NSString *)nameForElement:(NSString *)e {
    static NSDictionary *t; static dispatch_once_t once;
    dispatch_once(&once, ^{
        t = @{ @"a": @"A", @"b": @"B", @"x": @"X", @"y": @"Y", @"l1": @"L1", @"r1": @"R1", @"l2": @"L2", @"r2": @"R2",
               @"dUp": @"D-Pad Up", @"dDown": @"D-Pad Down", @"dLeft": @"D-Pad Left", @"dRight": @"D-Pad Right",
               @"lsUp": @"L Stick Up", @"lsDown": @"L Stick Down", @"lsLeft": @"L Stick Left", @"lsRight": @"L Stick Right",
               @"rsUp": @"R Stick Up", @"rsDown": @"R Stick Down", @"rsLeft": @"R Stick Left", @"rsRight": @"R Stick Right" };
    });
    return e.length ? (t[e] ?: e) : @"—";
}
// The layout a controller had before it could be remapped. Select / Start stay on the Pause button (Start, or Select with L1 held).
+ (NSDictionary<NSString *, NSString *> *)defaultControllerMapping {
    return @{ @"up": @"dUp", @"down": @"dDown", @"left": @"dLeft", @"right": @"dRight",
              @"lsUp": @"lsUp", @"lsDown": @"lsDown", @"lsLeft": @"lsLeft", @"lsRight": @"lsRight", @"l3": @"",
              @"rsUp": @"rsUp", @"rsDown": @"rsDown", @"rsLeft": @"rsLeft", @"rsRight": @"rsRight", @"r3": @"",
              @"triangle": @"y", @"square": @"x", @"circle": @"b", @"cross": @"a",
              @"l1": @"l1", @"l2": @"l2", @"r1": @"r1", @"r2": @"r2", @"select": @"", @"start": @"" };
}

static NSMutableDictionary *CxLoadPadProfiles(void) {
    id raw = CxObject(CxPrefPadProfiles);
    NSMutableDictionary *p = [raw isKindOfClass:[NSDictionary class]] ? [raw mutableCopy] : [NSMutableDictionary dictionary];
    if (!p.count) {
        p[@"Profile 1"] = [CxKeyboard defaultControllerMapping];
        [[NSUserDefaults standardUserDefaults] setObject:p forKey:CxPrefPadProfiles];   // seed without a notification
    }
    return p;
}
- (NSArray<NSString *> *)controllerProfileNames {
    return [[CxLoadPadProfiles() allKeys] sortedArrayUsingSelector:@selector(caseInsensitiveCompare:)];
}
- (NSDictionary<NSString *, NSString *> *)controllerMappingForProfile:(NSString *)name {
    NSMutableDictionary *m = [[CxKeyboard defaultControllerMapping] mutableCopy];
    NSDictionary *saved = CxLoadPadProfiles()[name];
    if ([saved isKindOfClass:[NSDictionary class]]) [m addEntriesFromDictionary:saved];
    return m;
}
- (void)setControllerMapping:(NSDictionary<NSString *, NSString *> *)mapping forProfile:(NSString *)name {
    if (!name.length) return;
    NSMutableDictionary *p = CxLoadPadProfiles();
    p[name] = mapping;
    CxSet(CxPrefPadProfiles, p);
}
- (void)deleteControllerProfileNamed:(NSString *)name {
    NSMutableDictionary *p = CxLoadPadProfiles();
    [p removeObjectForKey:name];
    CxSet(CxPrefPadProfiles, p);
}
- (NSString *)controllerProfileForPlayer:(int)player {
    NSArray *names = [self controllerProfileNames];
    id raw = CxObject(CxPrefPadProfile);
    NSString *n = [raw isKindOfClass:[NSDictionary class]] ? raw[[NSString stringWithFormat:@"%d", player]] : nil;
    return (n && [names containsObject:n]) ? n : names.firstObject;
}
- (void)setControllerProfile:(NSString *)name forPlayer:(int)player {
    id raw = CxObject(CxPrefPadProfile);
    NSMutableDictionary *d = [raw isKindOfClass:[NSDictionary class]] ? [raw mutableCopy] : [NSMutableDictionary dictionary];
    d[[NSString stringWithFormat:@"%d", player]] = name;
    CxSet(CxPrefPadProfile, d);
}

#pragma mark Profiles

- (NSMutableDictionary *)loadProfiles {
    id raw = CxObject(CxPrefKeyProfiles);
    NSMutableDictionary *p = [raw isKindOfClass:[NSDictionary class]] ? [raw mutableCopy] : [NSMutableDictionary dictionary];
    if (!p.count) {
        p[@"Profile 1"] = [CxKeyboard defaultMapping];
        [[NSUserDefaults standardUserDefaults] setObject:p forKey:CxPrefKeyProfiles];   // seed without a notification
    }
    return p;
}
- (NSArray<NSString *> *)profileNames {
    return [[[self loadProfiles] allKeys] sortedArrayUsingSelector:@selector(caseInsensitiveCompare:)];
}
- (NSDictionary<NSString *, NSNumber *> *)mappingForProfile:(NSString *)name {
    NSMutableDictionary *m = [[CxKeyboard defaultMapping] mutableCopy];
    NSDictionary *saved = [self loadProfiles][name];
    if ([saved isKindOfClass:[NSDictionary class]]) [m addEntriesFromDictionary:saved];
    return m;
}
- (void)setMapping:(NSDictionary<NSString *, NSNumber *> *)mapping forProfile:(NSString *)name {
    if (!name.length) return;
    NSMutableDictionary *p = [self loadProfiles];
    p[name] = mapping;
    CxSet(CxPrefKeyProfiles, p);
}
- (void)deleteProfileNamed:(NSString *)name {
    NSMutableDictionary *p = [self loadProfiles];
    [p removeObjectForKey:name];
    CxSet(CxPrefKeyProfiles, p);      // an empty set is re-seeded with "Profile 1" on the next read
}
- (NSString *)profileForPlayer:(int)player {
    NSArray *names = [self profileNames];
    id raw = CxObject(CxPrefKeyProfile);
    NSString *n = [raw isKindOfClass:[NSDictionary class]] ? raw[[NSString stringWithFormat:@"%d", player]] : nil;
    return (n && [names containsObject:n]) ? n : names.firstObject;
}
- (void)setProfile:(NSString *)name forPlayer:(int)player {
    id raw = CxObject(CxPrefKeyProfile);
    NSMutableDictionary *d = [raw isKindOfClass:[NSDictionary class]] ? [raw mutableCopy] : [NSMutableDictionary dictionary];
    d[[NSString stringWithFormat:@"%d", player]] = name;
    CxSet(CxPrefKeyProfile, d);
}

#pragma mark Events

- (void)reloadMapping {
    for (int p = 0; p < 4; p++) {
        BOOL kb = [CxPlayerSource(p + 1) isEqualToString:@"keyboard"];
        _maps[p] = kb ? [self mappingForProfile:[self profileForPlayer:p + 1]] : nil;
        if (_wasKeyboard[p] && !kb) {   // player switched away from the keyboard: let go of everything
            CxPadMask[p] = 0;
            for (int i = 0; i < 4; i++) CxAnalog[p][i] = 0;
        }
        _wasKeyboard[p] = kb;
    }
    [self publish];
}

- (void)handleKeyCode:(int)code down:(BOOL)down {
    if (down) {
        void (^h)(int) = self.captureHandler;
        if (h) { self.captureHandler = nil; h(code); return; }
        [_down addObject:@(code)];
    } else {
        [_down removeObject:@(code)];
    }
    [self publish];
}

- (void)publish {
    for (int p = 0; p < 4; p++) {
        NSDictionary *map = _maps[p];
        if (!map) continue;
        uint32_t mask = 0;
        int lx = 0, ly = 0, rx = 0, ry = 0;
        for (NSString *a in CxActionList()) {
            NSNumber *k = map[a];
            if (!k || ![_down containsObject:k]) continue;
            int bit = CxActionBit(a);
            if (bit >= 0) { mask |= (1u << bit); continue; }
            if ([a isEqualToString:@"lsUp"]) ly -= 1; else if ([a isEqualToString:@"lsDown"]) ly += 1;
            else if ([a isEqualToString:@"lsLeft"]) lx -= 1; else if ([a isEqualToString:@"lsRight"]) lx += 1;
            else if ([a isEqualToString:@"rsUp"]) ry -= 1; else if ([a isEqualToString:@"rsDown"]) ry += 1;
            else if ([a isEqualToString:@"rsLeft"]) rx -= 1; else if ([a isEqualToString:@"rsRight"]) rx += 1;
        }
        CxAnalog[p][0] = (int16_t)(lx * 32767); CxAnalog[p][1] = (int16_t)(ly * 32767);
        CxAnalog[p][2] = (int16_t)(rx * 32767); CxAnalog[p][3] = (int16_t)(ry * 32767);
        CxPadMask[p] = mask;
    }
}

- (void)releaseAll {
    for (int p = 0; p < 4; p++) if (_maps[p]) {
        CxPadMask[p] = 0;
        for (int i = 0; i < 4; i++) CxAnalog[p][i] = 0;
    }
}
@end

#pragma mark - CxApplication

@interface UIApplication (CxKeyPrivate)
- (void)handleKeyUIEvent:(id)event;   // private; present on iOS 9
@end

@implementation CxApplication
- (void)sendEvent:(UIEvent *)event {
    if (event.type == UIEventTypeTouches) CxNavTouched();
    [super sendEvent:event];
}
- (void)handleKeyUIEvent:(id)event {
    @try {
        int code = [[event valueForKey:@"_keyCode"] intValue];
        BOOL down = [[event valueForKey:@"_isKeyDown"] boolValue];
        if (code > 0 && !CxNavKey(code, down)) [[CxKeyboard shared] handleKeyCode:code down:down];
    } @catch (NSException *e) { /* not a keyboard event, or the private keys are missing: ignore */ }
    if ([UIApplication instancesRespondToSelector:@selector(handleKeyUIEvent:)]) [super handleKeyUIEvent:event];
}
@end

#pragma mark - Setup screen

@interface CxPadDiagramView : UIView
@end
@implementation CxPadDiagramView
- (instancetype)initWithFrame:(CGRect)f { self = [super initWithFrame:f]; self.backgroundColor = [UIColor clearColor]; self.userInteractionEnabled = NO; return self; }
- (void)drawRect:(CGRect)r {
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    UIColor *body = [UIColor colorWithWhite:0.70 alpha:1], *dark = [UIColor colorWithWhite:0.36 alpha:1], *line = [UIColor colorWithWhite:0.45 alpha:1];
    [body setFill]; [line setStroke];
    UIBezierPath *b = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(W * 0.08, H * 0.22, W * 0.84, H * 0.5) cornerRadius:H * 0.2];
    [b fill]; b.lineWidth = 2; [b stroke];
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(W * 0.1, H * 0.62, W * 0.16, H * 0.36) cornerRadius:H * 0.12] fill];   // grips
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(W * 0.74, H * 0.62, W * 0.16, H * 0.36) cornerRadius:H * 0.12] fill];
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(W * 0.12, H * 0.08, W * 0.2, H * 0.16) cornerRadius:8] fill];          // shoulders
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(W * 0.68, H * 0.08, W * 0.2, H * 0.16) cornerRadius:8] fill];
    [dark setFill];
    CGFloat dx = W * 0.22, dy = H * 0.46, a = H * 0.1;            // d-pad
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(dx - a * 0.5, dy - a * 1.5, a, a * 3) cornerRadius:4] fill];
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(dx - a * 1.5, dy - a * 0.5, a * 3, a) cornerRadius:4] fill];
    CGFloat fx = W * 0.78, fy = H * 0.46, rr = H * 0.075, off = H * 0.12;   // face buttons
    CGPoint fc[4] = { CGPointMake(fx, fy - off), CGPointMake(fx - off, fy), CGPointMake(fx + off, fy), CGPointMake(fx, fy + off) };
    for (int i = 0; i < 4; i++) [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(fc[i].x - rr, fc[i].y - rr, rr * 2, rr * 2)] fill];
    CGFloat sr = H * 0.13;                                         // sticks
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(W * 0.36 - sr, H * 0.7 - sr, sr * 2, sr * 2)] fill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(W * 0.64 - sr, H * 0.7 - sr, sr * 2, sr * 2)] fill];
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(W * 0.41, H * 0.42, W * 0.06, H * 0.05) cornerRadius:3] fill];          // select / start
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(W * 0.53, H * 0.42, W * 0.06, H * 0.05) cornerRadius:3] fill];
}
@end

#define CxDesignW 1024.0
#define CxDesignH 700.0

@implementation CxKeyboardSetupViewController {
    UIView *_container;
    UIButton *_playerBtn, *_deviceBtn, *_profileBtn;
    UILabel *_status;
    NSMutableDictionary<NSString *, UIButton *> *_keyButtons;
    NSMutableDictionary<NSString *, id> *_working;      // action -> key code (keyboard) or element id (controller)
    NSString *_profile, *_capturing;
    BOOL _dirty;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Input Setup";
    if (self.player < 1 || self.player > 4) self.player = 1;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(themeChanged:) name:CxPrefsDidChangeNotification object:nil];
    [self loadProfileForPlayer];
    [self buildUI];
}
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; [CxKeyboard shared].captureHandler = nil; if (_capturing) CxControllerCaptureStop(); }
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; CxUIPrepareController(self); }
- (void)viewWillDisappear:(BOOL)a { [super viewWillDisappear:a]; [self cancelCapture]; [self commit]; }
- (void)themeChanged:(NSNotification *)n {
    if (!self.isViewLoaded) return;
    // CxSet posts this before the caller can reload: after a device change _working would still hold the other
    // device's values (key codes are numbers, controller elements are strings) and drawing them crashes
    if (!_dirty) [self loadProfileForPlayer];
    CxUIPrepareController(self);
    [self buildUI];
}

#pragma mark Model

// The screen edits the keys of a keyboard or the buttons of a controller, depending on the player's Input Device.
- (BOOL)padMode { return [CxPlayerSource(self.player) isEqualToString:@"controller"]; }
- (NSArray<NSString *> *)profileList { return [self padMode] ? [[CxKeyboard shared] controllerProfileNames] : [[CxKeyboard shared] profileNames]; }
- (void)choose:(NSString *)name { if ([self padMode]) [[CxKeyboard shared] setControllerProfile:name forPlayer:self.player]; else [[CxKeyboard shared] setProfile:name forPlayer:self.player]; }
- (void)storeMapping:(NSDictionary *)m as:(NSString *)name { if ([self padMode]) [[CxKeyboard shared] setControllerMapping:(NSDictionary<NSString *, NSString *> *)m forProfile:name]; else [[CxKeyboard shared] setMapping:(NSDictionary<NSString *, NSNumber *> *)m forProfile:name]; }
- (void)loadProfileForPlayer {
    if ([self padMode]) {
        _profile = [[CxKeyboard shared] controllerProfileForPlayer:self.player];
        _working = [[[CxKeyboard shared] controllerMappingForProfile:_profile] mutableCopy];
    } else {
        _profile = [[CxKeyboard shared] profileForPlayer:self.player];
        _working = [[[CxKeyboard shared] mappingForProfile:_profile] mutableCopy];
    }
    _dirty = NO;
}
- (void)commit {
    if (!_dirty || !_profile.length) return;
    [self storeMapping:_working as:_profile];
    _dirty = NO;
}
- (void)cancelCapture { _capturing = nil; [CxKeyboard shared].captureHandler = nil; CxControllerCaptureStop(); [self refreshKeys]; }

#pragma mark UI building

- (UIView *)box:(NSString *)title frame:(CGRect)f small:(BOOL)small {
    UIView *v = [[UIView alloc] initWithFrame:f];
    // the border is its own subview under the title: a border on v.layer is drawn over its subviews
    UIView *edge = [[UIView alloc] initWithFrame:v.bounds];
    edge.userInteractionEnabled = NO;
    edge.layer.borderWidth = 1; edge.layer.cornerRadius = 4;
    edge.layer.borderColor = (CxIsLight() ? [UIColor colorWithWhite:0.7 alpha:1] : [UIColor colorWithWhite:0.32 alpha:1]).CGColor;
    [v addSubview:edge];
    UILabel *l = [UILabel new];
    l.text = [NSString stringWithFormat:@" %@ ", title]; l.font = [UIFont systemFontOfSize:small ? 13 : 15];
    l.textColor = CxTextColor(); l.backgroundColor = CxBackColor(); [l sizeToFit];
    l.center = CGPointMake(f.size.width / 2, 0);
    [v addSubview:l];
    return v;
}
- (UIButton *)flatButton:(NSString *)t frame:(CGRect)f {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = f; b.backgroundColor = CxCellColor(); b.layer.cornerRadius = 3; b.layer.borderWidth = 1;
    b.layer.borderColor = (CxIsLight() ? [UIColor colorWithWhite:0.75 alpha:1] : [UIColor colorWithWhite:0.3 alpha:1]).CGColor;
    [b setTitle:t forState:UIControlStateNormal]; [b setTitleColor:CxTextColor() forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:17]; b.titleLabel.adjustsFontSizeToFitWidth = YES; b.titleLabel.minimumScaleFactor = 0.6;
    return b;
}

- (void)buildUI {
    [_container removeFromSuperview];
    self.view.backgroundColor = CxBackColor();
    _container = [[UIView alloc] initWithFrame:CGRectMake(0, 0, CxDesignW, CxDesignH)];
    [self.view addSubview:_container];
    _keyButtons = [NSMutableDictionary dictionary];

    // header: Player | Input Device | Profile
    UIView *b1 = [self box:@"Player" frame:CGRectMake(5, 16, 170, 60) small:NO];
    _playerBtn = [self flatButton:@"" frame:CGRectMake(8, 14, 154, 38)];
    [_playerBtn addTarget:self action:@selector(pickPlayer:) forControlEvents:UIControlEventTouchUpInside];
    [b1 addSubview:_playerBtn]; [_container addSubview:b1];
    UIView *b2 = [self box:@"Input Device" frame:CGRectMake(180, 16, 275, 60) small:NO];
    _deviceBtn = [self flatButton:@"" frame:CGRectMake(8, 14, 259, 38)];
    [_deviceBtn addTarget:self action:@selector(pickDevice:) forControlEvents:UIControlEventTouchUpInside];
    [b2 addSubview:_deviceBtn]; [_container addSubview:b2];
    UIView *b3 = [self box:@"Profile" frame:CGRectMake(460, 16, 559, 60) small:NO];
    _profileBtn = [self flatButton:@"" frame:CGRectMake(8, 14, 265, 38)];
    [_profileBtn addTarget:self action:@selector(pickProfile:) forControlEvents:UIControlEventTouchUpInside];
    [b3 addSubview:_profileBtn];
    NSArray *acts = @[ @[@"Save", @"saveProfile"], @[@"New", @"createProfile"], @[@"Delete", @"deleteProfile"] ];
    CGFloat ax = 279;
    for (NSArray *a in acts) {
        UIButton *b = [self flatButton:a[0] frame:CGRectMake(ax, 14, 88, 38)];
        [b addTarget:self action:NSSelectorFromString(a[1]) forControlEvents:UIControlEventTouchUpInside];
        [b3 addSubview:b]; ax += 92;
    }
    [_container addSubview:b3];

    // groups
    NSArray *groups = @[ @[@"D-Pad", @4, @94, @213, @250], @[@"Left Stick", @4, @362, @213, @290],
                         @[@"Face Buttons", @807, @94, @213, @250], @[@"Right Stick", @807, @362, @213, @290] ];
    for (NSArray *g in groups)
        [_container addSubview:[self box:g[0] frame:CGRectMake([g[1] floatValue], [g[2] floatValue], [g[3] floatValue], [g[4] floatValue]) small:NO]];

    // key fields: action, x, y
    CGFloat lx = 0, rx = 803;   // left / right column offsets for the 4-way clusters
    NSArray *fields = @[
        @[@"up", @(lx + 59), @112], @[@"left", @(lx + 7), @180], @[@"right", @(lx + 112), @180], @[@"down", @(lx + 59), @248],
        @[@"lsUp", @(lx + 59), @380], @[@"lsLeft", @(lx + 7), @448], @[@"lsRight", @(lx + 112), @448], @[@"lsDown", @(lx + 59), @516],
        @[@"triangle", @(rx + 59), @112], @[@"square", @(rx + 7), @180], @[@"circle", @(rx + 112), @180], @[@"cross", @(rx + 59), @248],
        @[@"rsUp", @(rx + 59), @380], @[@"rsLeft", @(rx + 7), @448], @[@"rsRight", @(rx + 112), @448], @[@"rsDown", @(rx + 59), @516],
        @[@"l3", @(lx + 59), @586], @[@"r3", @(rx + 59), @586],
        @[@"l2", @226, @94], @[@"l1", @226, @162], @[@"select", @404, @94], @[@"start", @516, @94],
        @[@"r2", @694, @94], @[@"r1", @694, @162] ];
    for (NSArray *f in fields) {
        NSString *aid = f[0];
        BOOL tall = ![@[@"l3", @"r3", @"l2", @"l1", @"r2", @"r1", @"select", @"start"] containsObject:aid];
        CGRect fr = CGRectMake([f[1] floatValue], [f[2] floatValue], 102, tall ? 60 : 56);
        UIView *box = [self box:[CxKeyboard titleForAction:aid] frame:fr small:YES];
        UIButton *b = [self flatButton:@"" frame:CGRectMake(5, 14, 92, fr.size.height - 20)];
        b.accessibilityIdentifier = aid;
        [b addTarget:self action:@selector(keyTapped:) forControlEvents:UIControlEventTouchUpInside];
        [box addSubview:b]; [_container addSubview:box];
        _keyButtons[aid] = b;
    }
    NSString *imgPath = [[NSBundle mainBundle] pathForResource:@"controller" ofType:@"png"];   // Resources/controller.png
    UIImage *pic = imgPath ? [UIImage imageWithContentsOfFile:imgPath] : nil;
    if (pic) {   // the full controller picture in the middle, as in briefs/controller_setup.jpg
        UIImageView *dg = [[UIImageView alloc] initWithFrame:CGRectMake(224, 250, 576, 384)];
        dg.image = pic; dg.contentMode = UIViewContentModeScaleAspectFit; dg.userInteractionEnabled = NO;
        [_container addSubview:dg];
    } else {
        [_container addSubview:[[CxPadDiagramView alloc] initWithFrame:CGRectMake(224, 250, 576, 384)]];   // fallback drawing
    }
    _status = [[UILabel alloc] initWithFrame:CGRectMake(20, 658, 984, 38)];
    _status.numberOfLines = 2; _status.textAlignment = NSTextAlignmentCenter; _status.font = [UIFont systemFontOfSize:13];
    _status.textColor = CxUISecondaryText();
    [_container addSubview:_status];
    [self refreshAll];
    [self.view setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat W = self.view.bounds.size.width, top = 0, H = self.view.bounds.size.height - top;
    CGFloat s = MIN(W / CxDesignW, H / CxDesignH);
    _container.transform = CGAffineTransformIdentity;
    _container.frame = CGRectMake(0, 0, CxDesignW, CxDesignH);
    _container.transform = CGAffineTransformMakeScale(s, s);
    _container.center = CGPointMake(W / 2, top + CxDesignH * s / 2);
}

#pragma mark Refresh

- (NSString *)deviceText {
    NSString *s = CxPlayerSource(self.player);
    if ([s isEqualToString:@"keyboard"]) return @"Keyboard  ▾";
    if ([s isEqualToString:@"controller"]) return @"Controller (MFi)  ▾";
    if ([s isEqualToString:@"touch"]) return @"Touch  ▾";
    return @"None  ▾";
}
- (void)refreshKeys {
    for (NSString *aid in _keyButtons) {
        UIButton *b = _keyButtons[aid];
        BOOL cap = [aid isEqualToString:_capturing];
        BOOL pad = [self padMode];
        NSString *name = pad ? [CxKeyboard nameForElement:_working[aid]] : [CxKeyboard nameForKeyCode:[_working[aid] intValue]];
        [b setTitle:cap ? (pad ? @"Press…" : @"Press a key…") : name forState:UIControlStateNormal];
        b.backgroundColor = cap ? [UIColor colorWithRed:0.1 green:0.4 blue:0.85 alpha:1] : CxCellColor();
        [b setTitleColor:cap ? [UIColor whiteColor] : CxTextColor() forState:UIControlStateNormal];
    }
}
- (void)refreshAll {
    [_playerBtn setTitle:[NSString stringWithFormat:@"Player %d  ▾", self.player] forState:UIControlStateNormal];
    [_deviceBtn setTitle:[self deviceText] forState:UIControlStateNormal];
    [_profileBtn setTitle:[NSString stringWithFormat:@"%@%@  ▾", _profile, _dirty ? @" *" : @""] forState:UIControlStateNormal];
    [self refreshKeys];
    if (!_status.text.length)
        _status.text = [self padMode] ? @"Tap a button, then press the button or push the stick on the controller. Select and Start stay on the Pause button unless you assign them. Changes are saved when you press Save or leave this screen."
            : [CxPlayerSource(self.player) isEqualToString:@"keyboard"]
            ? @"Tap a button, then press a key on the Bluetooth keyboard. Changes are saved when you press Save or leave this screen."
            : @"Set Input Device to Keyboard or Controller (MFi) for this player, or these settings will be ignored.";
}
- (void)say:(NSString *)t { _status.text = t; }

#pragma mark Sheets

- (void)sheet:(NSString *)title from:(UIView *)src options:(NSArray<NSString *> *)opts checked:(NSInteger)checked pick:(void (^)(NSInteger))pick {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSUInteger i = 0; i < opts.count; i++) {
        NSString *t = ((NSInteger)i == checked) ? [@"✓ " stringByAppendingString:opts[i]] : opts[i];
        [a addAction:[UIAlertAction actionWithTitle:t style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { pick((NSInteger)i); }]];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = src;
    a.popoverPresentationController.sourceRect = src.bounds;
    [self presentViewController:a animated:YES completion:nil];
}

- (void)pickPlayer:(UIButton *)b {
    [self cancelCapture];
    __weak CxKeyboardSetupViewController *ws = self;
    [self sheet:@"Player" from:b options:@[@"Player 1", @"Player 2", @"Player 3", @"Player 4"] checked:self.player - 1 pick:^(NSInteger i) {
        CxKeyboardSetupViewController *me = ws; if (!me) return;
        [me commit]; me.player = (int)i + 1; [me loadProfileForPlayer]; me->_status.text = nil; [me refreshAll];
    }];
}
- (void)pickDevice:(UIButton *)b {
    NSArray *ids = @[@"controller", @"keyboard"];
    NSInteger cur = (NSInteger)[ids indexOfObject:CxPlayerSource(self.player)];
    __weak CxKeyboardSetupViewController *ws = self;
    [self sheet:@"Input Device" from:b options:@[@"Controller (MFi)", @"Keyboard"] checked:cur pick:^(NSInteger i) {
        CxKeyboardSetupViewController *me = ws; if (!me) return;
        [me cancelCapture]; [me commit];
        CxSet(CxPrefPlayerSource(me.player), ids[i]);
        [me loadProfileForPlayer];                      // the other device has its own profiles
        me->_status.text = nil; [me refreshAll];
    }];
}
- (void)pickProfile:(UIButton *)b {
    [self cancelCapture];
    NSArray *names = [self profileList];
    __weak CxKeyboardSetupViewController *ws = self;
    [self sheet:@"Profile" from:b options:names checked:(NSInteger)[names indexOfObject:_profile] pick:^(NSInteger i) {
        CxKeyboardSetupViewController *me = ws; if (!me) return;
        [me commit];
        [me choose:names[i]];
        [me loadProfileForPlayer]; me->_status.text = nil; [me refreshAll];
    }];
}

#pragma mark Buttons

- (void)keyTapped:(UIButton *)b {
    NSString *aid = b.accessibilityIdentifier;
    if ([aid isEqualToString:_capturing]) { [self cancelCapture]; return; }   // tap again to cancel
    _capturing = aid;
    [self refreshKeys];
    __weak CxKeyboardSetupViewController *ws = self;
    if ([self padMode]) {
        BOOL ok = CxControllerCaptureStart(^(NSString *element) {
            CxKeyboardSetupViewController *me = ws; if (!me || !me->_capturing) return;
            me->_working[me->_capturing] = element;
            me->_dirty = YES; me->_capturing = nil;
            [me say:[NSString stringWithFormat:@"Set to %@.", [CxKeyboard nameForElement:element]]];
            [me refreshAll];
        });
        if (!ok) { _capturing = nil; [self refreshKeys]; [self say:@"No controller is connected. Pair an MFi controller in the iPad's Bluetooth settings first."]; return; }
        [self say:[NSString stringWithFormat:@"Press the button for %@ on the controller. Tap the button again to cancel.", [CxKeyboard titleForAction:aid]]];
        return;
    }
    [self say:[NSString stringWithFormat:@"Press the key for %@. Tap the button again to cancel.", [CxKeyboard titleForAction:aid]]];
    [CxKeyboard shared].captureHandler = ^(int code) {
        CxKeyboardSetupViewController *me = ws; if (!me || !me->_capturing) return;
        me->_working[me->_capturing] = @(code);
        me->_dirty = YES; me->_capturing = nil;
        [me say:[NSString stringWithFormat:@"Key set to %@.", [CxKeyboard nameForKeyCode:code]]];
        [me refreshAll];
    };
}
- (void)saveProfile {
    [self cancelCapture];
    _dirty = YES; [self commit];
    [self say:[NSString stringWithFormat:@"Saved “%@”.", _profile]];
    [self refreshAll];
}
- (void)createProfile {
    [self cancelCapture];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"New Profile" message:@"The new profile starts as a copy of the current mapping." preferredStyle:UIAlertControllerStyleAlert];
    NSUInteger n = [self profileList].count + 1;
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.text = [NSString stringWithFormat:@"Profile %lu", (unsigned long)n]; tf.clearButtonMode = UITextFieldViewModeWhileEditing; }];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    __weak CxKeyboardSetupViewController *ws = self;
    [a addAction:[UIAlertAction actionWithTitle:@"Create" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        CxKeyboardSetupViewController *me = ws; if (!me) return;
        NSString *name = [a.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (!name.length) return;
        if ([[me profileList] containsObject:name]) { CxUIAlert(me, @"Name in use", @"A profile with that name already exists."); return; }
        [me storeMapping:me->_working as:name];
        [me choose:name];
        [me loadProfileForPlayer]; me->_status.text = nil; [me refreshAll];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)deleteProfile {
    [self cancelCapture];
    NSString *name = _profile;
    __weak CxKeyboardSetupViewController *ws = self;
    CxUIConfirm(self, [NSString stringWithFormat:@"Delete profile “%@”?", name], @"Players using it switch to another profile.", @"Delete", YES, ^{
        CxKeyboardSetupViewController *me = ws; if (!me) return;
        me->_dirty = NO;
        if ([me padMode]) [[CxKeyboard shared] deleteControllerProfileNamed:name]; else [[CxKeyboard shared] deleteProfileNamed:name];
        [me loadProfileForPlayer]; me->_status.text = nil; [me refreshAll];
    });
}
@end

UIViewController *CxMakeKeyboardSetupVC(int player) {
    CxKeyboardSetupViewController *vc = [CxKeyboardSetupViewController new];
    vc.player = player;
    return vc;
}
