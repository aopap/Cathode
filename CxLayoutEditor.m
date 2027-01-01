// CxLayoutEditor.m - skin layout editor.
// Positions are kept in the skin's own mapping units (landscape 1024 x 768, portrait band 768 x 448) so what is saved is a
// normal skin: Documents/skins/<name>/info.json plus the button art it uses. Every control has its own pdf
// (page 1 normal, page 2 pressed).
#import "CxLayoutEditor.h"
#import "Cathode.h"
#import "CxControlsView.h"
#import "CxCards.h"
#import "CxEngine.h"
#import <QuartzCore/QuartzCore.h>


#pragma mark - Model

@interface CxEditItem : NSObject
@property (nonatomic, copy) NSString *key;
@property (nonatomic) CGRect rect;                // mapping units, relative to the controls area
@property (nonatomic) UIEdgeInsets edges;         // hit box = rect grown by these
@property (nonatomic, copy) NSString *asset, *head;
@property (nonatomic) CGFloat aspect;             // width / height, never changes
- (CxEditItem *)copyItem;
@end
@implementation CxEditItem
- (CxEditItem *)copyItem {
    CxEditItem *c = [CxEditItem new];
    c.key = _key; c.rect = _rect; c.edges = _edges; c.asset = _asset; c.head = _head; c.aspect = _aspect;
    return c;
}
@end

static NSArray<NSString *> *CxEditKeys(void) {   // draw order = tray order
    return @[@"dpad", @"triangle", @"square", @"circle", @"cross", @"l1", @"r1", @"l2", @"r2", @"l3", @"r3",
             @"select", @"start", @"leftStick", @"rightStick", @"menu"];
}
static NSString *CxEditName(NSString *k) {       // for the overlap warning
    static NSDictionary *t; static dispatch_once_t once;
    dispatch_once(&once, ^{
        t = @{ @"dpad": @"D-Pad", @"triangle": @"Triangle", @"square": @"Square", @"circle": @"Circle", @"cross": @"Cross", @"l1": @"L1", @"r1": @"R1",
               @"l2": @"L2", @"r2": @"R2", @"l3": @"L3", @"r3": @"R3", @"select": @"Select", @"start": @"Start",
               @"leftStick": @"Left Stick", @"rightStick": @"Right Stick", @"menu": @"Menu" };
    });
    return t[k] ?: k;
}
static BOOL CxIsFace(NSString *k) { return [@[@"triangle", @"square", @"circle", @"cross"] containsObject:k]; }

// The canvas the editor works in: the skin's mapping size for this device, and the screen it belongs to.
static BOOL CxNarrow(void) { return [CxDeviceVariant() isEqualToString:@"iphone_narrow"]; }
static CGSize CxMapSize(int o) {                                          // 0 landscape, 1 portrait band
    if (!CxIsPhone()) return o == 0 ? CGSizeMake(1024, 768) : CGSizeMake(768, 448);
    if (CxNarrow()) return o == 0 ? CGSizeMake(480, 320) : CGSizeMake(320, 240);
    return o == 0 ? CGSizeMake(667, 362) : CGSizeMake(375, 384);
}
static CGSize CxScreenSize(int o) {
    CGSize p = !CxIsPhone() ? CGSizeMake(768, 1024) : (CxNarrow() ? CGSizeMake(320, 480) : CGSizeMake(375, 667));
    return o == 0 ? CGSizeMake(p.height, p.width) : p;
}
static CGPoint CxBandOrigin(int o) { return CGPointMake(0, CxScreenSize(o).height - CxMapSize(o).height); }

static CGFloat CxNum(id v) { return [v isKindOfClass:[NSNumber class]] ? [v floatValue] : 0; }

// One orientation of a flat skin json -> items. Edges: the orientation's extendedEdges, overridden per side by the control's own.
static NSMutableDictionary<NSString *, CxEditItem *> *CxParseOrientation(NSDictionary *o) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    if (![o isKindOfClass:[NSDictionary class]]) return out;
    NSDictionary *be = [o[@"extendedEdges"] isKindOfClass:[NSDictionary class]] ? o[@"extendedEdges"] : @{};
    for (NSString *k in CxEditKeys()) {
        NSDictionary *d = o[k];
        if (![d isKindOfClass:[NSDictionary class]] || CxNum(d[@"width"]) <= 0 || CxNum(d[@"height"]) <= 0) continue;
        NSDictionary *e = [d[@"extendedEdges"] isKindOfClass:[NSDictionary class]] ? d[@"extendedEdges"] : @{};
        CxEditItem *it = [CxEditItem new];
        it.key = k;
        it.rect = CGRectMake(CxNum(d[@"x"]), CxNum(d[@"y"]), CxNum(d[@"width"]), CxNum(d[@"height"]));
        it.edges = UIEdgeInsetsMake(CxNum(e[@"top"] ?: be[@"top"]), CxNum(e[@"left"] ?: be[@"left"]), CxNum(e[@"bottom"] ?: be[@"bottom"]), CxNum(e[@"right"] ?: be[@"right"]));
        it.asset = [d[@"asset"] isKindOfClass:[NSString class]] ? d[@"asset"] : nil;
        it.head = [d[@"head"] isKindOfClass:[NSString class]] ? d[@"head"] : nil;
        it.aspect = it.rect.size.width / it.rect.size.height;
        if (it.asset) out[k] = it;
    }
    return out;
}

static NSDictionary *CxDefaultJSON(void) {
    static NSDictionary *cached; static dispatch_once_t once;
    dispatch_once(&once, ^{
    NSString *p = [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:@"buttons/default_layout.json"];
    NSData *d = [NSData dataWithContentsOfFile:p];
    id j = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
    cached = [j isKindOfClass:[NSDictionary class]] ? j : @{};
    });
    return cached;
}
static NSMutableDictionary<NSString *, CxEditItem *> *CxDefaultLayout(int o) {
    return CxParseOrientation(CxSkinSection(CxDefaultJSON())[o == 0 ? @"landscape" : @"portrait"]);
}
static NSMutableDictionary *CxCopyLayout(NSDictionary<NSString *, CxEditItem *> *l) {
    NSMutableDictionary *c = [NSMutableDictionary dictionaryWithCapacity:l.count];
    for (NSString *k in l) c[k] = [l[k] copyItem];
    return c;
}

#pragma mark - Canvas

// Raw touches, not a pan recognizer: a button follows the finger from the first pixel.
@interface CxEditCanvas : UIView
@property (nonatomic, copy) void (^touch)(int phase, CGPoint p);   // 0 began, 1 moved, 2 ended
@end
@implementation CxEditCanvas
- (void)touchesBegan:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { if (_touch) _touch(0, [t.anyObject locationInView:self]); }
- (void)touchesMoved:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { if (_touch) _touch(1, [t.anyObject locationInView:self]); }
- (void)touchesEnded:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { if (_touch) _touch(2, [t.anyObject locationInView:self]); }
- (void)touchesCancelled:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { if (_touch) _touch(2, [t.anyObject locationInView:self]); }
@end

