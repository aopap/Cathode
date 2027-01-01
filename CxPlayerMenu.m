// CxPlayerMenu.m
#import "CxControlsView.h"
#import "CxPlayerMenu.h"
#import "CxEngine.h"
#import "CxStates.h"

static UIColor *CxAccent(void) { return [UIColor colorWithRed:0.25 green:0.55 blue:1.0 alpha:1]; }
static UIColor *CxRed(void) { return [UIColor colorWithRed:1 green:0.27 blue:0.23 alpha:1]; }
static UIColor *CxDim(UIColor *c, CGFloat a) { return [c colorWithAlphaComponent:a]; }

static NSString *CxDateString(NSDate *d) {
    static NSDateFormatter *f;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ f = [NSDateFormatter new]; f.dateStyle = NSDateFormatterShortStyle; f.timeStyle = NSDateFormatterShortStyle; });
    return d ? [f stringFromDate:d] : @"";
}

static void CxApplyNavTheme(UINavigationController *n) {
    n.navigationBar.barStyle = CxIsLight() ? UIBarStyleDefault : UIBarStyleBlack;
    n.navigationBar.translucent = NO;
    n.navigationBar.barTintColor = CxCellColor();
    n.navigationBar.tintColor = CxAccent();
    n.navigationBar.titleTextAttributes = @{ NSForegroundColorAttributeName: CxTextColor() };
}
static UINavigationController *CxStyledNav(UIViewController *root) {
    UINavigationController *n = [[UINavigationController alloc] initWithRootViewController:root];
    n.modalPresentationStyle = UIModalPresentationOverFullScreen;
    n.view.backgroundColor = [UIColor clearColor];
    CxApplyNavTheme(n);
    return n;
}

#pragma mark - Icons (UIBezierPath, no image files)

typedef NS_ENUM(NSInteger, CxIconKind) { CxIconSave, CxIconLoad, CxIconCheat, CxIconFast, CxIconHold, CxIconCamera, CxIconStats, CxIconSkins, CxIconDisc, CxIconScreen };

@interface CxIconView : UIView
@property (nonatomic) CxIconKind kind;
@property (nonatomic, strong) UIColor *color;
@end

@implementation CxIconView
- (instancetype)initWithFrame:(CGRect)f {
    self = [super initWithFrame:f];
    self.backgroundColor = [UIColor clearColor]; self.opaque = NO; self.userInteractionEnabled = NO;
    self.contentMode = UIViewContentModeRedraw; _color = [UIColor whiteColor];
    return self;
}
- (void)setColor:(UIColor *)c { _color = c; [self setNeedsDisplay]; }

