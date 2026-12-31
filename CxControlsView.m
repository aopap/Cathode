#import "CxControlsView.h"
#import "CxNav.h"
#import <GameController/GameController.h>
#import "CxKeyboard.h"

#ifndef RETRO_DEVICE_ANALOG
#define RETRO_DEVICE_ANALOG 5
#endif
#define CX_PAD_L2 12      // libretro ids that libretro_min.h does not list
#define CX_PAD_R2 13
#define CX_PAD_L3 14
#define CX_PAD_R3 15

#define CxBit(n) (1u << (n))

// 1: touching a button in hold mode latches it (the contract's original behaviour). Set to 0 if the engine does the
// "next button pressed latches" logic itself (it then also works for keyboard and MFi); holdMode is then ignored here.
#ifndef CxControlsHandlesHold
#define CxControlsHandlesHold 0
#endif

static NSInteger sOnScreen = 0;
static uint32_t sMFiBase[4], sMFiSys[4];     // MFi button state / short Start-Select pulses

#pragma mark - Preference helpers and contract functions

NSString *CxPlayerSource(int n) {
    NSString *s = CxString(CxPrefPlayerSource(n));
    if ([s isEqualToString:@"touch"] || [s isEqualToString:@"controller"] || [s isEqualToString:@"keyboard"] || [s isEqualToString:@"none"]) return s;
    return n == 1 ? @"touch" : @"none";
}

#pragma mark - Skins (info.json + PDF). Every skin is a folder; the built-in ones ship in Resources/skins.

static NSString *const CxDefaultSkinID = @"skin:Digital Dark";

BOOL CxIsPhone(void) { return [UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPhone; }
NSString *CxDeviceVariant(void) {
    if (!CxIsPhone()) return nil;
    CGSize s = [UIScreen mainScreen].bounds.size;
    return MAX(s.width, s.height) <= 480 ? @"iphone_narrow" : @"iphone";
}
NSDictionary *CxSkinSection(NSDictionary *info) {
    NSString *v = CxDeviceVariant();
    NSDictionary *s = v ? info[v] : nil;
    return ([s isKindOfClass:[NSDictionary class]] && [s[@"landscape"] isKindOfClass:[NSDictionary class]]) ? s : info;
}

static NSString *CxSkinFolder(NSString *name) {   // folder that holds info.json for this skin name, Documents first
    NSString *n = name.lastPathComponent;
    if (!n.length) return nil;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *docs = [CxDir(@"skins") stringByAppendingPathComponent:n];
    NSString *bundle = [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:[@"skins" stringByAppendingPathComponent:n]];
    for (NSString *p in @[docs, bundle])
        if ([fm fileExistsAtPath:[p stringByAppendingPathComponent:@"info.json"]]) return p;
    return nil;
}

// @{@"name", @"layout" (landscape "Resizable iPad"), @"pdf" (absolute path), @"analog" (BOOL: sticks or L3/R3)} or nil. Cached per file date.
static NSDictionary *CxLoadSkinInfo(NSString *folder) {
    static NSMutableDictionary *cache; static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });
    NSString *jsonPath = [folder stringByAppendingPathComponent:@"info.json"];
    NSDate *stamp = [[[NSFileManager defaultManager] attributesOfItemAtPath:jsonPath error:nil] fileModificationDate];
    @synchronized (cache) {
        NSDictionary *c = cache[folder];
        if (c && stamp && [c[@"stamp"] isEqual:stamp]) return [c[@"info"] isKindOfClass:[NSDictionary class]] ? c[@"info"] : nil;
    }
    NSDictionary *result = nil;
    NSData *data = [NSData dataWithContentsOfFile:jsonPath];
    id root = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    NSDictionary *sec = [root isKindOfClass:[NSDictionary class]] ? CxSkinSection(root) : nil;
    NSDictionary *land = sec[@"landscape"];
    if ([land isKindOfClass:[NSDictionary class]] && [land[@"mappingSize"] isKindOfClass:[NSDictionary class]]) {
        // Flat format (made by the layout editor): the controls sit directly in the orientation, each with its own "asset" pdf
        // (page 1 normal, page 2 pressed), plus an optional "background" pdf.
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *name = [root[@"name"] isKindOfClass:[NSString class]] ? root[@"name"] : folder.lastPathComponent;
        BOOL analog = NO;
        for (NSString *k in @[@"leftStick", @"rightStick", @"l3", @"r3"]) if ([land[k] isKindOfClass:[NSDictionary class]]) analog = YES;
        NSString *bg = [land[@"background"] isKindOfClass:[NSString class]] ? [folder stringByAppendingPathComponent:[land[@"background"] lastPathComponent]] : nil;
        NSMutableDictionary *r = [@{ @"name": name, @"layout": land, @"pdf": (bg && [fm fileExistsAtPath:bg]) ? bg : @"", @"analog": @(analog), @"flat": @YES, @"dir": folder } mutableCopy];
        NSDictionary *por = [sec[@"portrait"] isKindOfClass:[NSDictionary class]] ? sec[@"portrait"] : nil;
        if ([por[@"mappingSize"] isKindOfClass:[NSDictionary class]]) {
            NSString *pb = [por[@"background"] isKindOfClass:[NSString class]] ? [folder stringByAppendingPathComponent:[por[@"background"] lastPathComponent]] : nil;
            r[@"pLayout"] = por; r[@"pPdf"] = (pb && [fm fileExistsAtPath:pb]) ? pb : @"";
        }
        result = r;
    } else {
    NSDictionary *layout = [land isKindOfClass:[NSDictionary class]] ? land[@"layouts"][@"Resizable iPad"] : nil;
    NSString *asset = [land isKindOfClass:[NSDictionary class]] ? land[@"assets"][@"Resizable iPad"] : nil;
    if ([layout isKindOfClass:[NSDictionary class]] && [asset isKindOfClass:[NSString class]] && [layout[@"mappingSize"] isKindOfClass:[NSDictionary class]]) {
        NSString *pdf = [folder stringByAppendingPathComponent:asset.lastPathComponent];
        if ([[NSFileManager defaultManager] fileExistsAtPath:pdf]) {
            BOOL analog = NO;
            for (NSString *k in @[@"leftStick", @"rightStick", @"l3", @"r3"]) if ([layout[k] isKindOfClass:[NSDictionary class]]) analog = YES;
            NSString *name = [root[@"name"] isKindOfClass:[NSString class]] ? root[@"name"] : folder.lastPathComponent;
            NSMutableDictionary *r = [@{ @"name": name, @"layout": layout, @"pdf": pdf, @"analog": @(analog) } mutableCopy];
            NSDictionary *por = [sec[@"portrait"] isKindOfClass:[NSDictionary class]] ? sec[@"portrait"] : nil;     // optional
            NSDictionary *pl = [por[@"layouts"] isKindOfClass:[NSDictionary class]] ? por[@"layouts"][@"Resizable iPad"] : nil;
            NSString *pa = [por[@"assets"] isKindOfClass:[NSDictionary class]] ? por[@"assets"][@"Resizable iPad"] : nil;
            if ([pl isKindOfClass:[NSDictionary class]] && [pl[@"mappingSize"] isKindOfClass:[NSDictionary class]] && [pa isKindOfClass:[NSString class]]) {
                NSString *ppdf = [folder stringByAppendingPathComponent:pa.lastPathComponent];
                if ([[NSFileManager defaultManager] fileExistsAtPath:ppdf]) { r[@"pLayout"] = pl; r[@"pPdf"] = ppdf; }
            }
            result = r;
        }
    }
    }
    @synchronized (cache) { if (stamp) cache[folder] = @{ @"stamp": stamp, @"info": result ?: (id)[NSNull null] }; }
    return result;
}

NSArray<NSDictionary *> *CxAvailableSkins(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableOrderedSet *names = [NSMutableOrderedSet orderedSet];
    NSString *bundleSkins = [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:@"skins"];
    for (NSString *dir in @[CxDir(@"skins"), bundleSkins])
        for (NSString *f in [fm contentsOfDirectoryAtPath:dir error:nil]) {
            BOOL isDir = NO;
            if ([fm fileExistsAtPath:[dir stringByAppendingPathComponent:f] isDirectory:&isDir] && isDir) [names addObject:f];
        }
    NSSet *bundled = [NSSet setWithArray:[fm contentsOfDirectoryAtPath:bundleSkins error:nil] ?: @[]];   // the skins that ship with the app
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *n in names) {
        NSString *folder = CxSkinFolder(n);
        NSDictionary *info = folder ? CxLoadSkinInfo(folder) : nil;
        if (info) [out addObject:@{ @"id": [@"skin:" stringByAppendingString:n], @"title": info[@"name"], @"bundled": @([bundled containsObject:n]) }];
    }
    return [out sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *x, NSDictionary *y) { return [x[@"title"] caseInsensitiveCompare:y[@"title"]]; }];
}

void CxInstallBundledSkins(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *src = [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:@"skins"], *dst = CxDir(@"skins");
    for (NSString *n in [fm contentsOfDirectoryAtPath:src error:nil]) {
        NSString *to = [dst stringByAppendingPathComponent:n];
        NSString *from = [src stringByAppendingPathComponent:n];
        if ([fm fileExistsAtPath:to]) {
            NSData *d = [NSData dataWithContentsOfFile:[to stringByAppendingPathComponent:@"info.json"]];
            NSDictionary *mine = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
            BOOL edited = [mine isKindOfClass:[NSDictionary class]] && [mine[@"identifier"] isEqual:mine[@"name"]];     // the editor writes this
            if (edited || [d isEqualToData:[NSData dataWithContentsOfFile:[from stringByAppendingPathComponent:@"info.json"]]]) continue;
            [fm removeItemAtPath:to error:nil];
        }
        [fm copyItemAtPath:from toPath:to error:nil];
    }
}

static NSString *CxMapLegacySkin(NSString *s) {
    if (!s.length || [s isEqualToString:@"fight"]) return CxDefaultSkinID;
    if ([s isEqualToString:@"platformer"] || [s isEqualToString:@"novel"]) return CxDefaultSkinID;   // those skins are gone
    return s;
}
void CxMigrateSkinPref(void) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if (![ud boolForKey:@"cx.menuSkinsAdded"]) {       // once: saved menu lists lose Analog and Edit Layout and gain Skins
        id raw = [ud objectForKey:CxPrefMenuItems];
        if ([raw isKindOfClass:[NSArray class]]) {
            NSMutableArray *m = [raw mutableCopy];
            [m removeObject:@"analog"]; [m removeObject:@"editLayout"];
            if (![m containsObject:@"skins"]) [m addObject:@"skins"];
            [ud setObject:m forKey:CxPrefMenuItems];
        }
        [ud setBool:YES forKey:@"cx.menuSkinsAdded"];
    }
    NSString *s = CxString(CxPrefSkin), *m = CxMapLegacySkin(s);
    if (![m isEqualToString:s]) CxSet(CxPrefSkin, m);
}