// The grid is mirrored about the centre of the controls area, so it looks the same on both sides.
@interface CxEditGrid : UIView
@property (nonatomic) CGPoint centre;
@property (nonatomic) CGFloat step;
@property (nonatomic) BOOL overGame;
@end
@implementation CxEditGrid
- (instancetype)initWithFrame:(CGRect)f { self = [super initWithFrame:f]; self.opaque = NO; self.userInteractionEnabled = NO; return self; }
- (void)drawRect:(CGRect)r {
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, step = _step;
    while (step > 0 && step < 5) step *= 2;                 // 2 px snapping is still exact; only the drawing is thinned
    if (step <= 0) return;
    CGContextRef c = UIGraphicsGetCurrentContext();
    UIColor *ink = (_overGame || !CxIsLight()) ? [UIColor whiteColor] : [UIColor blackColor];
    CGFloat px = 1.0 / [UIScreen mainScreen].scale;
    CGContextSetFillColorWithColor(c, [ink colorWithAlphaComponent:_overGame ? 0.22 : 0.10].CGColor);
    for (CGFloat x = fmod(_centre.x, step); x < W; x += step) CGContextFillRect(c, CGRectMake(floor(x), 0, px, H));
    for (CGFloat y = fmod(_centre.y, step); y < H; y += step) CGContextFillRect(c, CGRectMake(0, floor(y), W, px));
    CGContextSetFillColorWithColor(c, [ink colorWithAlphaComponent:0.45].CGColor);      // true centre lines
    CGContextFillRect(c, CGRectMake(floor(_centre.x) - 1, 0, 2, H));
    CGContextFillRect(c, CGRectMake(0, floor(_centre.y) - 1, W, 2));
}
@end

// One control on screen: its art and the dashed outline of its touch area.
@interface CxEditNode : NSObject
@property (nonatomic, strong) UIImageView *art, *head;
@property (nonatomic, strong) CAShapeLayer *box;
@end
@implementation CxEditNode
@end

#pragma mark - Editor

static const CGFloat CxAlignThreshold = 10;         // mapping units: how close related buttons must be to snap to one axis
static const CGFloat CxDeckMin = 40;
#define CxDeckW (CxIsPhone() ? (CGFloat)312 : (CGFloat)700)
#define CxDeckH (CxIsPhone() ? (CGFloat)280 : (CGFloat)250)

// Pairs of related buttons that like to share a horizontal ('H': same centre height) or vertical ('V': same centre column) axis.
typedef struct { const char *a, *b; char axis; } CxRelated;
static const CxRelated CxRelatedPairs[] = {
    { "l1", "r1", 'H' }, { "l2", "r2", 'H' }, { "l1", "l2", 'V' }, { "r1", "r2", 'V' }, { "l3", "r3", 'H' },
    { "triangle", "cross", 'V' }, { "square", "circle", 'H' }, { "leftStick", "rightStick", 'H' }, { "select", "start", 'H' },
};
#define CX_RELATED_COUNT (sizeof(CxRelatedPairs) / sizeof(CxRelatedPairs[0]))

static UIColor *CxEdBlue(void) { return [UIColor colorWithRed:0 green:0.48 blue:1 alpha:1]; }
static UIColor *CxEdRed(void) { return [UIColor colorWithRed:1 green:0.23 blue:0.19 alpha:1]; }
static UIColor *CxEdOrange(void) { return [UIColor colorWithRed:1 green:0.58 blue:0 alpha:1]; }

// Buttons fill the tray, so a drag that starts on one has to be able to turn into scrolling.
@interface CxTrayScroll : UIScrollView
@end
@implementation CxTrayScroll
- (BOOL)touchesShouldCancelInContentView:(UIView *)view { return YES; }
@end

static BOOL CxEditorSwitch(NSString *key) {          // editor toggles are remembered; all start on
    id v = [[NSUserDefaults standardUserDefaults] objectForKey:key];
    return v ? [v boolValue] : YES;
}

@interface CxLayoutEditorViewController : UIViewController <UIGestureRecognizerDelegate>
@end

@implementation CxLayoutEditorViewController {
    NSMutableDictionary<NSString *, CxEditItem *> *_layouts[2];
    NSString *_bg[2];
    NSMutableArray *_undo[2];
    int _orient;                                 // follows the way the iPad is held: 0 landscape, 1 portrait
    BOOL _built;
    NSString *_sel;
    BOOL _snap, _group, _related;
    int _grid;                                   // snap grid in mapping units
    NSString *_skinDir, *_name;

    UIImage *_gameImage; CGFloat _gameAspect;    // the paused game behind the editor, when one is running

    CxEditCanvas *_canvas;
    UIImageView *_gameView, *_bgView;
    CxEditGrid *_gridView;
    CAShapeLayer *_guideLayer;
    NSMutableDictionary<NSString *, CxEditNode *> *_nodes;
    CGFloat _scale; CGPoint _origin;             // canvas point = origin + units * scale

    UIView *_deck, *_body;
    CGPoint _deckPos, _deckStart; BOOL _collapsed;
    UIButton *_cancelB, *_saveB, *_minB, *_undoB, *_resetB, *_delB;
    UILabel *_title, *_badge, *_coord, *_sizeV, *_marginV, *_gridV;
    UISlider *_sizeS, *_marginS, *_gridS;
    UISwitch *_groupW, *_snapW, *_relW;
    CGFloat _levelBefore; BOOL _raised;
    UIButton *_nudge[4];
    UIScrollView *_tray;
    NSMutableDictionary<NSString *, UIButton *> *_trayButtons;
    NSMutableDictionary<NSString *, UIImage *> *_imgs;
    NSTimer *_nudgeDelay, *_nudgeRepeat; int _nudgeDir;

    BOOL _dragging, _moved;
    CGPoint _dragFrom;
    NSMutableDictionary<NSString *, NSValue *> *_startRects;
    CGRect _dragUnion;
    NSMutableDictionary<NSString *, NSValue *> *_sizeStart; CGFloat _sizeStartPct; CGPoint _sizeCentre;
    NSMutableArray<NSValue *> *_guides;          // alignment lines being shown while dragging (mapping units)
}

- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)shouldAutorotate { return YES; }

// prefersStatusBarHidden is not asked when a panel without status-bar control sits underneath, so cover the bar.
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    UIWindow *w = [UIApplication sharedApplication].delegate.window;
    if (!_raised) { _levelBefore = w.windowLevel; _raised = YES; w.windowLevel = UIWindowLevelStatusBar + 1; }
}
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskAll; }

#pragma mark Setup

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = CxIsLight() ? [UIColor colorWithWhite:0.95 alpha:1] : [UIColor colorWithWhite:0.08 alpha:1];
    _group = CxEditorSwitch(@"cx.ed.group"); _snap = CxEditorSwitch(@"cx.ed.snap"); _related = CxEditorSwitch(@"cx.ed.related");
    _grid = CxIsPhone() ? 5 : 10; _deckPos = CGPointMake(-1, 14);
    _imgs = [NSMutableDictionary dictionary]; _trayButtons = [NSMutableDictionary dictionary];
    _nodes = [NSMutableDictionary dictionary]; _guides = [NSMutableArray array];
    _undo[0] = [NSMutableArray array]; _undo[1] = [NSMutableArray array];
    [self loadStart];

    // Over a running game the editor shows the paused picture behind the controls.
    if (CxSuspendedGame() != nil || [[CxEngine shared] isRunning]) {
        _gameImage = [[CxEngine shared] frameImageMaxWidth:640];
        _gameAspect = [[CxEngine shared] aspect];
    }

    _canvas = [CxEditCanvas new];
    __weak CxLayoutEditorViewController *ws = self;
    _canvas.touch = ^(int phase, CGPoint p) { [ws canvasTouch:phase at:p]; };
    [self.view addSubview:_canvas];
    _gameView = [UIImageView new]; _gameView.image = _gameImage; _bgView = [UIImageView new];
    _gridView = [CxEditGrid new]; _gridView.overGame = (_gameImage != nil);
    [_canvas addSubview:_gameView]; [_canvas addSubview:_bgView]; [_canvas addSubview:_gridView];
    _guideLayer = [CAShapeLayer layer];
    _guideLayer.strokeColor = [UIColor colorWithRed:0 green:0.75 blue:0.95 alpha:1].CGColor;
    _guideLayer.lineWidth = 2; _guideLayer.zPosition = 10;
    [_canvas.layer addSublayer:_guideLayer];

    [self buildDeck];
    if (CxIsPhone()) [self compactDeck];
}