- (void)drawRect:(CGRect)rect {
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGFloat s = self.bounds.size.width / 36.0;          // icons are drawn in a 36 x 36 box
    CGContextScaleCTM(c, s, s);
    [_color setStroke]; [_color setFill];
    UIBezierPath *p = [UIBezierPath bezierPath];
    p.lineWidth = 2.5; p.lineCapStyle = kCGLineCapRound; p.lineJoinStyle = kCGLineJoinRound;

    switch (_kind) {
        case CxIconSave:        // arrow down into a tray
            [p moveToPoint:CGPointMake(18, 3)];  [p addLineToPoint:CGPointMake(18, 22)];
            [p moveToPoint:CGPointMake(10, 14)]; [p addLineToPoint:CGPointMake(18, 22)]; [p addLineToPoint:CGPointMake(26, 14)];
            [p moveToPoint:CGPointMake(4, 23)];  [p addLineToPoint:CGPointMake(4, 32)];
            [p addLineToPoint:CGPointMake(32, 32)]; [p addLineToPoint:CGPointMake(32, 23)];
            [p stroke];
            break;
        case CxIconLoad:        // arrow up out of a tray
            [p moveToPoint:CGPointMake(18, 24)]; [p addLineToPoint:CGPointMake(18, 4)];
            [p moveToPoint:CGPointMake(10, 12)]; [p addLineToPoint:CGPointMake(18, 4)]; [p addLineToPoint:CGPointMake(26, 12)];
            [p moveToPoint:CGPointMake(4, 23)];  [p addLineToPoint:CGPointMake(4, 32)];
            [p addLineToPoint:CGPointMake(32, 32)]; [p addLineToPoint:CGPointMake(32, 23)];
            [p stroke];
            break;
        case CxIconCheat: {     // lightning bolt in a circle
            UIBezierPath *ring = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(2, 2, 32, 32)];
            ring.lineWidth = 2.5; [ring stroke];
            [p moveToPoint:CGPointMake(20, 7)]; [p addLineToPoint:CGPointMake(11, 19)]; [p addLineToPoint:CGPointMake(17, 19)];
            [p addLineToPoint:CGPointMake(15, 29)]; [p addLineToPoint:CGPointMake(25, 16)]; [p addLineToPoint:CGPointMake(19, 16)];
            [p closePath]; [p fill]; [p stroke];
            break;
        }
        case CxIconFast:        // two triangles
            [p moveToPoint:CGPointMake(4, 8)];  [p addLineToPoint:CGPointMake(17, 18)]; [p addLineToPoint:CGPointMake(4, 28)]; [p closePath];
            [p moveToPoint:CGPointMake(19, 8)]; [p addLineToPoint:CGPointMake(32, 18)]; [p addLineToPoint:CGPointMake(19, 28)]; [p closePath];
            [p fill]; [p stroke];
            break;
        case CxIconHold: {      // finger pressing a pad
            UIBezierPath *base = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(5, 27, 26, 7)];
            [base fill];
            UIBezierPath *finger = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(14, 3, 8, 19) cornerRadius:4];
            finger.lineWidth = 2.5; [finger stroke];
            UIBezierPath *dent = [UIBezierPath bezierPathWithArcCenter:CGPointMake(18, 22) radius:9
                                                            startAngle:M_PI * 0.15 endAngle:M_PI * 0.85 clockwise:YES];
            dent.lineWidth = 2.5; dent.lineCapStyle = kCGLineCapRound; [dent stroke];
            break;
        }
        case CxIconCamera: {    // camera body, viewfinder, lens
            UIBezierPath *body = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(3, 10, 30, 22) cornerRadius:4];
            body.lineWidth = 2.5; [body stroke];
            [p moveToPoint:CGPointMake(11, 10)]; [p addLineToPoint:CGPointMake(13, 5)];
            [p addLineToPoint:CGPointMake(23, 5)]; [p addLineToPoint:CGPointMake(25, 10)];
            [p stroke];
            UIBezierPath *lens = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(11.5, 15, 13, 13)];
            lens.lineWidth = 2.5; [lens stroke];
            break;
        }
        case CxIconDisc: {      // a disc: rim and hub
            for (int i = 0; i < 2; i++) {
                CGFloat rad = i ? 4.5 : 14;
                UIBezierPath *o = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(18 - rad, 18 - rad, rad * 2, rad * 2)];
                o.lineWidth = 2.4; [o stroke];
            }
        } break;
        case CxIconScreen: {    // a display on its foot
            UIBezierPath *o = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(3, 7, 30, 20) cornerRadius:3];
            o.lineWidth = 2.4; [o stroke];
            UIBezierPath *foot = [UIBezierPath bezierPath]; [foot moveToPoint:CGPointMake(12, 32)]; [foot addLineToPoint:CGPointMake(24, 32)];
            foot.lineWidth = 2.4; [foot stroke];
        } break;
        case CxIconSkins: {     // a gamepad: rounded body, a cross and two buttons
            UIBezierPath *body = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(2, 8, 32, 20) cornerRadius:9];
            body.lineWidth = 2.5; [body stroke];
            [p moveToPoint:CGPointMake(10, 14)]; [p addLineToPoint:CGPointMake(10, 22)];
            [p moveToPoint:CGPointMake(6, 18)]; [p addLineToPoint:CGPointMake(14, 18)];
            p.lineWidth = 2; [p stroke];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(23, 13, 4.5, 4.5)] fill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(27, 18, 4.5, 4.5)] fill];
            break;
        }
        case CxIconStats: {     // three bars on a baseline
            [p moveToPoint:CGPointMake(3, 32)]; [p addLineToPoint:CGPointMake(33, 32)];
            [p moveToPoint:CGPointMake(8, 28)]; [p addLineToPoint:CGPointMake(8, 20)];
            [p moveToPoint:CGPointMake(18, 28)]; [p addLineToPoint:CGPointMake(18, 6)];
            [p moveToPoint:CGPointMake(28, 28)]; [p addLineToPoint:CGPointMake(28, 14)];
            p.lineWidth = 4;
            [p stroke];
            break;
        }
    }
}
@end

#pragma mark - Tile

@interface CxMenuTile : UIControl
@property (nonatomic) BOOL on;
- (instancetype)initWithKind:(CxIconKind)kind title:(NSString *)title;
- (void)applyTheme;
@end

@implementation CxMenuTile {
    CxIconView *_icon; UILabel *_label;
}
- (instancetype)initWithKind:(CxIconKind)kind title:(NSString *)title {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    self.layer.cornerRadius = 16; self.clipsToBounds = YES;
    _icon = [[CxIconView alloc] initWithFrame:CGRectMake(0, 0, 40, 40)]; _icon.kind = kind;
    _label = [UILabel new]; _label.text = title;
    _label.font = [UIFont boldSystemFontOfSize:15]; _label.textAlignment = NSTextAlignmentCenter;
    _label.adjustsFontSizeToFitWidth = YES; _label.minimumScaleFactor = 0.7;
    _label.userInteractionEnabled = NO;
    [self addSubview:_icon]; [self addSubview:_label];
    [self applyTheme];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    _icon.frame = CGRectMake((w - 40) / 2, 16, 40, 40);
    _label.frame = CGRectMake(6, 62, w - 12, 24);
}
- (void)applyTheme {
    UIColor *t = self.on ? [UIColor whiteColor] : CxTextColor();
    _label.textColor = t; _icon.color = t;
    self.backgroundColor = self.on ? CxDim(CxAccent(), 0.85) : CxDim(CxCellColor(), self.highlighted ? 0.6 : 0.92);
}
- (void)setHighlighted:(BOOL)h { [super setHighlighted:h]; [self applyTheme]; }
- (void)setOn:(BOOL)on { _on = on; [self applyTheme]; }
@end