// The skin in use: always a "skin:<folder>" id. @"fight" only when no skin folder can be loaded at all (code-drawn pad).
static NSString *CxCurrentSkin(void) {
    NSString *s = CxMapLegacySkin(CxString(CxPrefSkin));
    NSString *f = [s hasPrefix:@"skin:"] ? CxSkinFolder([s substringFromIndex:5]) : nil;
    if (f && CxLoadSkinInfo(f)) return s;
    f = CxSkinFolder([CxDefaultSkinID substringFromIndex:5]);
    if (f && CxLoadSkinInfo(f)) return CxDefaultSkinID;
    return @"fight";
}

NSString *CxCurrentSkinID(void) { return CxCurrentSkin(); }

int CxActivePlayers(void) {
    for (int n = 4; n >= 1; n--) if (![CxPlayerSource(n) isEqualToString:@"none"]) return n;
    return 1;
}
int CxPadType(int port) {
    const int dualShock = (2 << 8) | RETRO_DEVICE_ANALOG;   // RETRO_DEVICE_PSE_DUALSHOCK: plain ANALOG (5) means "no pad" in the core
    return (port < 0 || port > 3) ? RETRO_DEVICE_JOYPAD : dualShock;   // every pad is a DualShock
}
NSInteger CxControlsViewsOnScreen(void) { return sOnScreen; }

#pragma mark - MFi controller hub (connection order -> player assignment)

@interface CxControllerHub : NSObject
+ (instancetype)shared;
@property (nonatomic, readonly) NSArray<GCController *> *connected;
- (GCController *)controllerForPlayer:(int)player;
@end

@implementation CxControllerHub { NSMutableArray<GCController *> *_list; }
+ (instancetype)shared {
    static CxControllerHub *h; static dispatch_once_t once;
    dispatch_once(&once, ^{ h = [CxControllerHub new]; });
    return h;
}
- (instancetype)init {
    self = [super init];
    _list = [NSMutableArray arrayWithArray:[GCController controllers]];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(didConnect:) name:GCControllerDidConnectNotification object:nil];
    [nc addObserver:self selector:@selector(didDisconnect:) name:GCControllerDidDisconnectNotification object:nil];
    return self;
}
- (NSArray<GCController *> *)connected { return _list; }
- (NSArray<NSNumber *> *)controllerPlayers {
    NSMutableArray *a = [NSMutableArray array];
    for (int n = 1; n <= 4; n++) if ([CxPlayerSource(n) isEqualToString:@"controller"]) [a addObject:@(n)];
    return a;
}
- (GCController *)controllerForPlayer:(int)p {
    NSUInteger i = [[self controllerPlayers] indexOfObject:@(p)];
    if (i == NSNotFound || i >= _list.count) return nil;
    return _list[i];
}
- (int)playerForController:(GCController *)c {
    NSUInteger ci = [_list indexOfObject:c];
    NSArray<NSNumber *> *cp = [self controllerPlayers];
    if (ci == NSNotFound || ci >= cp.count) return 0;
    return cp[ci].intValue;
}
static NSString *CxVendor(GCController *c) { return c.vendorName.length ? c.vendorName : @"Controller"; }
- (void)didConnect:(NSNotification *)n {
    GCController *c = n.object;
    if (![c isKindOfClass:[GCController class]]) return;
    if (![_list containsObject:c]) [_list addObject:c];
    int p = [self playerForController:c];
    CxShowMessage(p ? [NSString stringWithFormat:@"Player %d: %@ connected", p, CxVendor(c)]
                    : [NSString stringWithFormat:@"%@ connected", CxVendor(c)]);
    [[NSNotificationCenter defaultCenter] postNotificationName:CxControllersDidChangeNotification object:nil];
}
- (void)didDisconnect:(NSNotification *)n {
    GCController *c = n.object;
    if (![c isKindOfClass:[GCController class]]) return;
    int p = [self playerForController:c];
    c.extendedGamepad.valueChangedHandler = nil; c.gamepad.valueChangedHandler = nil; c.controllerPausedHandler = nil;
    [_list removeObject:c];
    CxShowMessage(p ? [NSString stringWithFormat:@"Player %d: %@ disconnected", p, CxVendor(c)]
                    : [NSString stringWithFormat:@"%@ disconnected", CxVendor(c)]);
    [[NSNotificationCenter defaultCenter] postNotificationName:CxControllersDidChangeNotification object:nil];
}
@end

NSString *CxControllerNameForPlayer(int player) {
    GCController *c = [[CxControllerHub shared] controllerForPlayer:player];
    return c ? CxVendor(c) : nil;
}

#pragma mark - MFi -> libretro

static void CxMFiPublish(int port) { CxPadMask[port] = sMFiBase[port] | sMFiSys[port]; }
static void CxMFiClear(int port) {
    sMFiBase[port] = 0; sMFiSys[port] = 0; CxPadMask[port] = 0;
    for (int i = 0; i < 4; i++) CxAnalog[port][i] = 0;
}
static int16_t CxAxis(float v) { if (v > 1) v = 1; if (v < -1) v = -1; return (int16_t)(v * 32767.0f); }

static NSDictionary<NSString *, NSString *> *sMFiMap[4];   // per port: action -> element (the player's controller profile)
static void CxReloadMFiMaps(void) {
    for (int p = 0; p < 4; p++)
        sMFiMap[p] = [CxPlayerSource(p + 1) isEqualToString:@"controller"]
            ? [[CxKeyboard shared] controllerMappingForProfile:[[CxKeyboard shared] controllerProfileForPlayer:p + 1]] : nil;
}

// element id -> strength 0...1 (buttons: 0 or 1 for digital ones, the trigger / stick amount for analog ones)
static NSDictionary<NSString *, NSNumber *> *CxElementValues(GCController *c) {
    NSMutableDictionary *v = [NSMutableDictionary dictionaryWithCapacity:20];
    GCExtendedGamepad *e = c.extendedGamepad;
    GCGamepad *g = e ? nil : c.gamepad;
    GCControllerDirectionPad *dp = e ? e.dpad : g.dpad;
    v[@"a"] = @((e ? e.buttonA : g.buttonA).value); v[@"b"] = @((e ? e.buttonB : g.buttonB).value);
    v[@"x"] = @((e ? e.buttonX : g.buttonX).value); v[@"y"] = @((e ? e.buttonY : g.buttonY).value);
    v[@"l1"] = @((e ? e.leftShoulder : g.leftShoulder).value); v[@"r1"] = @((e ? e.rightShoulder : g.rightShoulder).value);
    v[@"dUp"] = @(dp.up.pressed ? 1.0 : 0.0); v[@"dDown"] = @(dp.down.pressed ? 1.0 : 0.0);
    v[@"dLeft"] = @(dp.left.pressed ? 1.0 : 0.0); v[@"dRight"] = @(dp.right.pressed ? 1.0 : 0.0);
    if (e) {
        v[@"l2"] = @(e.leftTrigger.value); v[@"r2"] = @(e.rightTrigger.value);
        float lx = e.leftThumbstick.xAxis.value, ly = e.leftThumbstick.yAxis.value, rx = e.rightThumbstick.xAxis.value, ry = e.rightThumbstick.yAxis.value;
        v[@"lsUp"] = @(MAX(0, ly)); v[@"lsDown"] = @(MAX(0, -ly)); v[@"lsLeft"] = @(MAX(0, -lx)); v[@"lsRight"] = @(MAX(0, lx));   // GC: up is +
        v[@"rsUp"] = @(MAX(0, ry)); v[@"rsDown"] = @(MAX(0, -ry)); v[@"rsLeft"] = @(MAX(0, -rx)); v[@"rsRight"] = @(MAX(0, rx));
    }
    return v;
}

static void CxMFiUpdate(GCController *c, int port) {
    NSDictionary<NSString *, NSNumber *> *vals = CxElementValues(c);
    NSDictionary<NSString *, NSString *> *map = sMFiMap[port] ?: [CxKeyboard defaultControllerMapping];
    uint32_t m = 0;
    float lx = 0, ly = 0, rx = 0, ry = 0;
    for (NSString *a in [CxKeyboard actionIDs]) {
        NSString *el = map[a];
        float v = el.length ? [vals[el] floatValue] : 0;
        if (v <= 0.05f) continue;
        int bit = [CxKeyboard bitForAction:a];
        if (bit >= 0) { if (v > 0.5f) m |= CxBit(bit); continue; }
        if ([a isEqualToString:@"lsUp"]) ly -= v; else if ([a isEqualToString:@"lsDown"]) ly += v;
        else if ([a isEqualToString:@"lsLeft"]) lx -= v; else if ([a isEqualToString:@"lsRight"]) lx += v;
        else if ([a isEqualToString:@"rsUp"]) ry -= v; else if ([a isEqualToString:@"rsDown"]) ry += v;
        else if ([a isEqualToString:@"rsLeft"]) rx -= v; else if ([a isEqualToString:@"rsRight"]) rx += v;
    }
    CxAnalog[port][0] = CxAxis(lx); CxAnalog[port][1] = CxAxis(ly);
    CxAnalog[port][2] = CxAxis(rx); CxAnalog[port][3] = CxAxis(ry);
    if ([map[@"up"] isEqualToString:@"dUp"] && c.extendedGamepad) {   // default D-pad: the left stick also drives it, for games without analog support
        if ([vals[@"lsUp"] floatValue] > 0.5f) m |= CxBit(RETRO_PAD_UP);
        if ([vals[@"lsDown"] floatValue] > 0.5f) m |= CxBit(RETRO_PAD_DOWN);
        if ([vals[@"lsLeft"] floatValue] > 0.5f) m |= CxBit(RETRO_PAD_LEFT);
        if ([vals[@"lsRight"] floatValue] > 0.5f) m |= CxBit(RETRO_PAD_RIGHT);
    }
    sMFiBase[port] = m;
    CxMFiPublish(port);
}