// The same controls, rearranged for a phone: 312 x 280.
- (void)compactDeck {
    _cancelB.frame = CGRectMake(6, 6, 100, 30); _title.frame = CGRectMake(30, 3, 70, 24); _title.font = [UIFont boldSystemFontOfSize:11];
    _badge.frame = CGRectMake(108, 11, 44, 18); _badge.font = [UIFont boldSystemFontOfSize:9];
    _coord.frame = CGRectMake(153, 8, 48, 26); _coord.font = [UIFont systemFontOfSize:9];
    _minB.frame = CGRectMake(202, 6, 56, 30); _saveB.frame = CGRectMake(262, 6, 44, 30);
    _tray.frame = CGRectMake(8, 0, CxDeckW - 16, 46);
    for (UIButton *b in _tray.subviews) b.transform = CGAffineTransformIdentity;
    NSDictionary *labels = @{ @"Size": @(48), @"Margin": @(80), @"Grid": @(112) };
    NSDictionary *toggles = @{ @"Face Together": @(146), @"Snap": @(176), @"Axis Snap": @(206) };
    NSArray *switches = @[ _groupW, _snapW, _relW ];
    for (UIView *v in _body.subviews) {
        if (![v isKindOfClass:[UILabel class]]) continue;
        NSString *t = ((UILabel *)v).text ?: @"";
        if (labels[t]) v.frame = CGRectMake(8, [labels[t] floatValue], 44, 30);
        if (toggles[t]) v.frame = CGRectMake(68, [toggles[t] floatValue], 52, 28);
    }
    UISlider *sliders[3] = { _sizeS, _marginS, _gridS };
    UILabel *values[3] = { _sizeV, _marginV, _gridV };
    for (int i = 0; i < 3; i++) { sliders[i].frame = CGRectMake(54, 48 + i * 32, 208, 30); values[i].frame = CGRectMake(266, 48 + i * 32, 44, 30); }
    for (NSUInteger i = 0; i < switches.count; i++) {
        UISwitch *w = switches[i];
        w.transform = CGAffineTransformMakeScale(0.7, 0.7); w.center = CGPointMake(143, 160 + i * 30);
    }
    CGFloat y = 146;
    for (UIButton *b in @[ _resetB, _delB, _undoB ]) { b.frame = CGRectMake(8, y, 54, 27); b.titleLabel.font = [UIFont boldSystemFontOfSize:11]; y += 30; }
    CGRect pad[4] = { CGRectMake(226, 146, 30, 30), CGRectMake(226, 206, 30, 30), CGRectMake(196, 176, 30, 30), CGRectMake(256, 176, 30, 30) };
    for (int i = 0; i < 4; i++) _nudge[i].frame = pad[i];
    for (UIView *v in _body.subviews)        // the D-pad's middle square
        if ([v isMemberOfClass:[UIView class]] && v.frame.size.width == 40 && v.frame.size.height == 40) v.frame = CGRectMake(226, 176, 30, 30);
}