#pragma mark - Slider row (Volume, Opacity)

@interface CxSliderRow : UIView
@property (nonatomic, copy) void (^onChange)(int pct);
@property (nonatomic, copy) void (^onTracking)(BOOL tracking);
- (instancetype)initWithTitle:(NSString *)title;
- (void)setPercent:(int)pct;                    // ignored while the finger is on the slider
- (void)applyTheme;
@end

@implementation CxSliderRow {
    UILabel *_title, *_value; UISlider *_slider;
}
- (instancetype)initWithTitle:(NSString *)title {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    self.layer.cornerRadius = 14;
    _title = [UILabel new]; _title.text = title; _title.font = [UIFont boldSystemFontOfSize:15];
    _value = [UILabel new]; _value.font = [UIFont boldSystemFontOfSize:15]; _value.textAlignment = NSTextAlignmentRight;
    _slider = [UISlider new]; _slider.minimumValue = 0; _slider.maximumValue = 100; _slider.continuous = YES;
    _slider.minimumTrackTintColor = CxAccent();
    [_slider addTarget:self action:@selector(changed:) forControlEvents:UIControlEventValueChanged];
    [_slider addTarget:self action:@selector(down) forControlEvents:UIControlEventTouchDown];
    [_slider addTarget:self action:@selector(up) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [self addSubview:_title]; [self addSubview:_value]; [self addSubview:_slider];
    [self applyTheme];
    return self;
}
- (void)applyTheme {
    self.backgroundColor = CxCellColor();
    _title.textColor = CxTextColor(); _value.textColor = CxTextColor();
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    _title.frame = CGRectMake(16, 0, 70, h);
    _value.frame = CGRectMake(w - 66, 0, 52, h);
    _slider.frame = CGRectMake(92, 0, w - 92 - 70, h);
}
- (void)setPercent:(int)pct {
    if (_slider.isTracking) return;
    _slider.value = pct; _value.text = [NSString stringWithFormat:@"%d%%", pct];
}
- (void)changed:(UISlider *)s {
    int pct = (int)(floor(s.value / 5.0 + 0.5) * 5.0);     // steps of 5
    s.value = pct;
    _value.text = [NSString stringWithFormat:@"%d%%", pct];
    if (self.onChange) self.onChange(pct);
}
- (void)down { if (self.onTracking) self.onTracking(YES); }
- (void)up { if (self.onTracking) self.onTracking(NO); }
@end

#pragma mark - Internal resolution row

// Four buttons (1x Native, 2x Native, 2x Height, 2x Width), each with the game's actual resolution under it. The
// numbers come from the size the core reports now and the option that produced it, so they match the Stats overlay.
@interface CxResRow : UIView
- (void)reload;
- (void)applyTheme;
@end
@implementation CxResRow {
    UILabel *_title; NSMutableArray<UIButton *> *_btns; NSArray<NSString *> *_vals; NSString *_key, *_cur;
}
- (instancetype)init {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    self.layer.cornerRadius = 14;
    _title = [UILabel new]; _title.text = @"Internal Resolution"; _title.font = [UIFont boldSystemFontOfSize:13];
    [self addSubview:_title];
    _btns = [NSMutableArray array];
    [self reload];
    return self;
}
- (void)applyTheme { self.backgroundColor = CxCellColor(); _title.textColor = CxTextColor(); [self reload]; }
- (void)reload {
    NSDictionary *opt = nil;
    for (NSDictionary *o in [[CxEngine shared] optionList]) if ([o[@"key"] rangeOfString:@"enhancement_enable"].location != NSNotFound) opt = o;
    NSMutableArray *vals = [NSMutableArray array];
    for (NSString *v in @[@"disabled", @"enabled", @"height", @"width"]) if ([opt[@"values"] containsObject:v]) [vals addObject:v];
    _vals = vals; _key = opt[@"key"]; _cur = opt[@"value"];
    unsigned w = [[CxEngine shared] videoWidth], h = [[CxEngine shared] videoHeight];
    if (!w || !h) { w = 320; h = 240; }
    unsigned bw = w, bh = h;                                   // size at 1x
    if ([_cur isEqualToString:@"enabled"]) { bw = w / 2; bh = h / 2; }
    else if ([_cur isEqualToString:@"height"]) { bh = h / 2; }
    else if ([_cur isEqualToString:@"width"]) { bw = w / 2; }
    NSDictionary *names = @{ @"disabled": @"1x Native", @"enabled": @"2x Native", @"height": @"2x Height", @"width": @"2x Width" };
    NSDictionary *sizes = @{ @"disabled": @[@(bw), @(bh)], @"enabled": @[@(bw * 2), @(bh * 2)], @"height": @[@(bw), @(bh * 2)], @"width": @[@(bw * 2), @(bh)] };
    for (UIButton *b in _btns) [b removeFromSuperview];
    [_btns removeAllObjects];
    for (NSUInteger i = 0; i < vals.count; i++) {
        NSString *v = vals[i]; NSArray *sz = sizes[v]; BOOL on = [v isEqualToString:_cur];
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.tag = (NSInteger)i; b.layer.cornerRadius = 9;
        b.titleLabel.numberOfLines = 2; b.titleLabel.textAlignment = NSTextAlignmentCenter; b.titleLabel.font = [UIFont boldSystemFontOfSize:12];
        [b setTitle:[NSString stringWithFormat:@"%@\n%@\u00d7%@", names[v], sz[0], sz[1]] forState:UIControlStateNormal];
        [b setTitleColor:on ? [UIColor whiteColor] : CxTextColor() forState:UIControlStateNormal];
        b.backgroundColor = on ? CxAccent() : [UIColor colorWithWhite:CxIsLight() ? 0.90 : 0.22 alpha:1];
        [b addTarget:self action:@selector(tapped:) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:b]; [_btns addObject:b];
    }
    [self setNeedsLayout];
}
- (void)tapped:(UIButton *)b {
    if (!_key || (NSUInteger)b.tag >= _vals.count) return;
    [[CxEngine shared] setOption:_vals[(NSUInteger)b.tag] forKey:_key];
    NSString *newCur = _vals[(NSUInteger)b.tag];
    for (UIButton *x in _btns) {                       // highlight now; the sizes stay (they are derived from the 1x size)
        BOOL on = (NSUInteger)x.tag == (NSUInteger)b.tag;
        [x setTitleColor:on ? [UIColor whiteColor] : CxTextColor() forState:UIControlStateNormal];
        x.backgroundColor = on ? CxAccent() : [UIColor colorWithWhite:CxIsLight() ? 0.90 : 0.22 alpha:1];
    }
    _cur = newCur;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, n = (CGFloat)MAX((NSUInteger)1, _btns.count), gap = 8, bw = (w - 24 - gap * (n - 1)) / n;
    _title.frame = CGRectMake(12, 6, w - 24, 16);
    for (NSUInteger i = 0; i < _btns.count; i++) _btns[i].frame = CGRectMake(12 + i * (bw + gap), 26, bw, 44);
}
@end

#pragma mark - Menu view

#define CX_PANEL_WIDTH 478.0
#define CX_PANEL_TOP   55.0       // directly under the skin's MENU button

@interface CxPlayerMenuView () <UIGestureRecognizerDelegate>
@end

@implementation CxPlayerMenuView {
    NSMutableArray<CxMenuTile *> *_tiles; NSMutableArray<NSString *> *_keys;
    NSMutableArray *_layout;                       // ordered: CxMenuTile or CxSliderRow, nil entry = gap marker unused
    UIButton *_list, *_exit;
    CxSliderRow *_volume, *_opacity;
    CxResRow *_res;
}

- (instancetype)initWithFrame:(CGRect)f {
    self = [super initWithFrame:f];
    if (!self) return nil;
    self.backgroundColor = [UIColor clearColor];

    NSDictionary *meta = @{
        @"saveState":   @[@(CxIconSave),   @"Save State"],
        @"loadState":   @[@(CxIconLoad),   @"Load State"],
        @"cheats":      @[@(CxIconCheat),  @"Cheat Codes"],
        @"fastForward": @[@(CxIconFast),   @"Fast Forward"],
        @"hold":        @[@(CxIconHold),   @"Hold Buttons"],
        @"screenshot":  @[@(CxIconCamera), @"Screenshot"],
        @"stats":       @[@(CxIconStats),  @"Stats"],
        @"skins":       @[@(CxIconSkins),  @"Skins"],
        @"disc":        @[@(CxIconDisc),   @"Change Disc"],
        @"screen":      @[@(CxIconScreen), @"Screen"] };
    NSArray *items = CxObject(CxPrefMenuItems);          // ORDERED
    if (![items isKindOfClass:[NSArray class]])
        items = @[@"saveState", @"loadState", @"cheats", @"fastForward", @"hold", @"screenshot", @"stats", @"audio", @"opacity", @"resolution", @"skins"];

    _tiles = [NSMutableArray array]; _keys = [NSMutableArray array]; _layout = [NSMutableArray array];
    __weak CxPlayerMenuView *w = self;
    if ([[CxEngine shared] discTitles].count > 1) {        // not part of the customisable list: shown when it can be used
        NSMutableArray *a = [items mutableCopy];
        NSUInteger at = [a indexOfObject:@"loadState"];
        [a insertObject:@"disc" atIndex:at == NSNotFound ? 0 : at + 1];
        items = a;
    }
    items = [items arrayByAddingObject:@"screen"];       // always offered, after the customisable tiles
    for (NSString *k in items) {
        if ([_keys containsObject:k]) continue;
        if ([k isEqualToString:@"audio"] && !_volume) {
            _volume = [[CxSliderRow alloc] initWithTitle:@"Volume"];
            _volume.onChange = ^(int pct) { CxSet(CxPrefAudioVolume, @(pct / 100.0)); };
            [self addSubview:_volume]; [_layout addObject:_volume]; [_keys addObject:k];
        } else if ([k isEqualToString:@"opacity"] && !_opacity) {
            _opacity = [[CxSliderRow alloc] initWithTitle:@"Opacity"];
            _opacity.onChange = ^(int pct) { CxSet(CxPrefOverlayOpacity, @(pct)); };      // the skin updates live
            _opacity.onTracking = ^(BOOL on) { [w opacityTracking:on]; };
            [self addSubview:_opacity]; [_layout addObject:_opacity]; [_keys addObject:k];
        } else if ([k isEqualToString:@"resolution"] && !_res) {
            _res = [CxResRow new];
            [self addSubview:_res]; [_layout addObject:_res]; [_keys addObject:k];
        } else if (meta[k]) {
            NSArray *m = meta[k];
            CxMenuTile *t = [[CxMenuTile alloc] initWithKind:(CxIconKind)[m[0] integerValue] title:m[1]];
            t.tag = (NSInteger)_keys.count;
            [t addTarget:self action:@selector(tileTapped:) forControlEvents:UIControlEventTouchUpInside];
            [self addSubview:t]; [_tiles addObject:t]; [_layout addObject:t]; [_keys addObject:k];
        }
    }

    _list = [UIButton buttonWithType:UIButtonTypeCustom];
    [_list setTitle:@"Show Game List" forState:UIControlStateNormal];
    [_list setTitleColor:CxRed() forState:UIControlStateNormal];
    [_list setTitleColor:CxDim(CxRed(), 0.4) forState:UIControlStateHighlighted];
    [_list addTarget:self action:@selector(listTapped) forControlEvents:UIControlEventTouchUpInside];
    _exit = [UIButton buttonWithType:UIButtonTypeCustom];
    [_exit setTitle:@"Exit Game" forState:UIControlStateNormal];
    [_exit setTitleColor:CxRed() forState:UIControlStateNormal];
    [_exit setTitleColor:CxDim(CxRed(), 0.4) forState:UIControlStateHighlighted];
    [_exit addTarget:self action:@selector(exitTapped) forControlEvents:UIControlEventTouchUpInside];
    for (UIButton *b in @[_list, _exit]) {
        b.titleLabel.font = [UIFont boldSystemFontOfSize:20];
        b.layer.cornerRadius = 14; b.layer.borderWidth = 1;
        [self addSubview:b];
    }

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(backgroundTapped)];
    tap.delegate = self;
    [self addGestureRecognizer:tap];

    [self refreshState];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshState) name:CxPrefsDidChangeNotification object:nil];
    return self;
}
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }

- (BOOL)statsOn { return CxBool(CxPrefShowFPS) || CxBool(CxPrefShowSpeed) || CxBool(CxPrefShowResolution); }

- (void)refreshState {   // theme, stats tile, sliders
    for (NSUInteger i = 0; i < _tiles.count; i++) {
        CxMenuTile *t = _tiles[i];
        NSString *k = _keys[(NSUInteger)t.tag];
        if ([k isEqualToString:@"stats"]) t.on = [self statsOn];
        if ([k isEqualToString:@"fastForward"]) t.on = _fastForwardOn;
        [t applyTheme];
    }
    UIColor *line = CxDim(CxTextColor(), 0.18);
    for (UIButton *b in @[_list, _exit]) { b.backgroundColor = CxCellColor(); b.layer.borderColor = line.CGColor; }
    [_volume applyTheme]; [_opacity applyTheme]; [_res applyTheme];
    double v = CxObject(CxPrefAudioVolume) ? CxDouble(CxPrefAudioVolume) : 1.0;
    [_volume setPercent:(int)(floor(v * 100.0 / 5.0 + 0.5) * 5.0)];
    NSNumber *o = CxObject(CxPrefOverlayOpacity);
    [_opacity setPercent:o ? (int)(floor(o.doubleValue / 5.0 + 0.5) * 5.0) : 50];
}