static BOOL sCapturing;
BOOL CxControllerCaptureActive(void) { return sCapturing; }
BOOL CxControllerCaptureStart(void (^handler)(NSString *element)) {
    NSArray<GCController *> *list = [GCController controllers];
    if (!list.count) return NO;
    sCapturing = YES;
    __block BOOL done = NO;
    void (^check)(GCController *) = ^(GCController *c) {
        if (done) return;
        NSDictionary<NSString *, NSNumber *> *v = CxElementValues(c);
        for (NSString *e in [CxKeyboard elementIDs]) {
            if ([v[e] floatValue] <= 0.6f) continue;
            done = YES;
            dispatch_async(dispatch_get_main_queue(), ^{ CxControllerCaptureStop(); handler(e); });
            return;
        }
    };
    for (GCController *c in list) {
        c.controllerPausedHandler = nil;
        __weak GCController *wc = c;
        if (c.extendedGamepad) c.extendedGamepad.valueChangedHandler = ^(GCExtendedGamepad *gp, GCControllerElement *el) { GCController *s = wc; if (s) check(s); };
        else c.gamepad.valueChangedHandler = ^(GCGamepad *gp, GCControllerElement *el) { GCController *s = wc; if (s) check(s); };
    }
    return YES;
}
void CxControllerCaptureStop(void) {
    sCapturing = NO;
    for (GCController *c in [GCController controllers]) {
        c.extendedGamepad.valueChangedHandler = nil; c.gamepad.valueChangedHandler = nil; c.controllerPausedHandler = nil;
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:CxControllersDidChangeNotification object:nil];   // running games take their controllers back
}

#pragma mark - One on-screen pad (a player's buttons)

static UIColor *CxLit(BOOL on) { return [UIColor colorWithWhite:1 alpha:on ? 0.9 : 0.36]; }   // the whole layer is faded by the opacity pref

@protocol CxPadLike <NSObject>
- (void)layoutInSize:(CGSize)size;
- (BOOL)hitsPoint:(CGPoint)p;
- (void)updateWithTouches:(NSArray<UITouch *> *)active began:(NSSet *)began inView:(UIView *)v hold:(BOOL)hold;
- (void)clearLatch;
- (void)reset;
@end

@interface CxPadModel : NSObject <CxPadLike>
@property (nonatomic) CGFloat topOffset;   // compact pads: y of the first row (moved down when a skin has a menu button at the top)
- (instancetype)initWithPort:(int)port compact:(BOOL)compact skin:(NSString *)skin container:(UIView *)ui;
- (void)layoutInSize:(CGSize)size;
- (BOOL)hitsPoint:(CGPoint)p;
- (void)updateWithTouches:(NSArray<UITouch *> *)active began:(NSSet *)began inView:(UIView *)v hold:(BOOL)hold;
- (void)clearLatch;
- (void)reset;
@end

@implementation CxPadModel {
    int _port; BOOL _compact, _stickMode, _novel;
    int _ids[8]; CGRect _rects[8]; UILabel *_btn[8];
    UILabel *_dir[4]; CGPoint _dc; CGFloat _ds, _slop;
    CGRect _zone; CGFloat _stickR; CGPoint _rest, _stickOrigin;
    UIView *_ring, *_knob;
    __weak UITouch *_stickTouch;
    uint32_t _latch;
    UIView *_ui;
}

// A solid triangle drawn as a path (the text arrows turn into emoji on iOS). dir: 0 up, 1 down, 2 left, 3 right.
UIImage *CxArrowImage(int dir, CGFloat size, UIColor *color) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0);
    CGContextRef g = UIGraphicsGetCurrentContext();
    CGContextTranslateCTM(g, size / 2, size / 2);
    CGContextRotateCTM(g, dir == 1 ? M_PI : (dir == 2 ? -M_PI_2 : (dir == 3 ? M_PI_2 : 0)));
    UIBezierPath *p = [UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(0, -size * 0.34)];
    [p addLineToPoint:CGPointMake(size * 0.42, size * 0.34)];
    [p addLineToPoint:CGPointMake(-size * 0.42, size * 0.34)];
    [p closePath];
    [color setFill]; [p fill];
    UIImage *i = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return i;
}

- (UILabel *)mk:(NSString *)t size:(CGFloat)sz {
    UILabel *l = [UILabel new];
    l.text = t; l.textColor = [UIColor whiteColor]; l.textAlignment = NSTextAlignmentCenter;
    l.font = [UIFont boldSystemFontOfSize:sz]; l.backgroundColor = CxLit(NO);
    l.layer.borderColor = [UIColor whiteColor].CGColor; l.layer.borderWidth = 1;
    l.userInteractionEnabled = NO; l.clipsToBounds = YES;
    [_ui addSubview:l];
    return l;
}

- (instancetype)initWithPort:(int)port compact:(BOOL)compact skin:(NSString *)skin container:(UIView *)ui {
    self = [super init];
    _port = port; _compact = compact; _ui = ui;
    _stickMode = (!compact && port == 0 && [skin isEqualToString:@"platformer"]);
    _novel = (!compact && port == 0 && [skin isEqualToString:@"novel"]);
    _slop = compact ? 3 : 10;
    _topOffset = 6;
    static const int ids[8] = { RETRO_PAD_X, RETRO_PAD_B, RETRO_PAD_Y, RETRO_PAD_A, RETRO_PAD_L, RETRO_PAD_R, RETRO_PAD_SELECT, RETRO_PAD_START };
    NSArray *names = compact ? @[@"△", @"✕", @"□", @"○", @"L1", @"R1", @"SEL", @"STA"]
                             : @[@"△", @"✕", @"□", @"○", @"L1", @"R1", @"SELECT", @"START"];
    for (int i = 0; i < 8; i++) {
        _ids[i] = ids[i];
        _btn[i] = [self mk:names[i] size:compact ? (i < 4 ? 14 : 10) : (i < 4 ? 26 : 16)];
    }
    if (_stickMode) {
        _ring = [UIView new]; _ring.userInteractionEnabled = NO;
        _ring.backgroundColor = [UIColor colorWithWhite:1 alpha:0.14];
        _ring.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.8].CGColor; _ring.layer.borderWidth = 2;
        _knob = [UIView new]; _knob.userInteractionEnabled = NO;
        _knob.backgroundColor = [UIColor colorWithWhite:1 alpha:0.55];
        [_ui addSubview:_ring]; [_ui addSubview:_knob];
    } else {
        for (int i = 0; i < 4; i++) {
            _dir[i] = [self mk:@"" size:12];
            UIImageView *a = [[UIImageView alloc] initWithImage:CxArrowImage(i, compact ? 16 : 28, [UIColor whiteColor])];
            a.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
            [_dir[i] addSubview:a];   // centred when the key gets its size
        }
    }
    return self;
}

- (void)layoutInSize:(CGSize)sz {
    CGFloat W = sz.width, H = sz.height;
    if (_compact) [self layoutCompactW:W H:H]; else [self layoutFullW:W H:H];
    for (int i = 0; i < 8; i++) {
        _btn[i].frame = _rects[i];
        _btn[i].layer.cornerRadius = i < 4 ? _rects[i].size.width / 2 : 8;
    }
    if (!_stickMode) {
        CGFloat s = _ds;
        CGPoint dp[4] = { CGPointMake(_dc.x, _dc.y - s), CGPointMake(_dc.x, _dc.y + s), CGPointMake(_dc.x - s, _dc.y), CGPointMake(_dc.x + s, _dc.y) };
        for (int i = 0; i < 4; i++) {
            _dir[i].bounds = CGRectMake(0, 0, s - (_compact ? 2 : 0), s - (_compact ? 2 : 0));
            _dir[i].center = dp[i]; _dir[i].layer.cornerRadius = _compact ? 6 : 10;
            UIView *a = _dir[i].subviews.firstObject;
            a.center = CGPointMake(_dir[i].bounds.size.width / 2, _dir[i].bounds.size.height / 2);
        }
    } else if (!_stickTouch) {
        [self placeStickAt:_rest knob:_rest alpha:0.45];
    }
}

- (void)layoutFullW:(CGFloat)W H:(CGFloat)H {
    CGFloat s = H > 500 ? 72 : 52;
    CGFloat dy = _novel ? MAX(0, MIN(H * 0.22, H - 40 - 3 * s - 110)) : 0;   // visual novels: everything sits higher
    CGPoint pc = CGPointMake(40 + 1.5 * s, H - 40 - 1.5 * s - dy), fc = CGPointMake(W - 40 - 1.5 * s, H - 40 - 1.5 * s - dy);
    _dc = pc; _ds = s;
    CGFloat shY = _novel ? pc.y - 1.5 * s - 64 : 20;
    _rects[0] = CGRectMake(fc.x - s / 2, fc.y - s - s / 2, s, s);
    _rects[1] = CGRectMake(fc.x - s / 2, fc.y + s - s / 2, s, s);
    _rects[2] = CGRectMake(fc.x - s - s / 2, fc.y - s / 2, s, s);
    _rects[3] = CGRectMake(fc.x + s - s / 2, fc.y - s / 2, s, s);
    _rects[4] = CGRectMake(40, shY, 100, 50);
    _rects[5] = CGRectMake(W - 140, shY, 100, 50);
    _rects[6] = CGRectMake(W / 2 - 110, H - 60 - dy, 100, 40);
    _rects[7] = CGRectMake(W / 2 + 10, H - 60 - dy, 100, 40);
    if (_stickMode) {
        _zone = CGRectMake(0, H * 0.4, W * 0.36, H * 0.6);
        _stickR = s * 1.3; _rest = pc;
    }
}

- (void)layoutCompactW:(CGFloat)W H:(CGFloat)H {
    // Players 2-4 share the top edge. Only the ones set to Touch take a slot, so fewer players get bigger pads.
    int count = 0, slot = 0;
    for (int n = 2; n <= 4; n++) if ([CxPlayerSource(n) isEqualToString:@"touch"]) { if (n - 1 < _port) slot++; count++; }
    CGFloat margin = H > W ? 8 : (CxIsPhone() ? 70 : 160);       // landscape: stay clear of Player 1's shoulder buttons
    CGFloat sw = (W - 2 * margin) / MAX(1, count), pw = MIN(264, sw - 8), k = pw / 220.0;
    CGFloat x0 = margin + slot * sw + (sw - pw) / 2, y0 = _topOffset, c = 30 * k, shH = 24 * k, shW = 70 * k;
    CGFloat cy = y0 + shH + 6 * k + 1.5 * c;
    CGPoint fc = CGPointMake(x0 + pw - 1.5 * c, cy);
    _dc = CGPointMake(x0 + 1.5 * c, cy); _ds = c;
    CGFloat b = c - 2;
    _rects[0] = CGRectMake(fc.x - b / 2, fc.y - c - b / 2, b, b);
    _rects[1] = CGRectMake(fc.x - b / 2, fc.y + c - b / 2, b, b);
    _rects[2] = CGRectMake(fc.x - c - b / 2, fc.y - b / 2, b, b);
    _rects[3] = CGRectMake(fc.x + c - b / 2, fc.y - b / 2, b, b);
    _rects[4] = CGRectMake(x0, y0, shW, shH);
    _rects[5] = CGRectMake(x0 + pw - shW, y0, shW, shH);
    _rects[6] = CGRectMake(x0 + pw / 2 - 20 * k, cy - 24 * k, 40 * k, 22 * k);
    _rects[7] = CGRectMake(x0 + pw / 2 - 20 * k, cy + 2 * k, 40 * k, 22 * k);
}