- (UIButton *)button:(NSString *)t color:(UIColor *)bg action:(SEL)a {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    [b setTitle:t forState:UIControlStateNormal];
    [b setTitleColor:bg ? [UIColor whiteColor] : CxTextColor() forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    b.backgroundColor = bg ?: [self fieldColor]; b.layer.cornerRadius = 7;
    if (a) [b addTarget:self action:a forControlEvents:UIControlEventTouchUpInside];
    return b;
}
- (UIColor *)fieldColor { return CxIsLight() ? [UIColor colorWithWhite:0.93 alpha:1] : [UIColor colorWithWhite:0.22 alpha:1]; }
- (UILabel *)label:(NSString *)t frame:(CGRect)f in:(UIView *)v {
    UILabel *l = [[UILabel alloc] initWithFrame:f]; l.text = t; l.font = [UIFont systemFontOfSize:11]; l.textColor = CxTextColor();
    l.numberOfLines = 2; [v addSubview:l];
    return l;
}
- (UISlider *)slider:(CGRect)f min:(float)lo max:(float)hi action:(SEL)a {
    UISlider *s = [[UISlider alloc] initWithFrame:f]; s.minimumValue = lo; s.maximumValue = hi;
    [s addTarget:self action:a forControlEvents:UIControlEventValueChanged];
    [_body addSubview:s];
    return s;
}
- (UISwitch *)toggle:(NSString *)t row:(int)row on:(BOOL)on action:(SEL)a {
    CGFloat y = 65 + row * 48;       // level with the three sliders
    [self label:t frame:CGRectMake(450, y, 66, 34) in:_body];
    UISwitch *w = [UISwitch new]; w.on = on; w.center = CGPointMake(540, y + 17); w.transform = CGAffineTransformMakeScale(0.85, 0.85);
    [w addTarget:self action:a forControlEvents:UIControlEventValueChanged];
    [_body addSubview:w];
    return w;
}

- (void)buildDeck {
    _deck = [[UIView alloc] initWithFrame:CGRectMake(0, 0, CxDeckW, CxDeckH)];
    _deck.backgroundColor = CxIsLight() ? [UIColor whiteColor] : [UIColor colorWithWhite:0.13 alpha:1];
    _deck.layer.cornerRadius = 12; _deck.layer.borderWidth = 1;
    _deck.layer.borderColor = [UIColor colorWithWhite:0.5 alpha:0.35].CGColor;
    [self.view addSubview:_deck];
    // any empty part of the deck drags it
    UIPanGestureRecognizer *dp = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(deckPanned:)];
    dp.delegate = self; [_deck addGestureRecognizer:dp];

    // the three lines and the title are the cancel button (dragging from it still moves the deck)
    _cancelB = [self button:@"" color:nil action:@selector(cancelTapped)]; _cancelB.frame = CGRectMake(8, 6, 130, 30);
    for (int i = 0; i < 3; i++) {
        UIView *l = [[UIView alloc] initWithFrame:CGRectMake(12, 10 + i * 4.5, 14, 1.5)];
        l.backgroundColor = CxTextColor(); l.userInteractionEnabled = NO; [_cancelB addSubview:l];
    }
    _title = [self label:@"Editor Deck" frame:CGRectMake(34, 3, 92, 24) in:_cancelB]; _title.font = [UIFont boldSystemFontOfSize:13];
    [_deck addSubview:_cancelB];
    _badge = [self label:@"" frame:CGRectMake(150, 12, 100, 18) in:_deck];
    _badge.font = [UIFont boldSystemFontOfSize:11]; _badge.textAlignment = NSTextAlignmentCenter; _badge.textColor = [UIColor blackColor];
    _badge.layer.cornerRadius = 9; _badge.layer.masksToBounds = YES; _badge.backgroundColor = CxEdOrange();
    _coord = [self label:@"" frame:CGRectMake(270, 9, 160, 24) in:_deck]; _coord.textAlignment = NSTextAlignmentCenter; _coord.font = [UIFont systemFontOfSize:13];
    _minB = [self button:@"Minimize" color:CxEdBlue() action:@selector(minTapped)]; _minB.frame = CGRectMake(520, 6, 90, 30);
    _saveB = [self button:@"Save" color:CxEdBlue() action:@selector(saveTapped)]; _saveB.frame = CGRectMake(618, 6, 74, 30);
    [_deck addSubview:_minB]; [_deck addSubview:_saveB];

    _body = [[UIView alloc] initWithFrame:CGRectMake(0, CxDeckMin, CxDeckW, CxDeckH - CxDeckMin)];
    [_deck addSubview:_body];
    _tray = [[CxTrayScroll alloc] initWithFrame:CGRectMake(8, 0, CxDeckW - 16, 50)];
    _tray.showsHorizontalScrollIndicator = NO; _tray.alwaysBounceHorizontal = YES; [_body addSubview:_tray];
    UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(8, 54, CxDeckW - 16, 1)];
    sep.backgroundColor = [UIColor colorWithWhite:0.5 alpha:0.3]; [_body addSubview:sep];

    _resetB = [self button:@"Reset" color:CxEdBlue() action:@selector(resetTapped)];
    _delB = [self button:@"Delete" color:CxEdRed() action:@selector(deleteTapped)];
    _undoB = [self button:@"Undo" color:nil action:@selector(undoTapped)];
    CGFloat y = 60;
    for (UIButton *b in @[ _resetB, _delB, _undoB ]) { b.frame = CGRectMake(10, y + 2, 68, 40); b.titleLabel.font = [UIFont boldSystemFontOfSize:13]; [_body addSubview:b]; y += 48; }
    [self label:@"Size" frame:CGRectMake(90, 60, 50, 44) in:_body];
    [self label:@"Margin" frame:CGRectMake(90, 108, 50, 44) in:_body];
    [self label:@"Grid" frame:CGRectMake(90, 156, 50, 44) in:_body];
    _sizeS = [self slider:CGRectMake(142, 60, 250, 44) min:20 max:200 action:@selector(sizeChanged:)];
    _marginS = [self slider:CGRectMake(142, 108, 250, 44) min:0 max:200 action:@selector(marginChanged:)];
    _gridS = [self slider:CGRectMake(142, 156, 250, 44) min:2 max:40 action:@selector(gridChanged:)];
    _gridS.value = _grid;
    [_sizeS addTarget:self action:@selector(sizeDown) forControlEvents:UIControlEventTouchDown];
    [_marginS addTarget:self action:@selector(marginDown) forControlEvents:UIControlEventTouchDown];
    _sizeV = [self label:@"" frame:CGRectMake(398, 60, 48, 44) in:_body];
    _marginV = [self label:@"" frame:CGRectMake(398, 108, 48, 44) in:_body];
    _gridV = [self label:@"" frame:CGRectMake(398, 156, 48, 44) in:_body];
    _groupW = [self toggle:@"Face Together" row:0 on:_group action:@selector(toggled:)];
    _snapW = [self toggle:@"Snap" row:1 on:_snap action:@selector(toggled:)];
    _relW = [self toggle:@"Axis Snap" row:2 on:_related action:@selector(toggled:)];

    CGRect pad[4] = { CGRectMake(612, 66, 40, 40), CGRectMake(612, 146, 40, 40), CGRectMake(572, 106, 40, 40), CGRectMake(652, 106, 40, 40) };
    UIView *hub = [[UIView alloc] initWithFrame:CGRectMake(612, 106, 40, 40)]; hub.backgroundColor = [self fieldColor]; [_body addSubview:hub];
    for (int i = 0; i < 4; i++) {
        _nudge[i] = [self button:@"" color:nil action:nil];
        _nudge[i].frame = pad[i]; _nudge[i].tag = i; _nudge[i].layer.cornerRadius = 5;
        [_nudge[i] setImage:CxArrowImage(i, 20, CxTextColor()) forState:UIControlStateNormal];
        [_nudge[i] addTarget:self action:@selector(nudgeDown:) forControlEvents:UIControlEventTouchDown];
        [_nudge[i] addTarget:self action:@selector(nudgeUp) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        [_body addSubview:_nudge[i]];
    }
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldReceiveTouch:(UITouch *)t {
    if (t.view == _cancelB) return YES;
    return !([t.view isKindOfClass:[UIControl class]] || [t.view isDescendantOfView:_tray]);
}

// The skin in use when the editor made it (flat format); otherwise the default layout.
- (void)loadStart {
    NSDictionary *info = CxCurrentSkinInfo();
    _name = @"My Layout";
    NSDictionary *dj = CxDefaultJSON();
    for (int o = 0; o < 2; o++) {
        _layouts[o] = CxDefaultLayout(o);
        NSDictionary *od = CxSkinSection(dj)[o == 0 ? @"landscape" : @"portrait"];
        _bg[o] = [od[@"background"] isKindOfClass:[NSString class]] ? od[@"background"] : nil;
    }
    if ([info[@"flat"] boolValue]) {
        _skinDir = info[@"dir"]; _name = info[@"name"] ?: _name;
        NSDictionary *src[2] = { info[@"layout"], info[@"pLayout"] };
        NSString *bgs[2] = { info[@"pdf"], info[@"pPdf"] };
        for (int o = 0; o < 2; o++) {
            if (!src[o]) continue;
            NSMutableDictionary *l = CxParseOrientation(src[o]);
            if (!l.count) continue;
            _layouts[o] = l;
            _bg[o] = [bgs[o] length] ? [bgs[o] lastPathComponent] : nil;
        }
    }
    for (int o = 0; o < 2; o++) if (!_layouts[o][@"menu"]) { CxEditItem *m = CxDefaultLayout(o)[@"menu"]; if (m) _layouts[o][@"menu"] = m; }
}

- (void)buildTray {
    for (UIView *v in [_tray.subviews copy]) [v removeFromSuperview];
    [_trayButtons removeAllObjects];
    CGFloat x = 0;
    for (NSString *k in CxEditKeys()) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        CGFloat side = CxIsPhone() ? 40 : 46;
        b.frame = CGRectMake(x, 2, side, side); b.backgroundColor = [self fieldColor]; b.layer.cornerRadius = 8;
        b.accessibilityIdentifier = k; b.accessibilityLabel = CxEditName(k);
        [b addTarget:self action:@selector(trayTapped:) forControlEvents:UIControlEventTouchUpInside];
        CxEditItem *d = CxDefaultLayout(_orient)[k] ?: CxDefaultLayout(1 - _orient)[k];
        UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(5, 5, side - 10, side - 10)];
        iv.contentMode = UIViewContentModeScaleAspectFit;
        if (d.asset) iv.image = [self imageForAsset:d.asset aspect:d.aspect];
        [b addSubview:iv];
        UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(side - 9, 3, 6, 6)];       // green: it is on the screen
        dot.tag = 1; dot.layer.cornerRadius = 3; dot.userInteractionEnabled = NO;
        dot.backgroundColor = [UIColor colorWithRed:0.2 green:0.78 blue:0.35 alpha:1];
        [b addSubview:dot];
        [_tray addSubview:b]; _trayButtons[k] = b;
        x += side + 4;
    }
    _tray.contentSize = CGSizeMake(x, _tray.bounds.size.height);
}