// The size this menu needs on a phone held that way, at full (iPad) metrics.
- (CGSize)phoneDesignSize:(BOOL)wide {
    NSUInteger per = wide ? 6 : 3, i = 0; CGFloat y = 14 + 52 + 12; BOOL prevTiles = NO, first = YES;
    while (i < _layout.count) {
        if ([_layout[i] isKindOfClass:[CxMenuTile class]]) {
            NSUInteger j = i; while (j < _layout.count && [_layout[j] isKindOfClass:[CxMenuTile class]]) j++;
            NSUInteger rows = ((j - i) + per - 1) / per;
            y += (first ? 0 : (prevTiles ? 14 : 18)) + rows * 100 + (rows - 1) * 14; prevTiles = YES; i = j;
        } else {
            y += (first ? 0 : (prevTiles ? 18 : 8)) + ([_layout[i] isKindOfClass:[CxResRow class]] ? 78 : 52); prevTiles = NO; i++;
        }
        first = NO;
    }
    return CGSizeMake(wide ? 720 : 498, y + 18 + 52 + 10);
}

// Same layout as player_menu.png: 478 pt column, list button, tiles 3 per row (last row centred), sliders, Exit Game.
- (void)layoutSubviews {
    [super layoutSubviews];
    BOOL wide = CxIsPhone() && self.bounds.size.width > self.bounds.size.height;     // phone held sideways: six tiles a row
    NSUInteger per = wide ? 6 : 3;
    CGFloat colW = MIN(wide ? 700 : CX_PANEL_WIDTH, self.bounds.size.width - 20), x0 = (self.bounds.size.width - colW) / 2;
    CGFloat tgap = 14, th = 100, tw = (colW - (per - 1) * tgap) / per, rowH = 52;
    CGFloat y = CxIsPhone() ? 14 : CX_PANEL_TOP;
    _list.frame = CGRectMake(x0, y, colW, rowH); y += rowH + 12;

    NSUInteger i = 0; BOOL prevTiles = NO, first = YES;
    while (i < _layout.count) {
        id it = _layout[i];
        if ([it isKindOfClass:[CxMenuTile class]]) {
            NSUInteger j = i; while (j < _layout.count && [_layout[j] isKindOfClass:[CxMenuTile class]]) j++;   // one run of tiles
            if (!first) y += prevTiles ? 14 : 18;
            for (NSUInteger k = i; k < j; k++) {
                NSUInteger idx = k - i, rowStart = (idx / per) * per, inRow = MIN(per, (j - i) - rowStart);
                CGFloat rowW = inRow * tw + (inRow - 1) * tgap;
                CGFloat x = x0 + (colW - rowW) / 2 + (idx % per) * (tw + tgap);
                ((UIView *)_layout[k]).frame = CGRectMake(x, y + (idx / per) * (th + tgap), tw, th);
            }
            NSUInteger rows = ((j - i) + per - 1) / per;
            y += rows * th + (rows - 1) * tgap;
            prevTiles = YES; i = j;
        } else {
            y += first ? 0 : (prevTiles ? 18 : 8);
            CGFloat hh = [it isKindOfClass:[CxResRow class]] ? 78 : rowH;
            ((UIView *)it).frame = CGRectMake(x0, y, colW, hh); y += hh;
            prevTiles = NO; i++;
        }
        first = NO;
    }
    y += (_layout.count ? (prevTiles ? 18 : 8) : 12);
    _exit.frame = CGRectMake(x0, y, colW, rowH);
}