- (void)placeStickAt:(CGPoint)ring knob:(CGPoint)knob alpha:(CGFloat)a {
    _ring.bounds = CGRectMake(0, 0, _stickR * 2, _stickR * 2); _ring.center = ring; _ring.layer.cornerRadius = _stickR;
    CGFloat kd = _stickR * 0.9;
    _knob.bounds = CGRectMake(0, 0, kd, kd); _knob.center = knob; _knob.layer.cornerRadius = kd / 2;
    _ring.alpha = a; _knob.alpha = a;
}

- (BOOL)hitsPoint:(CGPoint)p {
    for (int i = 0; i < 8; i++) if (CGRectContainsPoint(CGRectInset(_rects[i], -_slop, -_slop), p)) return YES;
    if (_stickMode) return CGRectContainsPoint(_zone, p);
    return hypotf(p.x - _dc.x, p.y - _dc.y) < _ds * 2.1;
}

- (uint32_t)maskAtPoint:(CGPoint)p {
    uint32_t m = 0;
    for (int i = 0; i < 8; i++)   // slightly oversized hit boxes: touching the gap presses both neighbours
        if (CGRectContainsPoint(CGRectInset(_rects[i], -_slop, -_slop), p)) m |= CxBit(_ids[i]);
    if (!_stickMode) {
        CGFloat dx = p.x - _dc.x, dy = p.y - _dc.y, d = hypotf(dx, dy);
        if (d > _ds * 0.3 && d < _ds * 2.1) {   // 8-way: each direction covers a 135 degree wedge
            if (dy / d < -0.38) m |= CxBit(RETRO_PAD_UP);
            if (dy / d >  0.38) m |= CxBit(RETRO_PAD_DOWN);
            if (dx / d < -0.38) m |= CxBit(RETRO_PAD_LEFT);
            if (dx / d >  0.38) m |= CxBit(RETRO_PAD_RIGHT);
        }
    }
    return m;
}

- (void)show:(uint32_t)m {
    for (int i = 0; i < 8; i++) _btn[i].backgroundColor = CxLit((m >> _ids[i]) & 1);
    if (!_stickMode) for (int j = 0; j < 4; j++) _dir[j].backgroundColor = CxLit((m >> (RETRO_PAD_UP + j)) & 1);
}

- (void)updateWithTouches:(NSArray<UITouch *> *)active began:(NSSet *)began inView:(UIView *)v hold:(BOOL)hold {
    uint32_t momentary = 0, stickBits = 0;
    BOOL stickAlive = NO;
    for (UITouch *t in active) {
        CGPoint p = [t locationInView:v];
        BOOL isBegan = [began containsObject:t];
        uint32_t tm = [self maskAtPoint:p];
        if (hold) { if (isBegan) _latch ^= tm; }      // hold mode: a new touch flips the latch
        else momentary |= tm;
        if (_stickMode) {
            if (!_stickTouch && isBegan && CGRectContainsPoint(_zone, p)) { _stickTouch = t; _stickOrigin = p; }
            if (t == _stickTouch) {
                stickAlive = YES;
                CGFloat dx = p.x - _stickOrigin.x, dy = p.y - _stickOrigin.y, d = hypotf(dx, dy), nx = 0, ny = 0, f = 0;
                if (d > 0) { f = MIN(d, _stickR) / _stickR; nx = dx / d * f; ny = dy / d * f; }
                if (f < 0.1) { nx = 0; ny = 0; }
                CxAnalog[_port][0] = (int16_t)(nx * 32767.0f);
                CxAnalog[_port][1] = (int16_t)(ny * 32767.0f);
                CxAnalog[_port][2] = 0; CxAnalog[_port][3] = 0;
                CGFloat mag = hypotf(nx, ny);
                if (mag > 0.35) {   // the stick also presses the D-pad so games without analog support still work
                    if (ny / mag < -0.38) stickBits |= CxBit(RETRO_PAD_UP);
                    if (ny / mag >  0.38) stickBits |= CxBit(RETRO_PAD_DOWN);
                    if (nx / mag < -0.38) stickBits |= CxBit(RETRO_PAD_LEFT);
                    if (nx / mag >  0.38) stickBits |= CxBit(RETRO_PAD_RIGHT);
                }
                [self placeStickAt:_stickOrigin knob:CGPointMake(_stickOrigin.x + nx * _stickR, _stickOrigin.y + ny * _stickR) alpha:1];
            }
        }
    }
    if (_stickMode && !stickAlive) {
        _stickTouch = nil;
        for (int i = 0; i < 4; i++) CxAnalog[_port][i] = 0;
        [self placeStickAt:_rest knob:_rest alpha:0.45];
    }
    uint32_t m = (hold ? _latch : momentary) | stickBits;
    CxPadMask[_port] = m;
    [self show:m];
}

- (void)clearLatch { _latch = 0; }

- (void)reset {
    _latch = 0; _stickTouch = nil;
    CxPadMask[_port] = 0;
    for (int i = 0; i < 4; i++) CxAnalog[_port][i] = 0;
    [self show:0];
    if (_stickMode) [self placeStickAt:_rest knob:_rest alpha:0.45];
}

@end

#pragma mark - Skin pad (Player 1: any skin folder)

static UIImage *CxRenderPDFPage(NSString *path, size_t pageNumber, CGSize size) {   // one page scaled to size, transparent background
    if (!path.length || size.width < 1 || size.height < 1) return nil;
    CGPDFDocumentRef doc = CGPDFDocumentCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path]);
    if (!doc) return nil;
    CGPDFPageRef page = pageNumber <= CGPDFDocumentGetNumberOfPages(doc) ? CGPDFDocumentGetPage(doc, pageNumber) : NULL;
    UIImage *img = nil;
    if (page) {
        CGRect box = CGPDFPageGetBoxRect(page, kCGPDFCropBox);
        if (box.size.width > 0 && box.size.height > 0) {
            UIGraphicsBeginImageContextWithOptions(size, NO, 0);   // no fill: whatever the PDF does not paint stays clear
            CGContextRef ctx = UIGraphicsGetCurrentContext();
            CGContextTranslateCTM(ctx, 0, size.height);
            CGContextScaleCTM(ctx, 1, -1);
            CGContextScaleCTM(ctx, size.width / box.size.width, size.height / box.size.height);
            CGContextTranslateCTM(ctx, -box.origin.x, -box.origin.y);
            CGContextDrawPDFPage(ctx, page);
            img = UIGraphicsGetImageFromCurrentImageContext();
            UIGraphicsEndImageContext();
        }
    }
    CGPDFDocumentRelease(doc);
    return img;
}
static UIImage *CxRenderPDF(NSString *path, CGSize size) { return CxRenderPDFPage(path, 1, size); }

// Button art with a small cache (a skin has about 16 of them). Page 1 = normal, page 2 = pressed (a D-pad has 4 more: up, right, down, left).
static UIImage *CxButtonImage(NSString *path, size_t page, CGSize size) {
    static NSCache *cache; static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; cache.totalCostLimit = 6 * 1024 * 1024; });
    NSString *key = [NSString stringWithFormat:@"%@|%zu|%.0fx%.0f", path, page, size.width, size.height];
    UIImage *img = [cache objectForKey:key];
    if (!img) { img = CxRenderPDFPage(path, page, size); if (img) [cache setObject:img forKey:key cost:(NSUInteger)(size.width * size.height * 4)]; }
    return img;
}
// A skin's art file: in its own folder first, else among the bundled button art.
NSString *CxSkinAssetPath(NSString *dir, NSString *file) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *p = dir.length ? [dir stringByAppendingPathComponent:file.lastPathComponent] : nil;
    if (p && [fm fileExistsAtPath:p]) return p;
    NSString *b = [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:[@"buttons" stringByAppendingPathComponent:file.lastPathComponent]];
    return [fm fileExistsAtPath:b] ? b : nil;
}

static UIEdgeInsets CxSkinEdges(id dict, UIEdgeInsets base) {   // per-side override of the inherited extendedEdges
    UIEdgeInsets r = base;
    if (![dict isKindOfClass:[NSDictionary class]]) return r;
    if (dict[@"left"]) r.left = [dict[@"left"] floatValue];
    if (dict[@"right"]) r.right = [dict[@"right"] floatValue];
    if (dict[@"top"]) r.top = [dict[@"top"] floatValue];
    if (dict[@"bottom"]) r.bottom = [dict[@"bottom"] floatValue];
    return r;
}
static CGRect CxSkinRect(NSDictionary *d) {
    return CGRectMake([d[@"x"] floatValue], [d[@"y"] floatValue], [d[@"width"] floatValue], [d[@"height"] floatValue]);
}
static CGRect CxSkinHit(CGRect r, UIEdgeInsets e) {
    return CGRectMake(r.origin.x - e.left, r.origin.y - e.top, r.size.width + e.left + e.right, r.size.height + e.top + e.bottom);
}
static CGRect CxScaleRect(CGRect r, CGFloat sx, CGFloat sy) { return CGRectMake(r.origin.x * sx, r.origin.y * sy, r.size.width * sx, r.size.height * sy); }