#pragma mark Layout

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;
    int o = H > W ? 1 : 0;
    BOOL rebuild = !_built || o != _orient;
    _orient = o; _built = YES;
    CGSize scr = CxScreenSize(_orient), band = CxMapSize(_orient);
    _scale = MAX(0.2, MIN(W / scr.width, H / scr.height));
    _origin = CGPointMake(floor((W - scr.width * _scale) / 2), floor((H - scr.height * _scale) / 2));
    _canvas.frame = self.view.bounds;

    CGRect screen = CGRectMake(_origin.x, _origin.y, scr.width * _scale, scr.height * _scale);
    CGRect area = _orient == 0 ? screen : CGRectMake(screen.origin.x, screen.origin.y, screen.size.width, (CxScreenSize(1).height - CxMapSize(1).height) * _scale);
    CGFloat asp = _gameAspect > 0.1 ? _gameAspect : 4.0 / 3.0, gw = area.size.width, gh = gw / asp;
    if (gh > area.size.height) { gh = area.size.height; gw = gh * asp; }
    _gameView.frame = CGRectMake(area.origin.x + (area.size.width - gw) / 2, area.origin.y + (area.size.height - gh) / 2, gw, gh);
    CGRect bandR = [self toCanvas:CGRectMake(0, 0, band.width, band.height)];
    _bgView.frame = bandR;
    _bgView.backgroundColor = _orient == 1 ? [UIColor colorWithWhite:0.5 alpha:0.18] : [UIColor clearColor];   // portrait: the controls band
    _gridView.frame = _canvas.bounds;                       // the grid covers the whole screen
    _gridView.centre = CGPointMake(CGRectGetMidX(bandR), CGRectGetMidY(bandR));

    if (rebuild) {
        _sel = nil; _dragging = NO;
        [self buildTray];
        [self reloadArt];
        [self refreshAll];
    } else {
        [self placeAll];
    }
    [self placeDeck];
}

- (void)placeDeck {
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height, h = _collapsed ? CxDeckMin : CxDeckH;
    if (_deckPos.x < 0) _deckPos.x = 14;
    _deckPos.x = MAX(0, MIN(_deckPos.x, W - CxDeckW));
    _deckPos.y = MAX(0, MIN(_deckPos.y, H - h));
    _body.hidden = _collapsed;
    _deck.frame = CGRectMake(floor(_deckPos.x), floor(_deckPos.y), CxDeckW, h);
}

// Background art, grid and one view per control. Only needed when the set of controls changes.
- (void)reloadArt {
    CGRect bandR = _bgView.frame;
    _bgView.image = _bg[_orient] ? CxSkinButtonImage(CxSkinAssetPath(_skinDir, _bg[_orient]), 1, bandR.size) : nil;
    _gridView.step = _grid * _scale; [_gridView setNeedsDisplay];
    for (CxEditNode *n in _nodes.allValues) { [n.art removeFromSuperview]; [n.head removeFromSuperview]; [n.box removeFromSuperlayer]; }
    [_nodes removeAllObjects];
    for (NSString *k in CxEditKeys()) {
        CxEditItem *it = [self layout][k]; if (!it) continue;
        CxEditNode *n = [CxEditNode new];
        n.art = [[UIImageView alloc] initWithImage:[self imageForAsset:it.asset aspect:it.aspect]];
        [_canvas addSubview:n.art];
        if (it.head) { n.head = [[UIImageView alloc] initWithImage:[self imageForAsset:it.head aspect:it.aspect]]; [_canvas addSubview:n.head]; }
        n.box = [CAShapeLayer layer]; n.box.fillColor = nil; n.box.zPosition = 5;
        [_canvas.layer addSublayer:n.box];
        _nodes[k] = n;
    }
    [self placeAll];
}
- (void)placeAll {
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    for (NSString *k in _nodes) [self place:k];
    [CATransaction commit];
    [self refreshState];
}
- (CGRect)hitRect:(CxEditItem *)it { return UIEdgeInsetsInsetRect(it.rect, UIEdgeInsetsMake(-it.edges.top, -it.edges.left, -it.edges.bottom, -it.edges.right)); }
- (void)place:(NSString *)k {
    CxEditItem *it = [self layout][k]; CxEditNode *n = _nodes[k];
    if (!it || !n) return;
    CGRect r = [self toCanvas:it.rect];
    n.art.frame = r; n.head.frame = r;
    CGRect hit = [self toCanvas:[self hitRect:it]];
    if (!CGSizeEqualToSize(n.box.bounds.size, hit.size))       // the outline is redrawn only when its size changes
        n.box.path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, hit.size.width, hit.size.height) cornerRadius:8].CGPath;
    n.box.frame = hit;
}

// Outlines, overlap badge, guides, position readout. Cheap enough to run while dragging.
- (void)refreshState {
    NSMutableSet *over = [NSMutableSet set];
    NSUInteger pairs = 0;
    NSArray *ks = CxEditKeys();
    for (NSUInteger i = 0; i < ks.count; i++) for (NSUInteger j = i + 1; j < ks.count; j++) {
        CxEditItem *a = [self layout][ks[i]], *b = [self layout][ks[j]];
        if (!a || !b) continue;
        CGRect x = CGRectIntersection([self hitRect:a], [self hitRect:b]);
        if (CGRectIsNull(x) || x.size.width < 1 || x.size.height < 1) continue;
        [over addObject:ks[i]]; [over addObject:ks[j]]; pairs++;
    }
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    for (NSString *k in _nodes) {
        CAShapeLayer *box = _nodes[k].box;
        BOOL sel = [k isEqualToString:_sel], bad = [over containsObject:k];
        UIColor *c = sel ? (bad ? CxEdRed() : CxEdBlue()) : (bad ? CxEdOrange() : [UIColor colorWithWhite:(_gameImage || !CxIsLight()) ? 0.85 : 0.55 alpha:0.8]);
        box.strokeColor = c.CGColor;
        box.lineWidth = sel ? 2.5 : (bad ? 2 : 1);
        box.lineDashPattern = sel ? nil : @[ @5, @4 ];
    }
    UIBezierPath *g = [UIBezierPath bezierPath];
    for (NSValue *v in _guides) {
        CGRect r = [self toCanvas:v.CGRectValue];
        [g moveToPoint:r.origin]; [g addLineToPoint:CGPointMake(CGRectGetMaxX(r), CGRectGetMaxY(r))];
    }
    _guideLayer.path = g.CGPath;
    [CATransaction commit];
    _badge.hidden = pairs == 0;
    _badge.text = [NSString stringWithFormat:@"! %lu Overlap%@", (unsigned long)pairs, pairs == 1 ? @"" : @"s"];
    CxEditItem *it = _sel ? [self layout][_sel] : nil;
    _coord.text = it ? [NSString stringWithFormat:@"X:%d Y:%d", (int)round(CGRectGetMidX(it.rect)), (int)round(CGRectGetMidY(it.rect))] : @"";
}

// Everything in the deck that depends on the selection.
- (void)refreshAll {
    CxEditItem *sel = _sel ? [self layout][_sel] : nil;
    _undoB.enabled = _undo[_orient].count > 0;
    _delB.enabled = sel && ![_sel isEqualToString:@"menu"];
    for (UIButton *b in @[_undoB, _delB]) b.alpha = b.enabled ? 1 : 0.4;
    for (NSString *k in CxEditKeys()) {
        UIButton *b = _trayButtons[k];
        [b viewWithTag:1].hidden = ([self layout][k] == nil);
        b.layer.borderWidth = [k isEqualToString:_sel] ? 2 : 0; b.layer.borderColor = CxEdBlue().CGColor;
    }
    _sizeS.enabled = _marginS.enabled = (sel != nil);
    int pct = sel ? [self percentOf:sel] : 100;
    _sizeS.value = pct;
    _marginS.value = sel ? sel.edges.top : 0;
    _sizeV.text = sel ? [NSString stringWithFormat:@"%d%%", pct] : @"-";
    _marginV.text = sel ? [NSString stringWithFormat:@"%dpx", (int)sel.edges.top] : @"-";
    _gridV.text = [NSString stringWithFormat:@"%dpx", _grid];
    for (int i = 0; i < 4; i++) { _nudge[i].enabled = sel != nil; _nudge[i].alpha = sel ? 1 : 0.4; }
    [self refreshState];
}