- (void)setFastForwardOn:(BOOL)on { _fastForwardOn = on; [self refreshState]; }

// While the Opacity slider is held, everything else fades so the skin underneath can be judged.
- (void)opacityTracking:(BOOL)on {
    [UIView animateWithDuration:0.15 animations:^{
        for (UIView *v in self.subviews) if (v != self->_opacity) v.alpha = on ? 0.0 : 1.0;
    }];
    [self.delegate menuOpacityTracking:on];
}

- (void)closeSoon {
    __weak CxPlayerMenuView *w = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [w.delegate menuClose];
    });
}
- (void)tileTapped:(CxMenuTile *)t {
    NSString *k = _keys[(NSUInteger)t.tag];
    if ([k isEqualToString:@"saveState"]) [self.delegate menuOpenStates:YES];
    else if ([k isEqualToString:@"loadState"]) [self.delegate menuOpenStates:NO];
    else if ([k isEqualToString:@"cheats"]) [self.delegate menuOpenCheats];
    else if ([k isEqualToString:@"disc"]) [self.delegate menuChangeDisc];
    else if ([k isEqualToString:@"screen"]) [self.delegate menuOpenScreen];
    else if ([k isEqualToString:@"skins"]) [self.delegate menuOpenSkins];
    else if ([k isEqualToString:@"fastForward"]) {
        self.fastForwardOn = !_fastForwardOn; [self.delegate menuFastForwardChanged:_fastForwardOn]; [self closeSoon];
    } else if ([k isEqualToString:@"hold"]) {
        t.on = YES; [self.delegate menuHoldArm]; [self closeSoon];
    } else if ([k isEqualToString:@"screenshot"]) [self.delegate menuScreenshot];
    else if ([k isEqualToString:@"stats"]) {
        BOOL on = ![self statsOn];            // all diagnostics together
        CxSet(CxPrefShowFPS, @(on)); CxSet(CxPrefShowSpeed, @(on)); CxSet(CxPrefShowResolution, @(on));
        [self closeSoon];
    }
}
- (void)listTapped { [self.delegate menuShowGameList]; }
- (void)exitTapped { [self.delegate menuExitGame]; }
- (void)backgroundTapped { [self.delegate menuClose]; }
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldReceiveTouch:(UITouch *)touch {
    UIView *v = touch.view;
    while (v && v != self) { if ([v isKindOfClass:[UIControl class]] || [v isKindOfClass:[CxSliderRow class]]) return NO; v = v.superview; }
    return YES;
}
@end