// Where a skin's controls go in a view of this size. Landscape: the whole view. Portrait: a band along the bottom, as wide as the
// view and as tall as the art's own shape (its mapping size) says; the game picture takes the space above it.
static CGRect CxSkinArea(NSDictionary *info, BOOL portrait, CGSize size) {
    CGRect full = CGRectMake(0, 0, size.width, size.height);
    if (!portrait && info && CxIsPhone()) {       // phone landscape art may be a little shorter than the screen: sit at the bottom
        NSDictionary *m = info[@"layout"][@"mappingSize"];
        CGFloat h = [m[@"width"] floatValue] > 0 ? size.width * [m[@"height"] floatValue] / [m[@"width"] floatValue] : 0;
        return (h > 0 && h < size.height) ? CGRectMake(0, size.height - h, size.width, h) : full;
    }
    if (!portrait || !info) return full;
    NSDictionary *lay = info[@"pLayout"] ?: info[@"layout"];      // a skin without portrait art: the landscape art, smaller
    CGFloat mw = [lay[@"mappingSize"][@"width"] floatValue], mh = [lay[@"mappingSize"][@"height"] floatValue];
    if (mw <= 0 || mh <= 0) return full;
    CGFloat h = size.width * mh / mw;
    h = MAX(0, MIN(h, size.height - size.width * 0.5));            // always leave room for the picture
    return CGRectMake(0, size.height - h, size.width, h);
}

UIImage *CxSkinButtonImage(NSString *path, size_t page, CGSize size) { return CxButtonImage(path, page, size); }
NSDictionary *CxCurrentSkinInfo(void) {
    NSString *sk = CxCurrentSkin();
    NSString *f = [sk hasPrefix:@"skin:"] ? CxSkinFolder([sk substringFromIndex:5]) : nil;
    return f ? CxLoadSkinInfo(f) : nil;
}

CGRect CxGameRectForSize(CGSize size) {
    CGRect full = CGRectMake(0, 0, size.width, size.height);
    if (size.height <= size.width || ![CxPlayerSource(1) isEqualToString:@"touch"]) return full;
    NSString *sk = CxCurrentSkin();
    NSString *f = [sk hasPrefix:@"skin:"] ? CxSkinFolder([sk substringFromIndex:5]) : nil;
    NSDictionary *info = f ? CxLoadSkinInfo(f) : nil;
    if (!info) return full;
    CGRect area = CxSkinArea(info, YES, size);
    return CGRectMake(0, 0, size.width, area.origin.y);
}

#define CxMaxButtons 14

@interface CxSkinPad : NSObject <CxPadLike>
@property (nonatomic, copy) void (^onMenu)(void);
@property (nonatomic, readonly) BOOL hasMenu;
- (instancetype)initWithSkinName:(NSString *)name port:(int)port container:(UIView *)ui portrait:(BOOL)portrait;   // nil when the skin cannot be loaded
@end

@implementation CxSkinPad {
    NSDictionary *_info; BOOL _portrait;
    BOOL _flat; NSString *_dir;                       // flat skin: per-button art
    UIImageView *_art[CxMaxButtons]; NSString *_artFile[CxMaxButtons];
    UIImageView *_dpadArt; NSString *_dpadFile;
    UIImageView *_menuArt, *_menuArtP; NSString *_menuFile;
    UIImageView *_stickBase[2]; NSString *_stickBaseFile[2], *_stickHeadFile[2];
    int _port;
    UIView *_ui;
    NSString *_pdf;
    CGSize _mapSize;
    CGFloat _sx, _sy;
    CGRect _mapRect[CxMaxButtons], _mapHit[CxMaxButtons], _rect[CxMaxButtons], _hit[CxMaxButtons];
    int _bit[CxMaxButtons]; int _count;
    UIView *_hl[CxMaxButtons];
    CGRect _mapDpad, _mapDpadHit, _dpad, _dpadHit; BOOL _hasDpad;
    UIView *_arm[4];
    CGRect _mapMenu, _mapMenuHit, _menu, _menuHit; BOOL _hasMenuRect;
    CGRect _mapStick[2], _mapStickHit[2], _stick[2], _stickHit[2];   // 0 = left stick, 1 = right stick
    BOOL _hasStick[2], _floating[2];
    CGFloat _mapRadius[2];
    CGPoint _mapRest[2], _rest[2], _stickOrigin[2];
    UITouch *_stickTouch[2];
    BOOL _jumped[2];                                  // Stick Touch: the stick is at the finger until it lifts
    UIView *_ring[2], *_knob[2];
    UIImageView *_img; CGSize _imgSize;
    __weak UITouch *_menuTouch; BOOL _menuDown; CGPoint _menuLast;
    uint32_t _latch;
}

- (BOOL)hasMenu { return _hasMenuRect; }

- (instancetype)initWithSkinName:(NSString *)name port:(int)port container:(UIView *)ui portrait:(BOOL)portrait {
    NSString *folder = CxSkinFolder(name);
    NSDictionary *info = folder ? CxLoadSkinInfo(folder) : nil;
    if (!info) return nil;
    self = [super init];
    _info = info; _portrait = portrait; _flat = [info[@"flat"] boolValue]; _dir = info[@"dir"];
    BOOL usePortrait = portrait && info[@"pLayout"];
    _port = port; _ui = ui; _pdf = usePortrait ? info[@"pPdf"] : info[@"pdf"];
    NSDictionary *layout = usePortrait ? info[@"pLayout"] : info[@"layout"];
    _mapSize = CGSizeMake([layout[@"mappingSize"][@"width"] floatValue], [layout[@"mappingSize"][@"height"] floatValue]);
    if (_mapSize.width <= 0 || _mapSize.height <= 0) return nil;
    UIEdgeInsets base = CxSkinEdges(layout[@"extendedEdges"], UIEdgeInsetsZero);
    static const int bits[CxMaxButtons] = { RETRO_PAD_X, RETRO_PAD_Y, RETRO_PAD_A, RETRO_PAD_B, RETRO_PAD_L, RETRO_PAD_L, RETRO_PAD_R, RETRO_PAD_R,
                                            CX_PAD_L2, CX_PAD_R2, CX_PAD_L3, CX_PAD_R3, RETRO_PAD_SELECT, RETRO_PAD_START };
    NSArray *names = @[@"triangle", @"square", @"circle", @"cross", @"l", @"l1", @"r", @"r1", @"l2", @"r2", @"l3", @"r3", @"select", @"start"];
    _img = [UIImageView new]; _img.userInteractionEnabled = NO;
    [_ui addSubview:_img];
    if (_flat) {                       // the layers below the buttons: background art, then each control's art
        for (int i = 0; i < 2; i++) { _stickBase[i] = [UIImageView new]; _stickBase[i].userInteractionEnabled = NO; [_ui addSubview:_stickBase[i]]; }
        _dpadArt = [UIImageView new]; _dpadArt.userInteractionEnabled = NO; [_ui addSubview:_dpadArt];
    }
    for (int i = 0; i < CxMaxButtons; i++) {                 // controls the skin does not have simply stay absent
        NSDictionary *d = layout[names[i]];
        if (![d isKindOfClass:[NSDictionary class]]) continue;
        CGRect r = CxSkinRect(d);
        if (r.size.width <= 0 || r.size.height <= 0) continue;
        _mapRect[_count] = r;
        _mapHit[_count] = CxSkinHit(r, CxSkinEdges(d[@"extendedEdges"], base));
        _bit[_count] = bits[i];
        if (_flat && [d[@"asset"] isKindOfClass:[NSString class]]) {
            _artFile[_count] = d[@"asset"];
            _art[_count] = [UIImageView new]; _art[_count].userInteractionEnabled = NO; [_ui addSubview:_art[_count]];
            _hl[_count] = [UIImageView new]; _hl[_count].hidden = YES; _hl[_count].userInteractionEnabled = NO; [_ui addSubview:_hl[_count]];   // pressed art (page 2)
        } else
        _hl[_count] = [self highlightView];
        _count++;
    }
    NSDictionary *dp = layout[@"dpad"];
    if ([dp isKindOfClass:[NSDictionary class]] && [dp[@"width"] floatValue] > 0) {
        _mapDpad = CxSkinRect(dp);
        _mapDpadHit = CxSkinHit(_mapDpad, CxSkinEdges(dp[@"extendedEdges"], base));
        _hasDpad = YES;
        if (_flat && [dp[@"asset"] isKindOfClass:[NSString class]]) {
            _dpadFile = dp[@"asset"];
            for (int i = 0; i < 4; i++) { _arm[i] = [UIImageView new]; _arm[i].hidden = YES; _arm[i].userInteractionEnabled = NO; [_ui addSubview:_arm[i]]; }   // pages 2...5
        } else
        for (int i = 0; i < 4; i++) _arm[i] = [self highlightView];
    }
    NSDictionary *mn = layout[@"menu"];
    if ([mn isKindOfClass:[NSDictionary class]] && [mn[@"width"] floatValue] > 0) {
        _mapMenu = CxSkinRect(mn);
        _mapMenuHit = CxSkinHit(_mapMenu, CxSkinEdges(mn[@"extendedEdges"], base));
        _hasMenuRect = YES;
        if (_flat && [mn[@"asset"] isKindOfClass:[NSString class]]) {
            _menuFile = mn[@"asset"];
            _menuArt = [UIImageView new]; _menuArt.userInteractionEnabled = NO; [_ui addSubview:_menuArt];
            _menuArtP = [UIImageView new]; _menuArtP.hidden = YES; _menuArtP.userInteractionEnabled = NO; [_ui addSubview:_menuArtP];
        }
    }
    for (int i = 0; i < 2; i++) {                            // analog sticks: fixed (art shows the stick) or "floating" (circle appears under the thumb)
        NSDictionary *sd = layout[i ? @"rightStick" : @"leftStick"];
        if (![sd isKindOfClass:[NSDictionary class]] || [sd[@"width"] floatValue] <= 0) continue;
        _mapStick[i] = CxSkinRect(sd);
        _mapStickHit[i] = CxSkinHit(_mapStick[i], CxSkinEdges(sd[@"extendedEdges"], base));
        _hasStick[i] = YES;
        _floating[i] = [sd[@"floating"] boolValue];
        _mapRadius[i] = [sd[@"radius"] floatValue] > 0 ? [sd[@"radius"] floatValue] : 94;
        NSDictionary *rest = sd[@"rest"];
        _mapRest[i] = [rest isKindOfClass:[NSDictionary class]] ? CGPointMake([rest[@"x"] floatValue], [rest[@"y"] floatValue])
                                                               : CGPointMake(CGRectGetMidX(_mapStick[i]), CGRectGetMidY(_mapStick[i]));
        if (_floating[i]) {
            _ring[i] = [UIView new]; _ring[i].userInteractionEnabled = NO;
            _ring[i].backgroundColor = [UIColor colorWithWhite:1 alpha:0.14];
            _ring[i].layer.borderColor = [UIColor colorWithWhite:1 alpha:0.8].CGColor; _ring[i].layer.borderWidth = 2;
            [_ui addSubview:_ring[i]];
        }
        if (_flat && [sd[@"head"] isKindOfClass:[NSString class]]) {       // art for the base and a head sprite that follows the thumb
            _stickBaseFile[i] = sd[@"asset"]; _stickHeadFile[i] = sd[@"head"];
            _knob[i] = [UIImageView new]; _knob[i].userInteractionEnabled = NO;
            [_ui addSubview:_knob[i]];
            continue;
        }
        _knob[i] = [UIView new]; _knob[i].userInteractionEnabled = NO;
        _knob[i].backgroundColor = [UIColor colorWithWhite:1 alpha:0.55]; _knob[i].hidden = !_floating[i];
        [_ui addSubview:_knob[i]];
    }
    return self;
}