#pragma mark Model helpers

- (NSMutableDictionary<NSString *, CxEditItem *> *)layout { return _layouts[_orient]; }
- (CGPoint)toUnits:(CGPoint)p {                 // canvas point -> mapping units of the controls area
    CGPoint o = CxBandOrigin(_orient);
    return CGPointMake((p.x - _origin.x) / _scale - o.x, (p.y - _origin.y) / _scale - o.y);
}
- (CGRect)toCanvas:(CGRect)r {                  // mapping units -> canvas points
    CGPoint o = CxBandOrigin(_orient);
    return CGRectMake(_origin.x + (o.x + r.origin.x) * _scale, _origin.y + (o.y + r.origin.y) * _scale, r.size.width * _scale, r.size.height * _scale);
}
- (void)pushUndo {
    [_undo[_orient] addObject:CxCopyLayout([self layout])];
    if (_undo[_orient].count > 80) [_undo[_orient] removeObjectAtIndex:0];
}
// How far a rectangle has to move to be inside the controls area.
- (CGPoint)pushIn:(CGRect)r {
    CGSize m = CxMapSize(_orient);
    CGFloat dx = MAX(-r.origin.x, MIN(0, m.width - CGRectGetMaxX(r)));
    CGFloat dy = MAX(-r.origin.y, MIN(0, m.height - CGRectGetMaxY(r)));
    return CGPointMake(dx, dy);
}
- (void)moveInside:(NSArray<NSString *> *)keys {     // as one block, so a group keeps its shape
    CGRect u = CGRectNull;
    for (NSString *k in keys) u = CGRectUnion(u, [self layout][k].rect);
    CGPoint d = [self pushIn:u];
    for (NSString *k in keys) { CxEditItem *it = [self layout][k]; it.rect = CGRectOffset(it.rect, d.x, d.y); }
}
// Snapping measures from the centre of the controls area, so both halves land on mirrored positions.
- (CGPoint)snapCentre:(CGPoint)c {
    if (!_snap) return c;
    CGSize m = CxMapSize(_orient);
    return CGPointMake(m.width / 2 + round((c.x - m.width / 2) / _grid) * _grid, m.height / 2 + round((c.y - m.height / 2) / _grid) * _grid);
}

- (NSString *)keyAt:(CGPoint)u {              // the smallest control under the finger wins
    NSString *best = nil; CGFloat bestArea = 1e12;
    for (NSString *k in CxEditKeys()) {
        CxEditItem *it = [self layout][k]; if (!it) continue;
        if (!CGRectContainsPoint(CGRectInset(it.rect, -6, -6), u)) continue;
        CGFloat a = it.rect.size.width * it.rect.size.height;
        if (a < bestArea) { best = k; bestArea = a; }
    }
    return best;
}
- (NSArray<NSString *> *)groupFor:(NSString *)k {
    if (_group && CxIsFace(k)) {
        NSMutableArray *a = [NSMutableArray array];
        for (NSString *f in @[@"triangle", @"square", @"circle", @"cross"]) if ([self layout][f]) [a addObject:f];
        return a;
    }
    return @[k];
}
// 100% of a control is its size in the default layout.
- (CGSize)baseSizeFor:(CxEditItem *)it {
    CxEditItem *d = CxDefaultLayout(_orient)[it.key];
    if (d) return d.rect.size;
    d = CxDefaultLayout(1 - _orient)[it.key];
    if (d) { CGFloat f = CxMapSize(_orient).width / CxMapSize(1 - _orient).width; return CGSizeMake(d.rect.size.width * f, d.rect.size.height * f); }
    return it.rect.size;
}
- (int)percentOf:(CxEditItem *)it {
    CGSize b = [self baseSizeFor:it];
    int p = (int)(round(it.rect.size.width / MAX(1, b.width) * 100 / 5) * 5);
    return MAX(20, MIN(200, p));
}
- (UIImage *)imageForAsset:(NSString *)file aspect:(CGFloat)aspect {
    UIImage *img = _imgs[file];
    if (!img) {
        CGSize sz = aspect >= 1 ? CGSizeMake(220, 220 / aspect) : CGSizeMake(220 * aspect, 220);
        img = CxSkinButtonImage(CxSkinAssetPath(_skinDir, file), 1, sz);
        if (img) _imgs[file] = img;
    }
    return img;
}

#pragma mark Buttons

- (void)trayTapped:(UIButton *)b {
    NSString *k = b.accessibilityIdentifier;
    if ([self layout][k]) { _sel = k; [self refreshAll]; return; }       // already on the screen: select it
    CxEditItem *d = CxDefaultLayout(_orient)[k];
    if (!d) {                                                            // only the other orientation has it: scale it over
        d = [CxDefaultLayout(1 - _orient)[k] copyItem];
        if (!d) return;
        CGSize m = CxMapSize(_orient); CGFloat f = m.width / CxMapSize(1 - _orient).width;
        d.rect = CGRectMake(m.width / 2 - d.rect.size.width * f / 2, m.height / 2, d.rect.size.width * f, d.rect.size.height * f);
    }
    [self pushUndo];
    [self layout][k] = d; _sel = k;
    [self moveInside:@[k]];
    [self reloadArt]; [self refreshAll];
}
- (void)undoTapped {
    NSMutableDictionary *l = _undo[_orient].lastObject; if (!l) return;
    [_undo[_orient] removeLastObject];
    _layouts[_orient] = l;
    if (_sel && ![self layout][_sel]) _sel = nil;
    [self reloadArt]; [self refreshAll];
}
- (void)resetTapped {
    __weak CxLayoutEditorViewController *ws = self;
    CxUIConfirm(self, @"Reset layout?", [NSString stringWithFormat:@"The %@ layout goes back to the default one.", _orient == 0 ? @"landscape" : @"portrait"], @"Reset", YES, ^{ [ws resetNow]; });
}
- (void)resetNow {
    [self pushUndo];
    _layouts[_orient] = CxDefaultLayout(_orient);
    NSString *b = CxSkinSection(CxDefaultJSON())[_orient == 0 ? @"landscape" : @"portrait"][@"background"];
    _bg[_orient] = [b isKindOfClass:[NSString class]] ? b : nil;
    _sel = nil;
    [self reloadArt]; [self refreshAll];
}
- (void)deleteTapped {
    if (!_sel || [_sel isEqualToString:@"menu"]) return;
    [self pushUndo];
    [[self layout] removeObjectForKey:_sel]; _sel = nil;
    [self reloadArt]; [self refreshAll];
}
- (void)toggled:(UISwitch *)w {
    _group = _groupW.on; _snap = _snapW.on; _related = _relW.on;
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setBool:_group forKey:@"cx.ed.group"]; [d setBool:_snap forKey:@"cx.ed.snap"]; [d setBool:_related forKey:@"cx.ed.related"];
    [_guides removeAllObjects]; [self refreshAll];
}
- (void)minTapped {
    _collapsed = !_collapsed;
    [_minB setTitle:_collapsed ? @"Expand" : @"Minimize" forState:UIControlStateNormal];
    [UIView animateWithDuration:0.15 animations:^{ [self placeDeck]; }];
}
- (BOOL)cxNavBack { [self cancelTapped]; return YES; }     // asks before dropping changes
- (void)cancelTapped {
    BOOL edited = _undo[0].count || _undo[1].count;
    if (!edited) { [self dismissViewControllerAnimated:YES completion:nil]; return; }
    __weak CxLayoutEditorViewController *ws = self;
    CxUIConfirm(self, @"Leave without saving?", @"Your changes will be lost.", @"Discard", YES, ^{ [ws dismissViewControllerAnimated:YES completion:nil]; });
}