#pragma mark - Save / Load state screens

@interface CxStateCell : UICollectionViewCell
@property (nonatomic, strong) UIImageView *thumb;
@property (nonatomic, strong) UILabel *dateLabel;
@end

@implementation CxStateCell
- (instancetype)initWithFrame:(CGRect)f {
    self = [super initWithFrame:f];
    if (!self) return nil;
    _thumb = [UIImageView new];
    _thumb.contentMode = UIViewContentModeScaleAspectFill; _thumb.clipsToBounds = YES;
    _thumb.backgroundColor = CxCellColor();
    _thumb.layer.cornerRadius = 6; _thumb.layer.borderWidth = 1; _thumb.layer.borderColor = CxDim(CxTextColor(), 0.3).CGColor;
    _dateLabel = [UILabel new];
    _dateLabel.font = [UIFont systemFontOfSize:13]; _dateLabel.textColor = CxDim(CxTextColor(), 0.8);
    _dateLabel.textAlignment = NSTextAlignmentCenter;
    [self.contentView addSubview:_thumb]; [self.contentView addSubview:_dateLabel];
    return self;
}
- (void)prepareForReuse {
    [super prepareForReuse];
    _thumb.backgroundColor = CxCellColor(); _thumb.layer.borderColor = CxDim(CxTextColor(), 0.3).CGColor;
    _dateLabel.textColor = CxDim(CxTextColor(), 0.8);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width;
    _thumb.frame = CGRectMake(0, 0, w, floor(w * 0.75));
    _dateLabel.frame = CGRectMake(0, floor(w * 0.75) + 4, w, 20);
}
@end

@interface CxStateHeader : UICollectionReusableView
@property (nonatomic, strong) UILabel *label;
@end
@implementation CxStateHeader
- (instancetype)initWithFrame:(CGRect)f {
    self = [super initWithFrame:f];
    _label = [UILabel new]; _label.font = [UIFont boldSystemFontOfSize:20]; _label.textColor = CxTextColor();
    [self addSubview:_label];
    return self;
}
- (void)layoutSubviews { [super layoutSubviews]; _label.frame = CGRectMake(24, 10, self.bounds.size.width - 48, self.bounds.size.height - 14); }
@end

@interface CxStatePickerVC : UIViewController <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout>
- (instancetype)initWithGame:(CxGame *)game saving:(BOOL)saving actions:(id<CxStatePickerActions>)actions;
@end

@implementation CxStatePickerVC {
    CxGame *_game; BOOL _saving; __weak id<CxStatePickerActions> _actions;
    UICollectionView *_cv; NSMutableArray<NSDictionary *> *_sections; NSCache *_cache; UILabel *_empty;
}
- (instancetype)initWithGame:(CxGame *)game saving:(BOOL)saving actions:(id<CxStatePickerActions>)actions {
    self = [super initWithNibName:nil bundle:nil];
    if (!self) return nil;
    _game = game; _saving = saving; _actions = actions;
    _cache = [NSCache new]; _cache.countLimit = 40;
    self.title = saving ? @"Save State" : @"Load State";
    return self;
}
- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)shouldAutorotate { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskAll; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = CxDim(CxBackColor(), 0.97);   // no live blur: it is slow on the A5

    UICollectionViewFlowLayout *lay = [UICollectionViewFlowLayout new];
    lay.itemSize = CGSizeMake(220, 195);
    lay.minimumInteritemSpacing = 20; lay.minimumLineSpacing = 16;
    lay.sectionInset = UIEdgeInsetsMake(6, 24, 20, 24);
    lay.headerReferenceSize = CGSizeMake(100, 44);
    if (CxIsPhone()) { lay.itemSize = CGSizeMake(140, 130); lay.minimumInteritemSpacing = 10; lay.minimumLineSpacing = 10; lay.sectionInset = UIEdgeInsetsMake(6, 12, 10, 12); }
    _cv = [[UICollectionView alloc] initWithFrame:self.view.bounds collectionViewLayout:lay];
    _cv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _cv.backgroundColor = [UIColor clearColor];
    _cv.dataSource = (id)self; _cv.delegate = (id)self;
    _cv.alwaysBounceVertical = YES;
    [_cv registerClass:[CxStateCell class] forCellWithReuseIdentifier:@"c"];
    [_cv registerClass:[CxStateHeader class] forSupplementaryViewOfKind:UICollectionElementKindSectionHeader withReuseIdentifier:@"h"];
    [self.view addSubview:_cv];

    _empty = [UILabel new]; _empty.textColor = CxDim(CxTextColor(), 0.7); _empty.textAlignment = NSTextAlignmentCenter;
    _empty.font = [UIFont systemFontOfSize:18]; _empty.numberOfLines = 0;
    _empty.text = _saving ? @"No states yet.\nTap + to save the current game." : @"No saved states for this game.";
    _empty.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _empty.frame = self.view.bounds; _empty.userInteractionEnabled = NO;
    [self.view addSubview:_empty];

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Back" style:UIBarButtonItemStylePlain target:self action:@selector(back)];
    if (_saving)
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(addState)];

    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longPress:)];
    lp.minimumPressDuration = 0.6;
    [_cv addGestureRecognizer:lp];
    [self reload];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(themeChanged) name:CxPrefsDidChangeNotification object:nil];
}
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }
- (void)themeChanged {
    self.view.backgroundColor = CxDim(CxBackColor(), 0.97);
    _empty.textColor = CxDim(CxTextColor(), 0.7);
    if (self.navigationController) CxApplyNavTheme(self.navigationController);
    [_cv reloadData];
}