- (UIView *)highlightView {
    UIView *v = [UIView new];
    v.backgroundColor = [UIColor colorWithWhite:1 alpha:0.45]; v.hidden = YES; v.userInteractionEnabled = NO;
    [_ui addSubview:v];
    return v;
}

// ring (floating sticks only) and knob for stick i; `active` NO = resting look
- (void)placeStick:(int)i center:(CGPoint)c knob:(CGPoint)k active:(BOOL)active {
    if (_stickHeadFile[i]) {         // art head: as big as the base art, always shown, travels over half the base
        CGSize hs = _stick[i].size;
        _knob[i].bounds = CGRectMake(0, 0, hs.width, hs.height);
        _knob[i].center = CGPointMake(c.x + (k.x - c.x) * 0.5, c.y + (k.y - c.y) * 0.5);
        _knob[i].hidden = NO;
        return;
    }
    CGFloat R = _floating[i] ? _mapRadius[i] * _sx : MIN(_stick[i].size.width, _stick[i].size.height) / 2;
    CGFloat kd = R * (_floating[i] ? 0.9 : 0.8);
    if (_floating[i]) {
        _ring[i].bounds = CGRectMake(0, 0, R * 2, R * 2); _ring[i].center = c; _ring[i].layer.cornerRadius = R;
        _ring[i].alpha = active ? 1 : 0.45; _knob[i].alpha = active ? 1 : 0.45;
    } else {
        _knob[i].hidden = !active;
    }
    _knob[i].bounds = CGRectMake(0, 0, kd, kd); _knob[i].center = k; _knob[i].layer.cornerRadius = kd / 2;
}

- (void)layoutInSize:(CGSize)sz {
    CGRect area = CxSkinArea(_info, _portrait, sz);
    CGFloat ox = area.origin.x, oy = area.origin.y;
    _sx = area.size.width / _mapSize.width; _sy = area.size.height / _mapSize.height;
    for (int i = 0; i < _count; i++) {
        _rect[i] = CGRectOffset(CxScaleRect(_mapRect[i], _sx, _sy), ox, oy); _hit[i] = CGRectOffset(CxScaleRect(_mapHit[i], _sx, _sy), ox, oy);
        _hl[i].frame = _rect[i]; _hl[i].layer.cornerRadius = MIN(_rect[i].size.width, _rect[i].size.height) / 2;
    }
    if (_hasDpad) {
        _dpad = CGRectOffset(CxScaleRect(_mapDpad, _sx, _sy), ox, oy); _dpadHit = CGRectOffset(CxScaleRect(_mapDpadHit, _sx, _sy), ox, oy);
        CGFloat x = _dpad.origin.x, y = _dpad.origin.y, w = _dpad.size.width, h = _dpad.size.height;
        _arm[0].frame = CGRectMake(x + w / 3, y, w / 3, h / 3);               // up
        _arm[1].frame = CGRectMake(x + w / 3, y + 2 * h / 3, w / 3, h / 3);   // down
        _arm[2].frame = CGRectMake(x, y + h / 3, w / 3, h / 3);               // left
        _arm[3].frame = CGRectMake(x + 2 * w / 3, y + h / 3, w / 3, h / 3);   // right
        for (int i = 0; i < 4; i++) _arm[i].layer.cornerRadius = 10;
    }
    if (_hasMenuRect) { _menu = CGRectOffset(CxScaleRect(_mapMenu, _sx, _sy), ox, oy); _menuHit = CGRectOffset(CxScaleRect(_mapMenuHit, _sx, _sy), ox, oy); }
    for (int i = 0; i < 2; i++) {
        if (!_hasStick[i]) continue;
        _stick[i] = CGRectOffset(CxScaleRect(_mapStick[i], _sx, _sy), ox, oy); _stickHit[i] = CGRectOffset(CxScaleRect(_mapStickHit[i], _sx, _sy), ox, oy);
        _rest[i] = CGPointMake(_mapRest[i].x * _sx + ox, _mapRest[i].y * _sy + oy);
        if (!_stickTouch[i]) [self placeStick:i center:_rest[i] knob:_rest[i] active:NO];
    }
    if (_flat) {                                              // per-button art: page 1 normal, page 2 pressed
        for (int i = 0; i < _count; i++) {
            if (!_art[i]) continue;
            NSString *f = CxSkinAssetPath(_dir, _artFile[i]);
            _art[i].frame = _rect[i]; _hl[i].frame = _rect[i];
            _art[i].image = CxButtonImage(f, 1, _rect[i].size); ((UIImageView *)_hl[i]).image = CxButtonImage(f, 2, _rect[i].size);
        }
        if (_hasDpad && _dpadFile) {
            NSString *f = CxSkinAssetPath(_dir, _dpadFile);
            _dpadArt.frame = _dpad; _dpadArt.image = CxButtonImage(f, 1, _dpad.size);
            static const size_t armPage[4] = { 2, 4, 5, 3 };            // pages: 2 up, 3 right, 4 down, 5 left; arms are up, down, left, right
            for (int j = 0; j < 4; j++) { _arm[j].frame = _dpad; ((UIImageView *)_arm[j]).image = CxButtonImage(f, armPage[j], _dpad.size); }
        }
        if (_hasMenuRect && _menuFile) {
            NSString *f = CxSkinAssetPath(_dir, _menuFile);
            _menuArt.frame = _menu; _menuArtP.frame = _menu;
            _menuArt.image = CxButtonImage(f, 1, _menu.size); _menuArtP.image = CxButtonImage(f, 2, _menu.size);
        }
        for (int i = 0; i < 2; i++) {
            if (!_hasStick[i] || !_stickBaseFile[i]) continue;
            _stickBase[i].frame = _stick[i];
            _stickBase[i].image = CxButtonImage(CxSkinAssetPath(_dir, _stickBaseFile[i]), 1, _stick[i].size);
            ((UIImageView *)_knob[i]).image = CxButtonImage(CxSkinAssetPath(_dir, _stickHeadFile[i]), 1, _stick[i].size);
        }
    }
    _img.frame = area;
    if (!_img.image || fabs(_imgSize.width - area.size.width) > 0.5 || fabs(_imgSize.height - area.size.height) > 0.5) {
        _imgSize = area.size;
        _img.image = _pdf.length ? CxRenderPDF(_pdf, area.size) : nil;   // drawn once per size, never per frame
    }
}

- (BOOL)hitsPoint:(CGPoint)p {
    for (int i = 0; i < _count; i++) if (CGRectContainsPoint(_hit[i], p)) return YES;
    if (_hasDpad && CGRectContainsPoint(_dpadHit, p)) return YES;
    for (int i = 0; i < 2; i++) if (_hasStick[i] && CGRectContainsPoint(_stickHit[i], p)) return YES;
    return _hasMenuRect && CGRectContainsPoint(_menuHit, p);
}

- (uint32_t)maskAtPoint:(CGPoint)p {   // buttons and D-pad (sticks are handled separately)
    uint32_t m = 0;
    int best = -1; CGFloat bestDist = 1e9; BOOL bestInside = NO;
    for (int i = 0; i < _count; i++) {   // a control whose real rect holds the point wins; otherwise the nearest extended edge
        BOOL inside = CGRectContainsPoint(_rect[i], p);
        if (!inside && !CGRectContainsPoint(_hit[i], p)) continue;
        CGFloat d = hypotf(p.x - CGRectGetMidX(_rect[i]), p.y - CGRectGetMidY(_rect[i]));
        if ((inside && !bestInside) || (inside == bestInside && d < bestDist)) { best = i; bestDist = d; bestInside = inside; }
    }
    if (best >= 0) m |= CxBit(_bit[best]);
    if (_hasDpad && CGRectContainsPoint(_dpadHit, p)) {
        CGFloat dx = p.x - CGRectGetMidX(_dpad), dy = p.y - CGRectGetMidY(_dpad), d = hypotf(dx, dy);
        if (d > _dpad.size.width * 0.14) {
            if (dy / d < -0.38) m |= CxBit(RETRO_PAD_UP);
            if (dy / d >  0.38) m |= CxBit(RETRO_PAD_DOWN);
            if (dx / d < -0.38) m |= CxBit(RETRO_PAD_LEFT);
            if (dx / d >  0.38) m |= CxBit(RETRO_PAD_RIGHT);
        }
    }
    return m;
}

// Which free stick (0/1) a new touch at p starts, or -1. The stick's own area wins; its extended edge only counts
// when no button or D-pad is there.
- (int)stickToStartAt:(CGPoint)p {
    for (int i = 0; i < 2; i++) if (_hasStick[i] && !_stickTouch[i] && CGRectContainsPoint(_stick[i], p)) return i;
    if ([self maskAtPoint:p]) return -1;
    for (int i = 0; i < 2; i++) if (_hasStick[i] && !_stickTouch[i] && CGRectContainsPoint(_stickHit[i], p)) return i;
    return -1;
}

- (void)homeStick:(int)i {                          // undo a Stick Touch jump
    if (!_jumped[i]) return;
    _jumped[i] = NO;
    _stickBase[i].center = CGPointMake(CGRectGetMidX(_stick[i]), CGRectGetMidY(_stick[i]));
}