#pragma mark Sliders and nudging

- (void)sizeDown {
    if (!_sel) return;
    [self pushUndo];
    [self startSizing];
}
- (void)startSizing {                   // remember where everything was: distances are scaled from this, never accumulated
    _sizeStart = [NSMutableDictionary dictionary];
    CGRect u = CGRectNull;
    for (NSString *k in [self groupFor:_sel]) { CGRect r = [self layout][k].rect; _sizeStart[k] = [NSValue valueWithCGRect:r]; u = CGRectUnion(u, r); }
    _sizeCentre = CGPointMake(CGRectGetMidX(u), CGRectGetMidY(u));
    _sizeStartPct = [self percentOf:[self layout][_sel]];
}
- (void)sizeChanged:(UISlider *)s {
    int pct = (int)(round(s.value / 5) * 5);
    s.value = pct;
    if (!_sel) return;
    if (!_sizeStart[_sel]) [self startSizing];
    CGFloat ratio = pct / MAX(1, _sizeStartPct);
    for (NSString *k in _sizeStart) {
        CxEditItem *it = [self layout][k]; if (!it) continue;
        CGRect r0 = _sizeStart[k].CGRectValue;
        CGSize base = [self baseSizeFor:it];
        CGFloat w = base.width * pct / 100, h = w / it.aspect;
        // a group spreads or closes by the same ratio as its buttons; a single button keeps its centre
        CGFloat cx = _sizeCentre.x + (CGRectGetMidX(r0) - _sizeCentre.x) * ratio, cy = _sizeCentre.y + (CGRectGetMidY(r0) - _sizeCentre.y) * ratio;
        it.rect = CGRectMake(cx - w / 2, cy - h / 2, w, h);
    }
    [self moveInside:_sizeStart.allKeys];
    _sizeV.text = [NSString stringWithFormat:@"%d%%", pct];
    [self placeAll];
}
- (void)marginDown { if (_sel) [self pushUndo]; }
- (void)marginChanged:(UISlider *)s {       // how far the touch area reaches beyond the button
    int m = (int)(round(s.value / 5) * 5);
    s.value = m;
    if (!_sel) return;
    for (NSString *k in [self groupFor:_sel]) [self layout][k].edges = UIEdgeInsetsMake(m, m, m, m);
    _marginV.text = [NSString stringWithFormat:@"%dpx", m];
    [self placeAll];
}
- (void)gridChanged:(UISlider *)s {
    int g = (int)round(s.value);
    s.value = g;
    if (g == _grid) return;
    _grid = g;
    _gridV.text = [NSString stringWithFormat:@"%dpx", g];
    _gridView.step = g * _scale; [_gridView setNeedsDisplay];
}

- (void)nudgeOnce:(int)dir {
    if (!_sel) return;
    CGFloat dx = dir == 2 ? -1 : (dir == 3 ? 1 : 0), dy = dir == 0 ? -1 : (dir == 1 ? 1 : 0);
    NSArray *keys = [self groupFor:_sel];
    for (NSString *k in keys) { CxEditItem *it = [self layout][k]; it.rect = CGRectOffset(it.rect, dx, dy); }
    [self moveInside:keys];
    [_guides removeAllObjects];
    [self placeAll];
}
- (void)nudgeDown:(UIButton *)b {
    if (!_sel) return;
    [self pushUndo];
    _nudgeDir = (int)b.tag;
    [self nudgeOnce:_nudgeDir];
    [_nudgeDelay invalidate]; [_nudgeRepeat invalidate];
    _nudgeDelay = [NSTimer scheduledTimerWithTimeInterval:0.4 target:self selector:@selector(nudgeStartRepeat) userInfo:nil repeats:NO];
}
- (void)nudgeStartRepeat { _nudgeRepeat = [NSTimer scheduledTimerWithTimeInterval:0.04 target:self selector:@selector(nudgeTick) userInfo:nil repeats:YES]; }
- (void)nudgeTick { [self nudgeOnce:_nudgeDir]; }
- (void)nudgeUp { [_nudgeDelay invalidate]; [_nudgeRepeat invalidate]; _nudgeDelay = nil; _nudgeRepeat = nil; [self refreshAll]; }
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; [_nudgeDelay invalidate]; [_nudgeRepeat invalidate];
    if (_raised) { _raised = NO; [UIApplication sharedApplication].delegate.window.windowLevel = _levelBefore; }
}

#pragma mark Dragging

- (void)deckPanned:(UIPanGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) _deckStart = _deck.frame.origin;
    CGPoint t = [g translationInView:self.view];
    _deckPos = CGPointMake(MAX(0, _deckStart.x + t.x), MAX(0, _deckStart.y + t.y));
    [self placeDeck];
}

// Related buttons try to share an axis: while a button is dragged near its partner's centre line it snaps onto it.
- (CGRect)relatedSnap:(CGRect)r key:(NSString *)key {
    if (!_related) return r;
    for (size_t i = 0; i < CX_RELATED_COUNT; i++) {
        NSString *a = @(CxRelatedPairs[i].a), *b = @(CxRelatedPairs[i].b);
        NSString *partner = [a isEqualToString:key] ? b : ([b isEqualToString:key] ? a : nil);
        CxEditItem *p = partner ? [self layout][partner] : nil;
        if (!p) continue;
        if (CxRelatedPairs[i].axis == 'H') {
            CGFloat d = CGRectGetMidY(p.rect) - CGRectGetMidY(r);
            if (fabs(d) < CxAlignThreshold) {
                r.origin.y += d;
                CGFloat x0 = MIN(r.origin.x, p.rect.origin.x) - 6, x1 = MAX(CGRectGetMaxX(r), CGRectGetMaxX(p.rect)) + 6;
                [_guides addObject:[NSValue valueWithCGRect:CGRectMake(x0, CGRectGetMidY(r), x1 - x0, 0)]];
            }
        } else {
            CGFloat d = CGRectGetMidX(p.rect) - CGRectGetMidX(r);
            if (fabs(d) < CxAlignThreshold) {
                r.origin.x += d;
                CGFloat y0 = MIN(r.origin.y, p.rect.origin.y) - 6, y1 = MAX(CGRectGetMaxY(r), CGRectGetMaxY(p.rect)) + 6;
                [_guides addObject:[NSValue valueWithCGRect:CGRectMake(CGRectGetMidX(r), y0, 0, y1 - y0)]];
            }
        }
    }
    return r;
}