- (void)reload {
    [_cache removeAllObjects];
    NSMutableArray *autos = [NSMutableArray array], *gens = [NSMutableArray array];
    for (NSDictionary *s in [CxStates statesForKey:_game.key]) {
        if ([s[@"kind"] isEqualToString:@"auto"]) [autos addObject:s]; else [gens addObject:s];
    }
    _sections = [NSMutableArray array];
    if (autos.count) [_sections addObject:@{ @"title": @"Auto Save", @"items": autos }];
    if (gens.count) [_sections addObject:@{ @"title": @"General", @"items": gens }];
    _empty.hidden = (autos.count + gens.count) > 0;
    [_cv reloadData];
}

- (void)back { [self.navigationController dismissViewControllerAnimated:YES completion:nil]; }

- (void)alert:(NSString *)title message:(NSString *)msg {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)addState {
    BOOL ok = [_actions pickerSaveNew];
    if (ok) [_actions pickerFinished:@"State saved"];
    else [self alert:@"Couldn't save the state" message:nil];
}

- (NSDictionary *)stateAtIndexPath:(NSIndexPath *)ip {
    if (ip.section >= (NSInteger)_sections.count) return nil;
    NSArray *items = _sections[ip.section][@"items"];
    return ip.item < (NSInteger)items.count ? items[ip.item] : nil;
}

#pragma mark collection view

- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)cv { return _sections.count; }
- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)s { return [_sections[s][@"items"] count]; }

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
    CxStateCell *cell = [cv dequeueReusableCellWithReuseIdentifier:@"c" forIndexPath:ip];
    NSDictionary *st = [self stateAtIndexPath:ip];
    NSString *tp = st[@"thumb"];
    UIImage *img = nil;
    if (tp) {
        img = [_cache objectForKey:tp];
        if (!img) { img = [UIImage imageWithContentsOfFile:tp]; if (img) [_cache setObject:img forKey:tp]; }
    }
    cell.thumb.image = img;
    cell.dateLabel.text = CxDateString(st[@"date"]);
    return cell;
}
- (UICollectionReusableView *)collectionView:(UICollectionView *)cv viewForSupplementaryElementOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)ip {
    CxStateHeader *h = [cv dequeueReusableSupplementaryViewOfKind:kind withReuseIdentifier:@"h" forIndexPath:ip];
    h.label.text = _sections[ip.section][@"title"];
    h.label.textColor = CxTextColor();
    return h;
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
    NSDictionary *st = [self stateAtIndexPath:ip];
    if (!st) return;
    if (_saving) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Save State" message:CxDateString(st[@"date"]) preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"Overwrite" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            if ([self->_actions pickerOverwrite:st]) [self->_actions pickerFinished:@"State saved"];
            else [self alert:@"Couldn't save the state" message:nil];
        }]];
        [a addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
            [CxStates deleteStateID:st[@"id"] key:self->_game.key]; [self reload];
        }]];
        [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:a animated:YES completion:nil];
    } else {
        if ([_actions pickerLoad:st]) [_actions pickerFinished:@"State loaded"];
        else [self alert:@"Couldn't load this state" message:@"The file may be damaged or from another core version."];
    }
}

- (void)longPress:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan || _saving) return;   // the Save screen deletes through the tap alert
    NSIndexPath *ip = [_cv indexPathForItemAtPoint:[g locationInView:_cv]];
    [self confirmDeleteStateAt:ip];
}
- (BOOL)cxNavDelete:(UIView *)focused {
    if ([focused isKindOfClass:[UICollectionViewCell class]]) [self confirmDeleteStateAt:[_cv indexPathForCell:(UICollectionViewCell *)focused]];
    return YES;
}
- (void)confirmDeleteStateAt:(NSIndexPath *)ip {
    NSDictionary *st = ip ? [self stateAtIndexPath:ip] : nil;
    if (!st) return;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Delete this state?" message:CxDateString(st[@"date"]) preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
        [CxStates deleteStateID:st[@"id"] key:self->_game.key]; [self reload];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
@end

UINavigationController *CxMakeStatePickerNav(CxGame *game, BOOL saving, id<CxStatePickerActions> actions) {
    return CxStyledNav([[CxStatePickerVC alloc] initWithGame:game saving:saving actions:actions]);
}