// Writes CxAnalog for stick i from the finger at p; returns D-pad bits when this skin has no D-pad (left stick only).
- (uint32_t)applyStick:(int)i point:(CGPoint)p {
    CGPoint c = (_floating[i] || _jumped[i]) ? _stickOrigin[i] : CGPointMake(CGRectGetMidX(_stick[i]), CGRectGetMidY(_stick[i]));
    CGFloat R = _floating[i] ? _mapRadius[i] * _sx : MIN(_stick[i].size.width, _stick[i].size.height) / 2;
    CGFloat dx = p.x - c.x, dy = p.y - c.y, d = hypotf(dx, dy), nx = 0, ny = 0, f = 0;
    if (d > 0 && R > 0) { f = MIN(d, R) / R; nx = dx / d * f; ny = dy / d * f; }
    if (f < 0.1) { nx = 0; ny = 0; }
    CxAnalog[_port][i * 2] = (int16_t)(nx * 32767.0f);
    CxAnalog[_port][i * 2 + 1] = (int16_t)(ny * 32767.0f);
    [self placeStick:i center:c knob:CGPointMake(c.x + nx * R, c.y + ny * R) active:YES];
    uint32_t bits = 0;
    CGFloat mag = hypotf(nx, ny);
    if (i == 0 && !_hasDpad && mag > 0.35) {   // no D-pad on this skin: the stick also presses it, so digital-only games work
        if (ny / mag < -0.38) bits |= CxBit(RETRO_PAD_UP);
        if (ny / mag >  0.38) bits |= CxBit(RETRO_PAD_DOWN);
        if (nx / mag < -0.38) bits |= CxBit(RETRO_PAD_LEFT);
        if (nx / mag >  0.38) bits |= CxBit(RETRO_PAD_RIGHT);
    }
    return bits;
}

- (void)show:(uint32_t)m {
    for (int i = 0; i < _count; i++) _hl[i].hidden = !((m >> _bit[i]) & 1);
    if (_hasDpad) for (int j = 0; j < 4; j++) _arm[j].hidden = !((m >> (RETRO_PAD_UP + j)) & 1);
}

- (void)updateWithTouches:(NSArray<UITouch *> *)active began:(NSSet *)began inView:(UIView *)v hold:(BOOL)hold {
    uint32_t momentary = 0, stickBits = 0;
    BOOL menuAlive = NO, stickAlive[2] = { NO, NO };
    for (UITouch *t in active) {
        CGPoint p = [t locationInView:v];
        BOOL isBegan = [began containsObject:t];
        int si = -1;
        for (int i = 0; i < 2; i++) if (_stickTouch[i] == t) si = i;
        if (si < 0 && isBegan) {
            si = [self stickToStartAt:p];
            if (si >= 0) {
                _stickTouch[si] = t; _stickOrigin[si] = p;
                // Stick Touch: pressed in the touch area but more than 10 px off the stick, so the stick comes to the finger
                _jumped[si] = !_floating[si] && CxBool(@"cx.stickTouchOn") && !CGRectContainsPoint(CGRectInset(_stick[si], -10 * _sx, -10 * _sy), p);
                if (_jumped[si]) _stickBase[si].center = p;
            }
        }
        if (si >= 0) { stickAlive[si] = YES; stickBits |= [self applyStick:si point:p]; continue; }
        uint32_t tm = [self maskAtPoint:p];
        if (hold) { if (isBegan) _latch ^= tm; } else momentary |= tm;
        if (_hasMenuRect) {
            if (!_menuTouch && isBegan && CGRectContainsPoint(_menuHit, p)) { _menuTouch = t; _menuDown = YES; }
            if (t == _menuTouch) { menuAlive = YES; _menuLast = p; }
        }
    }
    for (int i = 0; i < 2; i++) {
        if (!_hasStick[i] || stickAlive[i]) continue;
        _stickTouch[i] = nil;
        [self homeStick:i];
        CxAnalog[_port][i * 2] = 0; CxAnalog[_port][i * 2 + 1] = 0;
        [self placeStick:i center:_rest[i] knob:_rest[i] active:NO];
    }
    _menuArtP.hidden = !menuAlive;
    if (_menuDown && !menuAlive) {   // the finger that started on the menu button is gone: a tap if it ended on the button
        _menuDown = NO; _menuTouch = nil;
        if (CGRectContainsPoint(_menuHit, _menuLast) && self.onMenu) self.onMenu();
    }
    uint32_t m = (hold ? _latch : momentary) | stickBits;
    CxPadMask[_port] = m;
    [self show:m];
}

- (void)clearLatch { _latch = 0; }
- (void)reset {
    _latch = 0; _menuDown = NO; _menuTouch = nil; _menuArtP.hidden = YES;
    for (int i = 0; i < 2; i++) {
        _stickTouch[i] = nil;
        [self homeStick:i];
        if (_hasStick[i]) [self placeStick:i center:_rest[i] knob:_rest[i] active:NO];
    }
    CxPadMask[_port] = 0;
    for (int i = 0; i < 4; i++) CxAnalog[_port][i] = 0;
    [self show:0];
}
@end

#pragma mark - Menu button (every skin has one; present for any Player 1 source)

@interface CxMenuPad : NSObject <CxPadLike>
@property (nonatomic, copy) void (^onMenu)(void);
- (instancetype)initWithSkinName:(NSString *)name container:(UIView *)ui portrait:(BOOL)portrait;   // name nil = no skin: top-centre button
@end

@implementation CxMenuPad {
    UIView *_ui; UILabel *_label;
    CGRect _map, _rect, _hit; CGSize _mapSize;
    BOOL _useSkinRect, _portrait; NSDictionary *_info;
    __weak UITouch *_touch; BOOL _down; CGPoint _last;
}
- (instancetype)initWithSkinName:(NSString *)name container:(UIView *)ui portrait:(BOOL)portrait {
    self = [super init];
    _ui = ui; _portrait = portrait;
    _mapSize = CGSizeMake(1024, 768);
    _map = CGRectMake(1024 / 2 - 45, 14, 90, 34);
    NSString *folder = name.length ? CxSkinFolder(name) : nil;
    NSDictionary *info = folder ? CxLoadSkinInfo(folder) : nil;
    NSDictionary *lay = (portrait && info[@"pLayout"]) ? info[@"pLayout"] : info[@"layout"];
    NSDictionary *mn = lay[@"menu"];
    NSDictionary *ms = lay[@"mappingSize"];
    _info = info;
    if ([mn isKindOfClass:[NSDictionary class]] && [mn[@"width"] floatValue] > 0 && [ms[@"width"] floatValue] > 0) {   // the skin replaces the button's place
        _map = CGRectMake([mn[@"x"] floatValue], [mn[@"y"] floatValue], [mn[@"width"] floatValue], [mn[@"height"] floatValue]);
        _mapSize = CGSizeMake([ms[@"width"] floatValue], [ms[@"height"] floatValue]);
        _useSkinRect = YES;
    }
    _label = [UILabel new];
    _label.text = @"MENU"; _label.textColor = [UIColor whiteColor]; _label.textAlignment = NSTextAlignmentCenter;
    _label.font = [UIFont boldSystemFontOfSize:15]; _label.backgroundColor = CxLit(NO);
    _label.layer.borderColor = [UIColor whiteColor].CGColor; _label.layer.borderWidth = 1;
    _label.layer.cornerRadius = 10; _label.clipsToBounds = YES; _label.userInteractionEnabled = NO;
    [_ui addSubview:_label];
    return self;
}
- (void)layoutInSize:(CGSize)sz {
    CGRect area = _useSkinRect ? CxSkinArea(_info, _portrait, sz) : CGRectMake(0, 0, sz.width, sz.height);
    CGFloat sx = area.size.width / _mapSize.width, sy = area.size.height / _mapSize.height;
    _rect = CGRectMake(area.origin.x + _map.origin.x * sx, area.origin.y + _map.origin.y * sy, _map.size.width * sx, _map.size.height * sy);
    _hit = CGRectInset(_rect, -14, -10);
    _label.frame = _rect;
    _label.layer.cornerRadius = MIN(10, _rect.size.height / 2);
}
- (BOOL)hitsPoint:(CGPoint)p { return CGRectContainsPoint(_hit, p); }
- (void)updateWithTouches:(NSArray<UITouch *> *)active began:(NSSet *)began inView:(UIView *)v hold:(BOOL)hold {
    BOOL alive = NO;
    for (UITouch *t in active) {
        CGPoint p = [t locationInView:v];
        if (!_touch && [began containsObject:t] && CGRectContainsPoint(_hit, p)) { _touch = t; _down = YES; }
        if (t == _touch) { alive = YES; _last = p; }
    }
    _label.backgroundColor = CxLit(alive);
    if (_down && !alive) {   // finger lifted: a tap when it ended on the button
        _down = NO; _touch = nil;
        if (CGRectContainsPoint(_hit, _last) && self.onMenu) self.onMenu();
    }
}
- (void)clearLatch {}
- (void)reset { _down = NO; _touch = nil; _label.backgroundColor = CxLit(NO); }
@end

#pragma mark - CxControlsView

@implementation CxControlsView {
    UIView *_ui;
    NSMutableArray<id<CxPadLike>> *_pads;
    NSString *_sig;
    BOOL _counted, _portraitBuilt;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.multipleTouchEnabled = YES; self.backgroundColor = [UIColor clearColor];
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _pads = [NSMutableArray array];
    _ui = [[UIView alloc] initWithFrame:self.bounds];
    _ui.userInteractionEnabled = NO; _ui.backgroundColor = [UIColor clearColor];
    [self addSubview:_ui];
    [CxControllerHub shared];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(prefsChanged:) name:CxPrefsDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(controllersChanged:) name:CxControllersDidChangeNotification object:nil];
    [self applyPrefs];
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    if (_counted) sOnScreen--;
}

- (void)prefsChanged:(NSNotification *)n { [self applyPrefs]; }
- (void)controllersChanged:(NSNotification *)n { [self bindControllers]; }

- (void)setHoldMode:(BOOL)holdMode {
    _holdMode = holdMode;
    if (!holdMode) {   // leaving hold mode: let go of everything that was latched
        for (id<CxPadLike> p in _pads) { [p clearLatch]; [p updateWithTouches:@[] began:nil inView:self hold:NO]; }
    }
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) {
        if (!_counted && self.userInteractionEnabled) { _counted = YES; sOnScreen++; }
        [self applyPrefs];       // skin / player changes made while the game was suspended take effect now
        if (!self.userInteractionEnabled) return;   // preview only: leave controllers alone
        [self bindControllers];
        for (int n = 1; n <= 4; n++) {   // tell the player which controller is on which port
            NSString *name = CxControllerNameForPlayer(n);
            if (name) CxShowMessage([NSString stringWithFormat:@"Player %d: %@", n, name]);
        }
    } else {
        if (_counted) { _counted = NO; sOnScreen--; }
        [self releaseAll];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if ((self.bounds.size.height > self.bounds.size.width) != _portraitBuilt && self.bounds.size.width > 0) [self rebuildPads];   // turned the iPad: the other half of the skin
    _ui.frame = self.bounds;
    [self updateOpacity];
    for (id<CxPadLike> p in _pads) [p layoutInSize:self.bounds.size];
}