- (void)canvasTouch:(int)phase at:(CGPoint)p {
    if (phase == 0) {
        NSString *k = [self keyAt:[self toUnits:p]];
        _sel = k; _sizeStart = nil;
        _dragging = (k != nil); _moved = NO; _dragFrom = p;
        if (k) {
            _startRects = [NSMutableDictionary dictionary];
            CGRect u = CGRectNull;
            for (NSString *g in [self groupFor:k]) { CGRect r = [self layout][g].rect; _startRects[g] = [NSValue valueWithCGRect:r]; u = CGRectUnion(u, r); }
            _dragUnion = u;
        }
        [self refreshAll];
        return;
    }
    if (!_dragging || !_sel) return;
    if (phase == 1) {
        CGFloat dx = (p.x - _dragFrom.x) / _scale, dy = (p.y - _dragFrom.y) / _scale;
        if (!_moved) {
            if (hypot(dx, dy) < 2) return;               // a tap only selects
            _moved = YES; [self pushUndo];
        }
        CGRect u = _dragUnion;
        CGPoint c = [self snapCentre:CGPointMake(CGRectGetMidX(u) + dx, CGRectGetMidY(u) + dy)];
        CGRect r = CGRectMake(c.x - u.size.width / 2, c.y - u.size.height / 2, u.size.width, u.size.height);
        [_guides removeAllObjects];
        if (_startRects.count == 1) r = [self relatedSnap:r key:_sel];
        CGPoint in = [self pushIn:r];
        CGFloat mx = r.origin.x + in.x - u.origin.x, my = r.origin.y + in.y - u.origin.y;
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        for (NSString *k in _startRects) { [self layout][k].rect = CGRectOffset(_startRects[k].CGRectValue, mx, my); [self place:k]; }
        [CATransaction commit];
        [self refreshState];
    } else {
        _dragging = NO; [_guides removeAllObjects];
        [self refreshAll];
    }
}

#pragma mark Save

- (NSDictionary *)jsonForOrientation:(int)o {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    CGSize m = CxMapSize(o);
    if (_bg[o]) d[@"background"] = _bg[o];
    d[@"mappingSize"] = @{ @"width": @(m.width), @"height": @(m.height) };
    NSNumber *ee = CxIsPhone() ? @4 : @12;
    d[@"extendedEdges"] = @{ @"left": ee, @"top": ee, @"right": ee, @"bottom": ee };
    for (NSString *k in CxEditKeys()) {
        CxEditItem *it = _layouts[o][k]; if (!it) continue;
        NSMutableDictionary *e = [NSMutableDictionary dictionary];
        e[@"x"] = @(round(it.rect.origin.x * 10) / 10); e[@"y"] = @(round(it.rect.origin.y * 10) / 10);
        e[@"width"] = @(round(it.rect.size.width * 10) / 10); e[@"height"] = @(round(it.rect.size.height * 10) / 10);
        e[@"extendedEdges"] = @{ @"left": @(it.edges.left), @"top": @(it.edges.top), @"right": @(it.edges.right), @"bottom": @(it.edges.bottom) };
        e[@"asset"] = it.asset;
        if (it.head) e[@"head"] = it.head;
        d[k] = e;
    }
    return d;
}

- (void)saveTapped {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Save Skin" message:@"The layout becomes a normal skin with this name." preferredStyle:UIAlertControllerStyleAlert];
    __weak CxLayoutEditorViewController *ws = self;
    NSString *startName = _name ?: @"My Layout";
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.text = startName; tf.placeholder = @"Skin name"; tf.clearButtonMode = UITextFieldViewModeWhileEditing; }];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        CxLayoutEditorViewController *me = ws; if (!me) return;
        NSString *name = [a.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (!name.length) { CxUIAlert(me, @"Name needed", @"Type a name for the skin."); return; }
        NSMutableString *folder = [name mutableCopy];
        for (NSString *bad in @[@"/", @"\\", @":", @"*", @"?", @"\"", @"<", @">", @"|"]) [folder replaceOccurrencesOfString:bad withString:@"-" options:0 range:NSMakeRange(0, folder.length)];
        NSString *dest = [CxDir(@"skins") stringByAppendingPathComponent:folder];
        if ([[NSFileManager defaultManager] fileExistsAtPath:dest])
            CxUIConfirm(me, [NSString stringWithFormat:@"Replace “%@”?", folder], @"A skin with this name already exists.", @"Replace", YES, ^{ [ws writeSkin:name folder:folder]; });
        else [me writeSkin:name folder:folder];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)writeSkin:(NSString *)name folder:(NSString *)folder {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
    [fm createDirectoryAtPath:tmp withIntermediateDirectories:YES attributes:nil error:nil];
    NSMutableSet *files = [NSMutableSet set];
    for (int o = 0; o < 2; o++) {
        if (_bg[o]) [files addObject:_bg[o]];
        for (CxEditItem *it in _layouts[o].allValues) { if (it.asset) [files addObject:it.asset]; if (it.head) [files addObject:it.head]; }
    }
    NSMutableDictionary *root = [NSMutableDictionary dictionary];
    NSData *old = _skinDir ? [NSData dataWithContentsOfFile:[_skinDir stringByAppendingPathComponent:@"info.json"]] : nil;
    id parsed = old ? [NSJSONSerialization JSONObjectWithData:old options:0 error:nil] : nil;
    if ([parsed isKindOfClass:[NSDictionary class]] && [CxSkinSection(parsed)[@"landscape"][@"mappingSize"] isKindOfClass:[NSDictionary class]]) {
        [root addEntriesFromDictionary:parsed];
        for (NSString *f in [fm contentsOfDirectoryAtPath:_skinDir error:nil])
            if (![f isEqualToString:@"info.json"]) [fm copyItemAtPath:[_skinDir stringByAppendingPathComponent:f] toPath:[tmp stringByAppendingPathComponent:f] error:nil];
    }
    BOOL ok = YES;
    for (NSString *f in files) {                      // copy first: the skin being edited may be the one that is replaced
        if ([fm fileExistsAtPath:[tmp stringByAppendingPathComponent:f]]) continue;
        NSString *src = CxSkinAssetPath(_skinDir, f);
        if (!src || ![fm copyItemAtPath:src toPath:[tmp stringByAppendingPathComponent:f] error:nil]) ok = NO;
    }
    root[@"name"] = name; root[@"identifier"] = name;
    NSDictionary *mine = @{ @"portrait": [self jsonForOrientation:1], @"landscape": [self jsonForOrientation:0] };
    if (CxDeviceVariant()) root[CxDeviceVariant()] = mine;
    else [root addEntriesFromDictionary:mine];
    NSData *json = [NSJSONSerialization dataWithJSONObject:root options:NSJSONWritingPrettyPrinted error:nil];
    ok = ok && json && [json writeToFile:[tmp stringByAppendingPathComponent:@"info.json"] atomically:YES];
    NSString *dest = [CxDir(@"skins") stringByAppendingPathComponent:folder];
    if (ok) { [fm removeItemAtPath:dest error:nil]; ok = [fm moveItemAtPath:tmp toPath:dest error:nil]; }
    if (!ok) { [fm removeItemAtPath:tmp error:nil]; CxUIAlert(self, @"Could not save", @"The skin could not be written. Check that the button art is still in the app."); return; }
    NSString *sid = [@"skin:" stringByAppendingString:folder];
    CxSet(CxPrefSkin, nil);                           // switch away and back so the controls reload even when the name is the same
    CxSet(CxPrefSkin, sid);
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

UIViewController *CxMakeLayoutEditorVC(void) {
    CxLayoutEditorViewController *vc = [CxLayoutEditorViewController new];
    vc.modalPresentationStyle = UIModalPresentationOverFullScreen;    // the game or panel underneath stays alive
    vc.modalPresentationCapturesStatusBarAppearance = YES;            // so prefersStatusBarHidden applies: no status bar in the editor
    return vc;
}