#pragma mark Prefs

- (void)applyPrefs {
    CxReloadMFiMaps();                       // controller profile edits apply at once
    [self updateOpacity];
    NSString *sig = [NSString stringWithFormat:@"%@|%@|%@|%@|%@", CxCurrentSkin(), CxPlayerSource(1), CxPlayerSource(2), CxPlayerSource(3), CxPlayerSource(4)];
    if ([sig isEqualToString:_sig]) return;
    _sig = sig;
    [self rebuildPads];
    [self layoutIfNeeded];
    [self bindControllers];
}

// Landscape follows the Opacity setting; portrait is always 100%.
- (void)updateOpacity {
    BOOL portrait = self.bounds.size.height > self.bounds.size.width;
    double op = CxDouble(CxPrefOverlayOpacity);
    op = MAX(0, MIN(100, op));
    _ui.alpha = portrait ? 1.0 : op / 100.0;    // the touch view itself stays at alpha 1: views at alpha < 0.01 stop receiving touches
}

- (void)rebuildPads {
    [self releaseAll];
    BOOL portrait = self.bounds.size.height > self.bounds.size.width;
    _portraitBuilt = portrait;
    for (UIView *v in [_ui.subviews copy]) [v removeFromSuperview];
    [_pads removeAllObjects];
    NSString *skin = CxCurrentSkin();
    BOOL custom = [skin hasPrefix:@"skin:"];
    CGFloat compactTop = 80;   // Players 2-4 sit below the menu button
    BOOL skinDrawsMenu = NO;
    for (int n = 1; n <= 4; n++) {
        if (![CxPlayerSource(n) isEqualToString:@"touch"]) continue;
        if (n == 1 && custom) {
            CxSkinPad *sp = [[CxSkinPad alloc] initWithSkinName:[skin substringFromIndex:5] port:0 container:_ui portrait:portrait];
            if (sp) {
                __weak CxControlsView *ws = self;
                sp.onMenu = ^{ [ws requestMenu]; };
                if (sp.hasMenu) skinDrawsMenu = YES;
                [_pads addObject:sp];
                continue;
            }
        }
        CxPadModel *pm = [[CxPadModel alloc] initWithPort:n - 1 compact:(n > 1) skin:(custom ? @"fight" : skin) container:_ui];
        pm.topOffset = compactTop;
        [_pads addObject:pm];
    }
    if (!skinDrawsMenu) {   // built-in skins, skins without a menu rect, and Player 1 on keyboard / controller
        CxMenuPad *mp = [[CxMenuPad alloc] initWithSkinName:(custom ? [skin substringFromIndex:5] : nil) container:_ui portrait:portrait];
        __weak CxControlsView *ws2 = self;
        mp.onMenu = ^{ [ws2 requestMenu]; };
        [_pads addObject:mp];
    }
    [self setNeedsLayout];
}

#pragma mark Skin menu button


- (void)requestMenu {
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    [[NSNotificationCenter defaultCenter] postNotificationName:CxControlsMenuRequestNotification object:self userInfo:info];
    if (info[@"handled"]) return;
    for (UIView *v in self.superview.subviews) {   // fallback: press the player's own MENU / RESUME button
        if (![v isKindOfClass:[UIButton class]]) continue;
        NSString *t = [(UIButton *)v titleForState:UIControlStateNormal];
        if ([t isEqualToString:@"MENU"] || [t isEqualToString:@"RESUME"]) { [(UIButton *)v sendActionsForControlEvents:UIControlEventTouchUpInside]; return; }
    }
}

#pragma mark MFi

- (void)bindControllers {
    CxReloadMFiMaps();
    CxControllerHub *hub = [CxControllerHub shared];
    for (GCController *c in hub.connected) {
        c.extendedGamepad.valueChangedHandler = nil; c.gamepad.valueChangedHandler = nil; c.controllerPausedHandler = nil;
    }
    for (int n = 1; n <= 4; n++) {
        int port = n - 1;
        NSString *src = CxPlayerSource(n);
        if ([src isEqualToString:@"controller"]) {
            GCController *c = [hub controllerForPlayer:n];
            if (!c) { CxMFiClear(port); continue; }
            if ([c respondsToSelector:@selector(setPlayerIndex:)]) c.playerIndex = (GCControllerPlayerIndex)port;
            __weak GCController *wc = c;
            if (c.extendedGamepad) {
                c.extendedGamepad.valueChangedHandler = ^(GCExtendedGamepad *gp, GCControllerElement *el) {
                    GCController *sc = wc; if (sc) CxMFiUpdate(sc, port); };
            } else {
                c.gamepad.valueChangedHandler = ^(GCGamepad *gp, GCControllerElement *el) {
                    GCController *sc = wc; if (sc) CxMFiUpdate(sc, port); };
            }
            // iOS 9 has no Start/Select buttons: the Pause button sends Start, or Select while L1 is held.
            c.controllerPausedHandler = ^(GCController *ctl) {
                if (CxNavPause(ctl)) return;      // menus, or R1 + Pause to open one
                BOOL l1 = ctl.extendedGamepad ? ctl.extendedGamepad.leftShoulder.pressed : ctl.gamepad.leftShoulder.pressed;
                uint32_t bit = l1 ? CxBit(RETRO_PAD_SELECT) : CxBit(RETRO_PAD_START);
                sMFiSys[port] |= bit; CxMFiPublish(port);
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    sMFiSys[port] &= ~bit; CxMFiPublish(port); });
            };
            CxMFiUpdate(c, port);
        } else if ([src isEqualToString:@"keyboard"]) {
            [[CxKeyboard shared] reloadMapping];   // keys arrive through CxApplication
        } else if ([src isEqualToString:@"none"]) {
            CxMFiClear(port);
        }
    }
}

#pragma mark Touch

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    for (id<CxPadLike> p in _pads) if ([p hitsPoint:point]) return YES;   // everything else falls through to the views below
    return NO;
}

- (void)handleEvent:(UIEvent *)e began:(NSSet *)began {
    NSMutableArray<UITouch *> *active = [NSMutableArray array];
    for (UITouch *t in [e touchesForView:self])
        if (t.phase != UITouchPhaseEnded && t.phase != UITouchPhaseCancelled) [active addObject:t];
    BOOL hold = CxControlsHandlesHold ? _holdMode : NO;
    for (id<CxPadLike> p in _pads) [p updateWithTouches:active began:began inView:self hold:hold];
}
- (void)touchesBegan:(NSSet *)t withEvent:(UIEvent *)e { [self handleEvent:e began:t]; }
- (void)touchesMoved:(NSSet *)t withEvent:(UIEvent *)e { [self handleEvent:e began:nil]; }
- (void)touchesEnded:(NSSet *)t withEvent:(UIEvent *)e { [self handleEvent:e began:nil]; }
- (void)touchesCancelled:(NSSet *)t withEvent:(UIEvent *)e { [self handleEvent:e began:nil]; }

- (void)releaseAll {
    for (id<CxPadLike> p in _pads) [p reset];
    for (int port = 0; port < 4; port++) CxMFiClear(port);
    [[CxKeyboard shared] releaseAll];
}

@end

#pragma mark - Skin preview pictures (skin picker)

static NSMutableDictionary *CxPreviewStore(void) {
    static NSMutableDictionary *store; static dispatch_once_t once;
    dispatch_once(&once, ^{ store = [NSMutableDictionary dictionary]; });
    return store;
}
static NSString *CxPreviewKey(NSString *skinID, CGSize size) { return [NSString stringWithFormat:@"%@|%.0fx%.0f", skinID, size.width, size.height]; }

UIImage *CxSkinPreviewCached(NSString *skinID, CGSize size) {
    NSMutableDictionary *store = CxPreviewStore();
    @synchronized (store) { return store[CxPreviewKey(skinID, size)]; }
}

UIImage *CxSkinPreviewImage(NSString *skinID, CGSize size) {   // safe on any thread; results are kept
    UIImage *hit = CxSkinPreviewCached(skinID, size);
    if (hit) return hit;
    if (![skinID hasPrefix:@"skin:"]) return nil;
    NSString *folder = CxSkinFolder([skinID substringFromIndex:5]);
    NSDictionary *info = folder ? CxLoadSkinInfo(folder) : nil;
    UIImage *art = nil;
    if ([info[@"flat"] boolValue]) {            // flat skin: background art plus each control's art
        NSDictionary *lay = info[@"layout"];
        CGSize ms = CGSizeMake([lay[@"mappingSize"][@"width"] floatValue], [lay[@"mappingSize"][@"height"] floatValue]);
        if (ms.width > 0 && ms.height > 0) {
            UIGraphicsBeginImageContextWithOptions(size, NO, 0);
            [CxRenderPDF(info[@"pdf"], size) drawInRect:CGRectMake(0, 0, size.width, size.height)];
            for (NSString *k in @[@"l2", @"l1", @"r2", @"r1", @"menu", @"dpad", @"leftStick", @"rightStick", @"l3", @"r3", @"triangle", @"square", @"circle", @"cross", @"select", @"start"]) {
                NSDictionary *d = lay[k]; if (![d isKindOfClass:[NSDictionary class]] || ![d[@"asset"] isKindOfClass:[NSString class]]) continue;
                CGRect r = CxScaleRect(CxSkinRect(d), size.width / ms.width, size.height / ms.height);
                UIImage *a = CxButtonImage(CxSkinAssetPath(info[@"dir"], d[@"asset"]), 1, r.size);
                [a drawInRect:r];
                if (d[@"head"]) [CxButtonImage(CxSkinAssetPath(info[@"dir"], d[@"head"]), 1, r.size) drawInRect:r];
            }
            art = UIGraphicsGetImageFromCurrentImageContext();
            UIGraphicsEndImageContext();
        }
    } else art = info ? CxRenderPDF(info[@"pdf"], size) : nil;
    if (!art) return nil;
    UIGraphicsBeginImageContextWithOptions(size, YES, 0);
    [[UIColor colorWithWhite:0.10 alpha:1] setFill];
    UIRectFill(CGRectMake(0, 0, size.width, size.height));
    [art drawInRect:CGRectMake(0, 0, size.width, size.height)];
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (img) { NSMutableDictionary *store = CxPreviewStore(); @synchronized (store) { store[CxPreviewKey(skinID, size)] = img; } }
    return img;
}
