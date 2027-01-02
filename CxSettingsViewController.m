#import "Cathode.h"
#import "CxSettingsViewController.h"
#import "CxGameSettings.h"
#import "CxCards.h"
#import "CxBios.h"
#import "CxControlsView.h"
#import "CxKeyboard.h"
#import "CxCovers.h"
#import "CxPlayerMenu.h"
#import "CxCheatsScreen.h"
#import "CxPlayerViewController.h"
#import "CxWiFi.h"
#import "CxBrowser.h"
#import "CxEngine.h"
#import "CxCoverManagerViewController.h"
#import "CxLibrary.h"
#import "CxStates.h"
#import "CxLayoutEditor.h"
#import "CxPrefs.h"

#pragma mark - Panel colours (template: panel #F2F2F7 / #1C1C1E, cards white / #2C2C2E)

static UIColor *PanelBG(void)  { return CxIsLight() ? [UIColor colorWithRed:0.949 green:0.949 blue:0.969 alpha:1] : [UIColor colorWithRed:0.110 green:0.110 blue:0.118 alpha:1]; }
static UIColor *CardBG(void)   { return CxIsLight() ? [UIColor whiteColor] : [UIColor colorWithRed:0.173 green:0.173 blue:0.180 alpha:1]; }
static UIColor *Hairline(void) { return CxIsLight() ? [UIColor colorWithWhite:0 alpha:0.12] : [UIColor colorWithWhite:1 alpha:0.14]; }
static UIColor *Gray(void)     { return CxIsLight() ? [UIColor colorWithRed:0.43 green:0.43 blue:0.45 alpha:1] : [UIColor colorWithRed:0.60 green:0.60 blue:0.63 alpha:1]; }
static UIColor *Blue(void)     { return CxIsLight() ? [UIColor colorWithRed:0 green:0.478 blue:1 alpha:1] : [UIColor colorWithRed:0.039 green:0.518 blue:1 alpha:1]; }
static UIColor *Green(void)    { return [UIColor colorWithRed:0.204 green:0.780 blue:0.349 alpha:1]; }
static UIColor *Red(void)      { return CxIsLight() ? [UIColor colorWithRed:1 green:0.231 blue:0.188 alpha:1] : [UIColor colorWithRed:1 green:0.271 blue:0.227 alpha:1]; }
static UIColor *TrackBG(void)  { return CxIsLight() ? [UIColor colorWithWhite:0.89 alpha:1] : [UIColor colorWithWhite:0.14 alpha:1]; }
static UIColor *PillBG(void)   { return CxIsLight() ? [UIColor whiteColor] : [UIColor colorWithWhite:0.39 alpha:1]; }
static UIColor *FieldBG(void)  { return CxIsLight() ? [UIColor colorWithRed:0.949 green:0.949 blue:0.969 alpha:1] : [UIColor colorWithWhite:0.23 alpha:1]; }
static UIFont *Font(CGFloat s) { return [UIFont systemFontOfSize:s]; }
static UIFont *BoldFont(CGFloat s) { return [UIFont boldSystemFontOfSize:s]; }

static CGFloat TextH(NSString *t, UIFont *f, CGFloat w) {
    if (!t.length) return 0;
    CGRect r = [t boundingRectWithSize:CGSizeMake(w, 2000) options:NSStringDrawingUsesLineFragmentOrigin attributes:@{ NSFontAttributeName: f } context:nil];
    return ceil(r.size.height);
}
static UILabel *Lbl(NSString *t, UIFont *f, UIColor *c, NSTextAlignment a) {
    UILabel *l = [UILabel new];
    l.text = t; l.font = f; l.textColor = c; l.textAlignment = a; l.backgroundColor = [UIColor clearColor];
    return l;
}
static UIButton *PillButton(NSString *title, UIColor *fg, UIColor *bg, CGFloat size) {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    [b setTitle:title forState:UIControlStateNormal]; [b setTitleColor:fg forState:UIControlStateNormal];
    [b setTitleColor:[fg colorWithAlphaComponent:0.35] forState:UIControlStateDisabled];
    b.titleLabel.font = BoldFont(size); b.backgroundColor = bg; b.layer.cornerRadius = 8;
    return b;
}

#pragma mark - Row / section model

typedef NS_ENUM(NSInteger, CxRowKind) { CxRowNav, CxRowSwitch, CxRowSlider, CxRowCheck, CxRowButton, CxRowInfo, CxRowNote, CxRowSegments, CxRowSkin, CxRowCheat, CxRowFile };

@class CxSettingsViewController;

@interface CxSettingsRow : NSObject
@property (nonatomic) CxRowKind kind;
@property (nonatomic, copy) NSString *title, *detail, *imageKey;
@property (nonatomic) BOOL on, destructive, enabled;
@property (nonatomic) float value, minValue, maxValue, step;
@property (nonatomic, copy) NSString *(^sliderText)(float);
@property (nonatomic, copy) NSArray<NSString *> *options;      // segments
@property (nonatomic) NSInteger selected;
@property (nonatomic) NSInteger lockedSegment;                 // 1-based; 0 = all can be chosen
@property (nonatomic, copy) void (^action)(CxSettingsViewController *panel);
@property (nonatomic, copy) void (^onSwitch)(CxSettingsViewController *panel, BOOL on);
@property (nonatomic, copy) void (^onSlider)(CxSettingsViewController *panel, float value);
@property (nonatomic, copy) void (^onSelect)(CxSettingsViewController *panel, NSInteger index);
@property (nonatomic, copy) void (^onDelete)(CxSettingsViewController *panel);   // shows a Delete button on check rows
@property (nonatomic, copy) void (^onSwipeDelete)(CxSettingsViewController *panel);   // skin and cheat rows: slide left for Delete
@property (nonatomic, copy) void (^onSwipeRename)(CxSettingsViewController *panel);   // skin rows: a second button
@property (nonatomic, copy) void (^onCode)(CxSettingsViewController *panel);          // cheat rows: show or hide the hex lines
@property (nonatomic, copy) NSArray<NSString *> *keys;   // what the row changes; none overridden = it shows the global value
@end
@implementation CxSettingsRow
- (instancetype)init { self = [super init]; _enabled = YES; return self; }
@end

@interface CxSettingsSection : NSObject
@property (nonatomic, copy) NSString *header, *footer;
@property (nonatomic, copy) NSArray<CxSettingsRow *> *rows;
@end
@implementation CxSettingsSection
@end

static CxSettingsSection *Sec(NSString *header, NSString *footer, NSArray<CxSettingsRow *> *rows) {
    CxSettingsSection *s = [CxSettingsSection new]; s.header = header; s.footer = footer; s.rows = rows; return s;
}
static CxSettingsRow *RNav(NSString *t, NSString *d, void (^a)(CxSettingsViewController *)) {
    CxSettingsRow *r = [CxSettingsRow new]; r.kind = CxRowNav; r.title = t; r.detail = d; r.action = a; return r;
}
static CxSettingsRow *RInfo(NSString *t, NSString *d) {
    CxSettingsRow *r = [CxSettingsRow new]; r.kind = CxRowInfo; r.title = t; r.detail = d; return r;
}
static CxSettingsRow *RSwitch(NSString *t, BOOL on, void (^f)(CxSettingsViewController *, BOOL)) {
    CxSettingsRow *r = [CxSettingsRow new]; r.kind = CxRowSwitch; r.title = t; r.on = on; r.onSwitch = f; return r;
}
static CxSettingsRow *RCheck(NSString *t, NSString *d, BOOL on, void (^a)(CxSettingsViewController *)) {
    CxSettingsRow *r = [CxSettingsRow new]; r.kind = CxRowCheck; r.title = t; r.detail = d; r.on = on; r.action = a; return r;
}
static CxSettingsRow *RButton(NSString *t, BOOL red, void (^a)(CxSettingsViewController *)) {
    CxSettingsRow *r = [CxSettingsRow new]; r.kind = CxRowButton; r.title = t; r.destructive = red; r.action = a; return r;
}
static CxSettingsRow *RSlider(NSString *t, float v, float lo, float hi, float step, NSString *(^txt)(float), void (^f)(CxSettingsViewController *, float)) {
    CxSettingsRow *r = [CxSettingsRow new]; r.kind = CxRowSlider; r.title = t; r.value = v; r.minValue = lo; r.maxValue = hi; r.step = step;
    r.sliderText = txt; r.onSlider = f; return r;
}
static CxSettingsRow *RSegs(NSString *t, NSArray<NSString *> *opts, NSInteger sel, BOOL enabled, void (^f)(CxSettingsViewController *, NSInteger)) {
    CxSettingsRow *r = [CxSettingsRow new]; r.kind = CxRowSegments; r.title = t; r.options = opts; r.selected = sel; r.enabled = enabled; r.onSelect = f; return r;
}
static CxSettingsRow *RSkin(NSString *t, NSString *d, NSString *key, BOOL on, void (^a)(CxSettingsViewController *)) {
    CxSettingsRow *r = [CxSettingsRow new]; r.kind = CxRowSkin; r.title = t; r.detail = d; r.imageKey = key; r.on = on; r.action = a; return r;
}

static const CGFloat CxDeleteW = 88;

static BOOL CxSegmentsAreTall(CxSettingsRow *r) {
    for (NSString *o in r.options) if ([o rangeOfString:@"\n"].location != NSNotFound) return YES;
    return NO;
}
static CGFloat CxRowHeight(CxSettingsRow *r, CGFloat w) {
    switch (r.kind) {
        case CxRowNav: case CxRowButton: case CxRowSwitch: return 48;
        case CxRowSlider: return 84;
        case CxRowSegments: return 12 + 22 + 8 + (CxSegmentsAreTall(r) ? 48 : 34) + 12;
        case CxRowCheck: case CxRowFile: return r.detail.length ? 58 : 48;
        case CxRowSkin: return 152;
        case CxRowCheat: return r.detail.length ? 84 + 15 * [r.detail componentsSeparatedByString:@"\n"].count : 76;
        case CxRowNote: return TextH(r.title, Font(12.5), w - 32) + 14;
        case CxRowInfo: {
            CGFloat th = r.title.length ? 20 : 0, dh = TextH(r.detail, Font(13), w - 32);
            return 12 + th + (th && dh ? 4 : 0) + dh + 12;
        }
    }
    return 48;
}

#pragma mark - Widgets

@interface CxPSwitch : UISwitch
@property (nonatomic, strong) CxSettingsRow *row;
@end
@implementation CxPSwitch
@end

@interface CxPSlider : UISlider
@property (nonatomic, strong) CxSettingsRow *row;
@property (nonatomic, weak) UILabel *badge;
@end
@implementation CxPSlider
@end

@interface CxPDelete : UIButton
@property (nonatomic, strong) CxSettingsRow *row;
@end
@implementation CxPDelete
@end

@interface CxPSegments : UIControl     // rounded track with a white pill, like the template (no animation)
@property (nonatomic, strong) CxSettingsRow *row;
@property (nonatomic, copy) NSArray<NSString *> *titles;
@property (nonatomic) NSInteger selectedIndex;
@property (nonatomic) NSInteger locked;                        // 1-based segment that cannot be chosen
@property (nonatomic) BOOL reselect;                           // a tap on the chosen segment fires again
@end
@implementation CxPSegments {
    UIView *_pill; NSMutableArray<UILabel *> *_labels;
}
- (instancetype)initWithFrame:(CGRect)f {
    self = [super initWithFrame:f];
    self.layer.cornerRadius = 10;
    _pill = [UIView new]; _pill.layer.cornerRadius = 8; _pill.userInteractionEnabled = NO;
    [self addSubview:_pill];
    _labels = [NSMutableArray array];
    return self;
}
- (void)setTitles:(NSArray<NSString *> *)titles {
    if ([_titles isEqualToArray:titles]) return;
    _titles = [titles copy];
    for (UILabel *l in _labels) [l removeFromSuperview];
    [_labels removeAllObjects];
    for (NSString *t in titles) {
        UILabel *l = [UILabel new];
        l.text = t; l.numberOfLines = 2; l.textAlignment = NSTextAlignmentCenter; l.font = BoldFont(13);
        l.adjustsFontSizeToFitWidth = YES; l.minimumScaleFactor = 0.7; l.userInteractionEnabled = NO;
        [self addSubview:l]; [_labels addObject:l];
    }
    [self setNeedsLayout];
}
- (void)setSelectedIndex:(NSInteger)i { _selectedIndex = i; [self setNeedsLayout]; }
- (void)layoutSubviews {
    [super layoutSubviews];
    self.backgroundColor = TrackBG(); _pill.backgroundColor = PillBG();
    NSUInteger n = _labels.count; if (!n) return;
    CGFloat pad = 3, sw = (self.bounds.size.width - 2 * pad) / n, h = self.bounds.size.height - 2 * pad;
    for (NSUInteger i = 0; i < n; i++) {
        UILabel *l = _labels[i];
        l.frame = CGRectMake(pad + i * sw, pad, sw, h);
        l.textColor = ((NSInteger)i == _selectedIndex) ? CxTextColor() : Gray();
        l.alpha = ((NSInteger)i + 1 == _locked) ? 0.3 : 1;
        if (CxIsPhone()) { l.adjustsFontSizeToFitWidth = YES; l.minimumScaleFactor = 0.6; }
    }
    if (_selectedIndex >= 0 && _selectedIndex < (NSInteger)n) { _pill.hidden = NO; _pill.frame = CGRectMake(pad + _selectedIndex * sw + 1, pad, sw - 2, h); }
    else _pill.hidden = YES;
}
- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)e {
    [super touchesEnded:touches withEvent:e];
    CGPoint p = [[touches anyObject] locationInView:self];
    NSUInteger n = _labels.count; if (!n || !CGRectContainsPoint(self.bounds, p)) return;
    NSInteger i = (NSInteger)floor((p.x - 3) / ((self.bounds.size.width - 6) / n));
    i = MAX(0, MIN((NSInteger)n - 1, i));
    if (i == _selectedIndex && !_reselect) return;
    if (i + 1 == _locked) return;
    _selectedIndex = i; [self setNeedsLayout];
    [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionCurveEaseInOut animations:^{ [self layoutIfNeeded]; } completion:nil];
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}
@end

#pragma mark - Panel interface (internal)

typedef NSArray *(^CxSectionsBuilder)(CxSettingsViewController *panel);

@protocol CxPanelContent <NSObject>
- (void)reloadContent;     // re-read the data and restyle (theme change, coming back to the page)
@end

@interface CxPanelPage : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) CxSectionsBuilder build;
@property (nonatomic, copy) UIView<CxPanelContent> *(^makeCustom)(CGSize size, CxSettingsViewController *panel);
@property (nonatomic, strong) UIView *view;
@property (nonatomic, strong) UIView *header;     // stays put while the rows are rebuilt
@end
@implementation CxPanelPage
@end

@interface CxSettingsViewController () <UIGestureRecognizerDelegate, UITextFieldDelegate>
@property (nonatomic) BOOL screenMode;
@property (nonatomic, strong) CxGame *gameScope;    // set: the per-game settings of this game
@property (nonatomic) BOOL gameMarks;        // per-game window (and its Screen page): grey what follows the global settings
@property (nonatomic) BOOL globalScope;             // the main Settings: shows global values even with a game suspended
@property (nonatomic, copy) void (^searchChangedBlock)(CxSettingsViewController *panel, NSString *query);
- (void)pushTitle:(NSString *)title build:(CxSectionsBuilder)build;
- (void)pushTitle:(NSString *)title custom:(UIView<CxPanelContent> *(^)(CGSize size, CxSettingsViewController *panel))custom;
- (void)popPage;
- (void)rebuild;
- (void)closePanel;
- (BOOL)followsGlobal:(CxSettingsRow *)row;
- (void)pushCheats:(CxGame *)game pick:(BOOL)canPick;
- (void)pSwitch:(CxPSwitch *)s;
- (void)pSlider:(CxPSlider *)s;
- (void)pSeg:(CxPSegments *)s;
- (void)pDelete:(CxPDelete *)b;
@end

#pragma mark - Cells (reused by row kind) and the page table

@interface CxPCardBG : UIView          // rounded group card, drawn once per configure
@property (nonatomic) int position;    // 0 only, 1 first, 2 middle, 3 last
@end
@implementation CxPCardBG
- (instancetype)initWithFrame:(CGRect)f { self = [super initWithFrame:f]; self.backgroundColor = [UIColor clearColor]; self.opaque = NO; return self; }
- (void)drawRect:(CGRect)r {
    UIRectCorner c = _position == 0 ? UIRectCornerAllCorners : (_position == 1 ? (UIRectCornerTopLeft | UIRectCornerTopRight) : (_position == 3 ? (UIRectCornerBottomLeft | UIRectCornerBottomRight) : 0));
    [CardBG() setFill];
    [[UIBezierPath bezierPathWithRoundedRect:self.bounds byRoundingCorners:c cornerRadii:CGSizeMake(14, 14)] fill];
    if (_position == 1 || _position == 2) { [Hairline() setFill]; UIRectFill(CGRectMake(16, self.bounds.size.height - 0.5, self.bounds.size.width - 16, 0.5)); }
}
@end

@interface CxPCell : UITableViewCell <UIScrollViewDelegate>
- (void)closeDelete;
@property (nonatomic, strong) CxSettingsRow *row;
@property (nonatomic, copy) NSString *representedKey;
@property (nonatomic, strong, readonly) UIImageView *img;
- (instancetype)initWithKind:(CxRowKind)kind reuseIdentifier:(NSString *)rid panel:(CxSettingsViewController *)panel;
- (void)configure:(CxSettingsRow *)r position:(int)pos;
- (void)markGlobal:(BOOL)global;      // after configure:
@end

@implementation CxPCell {
    CxRowKind _kind; CxPCardBG *_bg;
    UILabel *_title, *_detail, *_chev, *_check, *_badge, *_text;
    CxPSwitch *_sw; CxPSlider *_slider; CxPSegments *_seg; CxPDelete *_del;
    UIScrollView *_scroll; UIView *_face; UIButton *_trash, *_hex, *_rename; UILabel *_code;
    __weak CxSettingsViewController *_owner;
}
@synthesize img = _img;

- (instancetype)initWithKind:(CxRowKind)kind reuseIdentifier:(NSString *)rid panel:(CxSettingsViewController *)panel {
    self = [super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:rid];
    _kind = kind;
    self.backgroundColor = [UIColor clearColor]; self.selectionStyle = UITableViewCellSelectionStyleNone;
    _bg = [CxPCardBG new]; self.backgroundView = _bg;
    UIView *c = self.contentView;
    _owner = panel;
    if (kind == CxRowSkin || kind == CxRowCheat || kind == CxRowFile) {
        _scroll = [UIScrollView new]; _scroll.delegate = self;
        _scroll.showsHorizontalScrollIndicator = NO; _scroll.bounces = NO; _scroll.scrollsToTop = NO;
        _scroll.directionalLockEnabled = YES; _scroll.decelerationRate = UIScrollViewDecelerationRateFast;
        _face = [UIView new];
        [_face addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(faceTapped)]];
        _trash = [UIButton buttonWithType:UIButtonTypeCustom];
        [_trash setTitle:@"Delete" forState:UIControlStateNormal]; _trash.titleLabel.font = BoldFont(15);
        [_trash addTarget:self action:@selector(trashTapped) forControlEvents:UIControlEventTouchUpInside];
        _rename = [UIButton buttonWithType:UIButtonTypeCustom];
        [_rename setTitle:@"Rename" forState:UIControlStateNormal]; _rename.titleLabel.font = BoldFont(15);
        _rename.backgroundColor = [UIColor colorWithWhite:0.55 alpha:1];
        [_rename addTarget:self action:@selector(renameTapped) forControlEvents:UIControlEventTouchUpInside];
        [_scroll addSubview:_face]; [_scroll addSubview:_trash]; [_scroll addSubview:_rename]; [c addSubview:_scroll];
        c = _face;                                   // everything below goes on the sliding face
    }
    switch (kind) {
        case CxRowCheat:
            _title = Lbl(nil, Font(15), CxTextColor(), NSTextAlignmentLeft); _title.numberOfLines = 2; [c addSubview:_title];
            _sw = [CxPSwitch new]; _sw.onTintColor = Green();
            [_sw addTarget:panel action:@selector(pSwitch:) forControlEvents:UIControlEventValueChanged];
            [c addSubview:_sw];
            _hex = [UIButton buttonWithType:UIButtonTypeCustom]; _hex.titleLabel.font = Font(12.5);
            _hex.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
            [_hex addTarget:self action:@selector(hexTapped) forControlEvents:UIControlEventTouchUpInside];
            [c addSubview:_hex];
            _code = Lbl(nil, [UIFont fontWithName:@"Menlo" size:12.5] ?: Font(12.5), Gray(), NSTextAlignmentLeft); _code.numberOfLines = 0; [c addSubview:_code];
            break;
        case CxRowNav: case CxRowButton: case CxRowCheck: case CxRowSkin: case CxRowFile: {
            _title = Lbl(nil, Font(15), CxTextColor(), NSTextAlignmentLeft); [c addSubview:_title];
            if (kind != CxRowButton) { _detail = Lbl(nil, Font(15), Gray(), NSTextAlignmentRight); [c addSubview:_detail]; }
            if (kind == CxRowNav) { _chev = Lbl(@"›", BoldFont(22), Gray(), NSTextAlignmentCenter); [c addSubview:_chev]; }
            if (kind == CxRowCheck || kind == CxRowSkin || kind == CxRowFile) { _check = Lbl(@"✓", BoldFont(18), Blue(), NSTextAlignmentCenter); [c addSubview:_check]; }
            if (kind == CxRowCheck || kind == CxRowFile) {
                _del = [CxPDelete buttonWithType:UIButtonTypeCustom];
                [_del setTitle:@"Delete" forState:UIControlStateNormal]; _del.titleLabel.font = Font(14);
                [_del addTarget:panel action:@selector(pDelete:) forControlEvents:UIControlEventTouchUpInside];
                [c addSubview:_del];
            }
            if (kind == CxRowSkin) {
                _img = [UIImageView new]; _img.layer.cornerRadius = 8; _img.clipsToBounds = YES; _img.layer.borderWidth = 1;
                _img.backgroundColor = [UIColor colorWithWhite:0.1 alpha:1];
                [c addSubview:_img];
            }
            break;
        }
        case CxRowSwitch:
            _title = Lbl(nil, Font(15), CxTextColor(), NSTextAlignmentLeft); [c addSubview:_title];
            _sw = [CxPSwitch new]; _sw.onTintColor = Green();
            [_sw addTarget:panel action:@selector(pSwitch:) forControlEvents:UIControlEventValueChanged];
            [c addSubview:_sw];
            break;
        case CxRowSlider:
            _title = Lbl(nil, Font(15), CxTextColor(), NSTextAlignmentLeft); [c addSubview:_title];
            _badge = Lbl(nil, [UIFont fontWithName:@"Menlo-Bold" size:13] ?: BoldFont(13), Blue(), NSTextAlignmentRight); [c addSubview:_badge];
            _slider = [CxPSlider new];
            [_slider addTarget:panel action:@selector(pSlider:) forControlEvents:UIControlEventValueChanged];
            [c addSubview:_slider];
            break;
        case CxRowSegments:
            _title = Lbl(nil, Font(15), CxTextColor(), NSTextAlignmentLeft); [c addSubview:_title];
            _seg = [CxPSegments new];
            [_seg addTarget:panel action:@selector(pSeg:) forControlEvents:UIControlEventValueChanged];
            [c addSubview:_seg];
            break;
        case CxRowInfo:
            _title = Lbl(nil, Font(15), CxTextColor(), NSTextAlignmentLeft); [c addSubview:_title];
            _text = Lbl(nil, Font(13), Gray(), NSTextAlignmentLeft); _text.numberOfLines = 0; [c addSubview:_text];
            break;
        case CxRowNote:
            _text = Lbl(nil, Font(12.5), Gray(), NSTextAlignmentLeft); _text.numberOfLines = 0; [c addSubview:_text];
            break;
    }
    return self;
}

- (void)faceTapped {
    if (_scroll.contentOffset.x > 1) { [self closeDelete]; return; }
    if (self.row.enabled && self.row.action) self.row.action(_owner);
}
- (void)trashTapped {
    [_scroll setContentOffset:CGPointZero animated:NO];
    if (self.row.onSwipeDelete) self.row.onSwipeDelete(_owner);
}
- (void)renameTapped {
    [_scroll setContentOffset:CGPointZero animated:NO];
    if (self.row.onSwipeRename) self.row.onSwipeRename(_owner);
}
- (CGFloat)buttonsWidth { return self.row.onSwipeDelete ? CxDeleteW * (self.row.onSwipeRename ? 2 : 1) : 0; }
- (void)hexTapped { if (self.row.onCode) self.row.onCode(_owner); }
- (void)closeDelete { [_scroll setContentOffset:CGPointZero animated:YES]; }
- (void)scrollViewWillBeginDragging:(UIScrollView *)sv {           // only one row stays open
    UIView *t = self.superview;
    while (t && ![t isKindOfClass:[UITableView class]]) t = t.superview;
    for (UITableViewCell *other in ((UITableView *)t).visibleCells)
        if (other != self && [other isKindOfClass:[CxPCell class]]) [(CxPCell *)other closeDelete];
}
- (void)scrollViewWillEndDragging:(UIScrollView *)sv withVelocity:(CGPoint)v targetContentOffset:(inout CGPoint *)target {
    BOOL open = v.x > 0.2 || (v.x > -0.2 && sv.contentOffset.x > [self buttonsWidth] / 2);
    target->x = open ? [self buttonsWidth] : 0;
}

- (void)setFrame:(CGRect)f { f.origin.x += 16; f.size.width -= 32; [super setFrame:f]; }   // the card is inset from the table edges

- (void)setHighlighted:(BOOL)h animated:(BOOL)a {
    [super setHighlighted:h animated:NO];
    BOOL lit = h && (_kind == CxRowNav || _kind == CxRowCheck || _kind == CxRowButton);
    UIColor *color = lit ? Hairline() : [UIColor clearColor];
    if (lit) self.contentView.backgroundColor = color;     // instant on press, fades out on release
    else [UIView animateWithDuration:0.25 animations:^{ self.contentView.backgroundColor = color; }];
}

- (void)markGlobal:(BOOL)global {
    CxSettingsRow *r = self.row;
    CGFloat alpha = global ? 0.45 : 1;               // still usable: changing it makes it this game's own
    _sw.alpha = alpha; _seg.alpha = alpha; _slider.alpha = alpha; _badge.alpha = alpha; _check.alpha = alpha; _img.alpha = alpha;
    UIColor *color = (global || !r.enabled) ? Gray() : CxTextColor();
    NSString *mark = @" (global settings)";
    if (_kind == CxRowSkin) {                        // the title is narrow here: the note goes under it
        _title.textColor = color;
        _detail.text = global ? [r.detail stringByAppendingString:mark] : r.detail;
        return;
    }
    _title.textColor = color; _title.text = r.title;
    if (global) {
        NSMutableAttributedString *a = [[NSMutableAttributedString alloc] initWithString:r.title
            attributes:@{ NSFontAttributeName: Font(15), NSForegroundColorAttributeName: color }];
        [a appendAttributedString:[[NSAttributedString alloc] initWithString:mark
            attributes:@{ NSFontAttributeName: Font(12), NSForegroundColorAttributeName: color }]];
        _title.attributedText = a;
    }
}
- (void)configure:(CxSettingsRow *)r position:(int)pos {
    self.row = r;
    _bg.position = pos; [_bg setNeedsDisplay];
    UIColor *tc = r.enabled ? CxTextColor() : Gray();
    _title.text = r.title; _title.textColor = tc;
    _detail.text = r.detail; _detail.textColor = Gray(); _chev.textColor = Gray(); _check.textColor = Blue();
    _check.hidden = !r.on;
    switch (_kind) {
        case CxRowButton: _title.textColor = r.destructive ? Red() : Blue(); break;
        case CxRowSwitch: _sw.row = r; _sw.on = r.on; break;
        case CxRowSlider:
            _slider.row = r; _slider.badge = _badge;
            _slider.minimumValue = r.minValue; _slider.maximumValue = r.maxValue; _slider.value = r.value; _slider.enabled = r.enabled;
            _slider.minimumTrackTintColor = Blue();
            _slider.maximumTrackTintColor = CxIsLight() ? [UIColor colorWithWhite:0.82 alpha:1] : [UIColor colorWithWhite:0.23 alpha:1];
            _badge.text = r.sliderText ? r.sliderText(r.value) : @"";
            break;
        case CxRowSegments:
            _seg.row = r; _seg.titles = r.options; _seg.selectedIndex = r.selected;
            _seg.locked = r.lockedSegment; _seg.reselect = [r.title isEqualToString:@"Overscan Crop"]; [_seg setNeedsLayout];
            _seg.userInteractionEnabled = r.enabled; _seg.alpha = r.enabled ? 1 : 0.45;
            break;
        case CxRowCheck: case CxRowFile:
            _del.row = r; _del.hidden = (r.onDelete == nil); [_del setTitleColor:Red() forState:UIControlStateNormal];
            break;
        case CxRowSkin: _img.layer.borderColor = Hairline().CGColor; break;
        case CxRowInfo: _text.text = r.detail; break;
        case CxRowNote: _text.text = r.title; break;
        case CxRowCheat:
            _sw.row = r; _sw.on = r.on; _code.text = r.detail; _code.textColor = Gray();
            [_hex setTitleColor:Blue() forState:UIControlStateNormal];
            [_hex setTitle:r.detail.length ? @"Hide Hex Code" : @"Show Hex Code" forState:UIControlStateNormal];
            break;
        case CxRowNav: break;
    }
    if (_scroll) {
        _scroll.contentOffset = CGPointZero;
        _scroll.scrollEnabled = (r.onSwipeDelete != nil);
        _trash.hidden = (r.onSwipeDelete == nil);
        _rename.hidden = (r.onSwipeRename == nil);
        _trash.backgroundColor = Red();
    }
    self.contentView.alpha = (_kind == CxRowNav && !r.enabled) ? 0.45 : 1;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CxSettingsRow *r = self.row; if (!r) return;
    CGFloat w = self.contentView.bounds.size.width, h = self.contentView.bounds.size.height;
    if (_scroll) {
        _scroll.frame = CGRectMake(0, 0, w, h);
        _scroll.contentSize = CGSizeMake(w + [self buttonsWidth], h);
        _face.frame = CGRectMake(0, 0, w, h);
        _rename.frame = CGRectMake(w, 0, CxDeleteW, h);
        _trash.frame = CGRectMake(w + (r.onSwipeRename ? CxDeleteW : 0), 0, CxDeleteW, h);
        UIRectCorner corners = _bg.position == 0 ? (UIRectCornerTopRight | UIRectCornerBottomRight) : (_bg.position == 1 ? UIRectCornerTopRight : (_bg.position == 3 ? UIRectCornerBottomRight : 0));
        CAShapeLayer *mask = [CAShapeLayer layer];
        mask.path = [UIBezierPath bezierPathWithRoundedRect:_trash.bounds byRoundingCorners:corners cornerRadii:CGSizeMake(14, 14)].CGPath;
        _trash.layer.mask = mask;
    }
    switch (_kind) {
        case CxRowCheat:
            _title.frame = CGRectMake(16, 6, w - 100, 40);
            _sw.frame = CGRectMake(w - 67, 22, 51, 31);
            _hex.frame = CGRectMake(16, 46, 130, 26);
            _code.frame = CGRectMake(16, 76, w - 32, MAX(0, h - 82));
            break;
        case CxRowNav: {
            CGFloat dw = r.detail.length ? MIN(230, w * 0.45) : 0;
            _title.frame = CGRectMake(16, 0, w - 16 - dw - 40, h);
            _detail.frame = CGRectMake(w - 36 - dw, 0, dw, h); _detail.lineBreakMode = NSLineBreakByTruncatingMiddle;
            _chev.frame = CGRectMake(w - 32, 0, 20, h - 2);
            break;
        }
        case CxRowButton: _title.frame = CGRectMake(16, 0, w - 32, h); _title.textAlignment = NSTextAlignmentCenter; break;
        case CxRowSwitch: _title.frame = CGRectMake(16, 0, w - 100, h); _sw.frame = CGRectMake(w - 16 - 51, 8.5, 51, 31); break;
        case CxRowSlider:
            _title.frame = CGRectMake(16, 12, w - 120, 22); _badge.frame = CGRectMake(w - 16 - 90, 12, 90, 22);
            _slider.frame = CGRectMake(16, 44, w - 32, 30);
            break;
        case CxRowSegments: _title.frame = CGRectMake(16, 12, w - 32, 22); _seg.frame = CGRectMake(16, 42, w - 32, h - 54); break;
        case CxRowFile:
        case CxRowCheck: {
            CGFloat right = r.onDelete ? 150 : 56;
            _title.textAlignment = NSTextAlignmentLeft; _detail.textAlignment = NSTextAlignmentLeft;
            if (r.detail.length) { _title.frame = CGRectMake(16, 8, w - 16 - right, 22); _detail.font = Font(12); _detail.frame = CGRectMake(16, 31, w - 16 - right, 18); }
            else { _title.frame = CGRectMake(16, 0, w - 16 - right, h); _detail.frame = CGRectZero; }
            _check.frame = CGRectMake(w - (r.onDelete ? 112 : 40), 0, 28, h);
            _del.frame = CGRectMake(w - 78, (h - 30) / 2, 66, 30);
            break;
        }
        case CxRowSkin:
            _img.frame = CGRectMake(16, 10, 176, 132);
            _title.font = BoldFont(16); _title.frame = CGRectMake(208, 46, w - 208 - 50, 22);
            _detail.font = Font(12); _detail.textAlignment = NSTextAlignmentLeft; _detail.numberOfLines = 2; _detail.frame = CGRectMake(208, 70, w - 208 - 50, 40);
            _check.frame = CGRectMake(w - 40, 0, 28, h);
            break;
        case CxRowInfo: {
            CGFloat tw = w - 32, th = r.title.length ? 20 : 0, dh = TextH(r.detail, Font(13), tw);
            _title.frame = CGRectMake(16, 12, tw, th);
            _text.frame = CGRectMake(16, 12 + th + (th && dh ? 4 : 0), tw, dh);
            break;
        }
        case CxRowNote: _text.frame = CGRectMake(16, 7, w - 32, h - 14); break;
    }
}
@end

@interface CxPageTable : UITableView <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, copy) NSArray<CxSettingsSection *> *sections;
@property (nonatomic, weak) CxSettingsViewController *panel;
@end

@implementation CxPageTable
- (instancetype)initWithFrame:(CGRect)f panel:(CxSettingsViewController *)panel {
    self = [super initWithFrame:f style:UITableViewStyleGrouped];
    self.panel = panel;
    self.dataSource = self; self.delegate = self;
    self.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.backgroundColor = [UIColor clearColor]; self.backgroundView = nil;
    self.allowsSelection = YES;
    self.indicatorStyle = CxIsLight() ? UIScrollViewIndicatorStyleDefault : UIScrollViewIndicatorStyleWhite;
    return self;
}
- (CGFloat)cardWidth { return self.bounds.size.width - 32; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return (NSInteger)_sections.count; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return (NSInteger)_sections[s].rows.count; }
- (CGFloat)tableView:(UITableView *)tv heightForRowAtIndexPath:(NSIndexPath *)ip { return CxRowHeight(_sections[ip.section].rows[ip.row], [self cardWidth]); }
- (CGFloat)tableView:(UITableView *)tv heightForHeaderInSection:(NSInteger)s { return _sections[s].header.length ? 38 : (s == 0 ? 14 : 6); }
- (CGFloat)tableView:(UITableView *)tv heightForFooterInSection:(NSInteger)s {
    NSString *f = _sections[s].footer;
    return f.length ? TextH(f, Font(12.5), [self cardWidth] - 32) + 20 : 14;
}
- (UIView *)tableView:(UITableView *)tv viewForHeaderInSection:(NSInteger)s {
    NSString *t = _sections[s].header; if (!t.length) return nil;
    UIView *v = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.bounds.size.width, 38)];
    UILabel *l = Lbl([t uppercaseString], BoldFont(12), Gray(), NSTextAlignmentLeft);
    l.frame = CGRectMake(32, 16, self.bounds.size.width - 64, 16); [v addSubview:l];
    return v;
}
- (UIView *)tableView:(UITableView *)tv viewForFooterInSection:(NSInteger)s {
    NSString *t = _sections[s].footer; if (!t.length) return nil;
    CGFloat fw = [self cardWidth] - 32;
    UIView *v = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.bounds.size.width, TextH(t, Font(12.5), fw) + 20)];
    UILabel *l = Lbl(t, Font(12.5), Gray(), NSTextAlignmentLeft); l.numberOfLines = 0;
    l.frame = CGRectMake(32, 7, fw, TextH(t, Font(12.5), fw)); [v addSubview:l];
    return v;
}
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    CxSettingsSection *sec = _sections[ip.section];
    CxSettingsRow *r = sec.rows[ip.row];
    NSString *rid = [NSString stringWithFormat:@"k%d", (int)r.kind];
    CxPCell *c = (CxPCell *)[tv dequeueReusableCellWithIdentifier:rid];
    if (!c) c = [[CxPCell alloc] initWithKind:r.kind reuseIdentifier:rid panel:self.panel];
    NSUInteger n = sec.rows.count;
    int pos = n == 1 ? 0 : (ip.row == 0 ? 1 : ((NSUInteger)ip.row == n - 1 ? 3 : 2));
    [c configure:r position:pos];
    [c markGlobal:[self.panel followsGlobal:r]];
    if (r.kind == CxRowSkin) {   // preview pictures are cached; the first render happens off the main thread
        NSString *key = r.imageKey;
        c.representedKey = key;
        UIImage *cached = CxSkinPreviewCached(key, CGSizeMake(176, 132));
        c.img.image = cached;
        if (!cached && key) {
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                UIImage *i = CxSkinPreviewImage(key, CGSizeMake(176, 132));
                dispatch_async(dispatch_get_main_queue(), ^{ if ([c.representedKey isEqualToString:key]) c.img.image = i; });
            });
        }
    }
    return c;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:NO];
    CxSettingsRow *r = _sections[ip.section].rows[ip.row];
    BOOL tappable = (r.kind == CxRowNav || r.kind == CxRowCheck || r.kind == CxRowButton);   // skin and cheat rows handle their own tap
    if (tappable && r.enabled && r.action) r.action(self.panel);
}
@end

#pragma mark - Core option helpers

static NSArray<NSDictionary *> *CxCoreOptions(void) {
    CxEngine *e = [CxEngine shared];
    NSArray *l = [e optionList];
    static BOOL tried = NO;
    if (!l.count && !tried) { tried = YES; [e prepareCore]; l = [e optionList]; }   // the core must be loaded once to report its options
    return l ?: @[];
}
static NSDictionary *CxOptionForKey(NSString *key) {
    for (NSDictionary *o in CxCoreOptions()) if ([o[@"key"] isEqualToString:key]) return o;
    return nil;
}
// Options shown on the root page (matched by key substring, case-insensitive).
static NSDictionary<NSString *, NSDictionary *> *CxOptionRoles(NSArray<NSDictionary *> *opts) {
    NSMutableDictionary *r = [NSMutableDictionary dictionary];
    for (NSDictionary *o in opts) {
        NSString *k = [o[@"key"] lowercaseString];
        if ([k containsString:@"frameskip"]) {
            if ([k containsString:@"threshold"]) { if (!r[@"fsThreshold"]) r[@"fsThreshold"] = o; }
            else if ([k containsString:@"interval"]) { if (!r[@"fsInterval"]) r[@"fsInterval"] = o; }
            else if (!r[@"fsType"]) r[@"fsType"] = o;
        } else if ([k containsString:@"bootlogo"]) {
            if (!r[@"logo"]) r[@"logo"] = o;               // the app owns the intro setting; never listed
        } else if ([k hasSuffix:@"region"] || [k containsString:@"_region"]) {
            if (!r[@"region"]) r[@"region"] = o;
        } else if ([k hasSuffix:@"_bios"]) {
            if (!r[@"bios"]) r[@"bios"] = o;               // chosen on the BIOS page
        }
    }
    for (NSDictionary *o in opts)
        if (!r[@"res"] && [[o[@"key"] lowercaseString] containsString:@"enhancement_enable"]) r[@"res"] = o;
    if (!r[@"res"])
        for (NSDictionary *o in opts)
            if ([[o[@"key"] lowercaseString] containsString:@"resolution"]) { r[@"res"] = o; break; }
    return r;
}

static BOOL CxParseInt(NSString *s, int *out) {
    if (!s.length) return NO;
    NSScanner *sc = [NSScanner scannerWithString:s]; int n = 0;
    if (![sc scanInt:&n] || ![sc isAtEnd]) return NO;
    if (out) *out = n;
    return YES;
}
static NSString *CxPretty(NSString *v) {
    NSString *s = [v stringByReplacingOccurrencesOfString:@"_" withString:@" "];
    return s.length ? s.capitalizedString : @"";
}
// Resolution values -> pixels. PS1 native is 320x240; "enabled" = 640x480; "height" doubles only the height and "width" only the width.
static BOOL CxResolutionSize(NSString *v, int *ow, int *oh) {
    NSString *l = v.lowercaseString;
    int mult = 0, w = 0, h = 0, n = 0;
    if ([@[@"disabled", @"off", @"false", @"1x"] containsObject:l]) mult = 1;
    else if ([@[@"enabled", @"on", @"true", @"2x"] containsObject:l]) mult = 2;
    else if ([l isEqualToString:@"height"]) { w = 320; h = 480; }
    else if ([l isEqualToString:@"width"]) { w = 640; h = 240; }
    else if (CxParseInt(l, &n)) { if (n >= 1 && n <= 8) mult = n; else if (n > 8) { w = n; h = n * 3 / 4; } }
    else {
        NSArray *parts = [l componentsSeparatedByString:@"x"];
        int a = 0, b = 0;
        if (parts.count == 2 && CxParseInt(parts[0], &a)) {
            if (!((NSString *)parts[1]).length) mult = a;
            else if (CxParseInt(parts[1], &b)) { w = a; h = b; }
        }
    }
    if (mult > 0) { w = 320 * mult; h = 240 * mult; }
    if (w <= 0 || h <= 0) return NO;
    *ow = w; *oh = h;
    return YES;
}
static NSString *CxResolutionSegment(NSString *v) {   // "1x Native" over "320×240"
    if ([v isEqualToString:@"height"]) return @"2x Height\n320×480";
    if ([v isEqualToString:@"width"]) return @"2x Width\n640×240";
    int w, h; if (!CxResolutionSize(v, &w, &h)) return CxPretty(v);
    if (w % 320 == 0 && h % 240 == 0 && w / 320 == h / 240) return [NSString stringWithFormat:@"%dx Native\n%d×%d", w / 320, w, h];
    return [NSString stringWithFormat:@"%d×%d", w, h];
}

#pragma mark - Page builders (prototypes) and custom pages (prototypes)

static NSArray *CxRootSections(CxSettingsViewController *p);
static NSArray *CxGameSections(CxSettingsViewController *p);
static CxSettingsRow *Keyed(CxSettingsRow *r, NSString *key);
static NSArray *CxCardSourceSections(CxSettingsViewController *p, int port);
static NSArray *CxSkinsSections(CxSettingsViewController *p);
static NSArray *CxControlsSections(CxSettingsViewController *p);
static NSArray *CxStatsSections(CxSettingsViewController *p);
static NSArray *CxRegionSections(CxSettingsViewController *p);
static NSArray *CxBiosSections(CxSettingsViewController *p);
static NSArray *CxCoreSections(CxSettingsViewController *p);
static NSArray *CxScreenSections(CxSettingsViewController *p);
static NSArray *CxGraphicsSections(CxSettingsViewController *p);
static UIViewController *CxMakeScreenPanel(void);
static NSArray *CxRegionBiosSections(CxSettingsViewController *p);
static NSDictionary *CxOptionEnding(NSString *tail);
static NSArray *CxAboutSections(CxSettingsViewController *p);
static UIView<CxPanelContent> *CxMakeColumnsPage(CGSize size, CxSettingsViewController *panel);
static UIView<CxPanelContent> *CxMakeMenuItemsPage(CGSize size, CxSettingsViewController *panel);
static UIView<CxPanelContent> *CxMakeCardEditorPage(CGSize size, CxSettingsViewController *panel);
static UIView<CxPanelContent> *CxMakeStatesPage(CGSize size, CxSettingsViewController *panel);
static UIView<CxPanelContent> *CxMakeCoversPage(CGSize size, CxSettingsViewController *panel);

#pragma mark - The panel

// NO when the running game is not the one whose settings are shown: its picture would be misleading.
static BOOL CxHasPicture(void) {
    CxEngine *e = [CxEngine shared];
    return [e isRunning] && (!CxScopeKey() || [CxScopeKey() isEqualToString:e.runningKey]);
}

// Shown on the Screen page when no game is running: borders, a grid and a circle make stretching and cropping visible.
static UIImage *CxTestCard(void) {
    CGSize z = CGSizeMake(640, 480);
    UIGraphicsBeginImageContextWithOptions(z, YES, 1);
    CGContextRef c = UIGraphicsGetCurrentContext();
    [[UIColor colorWithWhite:0.22 alpha:1] setFill]; UIRectFill(CGRectMake(0, 0, z.width, z.height));
    [[UIColor colorWithWhite:0.45 alpha:1] setFill];
    for (int x = 40; x < 640; x += 40) UIRectFill(CGRectMake(x, 0, 1, 480));
    for (int y = 40; y < 480; y += 40) UIRectFill(CGRectMake(0, y, 640, 1));
    CGContextSetLineWidth(c, 6);
    [[UIColor colorWithRed:1 green:0.25 blue:0.2 alpha:1] setStroke]; CGContextStrokeRect(c, CGRectMake(3, 3, 634, 474));
    [[UIColor whiteColor] setStroke]; CGContextStrokeRect(c, CGRectMake(35, 35, 570, 410));
    CGContextStrokeEllipseInRect(c, CGRectMake(150, 70, 340, 340));
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

@implementation CxSettingsViewController {
    UIView *_panel, *_bar, *_host, *_barLine;
    UIButton *_back, *_done; UILabel *_title;
    NSMutableArray<CxPanelPage *> *_stack;
    CGSize _lastHost;
    BOOL _shown;
    // Screen mode: the picture behind, this panel as a window that can be moved and minimised
    UIImageView *_picture; UIImage *_image; UIButton *_minimise; UIPanGestureRecognizer *_windowPan;
    CGPoint _windowPos, _windowStart; BOOL _collapsed, _moved;
}

- (instancetype)init {
    self = [super initWithNibName:nil bundle:nil];
    self.modalPresentationStyle = UIModalPresentationOverFullScreen;
    self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    return self;
}
- (BOOL)prefersStatusBarHidden { return YES; }

- (void)viewDidLoad {
    [super viewDidLoad];
    _stack = [NSMutableArray array];
    _panel = [UIView new]; _panel.layer.cornerRadius = 20;   // no shadow and no clipping mask: both are costly while scrolling
    [self.view addSubview:_panel];
    _bar = [UIView new]; [_panel addSubview:_bar];
    _barLine = [UIView new]; [_bar addSubview:_barLine];
    _title = [UILabel new]; _title.textAlignment = NSTextAlignmentCenter; _title.font = BoldFont(17); [_bar addSubview:_title];
    _back = [UIButton buttonWithType:UIButtonTypeCustom];
    _back.titleLabel.font = Font(16); _back.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    _back.contentEdgeInsets = UIEdgeInsetsMake(0, 14, 0, 0);
    [_back addTarget:self action:@selector(popPage) forControlEvents:UIControlEventTouchUpInside];
    [_bar addSubview:_back];
    _done = [UIButton buttonWithType:UIButtonTypeCustom];
    [_done setTitle:@"Done" forState:UIControlStateNormal]; _done.titleLabel.font = BoldFont(14); _done.layer.cornerRadius = 15;
    [_done addTarget:self action:@selector(closePanel) forControlEvents:UIControlEventTouchUpInside];
    [_bar addSubview:_done];
    _host = [UIView new]; _host.clipsToBounds = YES; [_panel addSubview:_host];   // pages slide inside it

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(closePanel)];
    tap.delegate = self; [self.view addGestureRecognizer:tap];

    if (self.gameScope) CxScopeBeginPanel((__bridge const void *)self, self.gameScope.key);
    else if (self.globalScope) CxScopeBeginPanel((__bridge const void *)self, nil);

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    if (self.gameMarks) [nc addObserver:self selector:@selector(refreshMarks) name:CxOptionChangedNotification object:nil];
    [nc addObserver:self selector:@selector(prefsChanged:) name:CxPrefsDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(controllersChanged:) name:CxControllersDidChangeNotification object:nil];

    if (self.screenMode) {
        [self screenSetup];
        [_bar addSubview:_minimise]; [_bar addGestureRecognizer:_windowPan];
        [self applyChrome];
        [self pushTitle:@"Screen" build:^NSArray *(CxSettingsViewController *pn) { return CxScreenSections(pn); }];
        return;
    }
    [self applyChrome];
    if (self.gameScope) {
        [self pushTitle:@"Game Settings" build:^NSArray *(CxSettingsViewController *p) { return CxGameSections(p); }];
        return;
    }
    [self pushTitle:@"Settings" build:^NSArray *(CxSettingsViewController *p) { return CxRootSections(p); }];
    if (self.openSkins) [self pushTitle:@"Skins" build:^NSArray *(CxSettingsViewController *pn) { return CxSkinsSections(pn); }];
    if (self.cheatGame) [self pushCheats:self.cheatGame pick:NO];
    if (self.targetGame) [self pushTitle:@"Covers" custom:^UIView<CxPanelContent> *(CGSize sz, CxSettingsViewController *pn) { return CxMakeCoversPage(sz, pn); }];
}
- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    CxScopeEndPanel((__bridge const void *)self);
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isBeingDismissed || self.navigationController.isBeingDismissed) CxScopeEndPanel((__bridge const void *)self);
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldReceiveTouch:(UITouch *)t {
    if (g == _windowPan) return ![t.view isKindOfClass:[UIControl class]];
    return !self.screenMode && t.view == self.view;          // in Screen mode only Done closes
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:NO];
    [self applyChrome];
    if (_shown) [self rebuild];   // coming back from a screen shown on top (keyboard setup...): re-read what may have changed
    else if (!self.navigationController) [self zoomPanelFrom:0.92 to:1.0 duration:0.28];
    _shown = YES;
}

// A layer animation, so the panel's frame (set in viewDidLayoutSubviews) is never disturbed.
- (void)zoomPanelFrom:(CGFloat)from to:(CGFloat)to duration:(CFTimeInterval)duration {
    CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    a.fromValue = @(from); a.toValue = @(to); a.duration = duration;
    a.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    if (to < from) { a.fillMode = kCAFillModeForwards; a.removedOnCompletion = NO; }   // closing: stay small
    [_panel.layer addAnimation:a forKey:@"zoom"];
}

- (UIColor *)backdrop {
    BOOL over = (self.presentingViewController != nil && self.navigationController == nil);
    if (over) return [UIColor colorWithWhite:0 alpha:CxIsLight() ? 0.5 : 0.65];
    return CxIsLight() ? [UIColor colorWithWhite:0.55 alpha:1] : [UIColor colorWithWhite:0.04 alpha:1];
}
- (void)applyChrome {
    self.view.backgroundColor = [self backdrop];
    _panel.backgroundColor = PanelBG();
    _barLine.backgroundColor = Hairline();
    _title.textColor = CxTextColor();
    [_back setTitleColor:Blue() forState:UIControlStateNormal];
    [_done setTitleColor:Blue() forState:UIControlStateNormal];
    _done.backgroundColor = [Blue() colorWithAlphaComponent:0.15];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGSize v = self.view.bounds.size;
    CGFloat w = MIN(620, v.width - 32), h = MIN(730, floor(v.height * 0.8));
    if (CxIsPhone()) { w = MIN(620, v.width - 12); h = v.height - 12; }
    _panel.frame = CGRectMake(floor((v.width - w) / 2), floor((v.height - h) / 2), w, h);
    if (self.screenMode) {
        CGFloat full = 0;
        [self placePicture];
        [self layoutWindow];
        w = _panel.bounds.size.width;
        full = _collapsed ? MAX(52, _lastHost.height + 52) : _panel.bounds.size.height;   // keep the page's size while minimised
        h = full;
    }
    _bar.frame = CGRectMake(0, 0, w, 52); _barLine.frame = CGRectMake(0, 51.5, w, 0.5);
    CGFloat side = CxIsPhone() ? 92 : 120;
    _title.frame = CGRectMake(side, 0, w - 2 * side, 52);
    _title.adjustsFontSizeToFitWidth = CxIsPhone();
    _back.frame = CGRectMake(0, 0, CxIsPhone() ? 90 : 130, 52);
    _back.titleLabel.adjustsFontSizeToFitWidth = CxIsPhone();
    _done.frame = CGRectMake(w - 86, 11, 72, 30);
    if (self.screenMode) { _back.hidden = YES; _title.frame = CGRectMake(14, 0, 70, 52); _title.textAlignment = NSTextAlignmentLeft; _minimise.frame = CGRectMake(w - 180, 11, 86, 30); }
    _host.frame = CGRectMake(0, 52, w, h - 52);
    if (!CGSizeEqualToSize(_lastHost, _host.bounds.size)) {
        _lastHost = _host.bounds.size;
        for (CxPanelPage *pg in _stack) { pg.view.frame = _host.bounds; [self reloadPage:pg]; }
    }
}

#pragma mark Cheats

- (void)cheatsApply:(CxGame *)game {
    if (self.cheatsChanged) self.cheatsChanged();
    else if ([[CxEngine shared] isRunning] && [[CxEngine shared].runningKey isEqualToString:game.key]) [[CxEngine shared] applyCheats:CxCheatsActive(game.key)];
}
- (void)cheatsStore:(NSArray *)items game:(CxGame *)game {
    CxCheatsSave(game.key, items);
    [self cheatsApply:game];
}
// index < 0 adds a new cheat (switched off)
- (void)editCheat:(NSInteger)index game:(CxGame *)game {
    NSArray *items = CxCheatsLoad(game.key) ?: @[];
    NSDictionary *cur = (index >= 0 && index < (NSInteger)items.count) ? items[index] : nil;
    [self pushTitle:cur ? @"Edit Cheat" : @"Add Cheat" custom:^UIView<CxPanelContent> *(CGSize sz, CxSettingsViewController *pn) {
        __weak CxSettingsViewController *wp = pn;
        return (UIView<CxPanelContent> *)CxMakeCheatEditView(sz, cur[@"name"], cur[@"code"], pn, ^(NSString *name, NSString *code) {
            NSMutableArray *a = [(CxCheatsLoad(game.key) ?: @[]) mutableCopy];
            if (cur && index < (NSInteger)a.count) {
                NSMutableDictionary *d = [a[index] mutableCopy]; d[@"name"] = name; d[@"code"] = code; a[index] = d;
            } else [a insertObject:@{ @"name": name, @"code": code, @"enabled": @NO } atIndex:0];
            [wp cheatsStore:a game:game];
            [wp popPage];
        });
    }];
}

- (void)pushCheats:(CxGame *)first pick:(BOOL)canPick {
    __block CxGame *game = first;
    __block NSString *query = @"";
    NSMutableSet *open = [NSMutableSet set];                    // codes whose hex lines are showing
    CxPanelPage *pg = [CxPanelPage new]; pg.title = @"Cheats";

    UIView *head = [[UIView alloc] initWithFrame:CGRectMake(0, 0, MAX(620, _host.bounds.size.width), 52)];
    UITextField *search = [[UITextField alloc] initWithFrame:CGRectMake(16, 12, head.bounds.size.width - 32, 36)];
    search.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    search.backgroundColor = CardBG(); search.textColor = CxTextColor(); search.layer.cornerRadius = 10;
    search.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"Search cheats..." attributes:@{ NSForegroundColorAttributeName: Gray() }];
    search.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 14, 1)]; search.leftViewMode = UITextFieldViewModeAlways;
    search.clearButtonMode = UITextFieldViewModeAlways; search.autocorrectionType = UITextAutocorrectionTypeNo;
    search.returnKeyType = UIReturnKeyDone; search.delegate = (id<UITextFieldDelegate>)self;
    search.keyboardAppearance = CxIsLight() ? UIKeyboardAppearanceLight : UIKeyboardAppearanceDark;
    [search addTarget:self action:@selector(searchChanged:) forControlEvents:UIControlEventEditingChanged];
    [head addSubview:search];
    pg.header = head;
    self.searchChangedBlock = ^(CxSettingsViewController *p, NSString *q) { query = q ?: @""; [p rebuild]; };

    pg.build = ^NSArray *(CxSettingsViewController *p) {
        if (!game) return @[ Sec(nil, @"Add a game to the library first.", @[]) ];
        CxGame *g = game;
        NSArray *items = CxCheatsLoad(g.key) ?: @[];
        NSMutableArray *top = [NSMutableArray array];
        [top addObject:RSwitch(@"Enable Cheats", CxCheatsOn(g.key), ^(CxSettingsViewController *pp, BOOL on) {
            CxCheatsSetOn(g.key, on); [pp cheatsApply:g];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [pp rebuild]; });
        })];
        if (canPick) [top addObject:RNav(@"Game", g.displayName, ^(CxSettingsViewController *pp) {
            [pp pushTitle:@"Choose Game" build:^NSArray *(CxSettingsViewController *pn) {
                NSArray<CxGame *> *games = [[CxLibrary shared].games sortedArrayUsingComparator:^NSComparisonResult(CxGame *a, CxGame *b) {
                    return [a.displayName localizedCaseInsensitiveCompare:b.displayName];
                }];
                NSMutableArray *rows = [NSMutableArray array];
                for (CxGame *x in games)
                    [rows addObject:RCheck(x.displayName, x.serial, [x.key isEqualToString:game.key], ^(CxSettingsViewController *q) {
                        game = x; [open removeAllObjects]; [q popPage];
                    })];
                return @[ Sec(nil, nil, rows) ];
            }];
        })];

        CxSettingsRow *clear = RButton(@"Clear All", YES, ^(CxSettingsViewController *pp) {
            CxUIConfirm(pp, @"Delete All Cheats?", @"Every cheat in this game's list is deleted.", @"Delete All", YES, ^{
                [open removeAllObjects]; [pp cheatsStore:@[] game:g]; [pp rebuild];
            });
        });
        clear.enabled = items.count > 0;
        NSArray *actions = @[ RButton(@"+ Add Cheat", NO, ^(CxSettingsViewController *pp) { [pp editCheat:-1 game:g]; }),
                              RButton(@"Import", NO, ^(CxSettingsViewController *pp) {
                                  NSString *report = CxCheatsImport(g);
                                  [pp cheatsApply:g]; [pp rebuild];
                                  CxUIAlert(pp, @"Import", report);
                              }),
                              clear ];

        NSMutableArray *rows = [NSMutableArray array];
        NSUInteger active = 0;
        for (NSUInteger i = 0; i < items.count; i++) {
            NSDictionary *d = items[i];
            if ([d[@"enabled"] boolValue]) active++;
            NSString *title = CxCheatTitle(d[@"name"]), *code = d[@"code"] ?: @"";
            if (query.length && [title rangeOfString:query options:NSCaseInsensitiveSearch].location == NSNotFound) continue;
            CxSettingsRow *r = [CxSettingsRow new];
            r.kind = CxRowCheat; r.title = title; r.on = [d[@"enabled"] boolValue];
            r.detail = [open containsObject:code] ? [code stringByReplacingOccurrencesOfString:@"+" withString:@"\n"] : nil;
            r.action = ^(CxSettingsViewController *pp) { [pp editCheat:(NSInteger)i game:g]; };
            r.onCode = ^(CxSettingsViewController *pp) {
                if ([open containsObject:code]) [open removeObject:code]; else [open addObject:code];
                [pp rebuild];
            };
            r.onSwitch = ^(CxSettingsViewController *pp, BOOL on) {
                NSMutableArray *a = [(CxCheatsLoad(g.key) ?: @[]) mutableCopy];
                if (i >= a.count) return;
                NSMutableDictionary *m = [a[i] mutableCopy]; m[@"enabled"] = @(on); a[i] = m;
                [pp cheatsStore:a game:g];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [pp rebuild]; });   // after the switch has moved
            };
            r.onSwipeDelete = ^(CxSettingsViewController *pp) {
                NSMutableArray *a = [(CxCheatsLoad(g.key) ?: @[]) mutableCopy];
                if (i >= a.count) return;
                [a removeObjectAtIndex:i];
                [pp cheatsStore:a game:g]; [pp rebuild];
            };
            [rows addObject:r];
        }
        NSString *head2 = [NSString stringWithFormat:@"%lu cheats, %lu active", (unsigned long)items.count, (unsigned long)active];
        NSString *foot = !items.count ? @"No cheats for this game. Tap Import or + Add Cheat." : (rows.count ? @"Tap a cheat to edit it. Swipe it left to delete it." : @"No cheats match.");
        return @[ Sec(nil, CxCheatsOn(g.key) ? nil : @"Cheats are off for this game.", top), Sec(nil, nil, actions), Sec(head2, foot, rows) ];
    };
    [self pushPage:pg];
}
- (void)searchChanged:(UITextField *)f { if (self.searchChangedBlock) self.searchChangedBlock(self, f.text); }
- (BOOL)textFieldShouldReturn:(UITextField *)f { [f resignFirstResponder]; return YES; }
- (void)textFieldDidBeginEditing:(UITextField *)f { [self tableOf:f].contentInset = UIEdgeInsetsMake(0, 0, 300, 0); }   // room to scroll above the keyboard
- (void)textFieldDidEndEditing:(UITextField *)f { [self tableOf:f].contentInset = UIEdgeInsetsZero; }
- (UITableView *)tableOf:(UIView *)v {
    while (v && ![v isKindOfClass:[UITableView class]]) v = v.superview;
    return (UITableView *)v;
}

#pragma mark Closing

- (void)closePanel {
    UINavigationController *nc = self.navigationController;
    if (nc) {
        if (nc.presentingViewController && nc.viewControllers.firstObject == self) [nc dismissViewControllerAnimated:YES completion:nil];
        else [nc popViewControllerAnimated:YES];
    } else {
        [self zoomPanelFrom:1.0 to:0.94 duration:0.25];
        UIViewController *under = self.presentingViewController;
        [self dismissViewControllerAnimated:YES completion:^{       // a panel under this one (game settings) re-reads
            if ([under isKindOfClass:[CxSettingsViewController class]]) [(CxSettingsViewController *)under rebuild];
        }];
    }
}

#pragma mark Notifications

- (BOOL)followsGlobal:(CxSettingsRow *)row {
    if (!self.gameMarks || !row.keys.count) return NO;
    for (NSString *key in row.keys) if (CxScopedValue(key)) return NO;
    return YES;
}
// Switches and sliders do not rebuild the page: re-mark the visible rows after any change.
- (void)refreshMarks {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSMutableArray<UIView *> *todo = [NSMutableArray arrayWithObject:self.view];
        while (todo.count) {
            UIView *v = todo.lastObject; [todo removeLastObject];
            if ([v isKindOfClass:[CxPCell class]]) [(CxPCell *)v markGlobal:[self followsGlobal:((CxPCell *)v).row]];
            else [todo addObjectsFromArray:v.subviews];
        }
    });
}
- (void)prefsChanged:(NSNotification *)n {
    if (self.gameMarks) [self refreshMarks];
    if (![n.object isEqual:CxPrefTheme]) return;   // other prefs are changed by this panel's own controls, which refresh what they need
    [self applyChrome];
    for (CxPanelPage *pg in _stack) [self reloadPage:pg];   // reloadData keeps every scroll position
}
- (void)controllersChanged:(NSNotification *)n { if (self.isViewLoaded && self.view.window) [self rebuild]; }

#pragma mark Page stack

- (void)mountPage:(CxPanelPage *)pg {
    CGRect fr = _host.bounds;
    if (pg.makeCustom) {
        UIView<CxPanelContent> *c = pg.makeCustom(fr.size, self);
        c.frame = fr;
        pg.view = c;
    } else {
        CxPageTable *t = [[CxPageTable alloc] initWithFrame:fr panel:self];
        t.sections = pg.build(self);
        t.tableHeaderView = pg.header;
        t.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
        pg.view = t;
    }
    [_host addSubview:pg.view];
}
- (void)reloadPage:(CxPanelPage *)pg {
    if ([pg.view isKindOfClass:[CxPageTable class]]) {
        CxPageTable *t = (CxPageTable *)pg.view;
        t.sections = pg.build(self);
        t.indicatorStyle = CxIsLight() ? UIScrollViewIndicatorStyleDefault : UIScrollViewIndicatorStyleWhite;
        [t reloadData];   // keeps the scroll offset
    } else if ([pg.view conformsToProtocol:@protocol(CxPanelContent)]) {
        [(id<CxPanelContent>)pg.view reloadContent];
    }
}
#pragma mark Screen mode

// The paused game (or a test card) as it will look, with the controls over it.
- (void)screenSetup {
    UIView *back = [UIView new]; back.backgroundColor = [UIColor blackColor]; back.userInteractionEnabled = NO;
    back.frame = self.view.bounds; back.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view insertSubview:back atIndex:0];
    _picture = [UIImageView new]; [back addSubview:_picture];
    CxControlsView *skin = [[CxControlsView alloc] initWithFrame:back.bounds];
    skin.userInteractionEnabled = NO;                       // preview only
    [back addSubview:skin];
    _minimise = [UIButton buttonWithType:UIButtonTypeSystem];
    _minimise.titleLabel.font = Font(15);
    [_minimise setTitle:@"Minimize" forState:UIControlStateNormal];
    [_minimise addTarget:self action:@selector(minimiseTapped) forControlEvents:UIControlEventTouchUpInside];
    _windowPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(windowPanned:)];
    _windowPan.delegate = self;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(screenPrefsChanged) name:CxPrefsDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(screenOptionChanged) name:CxOptionChangedNotification object:nil];
    _image = CxHasPicture() ? [[CxEngine shared] previewImage] : CxTestCard();
}
- (void)screenOptionChanged {       // the core has to draw again; wait for a slider to settle
    if (!CxHasPicture()) return;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(redrawPreview) object:nil];
    [self performSelector:@selector(redrawPreview) withObject:nil afterDelay:0.2];
}
- (void)redrawPreview { _image = [[CxEngine shared] previewImage] ?: _image; [self placePicture]; }
- (void)screenPrefsChanged { dispatch_async(dispatch_get_main_queue(), ^{ [self placePicture]; }); }
- (void)placePicture {
    CGSize size = self.view.bounds.size;
    CGRect g = CxGameRectForSize(size);
    float aspect = CxViewAspect(CxHasPicture() ? [[CxEngine shared] aspect] : 4.0f / 3.0f, g.size);
    CGFloat w = g.size.width, h = g.size.height;
    if (w / h > aspect) w = h * aspect; else h = w / aspect;
    float t, b, l, r; CxCropInsets(&t, &b, &l, &r);
    _picture.image = _image;
    _picture.layer.contentsRect = CGRectMake(l, t, 1 - l - r, 1 - t - b);
    _picture.frame = CGRectMake(g.origin.x + (g.size.width - w) / 2, g.origin.y + (g.size.height - h) / 2, w, h);
}
- (void)layoutWindow {
    CGSize v = self.view.bounds.size;
    CGFloat w = MIN(360, v.width - 16), h = v.height > v.width ? floor(v.height * 0.52) : v.height - 24;
    h = MIN(h, 520);
    if (CxIsPhone() && v.height > v.width) h = floor(v.height * 0.5);
    if (_collapsed) h = 52;
    if (!_moved) _windowPos = CGPointMake(v.width - w - 8, v.height > v.width ? v.height - h - 8 : 12);
    _windowPos.x = MAX(0, MIN(_windowPos.x, v.width - w));
    _windowPos.y = MAX(0, MIN(_windowPos.y, v.height - h));
    _panel.frame = CGRectMake(floor(_windowPos.x), floor(_windowPos.y), w, h);
}
- (void)minimiseTapped {
    _collapsed = !_collapsed;
    [_minimise setTitle:_collapsed ? @"Expand" : @"Minimize" forState:UIControlStateNormal];
    _host.hidden = _collapsed;
    [UIView animateWithDuration:0.15 animations:^{ [self layoutWindow]; }];
}
- (void)windowPanned:(UIPanGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) { _windowStart = _panel.frame.origin; _moved = YES; }
    CGPoint t = [g translationInView:self.view];
    _windowPos = CGPointMake(_windowStart.x + t.x, _windowStart.y + t.y);
    [self layoutWindow];
}

- (void)rebuild { if (_stack.lastObject) [self reloadPage:_stack.lastObject]; }
- (void)updateBar {
    _title.text = _stack.lastObject.title;
    BOOL sub = _stack.count > 1;
    _back.hidden = !sub;
    if (sub) [_back setTitle:[@"‹ " stringByAppendingString:_stack[_stack.count - 2].title ?: @"Back"] forState:UIControlStateNormal];
}
- (void)pushPage:(CxPanelPage *)pg {
    UIView *old = _stack.lastObject.view;
    [_stack addObject:pg];
    [self mountPage:pg];
    if (!old || !self.view.window) { old.hidden = YES; [self updateBar]; return; }
    UIView *page = pg.view;
    CGFloat W = _host.bounds.size.width;
    page.transform = CGAffineTransformMakeTranslation(W, 0);
    [self animatePages:^{
        page.transform = CGAffineTransformIdentity;
        old.transform = CGAffineTransformMakeTranslation(-W * 0.3, 0); old.alpha = 0;
    } done:^{ old.hidden = YES; old.transform = CGAffineTransformIdentity; old.alpha = 1; }];
}
- (void)animatePages:(void (^)(void))moves done:(void (^)(void))done {
    _panel.userInteractionEnabled = NO;       // no second tap while a page is moving
    [UIView transitionWithView:_bar duration:0.25 options:UIViewAnimationOptionTransitionCrossDissolve
                    animations:^{ [self updateBar]; } completion:nil];
    [UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionCurveEaseInOut animations:moves
                     completion:^(BOOL f) { done(); self->_panel.userInteractionEnabled = YES; }];
}
- (void)pushTitle:(NSString *)title build:(CxSectionsBuilder)build {
    CxPanelPage *pg = [CxPanelPage new]; pg.title = title; pg.build = build; [self pushPage:pg];
}
- (void)pushTitle:(NSString *)title custom:(UIView<CxPanelContent> *(^)(CGSize, CxSettingsViewController *))custom {
    CxPanelPage *pg = [CxPanelPage new]; pg.title = title; pg.makeCustom = custom; [self pushPage:pg];
}
- (void)popPage {
    if (_stack.count < 2) return;
    UIView *old = _stack.lastObject.view;
    [_stack removeLastObject];
    UIView *page = _stack.lastObject.view;
    page.hidden = NO;
    [self reloadPage:_stack.lastObject];   // what the sub-page changed shows right away
    if (!self.view.window) { [old removeFromSuperview]; [self updateBar]; return; }
    CGFloat W = _host.bounds.size.width;
    page.transform = CGAffineTransformMakeTranslation(-W * 0.3, 0); page.alpha = 0;
    [self animatePages:^{
        page.transform = CGAffineTransformIdentity; page.alpha = 1;
        old.transform = CGAffineTransformMakeTranslation(W, 0);
    } done:^{ [old removeFromSuperview]; }];
}

- (void)presentFull:(UIViewController *)vc {
    UINavigationController *nav = [vc isKindOfClass:[UINavigationController class]] ? (UINavigationController *)vc : [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:nav animated:YES completion:nil];
}

#pragma mark Control actions

- (void)pSwitch:(CxPSwitch *)s { s.row.on = s.on; if (s.row.onSwitch) s.row.onSwitch(self, s.on); }
- (void)pSlider:(CxPSlider *)s {
    CxSettingsRow *r = s.row;
    float step = r.step > 0 ? r.step : 1;
    float v = roundf(s.value / step) * step;
    v = MAX(r.minValue, MIN(r.maxValue, v));
    if (fabsf(v - s.value) > 0.0001f) s.value = v;
    if (fabsf(v - r.value) < 0.0001f) return;
    r.value = v;
    if (s.badge && r.sliderText) s.badge.text = r.sliderText(v);
    if (r.onSlider) r.onSlider(self, v);
}
- (void)pSeg:(CxPSegments *)s { s.row.selected = s.selectedIndex; if (s.row.onSelect) s.row.onSelect(self, s.selectedIndex); }
- (void)pDelete:(CxPDelete *)b { if (b.row.onDelete) b.row.onDelete(self); }

@end

#pragma mark - Small helpers

static NSString *CxSourceText(int n) {
    NSString *s = CxPlayerSource(n);
    if ([s isEqualToString:@"touch"]) return @"Touch";
    if ([s isEqualToString:@"none"]) return @"None";
    if ([s isEqualToString:@"keyboard"]) return @"Keyboard";
    NSString *name = CxControllerNameForPlayer(n);
    return name ? name : @"Controller (not connected)";
}
static NSString *CxCardModeText(NSString *m) {
    if ([m hasPrefix:@"shared:"]) {
        NSString *name = [m substringFromIndex:7];
        CxGame *g = [[CxLibrary shared] gameForKey:name];
        return g.displayName.length ? g.displayName : name;
    }
    return [m isEqualToString:@"none"] ? @"None" : @"Per-game";
}
static NSString *CxSkinTitle(NSString *sid) {
    for (NSDictionary *d in CxAvailableSkins()) if ([d[@"id"] isEqualToString:sid]) return d[@"title"];
    return @"Fight and 2D scroll";
}
// Tells the core about the chosen region when it has such an option (values are matched case-insensitively).
static void CxApplyRegion(void) {
    NSDictionary *o = CxOptionRoles(CxCoreOptions())[@"region"];
    if (!o) return;
    NSString *want = CxString(CxPrefRegion) ?: @"auto";
    for (NSString *v in o[@"values"]) {
        NSString *l = v.lowercaseString;
        if (([want isEqualToString:@"auto"] && [l hasPrefix:@"auto"]) || ([want isEqualToString:@"ntsc"] && [l hasPrefix:@"ntsc"]) || ([want isEqualToString:@"pal"] && [l hasPrefix:@"pal"])) {
            [[CxEngine shared] setOption:v forKey:o[@"key"]]; return;
        }
    }
}

#pragma mark - Root page

static NSArray *CxRootSections(CxSettingsViewController *p) {
    NSMutableArray *secs = [NSMutableArray array];

    // Game
    NSMutableArray *g = [NSMutableArray array];
    [g addObject:RNav(@"Skins", CxSkinTitle(CxCurrentSkinID()), ^(CxSettingsViewController *pp) {
        [pp pushTitle:@"Skins" build:^NSArray *(CxSettingsViewController *pn) { return CxSkinsSections(pn); }]; })];
    [g addObject:RNav(@"On Screen Controls", nil, ^(CxSettingsViewController *pp) {
        [pp pushTitle:@"On Screen Controls" build:^NSArray *(CxSettingsViewController *pn) { return CxControlsSections(pn); }]; })];
    [secs addObject:Sec(@"Controls", nil, g)];
    [secs addObject:Sec(@"Screen & Graphics", nil, @[
        RNav(@"Screen", nil, ^(CxSettingsViewController *pp) { [pp presentViewController:CxMakeScreenPanel() animated:YES completion:nil]; }),
        RNav(@"Graphics", nil, ^(CxSettingsViewController *pp) {
            [pp pushTitle:@"Graphics" build:^NSArray *(CxSettingsViewController *pn) { return CxGraphicsSections(pn); }]; }) ])];

    // Audio
    [secs addObject:Sec(@"Audio", nil, @[
        RSwitch(@"Mix with other audio", CxBool(CxPrefMixAudio), ^(CxSettingsViewController *pp, BOOL on) { CxSet(CxPrefMixAudio, @(on)); }),
        RSlider(@"Game Audio", (float)round(CxDouble(CxPrefAudioVolume) * 100.0 / 5.0) * 5, 0, 100, 5,
                ^NSString *(float v) { return [NSString stringWithFormat:@"%d%%", (int)v]; },
                ^(CxSettingsViewController *pp, float v) { CxSet(CxPrefAudioVolume, @((double)v / 100.0)); }) ])];

    // Memory
    [secs addObject:Sec(@"Memory", CxSuspendedGame() ? @"A game is suspended: memory cards cannot be changed until it ends." : nil, @[
        RNav(@"Memory Card Editor", nil, ^(CxSettingsViewController *pp) { [pp pushTitle:@"Memory Card Editor" custom:^UIView<CxPanelContent> *(CGSize sz, CxSettingsViewController *pn) { return CxMakeCardEditorPage(sz, pn); }]; }),
        RNav(@"Save State Manager", nil, ^(CxSettingsViewController *pp) { [pp pushTitle:@"Save State Manager" custom:^UIView<CxPanelContent> *(CGSize sz, CxSettingsViewController *pn) { return CxMakeStatesPage(sz, pn); }]; }) ])];

    // Wi-Fi Transfer
    NSString *address = CxWiFiAddress();
    NSString *wifi = !CxWiFiIsOn() ? @"Add games, covers and more from a browser on the same network."
        : (address ? [NSString stringWithFormat:@"Open %@ in a browser on the same network. It stays on while Cathode is open.", address]
                   : [NSString stringWithFormat:@"Connect the %@ to a Wi-Fi network, then switch this off and on.", CxDeviceName()]);
    [secs addObject:Sec(@"File Sharing", wifi, @[
        RNav(@"Web", nil, ^(CxSettingsViewController *pp) { [pp presentViewController:CxMakeBrowser() animated:YES completion:nil]; }),
        RSwitch(@"Wi-Fi Transfer", CxWiFiIsOn(), ^(CxSettingsViewController *pp, BOOL on) {
            if (!CxWiFiSetOn(on)) CxUIAlert(pp, @"Wi-Fi Transfer", @"The server could not start.");
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [pp rebuild]; });
        }) ])];

    // List
    [secs addObject:Sec(@"List", nil, @[
        RNav(@"List Columns", nil, ^(CxSettingsViewController *pp) { [pp pushTitle:@"List Columns" custom:^UIView<CxPanelContent> *(CGSize sz, CxSettingsViewController *pn) { return CxMakeColumnsPage(sz, pn); }]; }),
        RNav(@"Player Menu", nil, ^(CxSettingsViewController *pp) { [pp pushTitle:@"Player Menu" custom:^UIView<CxPanelContent> *(CGSize sz, CxSettingsViewController *pn) { return CxMakeMenuItemsPage(sz, pn); }]; }),
        RNav(@"Covers", nil, ^(CxSettingsViewController *pp) { [pp pushTitle:@"Covers" custom:^UIView<CxPanelContent> *(CGSize sz, CxSettingsViewController *pn) { return CxMakeCoversPage(sz, pn); }]; }),
        RSwitch(@"Grid View Card", CxBool(CxPrefGridTopBar), ^(CxSettingsViewController *pp, BOOL on) { CxSet(CxPrefGridTopBar, @(on)); }),
        RSwitch(@"Remember last game", CxBool(CxPrefRememberLast), ^(CxSettingsViewController *pp, BOOL on) { CxSet(CxPrefRememberLast, @(on)); }),
        RSwitch(@"Auto Save", CxBool(CxPrefAutoSave), ^(CxSettingsViewController *pp, BOOL on) { CxSet(CxPrefAutoSave, @(on)); }),
        RSwitch(@"Keep track of play time", CxBool(CxPrefTrackPlayTime), ^(CxSettingsViewController *pp, BOOL on) {
            if (on) { CxSet(CxPrefTrackPlayTime, @YES); return; }
            [pp rebuild];   // the switch snaps back until the user confirms
            CxUIConfirm(pp, @"Turn off play time?", @"Play time data will be deleted", @"Turn Off", YES, ^{
                CxSet(CxPrefTrackPlayTime, @NO);
                CxClearPlayTime();
                [pp rebuild];
            });
        }) ])];

    // Extra: theme, stats and the rest
    [secs addObject:Sec(@"Extra", nil, @[
        RSegs(@"Theme", @[@"Light", @"Dark"], CxIsLight() ? 0 : 1, YES, ^(CxSettingsViewController *pp, NSInteger i) { CxSet(CxPrefTheme, i == 0 ? @"light" : @"dark"); }),
        RNav(@"Stats", nil, ^(CxSettingsViewController *pp) {
            [pp pushTitle:@"Stats" build:^NSArray *(CxSettingsViewController *pn) { return CxStatsSections(pn); }]; }),
        RNav(@"Cheats", nil, ^(CxSettingsViewController *pp) {
            [pp pushCheats:CxSuspendedGame() ?: [[CxLibrary shared] lastPlayedGame] ?: [CxLibrary shared].games.firstObject pick:YES];
        }),
        RNav(@"Region & BIOS", nil, ^(CxSettingsViewController *pp) {
            [pp pushTitle:@"Region & BIOS" build:^NSArray *(CxSettingsViewController *pn) { return CxRegionBiosSections(pn); }]; }),
        RNav(@"Core Settings", nil, ^(CxSettingsViewController *pp) {
            [pp pushTitle:@"Core Settings" build:^NSArray *(CxSettingsViewController *pn) { return CxCoreSections(pn); }]; }),
        RNav(@"About", nil, ^(CxSettingsViewController *pp) {
            [pp pushTitle:@"About" build:^NSArray *(CxSettingsViewController *pn) { return CxAboutSections(pn); }]; }) ])];
    return secs;
}

#pragma mark - Per-game settings

// Everything a page can change, read from its own rows: the page is grey while none of it is the game's own.
static NSArray<NSString *> *CxPageKeys(NSArray<CxSettingsSection *> *sections) {
    NSMutableArray *keys = [NSMutableArray array];
    for (CxSettingsSection *sec in sections)
        for (CxSettingsRow *r in sec.rows) if (r.keys) [keys addObjectsFromArray:r.keys];
    return keys;
}
static CxSettingsRow *CxGamePageRow(CxSettingsViewController *p, NSString *title, NSString *value, NSArray *(*sections)(CxSettingsViewController *)) {
    CxSettingsRow *row = RNav(title, value, ^(CxSettingsViewController *pp) {
        [pp pushTitle:title build:^NSArray *(CxSettingsViewController *pn) { return sections(pn); }];
    });
    row.keys = CxPageKeys(sections(p));
    return row;
}
// The root of the per-game window: one row per page, like the main Settings.
static NSArray *CxGameSections(CxSettingsViewController *p) {
    CxSettingsRow *screenRow = RNav(@"Screen", nil, ^(CxSettingsViewController *pp) {
            CxSettingsViewController *screen = (CxSettingsViewController *)CxMakeScreenPanel();
            screen.gameMarks = YES;
            [pp presentViewController:screen animated:YES completion:nil];
        });
    screenRow.keys = CxPageKeys(CxScreenSections(p));
    CxSettingsSection *pages = Sec(nil, nil, @[
        CxGamePageRow(p, @"Graphics", nil, CxGraphicsSections),
        screenRow,
        CxGamePageRow(p, @"Skins", CxSkinTitle(CxCurrentSkinID()), CxSkinsSections),
        CxGamePageRow(p, @"On Screen Controls", nil, CxControlsSections),
        CxGamePageRow(p, @"Region", nil, CxRegionSections) ]);
    CxGame *game = p.gameScope;
    CxSettingsRow *del = RButton(@"Delete Game Settings", YES, ^(CxSettingsViewController *pp) {
        CxUIConfirm(pp, @"Delete Game Settings?", [NSString stringWithFormat:@"\"%@\" goes back to the global settings.", game.displayName], @"Delete", YES, ^{
            CxGameSettingsDelete(game.key);
            [pp closePanel];
        });
    });
    NSString *note = [NSString stringWithFormat:@"These settings apply to %@ only. Anything you have not changed here follows Settings.", game.displayName];
    return @[ pages, Sec(nil, note, @[ del ]) ];
}

#pragma mark - Sub pages

static NSArray *CxCardSourceSections(CxSettingsViewController *p, int port) {
    NSString *prefKey = port == 0 ? CxPrefCard1Mode : CxPrefCard2Mode;
    NSString *cur = CxString(prefKey) ?: (port == 0 ? @"pergame" : @"none");
    NSString *other = CxString(port == 0 ? CxPrefCard2Mode : CxPrefCard1Mode) ?: @"";
    BOOL curShared = [cur hasPrefix:@"shared:"];
    NSMutableArray *rows = [NSMutableArray array];
    [rows addObject:RCheck(port == 0 ? @"Per-game (default)" : @"None", nil, !curShared, ^(CxSettingsViewController *pp) {
        CxSet(prefKey, port == 0 ? @"pergame" : @"none"); [pp rebuild]; })];
    NSMutableArray *cards = [NSMutableArray array];
    for (NSDictionary *d in [CxCardFiles allCards]) {   // every card in cards/, per-game ones included
        NSString *name = d[@"name"], *mode = [@"shared:" stringByAppendingString:name], *path = d[@"path"], *title = d[@"title"];
        CxSettingsRow *r = RCheck(title, nil, [cur isEqualToString:mode], ^(CxSettingsViewController *pp) {
            if ([other isEqualToString:mode]) {
                CxUIAlert(pp, @"Already in use", [NSString stringWithFormat:@"Card %d already uses this card. The same card cannot be in both ports.", port == 0 ? 2 : 1]);
                return;
            }
            CxSet(prefKey, mode); [pp rebuild];
        });
        r.onDelete = ^(CxSettingsViewController *pp) {
            CxUIConfirm(pp, [NSString stringWithFormat:@"Delete card “%@”?", title], @"The whole card file and every save on it will be deleted. This cannot be undone.", @"Delete Card", YES, ^{
                NSString *err = nil;
                if (![CxCardFiles deleteCardAtPath:path error:&err]) CxUIAlert(pp, @"Could not delete", err);
                [pp rebuild];   // a selected card falls back to the default mode
            });
        };
        [cards addObject:r];
    }
    [cards addObject:RButton(@"New Card…", NO, ^(CxSettingsViewController *pp) {
        CxPromptNewCard(pp, ^(NSString *path) {
            NSString *mode = [@"shared:" stringByAppendingString:path.lastPathComponent.stringByDeletingPathExtension];
            if (![other isEqualToString:mode]) CxSet(prefKey, mode);
            [pp rebuild];
        });
    })];
    return @[ Sec(nil, port == 0 ? @"Per-game gives every game its own card (cards/<game>.mcr)." : @"Card 2 is off unless you pick a card.", rows),
              Sec(@"Cards", @"All memory cards are stored in the cards folder. Any card can be used here, and the same card cannot be in both ports. Changes apply the next time a game starts.", cards) ];
}

// The skin's folder and the name inside info.json change together.
// A user skin was renamed or deleted (now = nil): fix the global choice and every game's, whatever is in scope.
static void CxReplaceSkin(NSString *was, NSString *now) {
    CxGameSettingsReplaceValue(CxPrefSkin, was, now);
    CxPrefStore *d = [CxPrefStore shared];
    if ([[d stringForKey:CxPrefSkin] isEqualToString:was]) {
        if (now) [d setObject:now forKey:CxPrefSkin]; else [d removeObjectForKey:CxPrefSkin];
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:CxPrefsDidChangeNotification object:CxPrefSkin];
}

static void CxRenameSkin(CxSettingsViewController *panel, NSString *folder, NSString *title) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Rename Skin" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f) { f.text = title; f.clearButtonMode = UITextFieldViewModeAlways; }];
    __weak UIAlertController *wa = a;
    __weak CxSettingsViewController *wp = panel;
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Rename" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        CxSettingsViewController *p = wp; if (!p) return;
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *name = [wa.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (!name.length || [name isEqualToString:title]) return;
        NSString *dirName = [name stringByReplacingOccurrencesOfString:@"/" withString:@"-"];
        NSString *from = [CxDir(@"skins") stringByAppendingPathComponent:folder], *to = [CxDir(@"skins") stringByAppendingPathComponent:dirName];
        NSString *shipped = [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:[@"skins" stringByAppendingPathComponent:dirName]];
        BOOL same = [dirName isEqualToString:folder];
        if ([dirName hasPrefix:@"."] || (!same && ([fm fileExistsAtPath:to] || [fm fileExistsAtPath:shipped]))) {
            CxUIAlert(p, @"Rename Skin", @"That name is already used."); return;
        }
        if (!same && ![fm moveItemAtPath:from toPath:to error:nil]) { CxUIAlert(p, @"Rename Skin", @"The skin could not be renamed."); return; }
        NSString *json = [to stringByAppendingPathComponent:@"info.json"];
        NSData *data = [NSData dataWithContentsOfFile:json];
        NSMutableDictionary *info = data ? [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:nil] : nil;
        if ([info isKindOfClass:[NSMutableDictionary class]]) {
            info[@"name"] = name;
            [[NSJSONSerialization dataWithJSONObject:info options:NSJSONWritingPrettyPrinted error:nil] writeToFile:json atomically:YES];
        }
        NSString *was = [@"skin:" stringByAppendingString:folder], *now = [@"skin:" stringByAppendingString:dirName];
        CxReplaceSkin(was, now);
        [p rebuild];
    }]];
    [panel presentViewController:a animated:YES completion:nil];
}

static NSArray *CxSkinsSections(CxSettingsViewController *p) {
    NSString *cur = CxCurrentSkinID();
    NSDictionary *blurbs = @{ @"PS1 Classic Blue": @"Classic PlayStation layout, landscape and portrait" };
    NSMutableArray *rows = [NSMutableArray array];
    for (NSDictionary *d in CxAvailableSkins()) {
        NSString *sid = d[@"id"], *title = d[@"title"];
        CxSettingsRow *sr = RSkin(title, blurbs[title] ?: ([d[@"bundled"] boolValue] ? @"Built in" : @"Your skin"), sid, [cur isEqualToString:sid], ^(CxSettingsViewController *pp) {
            CxSet(CxPrefSkin, sid); [pp rebuild]; });
        if (!p.gameScope && ![d[@"bundled"] boolValue]) {            // skins that come with the app cannot be deleted
            NSString *folder = [sid substringFromIndex:5];
            sr.onSwipeDelete = ^(CxSettingsViewController *pp) {
                CxUIConfirm(pp, @"Delete Skin?", [NSString stringWithFormat:@"\"%@\" is removed from the %@.", title, CxDeviceName()], @"Delete", YES, ^{
                    [[NSFileManager defaultManager] removeItemAtPath:[CxDir(@"skins") stringByAppendingPathComponent:folder] error:nil];
                    CxReplaceSkin(sid, nil);      // games that used it follow the global skin; globally, the default
                    [pp rebuild];
                });
            };
            sr.onSwipeRename = ^(CxSettingsViewController *pp) { CxRenameSkin(pp, folder, title); };
        }
        if (sr.on) sr.keys = @[ CxPrefSkin ];
        [rows addObject:sr];
    }
    NSArray *sections = @[
        Sec(@"Layout", @"Place and size the buttons yourself. The result is saved as a normal skin that shows up in this list.", @[
            RNav(@"Edit Layout", nil, ^(CxSettingsViewController *pp) { [pp presentViewController:CxMakeLayoutEditorVC() animated:YES completion:nil]; }) ]),
        Sec(@"Controller Opacity", @"Applies to landscape. Portrait skins are always fully opaque.", @[
            RSlider(@"Opacity", (float)(round(CxDouble(CxPrefOverlayOpacity) / 5.0) * 5), 0, 100, 5,
                    ^NSString *(float v) { return [NSString stringWithFormat:@"%d%%", (int)v]; },
                    ^(CxSettingsViewController *pp, float v) { CxSet(CxPrefOverlayOpacity, @((int)v)); }) ]),
        Sec(@"Skins", @"Every skin is a folder in the skins folder (skins/<name>). Add more skins with file sharing. Skins apply to Player 1.", rows) ];
    CxSettingsSection *stick = Sec(nil, @"Press inside a stick's touch area, away from the stick, and it jumps to your finger until you lift it. A larger Margin in Edit Layout gives it more room.",
        @[ Keyed(RSwitch(@"Stick Touch", CxBool(@"cx.stickTouchOn"), ^(CxSettingsViewController *pp, BOOL on) { CxSet(@"cx.stickTouchOn", @(on)); }), @"cx.stickTouchOn") ]);
    if (p.gameScope) return @[ stick, Sec(@"Skins", nil, rows) ];      // per game: no editing, deleting or opacity
    NSMutableArray *all = [sections mutableCopy];
    [all insertObject:stick atIndex:MIN((NSUInteger)1, all.count)];
    return all;
}

#pragma mark - Screen & Graphics

static NSDictionary *CxOptionEnding(NSString *tail) {
    for (NSDictionary *o in CxCoreOptions()) if ([o[@"key"] hasSuffix:tail]) return o;
    return nil;
}
static NSString *CxInfo(NSDictionary *o, NSString *fallback) { return o ? (CxCoreOptionInfo(o[@"key"]) ?: fallback) : fallback; }

static CxSettingsRow *Keyed(CxSettingsRow *r, NSString *key) {
    r.keys = @[ key ];
    return r;
}
// A segmented control over some of a core option's values, in the given order.
static void CxAddChoice(NSMutableArray *secs, NSString *title, NSDictionary *o, NSArray *order, NSArray *titles, NSString *foot) {
    if (!o) return;
    NSMutableArray *vals = [NSMutableArray array], *names = [NSMutableArray array];
    for (NSUInteger i = 0; i < order.count; i++)
        if ([o[@"values"] containsObject:order[i]]) { [vals addObject:order[i]]; [names addObject:titles[i]]; }
    if (!vals.count) return;
    NSString *key = o[@"key"];
    NSInteger sel = (NSInteger)[vals indexOfObject:o[@"value"]]; if (sel == NSNotFound) sel = -1;
    [secs addObject:Sec(nil, CxInfo(o, foot), @[ Keyed(RSegs(title, names, sel, YES, ^(CxSettingsViewController *pp, NSInteger i) {
        [[CxEngine shared] setOption:vals[i] forKey:key]; [pp rebuild]; }), key) ])];
}
// A slider stepping through a core option's values.
static CxSettingsRow *CxOptionSlider(NSString *title, NSDictionary *o, BOOL enabled) {
    NSArray *vals = o[@"values"]; NSString *key = o[@"key"];
    NSInteger cur = (NSInteger)[vals indexOfObject:o[@"value"]]; if (cur == NSNotFound) cur = 0;
    CxSettingsRow *r = RSlider(title, (float)cur, 0, (float)vals.count - 1, 1,
        ^NSString *(float v) { return vals[MAX(0, MIN((int)vals.count - 1, (int)v))]; },
        ^(CxSettingsViewController *pp, float v) { [[CxEngine shared] setOption:vals[MAX(0, MIN((int)vals.count - 1, (int)v))] forKey:key]; });
    r.enabled = enabled;
    return Keyed(r, key);
}
static CxSettingsRow *CxPrefSlider(NSString *title, NSString *key, float lo, float hi, float step, float fallback, NSString *unit) {
    float v = (float)CxDouble(key);
    if (v < lo || v > hi || (v == 0 && !CxObject(key))) v = fallback;
    return Keyed(RSlider(title, v, lo, hi, step, ^NSString *(float x) { return [NSString stringWithFormat:@"%d%@", (int)x, unit]; },
                         ^(CxSettingsViewController *pp, float x) { CxSet(key, @((int)x)); }), key);
}

static NSArray *CxGraphicsSections(CxSettingsViewController *p) {
    NSDictionary *roles = CxOptionRoles(CxCoreOptions());
    NSMutableArray *secs = [NSMutableArray array];
    NSDictionary *res = roles[@"res"];
    if (res) {
        NSArray *vals = res[@"values"]; NSString *key = res[@"key"];
        NSMutableArray *titles = [NSMutableArray array];
        for (NSString *v in vals) [titles addObject:CxResolutionSegment(v)];
        NSInteger sel = (NSInteger)[vals indexOfObject:res[@"value"]]; if (sel == NSNotFound) sel = -1;
        [secs addObject:Sec(nil, CxInfo(res, @"Higher resolutions look sharper and cost speed."), @[
            Keyed(RSegs(@"Internal Resolution", titles, sel, YES, ^(CxSettingsViewController *pp, NSInteger i) {
                [[CxEngine shared] setOption:vals[i] forKey:key]; [pp rebuild]; }), key) ])];
    }

    // frame skip: its three settings together, one explanation
    NSDictionary *t = roles[@"fsType"], *th = roles[@"fsThreshold"], *iv = roles[@"fsInterval"];
    NSString *mode = [t[@"value"] lowercaseString];
    NSMutableArray *skip = [NSMutableArray array];
    if (t) {
        CxAddChoice(skip, @"Frame Skip", t, @[@"disabled", @"auto", @"auto_threshold", @"fixed_interval"], @[@"Off", @"Auto", @"Threshold", @"Interval"], @"");
        NSMutableArray *rows = [NSMutableArray array];
        for (CxSettingsSection *x in skip) [rows addObjectsFromArray:x.rows];
        if (th && [th[@"values"] count] > 1) [rows addObject:CxOptionSlider(@"Frame Skip Threshold (%)", th, [mode isEqualToString:@"auto_threshold"])];
        if (iv && [iv[@"values"] count]) {
            NSMutableArray *nums = [NSMutableArray array];
            for (NSString *v in iv[@"values"]) { int n; if (CxParseInt(v, &n) && n >= 1 && n <= 6) [nums addObject:v]; }
            NSString *key = iv[@"key"];
            NSInteger sel = (NSInteger)[nums indexOfObject:iv[@"value"]]; if (sel == NSNotFound) sel = -1;
            [rows addObject:Keyed(RSegs(@"Frame Skip Interval", nums, sel, [mode isEqualToString:@"fixed_interval"],
                ^(CxSettingsViewController *pp, NSInteger i) { [[CxEngine shared] setOption:nums[i] forKey:key]; [pp rebuild]; }), key)];
        }
        if (rows.count) [secs addObject:Sec(nil, @"Frame skip leaves out drawing some frames to keep full speed; lower the resolution first. Auto skips when sound is about to run out, Threshold when the sound buffer falls below the percentage, Interval draws one frame and skips that many.", rows)];
    }
    CxAddChoice(secs, @"Interlaced Video", CxOptionEnding(@"neon_interlace_enable_v2"), @[@"auto", @"disabled", @"enabled"], @[@"Auto", @"Disabled", @"Enabled"],
                @"Shows the interlaced picture of high resolution screens.");
    return secs;
}

static NSArray *CxScreenSections(CxSettingsViewController *p) {
    NSMutableArray *secs = [NSMutableArray array];
    NSInteger aspect = (NSInteger)CxDouble(@"cx.aspect");
    [secs addObject:Sec(nil, @"4:3 is the original shape. 16:9 is for games with a widescreen patch: it stretches the picture, it does not show more. Stretch to Fit fills the whole space for the game.", @[
        Keyed(RSegs(@"Aspect Ratio", @[@"4:3", @"16:9", @"Stretch to Fit"], aspect, YES, ^(CxSettingsViewController *pp, NSInteger i) { CxSet(@"cx.aspect", @(i)); [pp rebuild]; }), @"cx.aspect") ])];

    NSInteger crop = (NSInteger)CxDouble(@"cx.cropMode") == 2 ? 2 : 0;
    CxSettingsRow *cr = RSegs(@"Overscan Crop", @[@"Off", @"Detect", @"Manual"], crop, YES, ^(CxSettingsViewController *pp, NSInteger i) {
        if (i == 1 && !CxDetectCrop()) { CxUIAlert(pp, @"Overscan Crop", @"The borders could not be measured. Try again on a scene that is not dark."); [pp rebuild]; return; }
        if (i != 1) CxSet(@"cx.cropMode", @(i));          // Detect has already switched to Manual
        [pp rebuild];
    });
    cr.keys = @[ @"cx.cropMode" ];
    cr.lockedSegment = CxHasPicture() ? 0 : 2;                  // Detect needs a paused picture to look at
    NSString *foot = @"Cuts black borders off the picture. Detect measures the paused game and sets the sliders in Manual, where you can adjust them.";
    NSMutableArray *cropRows = [NSMutableArray arrayWithObject:cr];
    for (NSArray *a in @[ @[@"Top", @"cx.cropT", @36], @[@"Bottom", @"cx.cropB", @36], @[@"Left", @"cx.cropL", @48], @[@"Right", @"cx.cropR", @48] ]) {
        CxSettingsRow *r = CxPrefSlider(a[0], a[1], 0, [a[2] floatValue], 1, 0, @" px");
        r.enabled = (crop == 2);
        [cropRows addObject:r];
    }
    [secs addObject:Sec(nil, foot, cropRows)];

    NSDictionary *cen = CxOptionEnding(@"screen_centering");
    CxAddChoice(secs, @"Screen Centering", cen, @[@"auto", @"game", @"borderless", @"manual"], @[@"Auto", @"Game", @"Borderless", @"Manual"],
                @"Where the picture is placed on the emulated screen.");
    BOOL manual = [cen[@"value"] isEqualToString:@"manual"];
    NSMutableArray *pos = [NSMutableArray array];
    for (NSArray *a in @[ @[@"screen_centering_x", @"X", @(-16), @16], @[@"screen_centering_y", @"Y", @(-16), @16], @[@"screen_centering_h_adj", @"Height", @0, @64] ]) {
        NSDictionary *o = CxOptionEnding(a[0]);
        if (!o) continue;
        NSString *key = o[@"key"];
        int lo = [a[2] intValue], hi = [a[3] intValue], sign = [a[0] hasSuffix:@"h_adj"] ? -1 : 1;
        int cur = MAX(lo, MIN(hi, [o[@"value"] intValue] * sign));
        CxSettingsRow *r = RSlider(a[1], cur, lo, hi, 1, ^NSString *(float v) { return [NSString stringWithFormat:@"%d", (int)lroundf(v) * sign]; },
            ^(CxSettingsViewController *pp, float v) { [[CxEngine shared] setOption:[NSString stringWithFormat:@"%d", (int)lroundf(v) * sign] forKey:key]; });
        r.enabled = manual;
        [pos addObject:Keyed(r, key)];
    }
    if (pos.count) [secs addObject:Sec(nil, @"Position and height used when Screen Centering is Manual.", pos)];

    CxAddChoice(secs, @"Horizontal Overscan", CxOptionEnding(@"show_overscan"), @[@"disabled", @"auto", @"hack"], @[@"Disabled", @"Auto", @"Hack"],
                @"Shows the areas left and right of the picture that a television would hide.");
    return secs;
}

#pragma mark - On Screen Controls

static NSArray *CxControlsSections(CxSettingsViewController *p) {
    NSArray *ids = @[ @"touch", @"controller", @"keyboard", @"none" ], *names = @[ @"Touch", @"Controller", @"Keyboard", @"None" ];
    NSMutableArray *players = [NSMutableArray array];
    for (int n = 1; n <= 4; n++) {
        NSString *cur = CxPlayerSource(n);
        NSString *title = [NSString stringWithFormat:@"Player %d", n], *key = CxPrefPlayerSource(n);
        CxSettingsRow *player = RNav(title, CxSourceText(n), ^(CxSettingsViewController *pp) {
            [pp pushTitle:title build:^NSArray *(CxSettingsViewController *pn) {
                NSString *now = CxString(key) ?: @"none";
                NSMutableArray *rows = [NSMutableArray array];
                for (NSUInteger i = 0; i < ids.count; i++) {
                    NSString *pick = ids[i];
                    CxSettingsRow *row = RCheck(names[i], nil, [now isEqualToString:pick], ^(CxSettingsViewController *q) {
                        CxSet(key, pick); [q rebuild]; });
                    if (row.on) row.keys = @[ key ];
                    [rows addObject:row];
                }
                NSMutableArray *page = [NSMutableArray arrayWithObject:Sec(nil, nil, rows)];
                if ([now isEqualToString:@"controller"] || [now isEqualToString:@"keyboard"]) {     // only these can be remapped
                    CxSettingsRow *setup = RNav(@"Input Setup", nil, ^(CxSettingsViewController *q) { [q presentFull:CxMakeKeyboardSetupVC(n)]; });
                    setup.keys = @[ CxPrefKeyProfile, CxPrefPadProfile ];
                    [page addObject:Sec(nil, @"Remap the keys of a keyboard or the buttons of a controller.", @[ setup ])];
                }
                return page;
            }];
        });
        // the profile keys are listed here too, so per-game marking still sees what Input Setup changes
        player.keys = [cur isEqualToString:@"controller"] || [cur isEqualToString:@"keyboard"] ? @[ key, CxPrefKeyProfile, CxPrefPadProfile ] : @[ key ];
        [players addObject:player];
    }
    NSDictionary *bounds = CxOptionEnding(@"analog_axis_modifier");
    NSMutableArray *analog = [NSMutableArray array];
    [analog addObject:Keyed(RSwitch(@"Start in Analog Mode", CxBool(@"cx.analogStart"), ^(CxSettingsViewController *pp, BOOL on) { CxSet(@"cx.analogStart", @(on)); }), @"cx.analogStart")];
    NSMutableArray *secs = [NSMutableArray array];
    [secs addObject:Sec(@"Players", @"Touch for players 2 to 4 shows a compact pad along the top. Controllers are assigned in the order they connect.", players)];
    [secs addObject:Sec(nil, @"Early PlayStation 1 games ignore or completely lock up when analog mode is enabled", analog)];
    CxAddChoice(secs, @"Analog Axis Bounds", bounds, @[@"square", @"circle"], @[@"Square", @"Circle"], @"The range the sticks report: a circle like the real pad, or a square.");
    [secs addObject:Sec(@"Analog Sticks", @"Shared by all players. Precise gives finer control near the centre.", @[
        CxPrefSlider(@"Sensitivity", @"cx.stickSensitivity", 50, 200, 5, 100, @"%"),
        CxPrefSlider(@"Dead Zone", @"cx.stickDeadZone", 0, 30, 1, 0, @"%"),
        Keyed(RSegs(@"Response Curve", @[@"Linear", @"Precise"], CxBool(@"cx.stickPrecise") ? 1 : 0, YES, ^(CxSettingsViewController *pp, NSInteger i) { CxSet(@"cx.stickPrecise", @(i == 1)); }), @"cx.stickPrecise") ])];
    NSInteger multi = (NSInteger)CxDouble(@"cx.multitapPort");
    [secs addObject:Sec(nil, @"Only for games that support a Multitap. Off for two player games. Port 1 for 4 player games. Some games only look for it when they start or on their player screen.", @[
        Keyed(RSegs(@"Multitap", @[@"Off", @"Port 1", @"Port 2"], multi, YES, ^(CxSettingsViewController *pp, NSInteger i) { CxSet(@"cx.multitapPort", @(i)); [[CxEngine shared] refreshOptions]; [pp rebuild]; }), @"cx.multitapPort") ])];
    return secs;
}

static NSArray *CxStatsSections(CxSettingsViewController *p) {
    NSString *pos = CxString(CxPrefDiagPosition) ?: @"tl";
    return @[
        Sec(nil, @"Shown on top of the game while you play.", @[
            RSwitch(@"Show Messages", CxBool(CxPrefShowMessages), ^(CxSettingsViewController *pp, BOOL on) { CxSet(CxPrefShowMessages, @(on)); }),
            RSwitch(@"Show FPS", CxBool(CxPrefShowFPS), ^(CxSettingsViewController *pp, BOOL on) { CxSet(CxPrefShowFPS, @(on)); }),
            RSwitch(@"Show Game Speed (%)", CxBool(CxPrefShowSpeed), ^(CxSettingsViewController *pp, BOOL on) { CxSet(CxPrefShowSpeed, @(on)); }),
            RSwitch(@"Show Resolution", CxBool(CxPrefShowResolution), ^(CxSettingsViewController *pp, BOOL on) { CxSet(CxPrefShowResolution, @(on)); }) ]),
        Sec(nil, nil, @[
            RSegs(@"HUD Position", @[@"Top Left", @"Top Right"], [pos isEqualToString:@"tr"] ? 1 : 0, YES, ^(CxSettingsViewController *pp, NSInteger i) {
                CxSet(CxPrefDiagPosition, i == 1 ? @"tr" : @"tl"); }) ]) ];
}

static NSArray *CxRegionSections(CxSettingsViewController *p) {
    NSString *cur = CxString(CxPrefRegion) ?: @"auto";
    NSArray *items = @[ @[@"auto", @"Auto-Detect", @"Match the disc (SLUS / SLPS / SLES)"],
                        @[@"ntsc", @"NTSC", @"60 Hz: North America and Japan"],
                        @[@"pal", @"PAL", @"50 Hz: Europe and Australia"] ];
    NSMutableArray *rows = [NSMutableArray array];
    for (NSArray *it in items) {
        NSString *rid = it[0];
        CxSettingsRow *row = RCheck(it[1], it[2], [cur isEqualToString:rid], ^(CxSettingsViewController *pp) {
            CxSet(CxPrefRegion, rid); CxApplyRegion(); [pp rebuild]; });
        if (row.on) row.keys = @[ CxPrefRegion ];
        [rows addObject:row];
    }
    NSString *info = CxCoreOptionInfo(@"pcsx_rearmed_region");
    return @[ Sec(@"Console Region", [NSString stringWithFormat:@"%@%@Applied to the core's region option when it has one. A suspended game keeps its region until it is restarted.",
                                       info ?: @"", info ? @"\n\n" : @""], rows) ];
}

static NSArray *CxBiosSections(CxSettingsViewController *p) {
    NSArray<CxBiosFile *> *files = [CxBios scan];
    NSString *cur = CxString(CxPrefBios);
    NSMutableArray *rows = [NSMutableArray array];
    [rows addObject:RCheck(@"Automatic", files.count ? @"Use the first BIOS file found" : @"No BIOS file found: the built-in HLE BIOS is used", cur.length == 0, ^(CxSettingsViewController *pp) {
        CxSet(CxPrefBios, nil); [[CxEngine shared] setOption:@"auto" forKey:@"pcsx_rearmed_bios"]; [pp rebuild]; })];
    for (CxBiosFile *f in files) {
        NSString *size = [NSByteCountFormatter stringFromByteCount:(long long)f.size countStyle:NSByteCountFormatterCountStyleFile];
        NSString *name = f.name;
        CxSettingsRow *row = RCheck(f.name, [NSString stringWithFormat:@"%@  ·  %@  ·  %@", f.region, size, f.folder], [cur isEqualToString:name], ^(CxSettingsViewController *pp) {
            CxSet(CxPrefBios, name); [[CxEngine shared] setOption:name forKey:@"pcsx_rearmed_bios"]; [pp rebuild]; });
        NSString *path = f.path;
        row.kind = CxRowFile;
        row.onSwipeDelete = ^(CxSettingsViewController *pp) {
            CxUIConfirm(pp, @"Delete BIOS?", [NSString stringWithFormat:@"%@ is deleted from the %@.", name, CxDeviceName()], @"Delete", YES, ^{
                [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
                if ([CxString(CxPrefBios) isEqualToString:name]) { CxSet(CxPrefBios, nil); [[CxEngine shared] setOption:@"auto" forKey:@"pcsx_rearmed_bios"]; }
                [pp rebuild];
            });
        };
        [rows addObject:row];
    }
    CxSettingsRow *intro = RSwitch(@"PS1 Boot Intro", CxBool(CxPrefBiosIntro), ^(CxSettingsViewController *pp, BOOL on) { CxSet(CxPrefBiosIntro, @(on)); });
    NSString *introNote = files.count ? @"Plays the PlayStation logo before the game when it starts fresh. It needs a real BIOS file (the built-in HLE BIOS has no intro) and applies the next time a game starts. Resuming a state skips it."
                                      : @"No BIOS file found, so there is no intro to play yet. Copy a BIOS file into the system folder first.";
    return @[ Sec(@"Boot Intro", introNote, @[ intro ]),
              Sec(@"BIOS files", @"BIOS files are looked up in the system folder (and the main folder). Copy them there with file sharing. Without one the built-in HLE BIOS runs most games, but less accurately. Swipe a file left to delete it.", rows) ];
}

static NSArray *CxRegionBiosSections(CxSettingsViewController *p) {
    return [CxRegionSections(p) arrayByAddingObjectsFromArray:CxBiosSections(p)];
}

static NSArray *CxCoreSections(CxSettingsViewController *p) {
    NSArray *opts = CxCoreOptions();
    NSMutableSet *used = [NSMutableSet set];
    for (NSDictionary *o in [CxOptionRoles(opts) allValues]) [used addObject:o[@"key"]];
    NSMutableArray *rows = [NSMutableArray array];
    for (NSDictionary *o in opts) {
        NSString *key = o[@"key"], *label = o[@"label"] ?: key;
        if ([used containsObject:key]) continue;
        BOOL gone = NO;            // lightgun / mouse settings, and everything that moved to other pages
        for (NSString *part in @[ @"guncon", @"konami", @"lightgun", @"crosshair", @"input_sensitivity", @"display_", @"show_overscan", @"screen_centering",
                                  @"neon_interlace", @"frameskip", @"analog_axis", @"multitap" ])
            if ([key rangeOfString:part].location != NSNotFound) gone = YES;
        if (gone) continue;
        [rows addObject:RNav(label, CxPretty(o[@"value"]), ^(CxSettingsViewController *pp) {
            [pp pushTitle:label build:^NSArray *(CxSettingsViewController *pn) {
                NSDictionary *cur = CxOptionForKey(key);
                NSMutableArray *vr = [NSMutableArray array];
                for (NSString *v in cur[@"values"])
                    [vr addObject:RCheck(v, nil, [v isEqualToString:cur[@"value"]], ^(CxSettingsViewController *pm) {
                        [[CxEngine shared] setOption:v forKey:key]; [pm popPage]; })];
                if (!vr.count) [vr addObject:RInfo(@"No values", @"The core did not report any values for this option.")];
                NSString *info = CxCoreOptionInfo(key);
                NSMutableArray *secs = [NSMutableArray array];
                if (info.length) [secs addObject:Sec(@"What it does", nil, @[ RInfo(nil, info) ])];
                [secs addObject:Sec(@"Value", @"Takes effect the next time a game starts.", vr)];
                if ([key hasSuffix:@"cd_readahead"])
                    [secs addObject:Sec(nil, @"Adds the read-ahead buffer (read / size) to the stats overlay. Only has a value while read-ahead is on.", @[
                        RSwitch(@"Show CD Buffer", CxBool(@"cx.showCDBuffer"), ^(CxSettingsViewController *pm, BOOL on) { CxSet(@"cx.showCDBuffer", @(on)); [[CxEngine shared] refreshOptions]; }) ])];
                return secs;
            }];
        })];
    }
    if (!rows.count)
        return @[ Sec(nil, nil, @[ RInfo(@"No options", @"The core did not report any options. Is pcsx_rearmed_libretro.dylib inside the app?") ]) ];
    return @[ Sec(nil, @"Tap an option to read what it does and to change it. Options already on the main page are not repeated here. Changes apply the next time a game starts.", rows),
              Sec(nil, nil, @[ RButton(@"Reset All Core Options", YES, ^(CxSettingsViewController *pp) {
                  CxUIConfirm(pp, @"Reset core options?", @"Every core option goes back to its default value.", @"Reset", YES, ^{
                      [[CxEngine shared] resetOptions]; [pp rebuild]; }); }) ]) ];
}

static CxSettingsRow *CxLinkRow(NSString *title, NSString *detail, NSString *url) {
    return RNav(title, detail, ^(CxSettingsViewController *pp) { [[UIApplication sharedApplication] openURL:[NSURL URLWithString:url]]; });
}
static NSArray *CxAboutSections(CxSettingsViewController *p) {
    NSString *ver = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"0.6";
    return @[
        Sec(nil, nil, @[ RInfo(@"Cathode", [NSString stringWithFormat:@"Version %@", ver]) ]),
        Sec(nil, nil, @[
            CxLinkRow(@"Author: aopap", @"github.com/aopap", @"https://github.com/aopap"),
            CxLinkRow(@"License: GNU GPL 2.0", @"Source code", @"https://github.com/aopap/Cathode") ]),
        Sec(@"Credits", nil, @[
            RInfo(@"PCSX ReARMed", @"PlayStation emulation core by notaz and contributors, based on PCSX. Used under the GNU GPL."),
            RInfo(@"libretro", @"The libretro API connects the emulation core to this app."),
            RInfo(@"Game database", @"Titles, serial numbers, regions and release years come from Redump (redump.org)."),
            RInfo(@"Cheat database", @"DuckStation chtdb. Cheats are copyright of their original authors."),
            RInfo(@"LZMA SDK", @"7z support by Igor Pavlov. Public domain.") ]) ];
}

UIViewController *CxMakeSettingsVC(void) {
    CxSettingsViewController *v = [CxSettingsViewController new];
    v.globalScope = YES;
    return v;
}
void CxPresentGameSettings(UIViewController *host, CxGame *game) {
    if (!host || !game.key) return;
    CxGameSettingsCreate(game.key);
    CxSettingsViewController *v = [CxSettingsViewController new];
    v.gameScope = game;
    v.gameMarks = YES;
    [host presentViewController:v animated:YES completion:nil];
}
void CxPresentSkinsPage(UIViewController *host) {
    if (!host) return;
    CxSettingsViewController *s = [CxSettingsViewController new];
    s.openSkins = YES;
    [host presentViewController:s animated:YES completion:nil];
}
void CxPresentCoversForGame(UIViewController *host, CxGame *game) {
    if (!host || !game) return;
    CxSettingsViewController *s = [CxSettingsViewController new];
    s.targetGame = game;
    [host presentViewController:s animated:YES completion:nil];
}

#pragma mark - Reorderable on/off lists (List Columns, Player Menu)

@interface CxOrderListView : UIView <CxPanelContent, UITableViewDataSource, UITableViewDelegate>
- (instancetype)initWithFrame:(CGRect)f allIDs:(NSArray<NSString *> *)all titles:(NSDictionary *)titles shown:(NSArray<NSString *> *)shown
                        fixed:(NSSet *)fixed footer:(NSString *)footer save:(void (^)(NSArray<NSString *> *onIDs))save;
@end

@interface CxOrderSwitch : UISwitch
@property (nonatomic, copy) NSString *itemID;
@end
@implementation CxOrderSwitch
@end

@implementation CxOrderListView {
    UITableView *_table; UILabel *_foot;
    NSDictionary *_titles; NSSet *_fixed; NSString *_footerText;
    NSMutableArray<NSString *> *_order; NSMutableSet<NSString *> *_on;
    void (^_save)(NSArray<NSString *> *);
}
- (instancetype)initWithFrame:(CGRect)f allIDs:(NSArray<NSString *> *)all titles:(NSDictionary *)titles shown:(NSArray<NSString *> *)shown
                        fixed:(NSSet *)fixed footer:(NSString *)footer save:(void (^)(NSArray<NSString *> *))save {
    self = [super initWithFrame:f];
    _titles = titles; _fixed = fixed; _footerText = footer; _save = [save copy];
    _on = [NSMutableSet setWithArray:shown];
    [_on unionSet:fixed];
    _order = [NSMutableArray array];
    for (NSString *x in shown) if ([all containsObject:x] && ![_order containsObject:x]) [_order addObject:x];
    for (NSString *x in all) if (![_order containsObject:x]) [_order addObject:x];
    _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _table.dataSource = self; _table.delegate = self; _table.rowHeight = 48;
    _table.allowsSelectionDuringEditing = NO;
    _table.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_table setEditing:YES animated:NO];
    [self addSubview:_table];
    _foot = Lbl(footer, Font(12.5), Gray(), NSTextAlignmentLeft); _foot.numberOfLines = 0;
    [self reloadContent];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _table.frame = self.bounds;
    CGFloat fw = self.bounds.size.width - 32, fh = TextH(_footerText, Font(12.5), fw);
    UIView *fv = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.bounds.size.width, fh + 28)];
    _foot.frame = CGRectMake(16, 10, fw, fh); [fv addSubview:_foot];
    _table.tableFooterView = fv;
}
- (void)reloadContent {
    self.backgroundColor = [UIColor clearColor];
    _table.backgroundColor = [UIColor clearColor]; _table.separatorColor = Hairline();
    _table.indicatorStyle = CxIsLight() ? UIScrollViewIndicatorStyleDefault : UIScrollViewIndicatorStyleWhite;
    _foot.textColor = Gray();
    [_table reloadData];
}
- (void)persist {
    NSMutableArray *a = [NSMutableArray array];
    for (NSString *x in _order) if ([_on containsObject:x]) [a addObject:x];
    if (_save) _save(a);
}
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return (NSInteger)_order.count; }
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:@"o"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"o"];
    NSString *iid = _order[ip.row];
    c.backgroundColor = CardBG(); c.textLabel.textColor = CxTextColor(); c.textLabel.font = Font(15);
    c.textLabel.text = _titles[iid] ?: iid;
    CxOrderSwitch *sw = (CxOrderSwitch *)c.editingAccessoryView;
    if (![sw isKindOfClass:[CxOrderSwitch class]]) {
        sw = [CxOrderSwitch new]; sw.onTintColor = Green();
        [sw addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventValueChanged];
        c.accessoryView = sw; c.editingAccessoryView = sw;
    }
    sw.itemID = iid; sw.on = [_on containsObject:iid]; sw.enabled = ![_fixed containsObject:iid];
    c.showsReorderControl = YES; c.selectionStyle = UITableViewCellSelectionStyleNone;
    return c;
}
- (void)toggled:(CxOrderSwitch *)sw {
    if (sw.on) [_on addObject:sw.itemID]; else [_on removeObject:sw.itemID];
    [self persist];
}
- (UITableViewCellEditingStyle)tableView:(UITableView *)tv editingStyleForRowAtIndexPath:(NSIndexPath *)ip { return UITableViewCellEditingStyleNone; }
- (BOOL)tableView:(UITableView *)tv shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)ip { return NO; }
- (BOOL)tableView:(UITableView *)tv canMoveRowAtIndexPath:(NSIndexPath *)ip { return YES; }
- (void)tableView:(UITableView *)tv moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    NSString *x = _order[from.row];
    [_order removeObjectAtIndex:from.row]; [_order insertObject:x atIndex:to.row];
    [self persist];
}
@end

static NSArray<NSString *> *CxAllColumnIDs(void) {
    return @[@"icon", @"serial", @"title", @"year", @"developer", @"publisher", @"genre", @"players", @"timePlayed", @"lastPlayed", @"size", @"region"];
}
static NSArray<NSString *> *CxShownColumns(void) {   // validated copy of the pref, "title" always present
    NSMutableArray *a = [NSMutableArray array];
    id raw = CxObject(CxPrefListColumns);
    if ([raw isKindOfClass:[NSArray class]])
        for (id x in raw) if ([x isKindOfClass:[NSString class]] && [CxAllColumnIDs() containsObject:x] && ![a containsObject:x]) [a addObject:x];
    if (![a containsObject:@"title"]) [a addObject:@"title"];
    return a;
}
static UIView<CxPanelContent> *CxMakeColumnsPage(CGSize size, CxSettingsViewController *panel) {
    NSDictionary *titles = @{ @"icon": @"Icon", @"serial": @"Serial", @"title": @"Title", @"year": @"Year", @"developer": @"Developer", @"publisher": @"Publisher",
                              @"genre": @"Genre", @"players": @"Players", @"timePlayed": @"Time Played", @"lastPlayed": @"Last Played", @"size": @"Size", @"region": @"Region" };
    return [[CxOrderListView alloc] initWithFrame:CGRectMake(0, 0, size.width, size.height) allIDs:CxAllColumnIDs() titles:titles shown:CxShownColumns()
        fixed:[NSSet setWithObject:@"title"] footer:@"Switch columns on or off and drag the handles to change the order. “Title” is always shown."
        save:^(NSArray<NSString *> *ids) { CxSet(CxPrefListColumns, ids); }];
}

// Ordered array: the menu shows the switched-on tiles in this order. Show Game List and Exit Game are fixed and not listed.
static UIView<CxPanelContent> *CxMakeMenuItemsPage(CGSize size, CxSettingsViewController *panel) {
    NSArray *all = [CxDefaultMenuItems() arrayByAddingObjectsFromArray:@[@"cheats", @"screen", @"hold", @"screenshot"]];
    NSDictionary *titles = @{ @"saveState": @"Save State", @"loadState": @"Load State", @"cheats": @"Cheat Codes", @"fastForward": @"Fast Forward",
                              @"hold": @"Hold Buttons", @"screenshot": @"Screenshot", @"stats": @"Stats", @"audio": @"Audio", @"opacity": @"Opacity", @"resolution": @"Internal Resolution", @"skins": @"Skins",
                              @"disc": @"Swap Disc", @"screen": @"Screen" };
    return [[CxOrderListView alloc] initWithFrame:CGRectMake(0, 0, size.width, size.height) allIDs:all titles:titles shown:CxMenuItems() fixed:[NSSet setWithObject:@"disc"]
        footer:@"Choose which tiles the in-game menu shows and drag the handles to set their order. Show Game List and Exit Game are always in the menu. Swap Disc is always on and appears only for games with more than one disc."
        save:^(NSArray<NSString *> *ids) { CxSet(CxPrefMenuItems, ids); }];
}

#pragma mark - Memory Card Editor page (two slots side by side)

@interface CxMeterView : UIView        // 15 blocks, used ones filled
@property (nonatomic) int used;
@end
@implementation CxMeterView
- (instancetype)initWithFrame:(CGRect)f { self = [super initWithFrame:f]; self.backgroundColor = [UIColor clearColor]; return self; }
- (void)setUsed:(int)u { _used = u; [self setNeedsDisplay]; }
- (void)drawRect:(CGRect)r {
    CGFloat gap = 2, w = (self.bounds.size.width - 14 * gap) / 15.0, h = self.bounds.size.height;
    for (int i = 0; i < 15; i++) {
        [(i < _used ? Blue() : TrackBG()) setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(i * (w + gap), 0, w, h) cornerRadius:2] fill];
    }
}
@end

@interface CxSaveCell : UITableViewCell
@property (nonatomic, strong, readonly) UIImageView *icon;
@property (nonatomic, strong, readonly) UILabel *titleLabel, *subLabel;
@end
@implementation CxSaveCell
@synthesize icon = _icon, titleLabel = _titleLabel, subLabel = _subLabel;
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)rid {
    self = [super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:rid];
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    _icon = [UIImageView new]; _icon.layer.magnificationFilter = kCAFilterNearest; _icon.contentMode = UIViewContentModeScaleAspectFit;
    _titleLabel = Lbl(nil, BoldFont(14), CxTextColor(), NSTextAlignmentLeft);
    _subLabel = Lbl(nil, Font(11), Gray(), NSTextAlignmentLeft);
    [self.contentView addSubview:_icon]; [self.contentView addSubview:_titleLabel]; [self.contentView addSubview:_subLabel];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width, h = self.contentView.bounds.size.height;
    _icon.frame = CGRectMake(10, (h - 34) / 2, 34, 34);
    _titleLabel.frame = CGRectMake(52, 7, w - 60, 20); _subLabel.frame = CGRectMake(52, 27, w - 60, 16);
}
@end

@interface CxMemPane : UIView <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic) int slot;
@property (nonatomic, copy) NSString *path;
@property (nonatomic, strong) CxCard *card;
@property (nonatomic, copy) NSString *errorText;
@property (nonatomic) BOOL active, locked;
@property (nonatomic) NSInteger selectedRow;                 // -1 = none
@property (nonatomic, copy) void (^onActivate)(int slot);
@property (nonatomic, copy) void (^onSelect)(int slot, NSInteger row);
@property (nonatomic, copy) void (^onPick)(int slot);
@property (nonatomic, copy) void (^onFormat)(int slot);
@property (nonatomic, copy) void (^onDeleteCard)(int slot);
- (void)refresh;
@end

@implementation CxMemPane {
    UILabel *_slotLabel, *_used, *_free, *_empty;
    UIButton *_pick, *_fmt, *_delCard;
    CxMeterView *_meter; UITableView *_table;
}
- (instancetype)initWithFrame:(CGRect)f {
    self = [super initWithFrame:f];
    self.layer.cornerRadius = 14; self.layer.borderWidth = 2; _selectedRow = -1;
    _slotLabel = Lbl(nil, BoldFont(11), Blue(), NSTextAlignmentLeft); [self addSubview:_slotLabel];
    _pick = [UIButton buttonWithType:UIButtonTypeCustom];
    _pick.titleLabel.font = BoldFont(14); _pick.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail; _pick.layer.cornerRadius = 8;
    [_pick addTarget:self action:@selector(pickTapped) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_pick];
    _meter = [CxMeterView new]; [self addSubview:_meter];
    _used = Lbl(nil, Font(11), Gray(), NSTextAlignmentLeft); [self addSubview:_used];
    _free = Lbl(nil, Font(11), Gray(), NSTextAlignmentRight); [self addSubview:_free];
    _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _table.dataSource = self; _table.delegate = self; _table.rowHeight = 50; _table.backgroundColor = [UIColor clearColor];
    [self addSubview:_table];
    _empty = Lbl(nil, Font(13), Gray(), NSTextAlignmentCenter); _empty.numberOfLines = 0; [self addSubview:_empty];
    _fmt = [UIButton buttonWithType:UIButtonTypeCustom]; [_fmt setTitle:@"Format Card" forState:UIControlStateNormal];
    _delCard = [UIButton buttonWithType:UIButtonTypeCustom]; [_delCard setTitle:@"Delete Card" forState:UIControlStateNormal];
    for (UIButton *b in @[_fmt, _delCard]) { b.titleLabel.font = BoldFont(13); b.layer.cornerRadius = 8; [self addSubview:b]; }
    [_fmt addTarget:self action:@selector(fmtTapped) forControlEvents:UIControlEventTouchUpInside];
    [_delCard addTarget:self action:@selector(delCardTapped) forControlEvents:UIControlEventTouchUpInside];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(activateTapped)];
    tap.cancelsTouchesInView = NO; [self addGestureRecognizer:tap];
    return self;
}
- (void)pickTapped { if (self.onPick) self.onPick(self.slot); }
- (void)fmtTapped { if (self.onFormat) self.onFormat(self.slot); }
- (void)delCardTapped { if (self.onDeleteCard) self.onDeleteCard(self.slot); }
- (void)activateTapped { if (self.onActivate) self.onActivate(self.slot); }
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    _slotLabel.frame = CGRectMake(12, 8, W - 24, 14);
    _pick.frame = CGRectMake(10, 24, W - 20, 32);
    _meter.frame = CGRectMake(12, 64, W - 24, 8);
    _used.frame = CGRectMake(12, 76, (W - 24) / 2, 14); _free.frame = CGRectMake(W / 2, 76, W / 2 - 12, 14);
    _table.frame = CGRectMake(0, 96, W, H - 96 - 42);
    _empty.frame = CGRectMake(16, 110, W - 32, 80);
    CGFloat bw = (W - 30) / 2;
    _fmt.frame = CGRectMake(10, H - 36, bw, 28); _delCard.frame = CGRectMake(20 + bw, H - 36, bw, 28);
    if (CxIsPhone()) {
        BOOL low = H < 240;
        _slotLabel.hidden = _meter.hidden = _used.hidden = _free.hidden = low;
        _pick.frame = CGRectMake(10, low ? 4 : 24, W - 20, 32);
        if (low) { _table.frame = CGRectMake(0, 40, W, H - 40 - 42); _empty.frame = CGRectMake(16, 44, W - 32, 60); }
    }
}
- (void)refresh {
    self.backgroundColor = CardBG();
    self.layer.borderColor = (self.active ? Blue() : Hairline()).CGColor;
    _slotLabel.text = [NSString stringWithFormat:@"SLOT %d", self.slot + 1]; _slotLabel.textColor = self.active ? Blue() : Gray();
    NSString *name = self.path ? [CxCardFiles displayNameForPath:self.path] : @"Choose a card…";
    [_pick setTitle:[name stringByAppendingString:@"  ▾"] forState:UIControlStateNormal];
    [_pick setTitleColor:CxTextColor() forState:UIControlStateNormal]; _pick.backgroundColor = FieldBG();
    int used = (self.card && self.card.formatted) ? 15 - self.card.freeBlocks : 0;
    _meter.used = used;
    _used.text = self.card.formatted ? [NSString stringWithFormat:@"%d / 15 blocks used", used] : @"";
    _free.text = self.card.formatted ? [NSString stringWithFormat:@"%d free", self.card.freeBlocks] : @"";
    _used.textColor = Gray(); _free.textColor = Gray();
    BOOL hasSaves = self.card.formatted && self.card.saves.count > 0;
    if (!self.path) _empty.text = @"No card selected";
    else if (!self.card) _empty.text = self.errorText ?: @"The card could not be read";
    else if (!self.card.formatted) _empty.text = @"Unformatted card. Use Format Card to prepare it.";
    else if (!hasSaves) _empty.text = @"Empty Memory Card";
    else _empty.text = nil;
    _empty.textColor = Gray();
    _table.separatorColor = Hairline();
    _table.indicatorStyle = CxIsLight() ? UIScrollViewIndicatorStyleDefault : UIScrollViewIndicatorStyleWhite;
    UIColor *red = Red();
    for (UIButton *b in @[_fmt, _delCard]) { [b setTitleColor:red forState:UIControlStateNormal]; [b setTitleColor:[red colorWithAlphaComponent:0.35] forState:UIControlStateDisabled]; b.backgroundColor = [red colorWithAlphaComponent:0.12]; }
    _fmt.enabled = self.card != nil && !self.locked;
    _delCard.enabled = self.path != nil && !self.locked;
    [_table reloadData];
}
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return self.card.formatted ? (NSInteger)self.card.saves.count : 0; }
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    CxSaveCell *c = (CxSaveCell *)[tv dequeueReusableCellWithIdentifier:@"s"];
    if (!c) c = [[CxSaveCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"s"];
    CxCardSave *s = self.card.saves[ip.row];
    BOOL sel = (self.active && ip.row == self.selectedRow);
    c.backgroundColor = sel ? [Blue() colorWithAlphaComponent:0.14] : [UIColor clearColor];
    c.titleLabel.text = s.title; c.titleLabel.textColor = CxTextColor();
    c.subLabel.text = [NSString stringWithFormat:@"%@  ·  %d block%@", s.code, s.blocks, s.blocks == 1 ? @"" : @"s"]; c.subLabel.textColor = Gray();
    c.icon.image = s.icon;
    return c;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:NO];
    if (self.onSelect) self.onSelect(self.slot, ip.row);
}
@end

@interface CxCardEditorPage : UIView <CxPanelContent>
- (instancetype)initWithFrame:(CGRect)f panel:(CxSettingsViewController *)panel;
- (void)assignPath:(NSString *)path toSlot:(int)slot;
- (void)forgetPath:(NSString *)path;
- (NSString *)pathForSlot:(int)slot;
@end

@implementation CxCardEditorPage {
    __weak CxSettingsViewController *_panel;
    CxMemPane *_panes[2];
    NSString *_paths[2];
    CxCard *_cards[2];
    int _slot; NSInteger _sel;
    UILabel *_desc, *_selLabel;
    UIView *_bar; UIButton *_copyBtn, *_delBtn;
    UIButton *_port1, *_port2;                  // which card each console slot uses
    UISegmentedControl *_which;                  // phones show one card at a time
}
- (instancetype)initWithFrame:(CGRect)f panel:(CxSettingsViewController *)panel {
    self = [super initWithFrame:f];
    _panel = panel; _sel = -1;
    _desc = Lbl(@"Open two memory cards side by side. Select a save, then copy it to the other slot or delete it.", Font(12), Gray(), NSTextAlignmentLeft);
    _desc.numberOfLines = 2; [self addSubview:_desc];
    __weak CxCardEditorPage *ws = self;
    for (int s = 0; s < 2; s++) {
        CxMemPane *p = [CxMemPane new]; p.slot = s; p.selectedRow = -1;
        p.onActivate = ^(int slot) { [ws activate:slot]; };
        p.onSelect = ^(int slot, NSInteger row) { [ws selectRow:row inSlot:slot]; };
        p.onPick = ^(int slot) { [ws pickForSlot:slot]; };
        p.onFormat = ^(int slot) { [ws formatSlot:slot]; };
        p.onDeleteCard = ^(int slot) { [ws deleteCardInSlot:slot]; };
        [self addSubview:p]; _panes[s] = p;
    }
    if (CxIsPhone()) {
        _which = [[UISegmentedControl alloc] initWithItems:@[ @"Card 1", @"Card 2" ]];
        _which.selectedSegmentIndex = 0; [_which addTarget:self action:@selector(whichChanged) forControlEvents:UIControlEventValueChanged];
        _desc.hidden = YES; [self addSubview:_which];
    }
    _bar = [UIView new]; _bar.layer.cornerRadius = 14; [self addSubview:_bar];
    _selLabel = Lbl(nil, Font(13), CxTextColor(), NSTextAlignmentLeft); _selLabel.lineBreakMode = NSLineBreakByTruncatingTail; [_bar addSubview:_selLabel];
    _copyBtn = PillButton(@"", Blue(), [Blue() colorWithAlphaComponent:0.15], 13);
    [_copyBtn addTarget:self action:@selector(transferTapped) forControlEvents:UIControlEventTouchUpInside]; [_bar addSubview:_copyBtn];
    _delBtn = PillButton(@"Delete", Red(), [Red() colorWithAlphaComponent:0.15], 13);
    [_delBtn addTarget:self action:@selector(deleteSaveTapped) forControlEvents:UIControlEventTouchUpInside]; [_bar addSubview:_delBtn];
    [self chooseInitialCards];
    [self reloadContent];
    return self;
}
- (void)showPorts {
    [_port1 setTitle:[@"Card 1: " stringByAppendingString:CxCardModeText(CxString(CxPrefCard1Mode))] forState:UIControlStateNormal];
    [_port2 setTitle:[@"Card 2: " stringByAppendingString:CxCardModeText(CxString(CxPrefCard2Mode))] forState:UIControlStateNormal];
    // grey like "Choose a card"; a step darker in light mode, where FieldBG is the panel's own colour
    for (UIButton *b in @[ _port1, _port2 ]) {
        [b setTitleColor:CxTextColor() forState:UIControlStateNormal];
        b.backgroundColor = CxIsLight() ? TrackBG() : FieldBG();
    }
}
- (void)portTapped:(UIButton *)b {
    int port = (b == _port1) ? 0 : 1;
    if (CxSuspendedGame()) { CxUIAlert(_panel, @"Game suspended", @"Memory cards cannot be changed until it ends."); return; }
    [_panel pushTitle:port ? @"Card 2" : @"Card 1" build:^NSArray *(CxSettingsViewController *pn) { return CxCardSourceSections(pn, port); }];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height - 46, m = 16, gap = 12;
    if (!_port1) {
        _port1 = PillButton(@"", CxTextColor(), FieldBG(), 14); _port2 = PillButton(@"", CxTextColor(), FieldBG(), 14);
        for (UIButton *b in @[ _port1, _port2 ]) { [b addTarget:self action:@selector(portTapped:) forControlEvents:UIControlEventTouchUpInside]; b.titleLabel.adjustsFontSizeToFitWidth = YES; [self addSubview:b]; }
        [self showPorts];
    }
    _port1.frame = CGRectMake(m, H, (W - 2 * m - gap) / 2, 38); _port2.frame = CGRectMake(W / 2 + gap / 2, H, (W - 2 * m - gap) / 2, 38);
    _desc.frame = CGRectMake(m, 6, W - 2 * m, 32);
    CGFloat ph = H - 44 - 72, pw = (W - 2 * m - gap) / 2;
    _panes[0].frame = CGRectMake(m, 44, pw, ph); _panes[1].frame = CGRectMake(m + pw + gap, 44, pw, ph);
    _bar.frame = CGRectMake(m, H - 62, W - 2 * m, 52);
    _delBtn.frame = CGRectMake(_bar.bounds.size.width - 76, 11, 66, 30);
    _copyBtn.frame = CGRectMake(_bar.bounds.size.width - 76 - 142, 11, 134, 30);
    _selLabel.frame = CGRectMake(14, 0, _bar.bounds.size.width - 14 - 76 - 142 - 8, 52);
    if (CxIsPhone()) {
        CGFloat bar = H < 320 ? 40 : 52, top = H < 320 ? 36 : 44, bw = W - 2 * m;
        _which.frame = CGRectMake(m, 6, bw, 28);
        for (int s = 0; s < 2; s++) { _panes[s].frame = CGRectMake(m, top, bw, H - top - bar - 14); _panes[s].hidden = (s != _slot); }
        _bar.frame = CGRectMake(m, H - bar - 8, bw, bar);
        _delBtn.frame = CGRectMake(bw - 62, (bar - 30) / 2, 56, 30);
        _copyBtn.frame = CGRectMake(bw - 62 - 110, (bar - 30) / 2, 104, 30);
        _selLabel.frame = CGRectMake(10, 0, bw - 62 - 110 - 14, bar);
    }
}
- (void)whichChanged { [self activate:(int)_which.selectedSegmentIndex]; }
- (void)chooseInitialCards {
    NSString *m1 = CxString(CxPrefCard1Mode), *m2 = CxString(CxPrefCard2Mode);
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([m1 hasPrefix:@"shared:"]) {
        NSString *p = [CxCardFiles pathForName:[m1 substringFromIndex:7]];
        if (p && [fm fileExistsAtPath:p]) _paths[0] = p;
    }
    if (!_paths[0]) {
        NSString *key = CxString(CxPrefLastGameKey);
        NSString *p = key.length ? [CxCardFiles pathForName:key] : nil;
        if (p && [fm fileExistsAtPath:p]) _paths[0] = p;
        else _paths[0] = [CxCardFiles allCards].firstObject[@"path"];
    }
    if ([m2 hasPrefix:@"shared:"]) {
        NSString *p = [CxCardFiles pathForName:[m2 substringFromIndex:7]];
        if (p && [fm fileExistsAtPath:p]) _paths[1] = p;
    }
}
- (void)reloadContent {
    [self showPorts];
    BOOL locked = CxCardsLocked();
    for (int s = 0; s < 2; s++) {
        NSString *err = nil;
        _cards[s] = (_paths[s] && [[NSFileManager defaultManager] fileExistsAtPath:_paths[s]]) ? [CxCard cardWithPath:_paths[s] error:&err] : nil;
        if (_paths[s] && ![[NSFileManager defaultManager] fileExistsAtPath:_paths[s]]) _paths[s] = nil;
        CxMemPane *p = _panes[s];
        p.path = _paths[s]; p.card = _cards[s]; p.errorText = err; p.locked = locked; p.active = (s == _slot);
        p.selectedRow = (s == _slot) ? _sel : -1;
        [p refresh];
    }
    _desc.textColor = locked ? [UIColor colorWithRed:0.92 green:0.22 blue:0.22 alpha:1] : Gray();
    _desc.text = locked ? @"A game is suspended or running: memory cards are read-only until it ends." : @"Open two memory cards side by side. Select a save, then copy it to the other slot or delete it.";
    _bar.backgroundColor = CardBG();
    [self updateBar];
}
- (CxCardSave *)selectedSave {
    CxCard *c = _cards[_slot];
    if (_sel < 0 || !c || !c.formatted || _sel >= (NSInteger)c.saves.count) return nil;
    return c.saves[_sel];
}
- (void)updateBar {
    CxCardSave *s = [self selectedSave];
    BOOL locked = CxCardsLocked();
    if (_which) { _which.selectedSegmentIndex = _slot; _panes[0].hidden = (_slot != 0); _panes[1].hidden = (_slot != 1); }
    _selLabel.textColor = CxTextColor();
    _selLabel.text = s ? [NSString stringWithFormat:@"Selected: %@", s.title] : @"No save selected";
    [_copyBtn setTitle:[NSString stringWithFormat:@"Copy → Slot %d", 2 - _slot] forState:UIControlStateNormal];
    [_copyBtn setTitleColor:Blue() forState:UIControlStateNormal]; _copyBtn.backgroundColor = [Blue() colorWithAlphaComponent:0.15];
    [_delBtn setTitleColor:Red() forState:UIControlStateNormal]; _delBtn.backgroundColor = [Red() colorWithAlphaComponent:0.15];
    _copyBtn.enabled = s != nil && _cards[1 - _slot] != nil && !locked;
    _delBtn.enabled = s != nil && !locked;
}
- (void)activate:(int)slot {
    if (slot == _slot) return;
    _slot = slot; _sel = -1;
    for (int s = 0; s < 2; s++) { _panes[s].active = (s == _slot); _panes[s].selectedRow = -1; [_panes[s] refresh]; }
    [self updateBar];
}
- (void)selectRow:(NSInteger)row inSlot:(int)slot {
    _slot = slot; _sel = row;
    for (int s = 0; s < 2; s++) { _panes[s].active = (s == _slot); _panes[s].selectedRow = (s == _slot) ? _sel : -1; [_panes[s] refresh]; }
    [self updateBar];
}
- (BOOL)checkUnlocked {
    if (!CxCardsLocked()) return YES;
    CxUIAlert(_panel, @"Game is running", @"Close or end the running game before changing memory cards.");
    return NO;
}
- (void)assignPath:(NSString *)path toSlot:(int)slot { _paths[slot] = path; if (slot == _slot) _sel = -1; }
- (NSString *)pathForSlot:(int)slot { return _paths[slot]; }
- (void)forgetPath:(NSString *)path { for (int i = 0; i < 2; i++) if ([_paths[i] isEqualToString:path]) _paths[i] = nil; }

- (void)pickForSlot:(int)s {
    __weak CxCardEditorPage *ws = self;
    [_panel pushTitle:[NSString stringWithFormat:@"Slot %d Card", s + 1] build:^NSArray *(CxSettingsViewController *pn) {
        NSMutableArray *rows = [NSMutableArray array];
        for (NSDictionary *d in [CxCardFiles allCards]) {
            NSString *path = d[@"path"], *title = d[@"title"];
            CxSettingsRow *r = RCheck(title, nil, [[ws pathForSlot:s] isEqualToString:path], ^(CxSettingsViewController *pp) {
                [ws assignPath:path toSlot:s]; [pp popPage]; });
            r.onDelete = ^(CxSettingsViewController *pp) {
                CxUIConfirm(pp, [NSString stringWithFormat:@"Delete card “%@”?", title], @"The whole card file and every save on it will be deleted. This cannot be undone.", @"Delete Card", YES, ^{
                    NSString *err = nil;
                    if (![CxCardFiles deleteCardAtPath:path error:&err]) { CxUIAlert(pp, @"Could not delete", err); return; }
                    [ws forgetPath:path]; [pp rebuild];
                });
            };
            [rows addObject:r];
        }
        [rows addObject:RButton(@"New Card…", NO, ^(CxSettingsViewController *pp) {
            CxPromptNewCard(pp, ^(NSString *path) { [ws assignPath:path toSlot:s]; [pp popPage]; });
        })];
        return @[ Sec(nil, @"Pick the card to open in this slot. Delete removes the whole card file.", rows) ];
    }];
}
- (void)formatSlot:(int)s {
    if (!_cards[s] || ![self checkUnlocked]) return;
    __weak CxCardEditorPage *ws = self;
    CxUIConfirm(_panel, @"Format card?", @"Every save on this card will be erased. This cannot be undone.", @"Format", YES, ^{
        CxCardEditorPage *me = ws; if (!me || !me->_cards[s]) return;
        [me->_cards[s] format];
        NSString *err = nil;
        if (![me->_cards[s] writeToDisk:&err]) CxUIAlert(me->_panel, @"Could not format", err);
        me->_sel = -1; [me reloadContent];
    });
}
- (void)deleteCardInSlot:(int)s {
    if (!_paths[s] || ![self checkUnlocked]) return;
    NSString *path = _paths[s];
    __weak CxCardEditorPage *ws = self;
    CxUIConfirm(_panel, [NSString stringWithFormat:@"Delete card “%@”?", [CxCardFiles displayNameForPath:path]],
                @"The whole card file and every save on it will be deleted. This cannot be undone.", @"Delete Card", YES, ^{
        CxCardEditorPage *me = ws; if (!me) return;
        NSString *err = nil;
        if (![CxCardFiles deleteCardAtPath:path error:&err]) { CxUIAlert(me->_panel, @"Could not delete", err); return; }
        [me forgetPath:path]; me->_sel = -1; [me reloadContent];
    });
}
- (void)deleteSaveTapped {
    CxCardSave *save = [self selectedSave];
    if (!save || ![self checkUnlocked]) return;
    int s = _slot;
    __weak CxCardEditorPage *ws = self;
    NSString *msg = [NSString stringWithFormat:@"This frees %d block%@ on this card.", save.blocks, save.blocks == 1 ? @"" : @"s"];
    CxUIConfirm(_panel, [NSString stringWithFormat:@"Delete “%@”?", save.title], msg, @"Delete", YES, ^{
        CxCardEditorPage *me = ws; if (!me || !me->_cards[s]) return;
        [me->_cards[s] deleteSave:save];
        NSString *err = nil;
        if (![me->_cards[s] writeToDisk:&err]) CxUIAlert(me->_panel, @"Could not delete", err);
        me->_sel = -1; [me reloadContent];
    });
}
- (void)transferTapped {
    int s = _slot, o = 1 - s;
    CxCardSave *save = [self selectedSave];
    if (!save || !_cards[s] || !_cards[o] || ![self checkUnlocked]) return;
    if ([_paths[0] isEqualToString:_paths[1]]) { CxUIAlert(_panel, @"Cannot copy", @"Both slots show the same card."); return; }
    NSString *err = nil;
    if (![_cards[s] transferSave:save toCard:_cards[o] error:&err]) { CxUIAlert(_panel, @"Cannot copy", err); return; }
    if (![_cards[o] writeToDisk:&err]) { CxUIAlert(_panel, @"Could not write the other card", err); [self reloadContent]; return; }
    [self reloadContent];
    CxUIAlert(_panel, @"Copied", [NSString stringWithFormat:@"“%@” was copied to Slot %d.", save.title, o + 1]);
}
@end

static UIView<CxPanelContent> *CxMakeCardEditorPage(CGSize size, CxSettingsViewController *panel) {
    return [[CxCardEditorPage alloc] initWithFrame:CGRectMake(0, 0, size.width, size.height) panel:panel];
}

#pragma mark - Save State Manager page

static NSCache *CxPanelThumbs(void) {
    static NSCache *c; static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [NSCache new]; c.countLimit = 80; });
    return c;
}
static NSDate *CxStateDate(id v) {
    if ([v isKindOfClass:[NSDate class]]) return v;
    if ([v isKindOfClass:[NSNumber class]]) return [NSDate dateWithTimeIntervalSince1970:[v doubleValue]];
    return [NSDate distantPast];
}
// Loads a downscaled picture off the main thread (cached) and hands it to `done` on the main queue.
static void CxLoadPanelImage(NSString *path, CGFloat maxPixel, void (^done)(UIImage *img)) {
    UIImage *hit = [CxPanelThumbs() objectForKey:path];
    if (hit) { done(hit); return; }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        UIImage *img = CxThumbnailAtPath(path, maxPixel);
        if (img) [CxPanelThumbs() setObject:img forKey:path];
        dispatch_async(dispatch_get_main_queue(), ^{ done(img); });
    });
}

@interface CxStateRow : UITableViewCell
@property (nonatomic, copy) NSString *representedPath;
@property (nonatomic, strong, readonly) UIImageView *thumb;
@property (nonatomic, strong, readonly) UILabel *titleLabel, *subLabel;
@property (nonatomic, strong, readonly) UIButton *deleteButton;
@end
@implementation CxStateRow
@synthesize thumb = _thumb, titleLabel = _titleLabel, subLabel = _subLabel, deleteButton = _deleteButton;
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)rid {
    self = [super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:rid];
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    _thumb = [UIImageView new]; _thumb.contentMode = UIViewContentModeScaleAspectFit; _thumb.layer.cornerRadius = 8; _thumb.clipsToBounds = YES;
    _titleLabel = Lbl(nil, BoldFont(15), CxTextColor(), NSTextAlignmentLeft);
    _subLabel = Lbl(nil, Font(12), Gray(), NSTextAlignmentLeft);
    _subLabel.adjustsFontSizeToFitWidth = YES; _subLabel.minimumScaleFactor = 0.7;
    _deleteButton = PillButton(@"Delete", Red(), [Red() colorWithAlphaComponent:0.15], 13);
    for (UIView *v in @[_thumb, _titleLabel, _subLabel, _deleteButton]) [self.contentView addSubview:v];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width, h = self.contentView.bounds.size.height;
    CGFloat tw = CxIsPhone() ? 62 : 88, x = 16 + tw + 12;
    _thumb.frame = CGRectMake(16, (h - 62) / 2, tw, 62);
    _deleteButton.frame = CGRectMake(w - 16 - 66, (h - 30) / 2, 66, 30);
    _titleLabel.frame = CGRectMake(x, 16, w - x - 96, 22); _subLabel.frame = CGRectMake(x, 40, w - x - 96, 18);
}
@end

@interface CxStatesPage : UIView <CxPanelContent, UITableViewDataSource, UITableViewDelegate>
// key nil = one folder per game; otherwise the states of that game.
- (instancetype)initWithFrame:(CGRect)f panel:(CxSettingsViewController *)panel key:(NSString *)key;
@end

@interface CxStateCard : UICollectionViewCell
@property (nonatomic, strong) UIImageView *thumb;
@property (nonatomic, strong) UILabel *title, *sub;
@property (nonatomic, strong) UIButton *load, *del;
@property (nonatomic, copy) NSString *path;
@end
@implementation CxStateCard
- (instancetype)initWithFrame:(CGRect)f {
    self = [super initWithFrame:f];
    self.contentView.layer.cornerRadius = 12; self.contentView.clipsToBounds = YES;
    _thumb = [UIImageView new]; _thumb.contentMode = UIViewContentModeScaleAspectFill; _thumb.clipsToBounds = YES;
    _title = Lbl(nil, BoldFont(14), CxTextColor(), NSTextAlignmentLeft); _sub = Lbl(nil, Font(12), Gray(), NSTextAlignmentLeft);
    _sub.adjustsFontSizeToFitWidth = YES;
    _load = PillButton(@"Load", [UIColor whiteColor], Blue(), 13); _del = PillButton(@"Delete", Red(), [Red() colorWithAlphaComponent:0.15], 13);
    for (UIView *v in @[ _thumb, _title, _sub, _load, _del ]) [self.contentView addSubview:v];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, th = floor(w * 0.66), bw = floor((w - 24) / 2);
    _thumb.frame = CGRectMake(0, 0, w, th);
    _title.frame = CGRectMake(8, th + 6, w - 16, 18); _sub.frame = CGRectMake(8, th + 24, w - 16, 16);
    _load.frame = CGRectMake(8, th + 46, bw, 30); _del.frame = CGRectMake(16 + bw, th + 46, bw, 30);
}
@end

// Starts (or resumes) the game and loads the state.
static void CxLoadStateFromPanel(CxSettingsViewController *panel, NSString *key, NSString *path) {
    CxGame *game = [[CxLibrary shared] gameForKey:key], *suspended = CxSuspendedGame();
    if (!game) { CxUIAlert(panel, @"Game not found", @"The game of this state is no longer in the library."); return; }
    if (suspended && [suspended.key isEqualToString:key]) { CxPendingStatePath = path; CxResumeSuspended(panel); return; }
    if (!suspended && [[CxEngine shared] isRunning]) {         // Settings opened from inside a running game
        if (![[CxEngine shared].runningKey isEqualToString:key]) { CxUIAlert(panel, @"Another game is running", @"Exit it first, then load this state."); return; }
        [[CxEngine shared] loadStateFromPath:path];
        [panel.presentingViewController dismissViewControllerAnimated:YES completion:nil];
        return;
    }
    void (^go)(void) = ^{
        CxPendingStatePath = path;
        [panel.presentingViewController dismissViewControllerAnimated:YES completion:^{
            [[NSNotificationCenter defaultCenter] postNotificationName:CxPlayGameNotification object:nil userInfo:@{ @"game": game }];
        }];
    };
    if (suspended) CxUIConfirm(panel, @"Close the suspended game?", [NSString stringWithFormat:@"“%@” is closed and its unsaved progress is lost.", suspended.displayName], @"Close and Load", YES, go);
    else go();
}

@interface CxStateGrid : UIView <CxPanelContent, UICollectionViewDataSource, UICollectionViewDelegate>
- (instancetype)initWithFrame:(CGRect)f panel:(CxSettingsViewController *)panel key:(NSString *)key;
@end
@implementation CxStateGrid {
    __weak CxSettingsViewController *_panel;
    UICollectionView *_grid; UILabel *_empty;
    NSArray<NSDictionary *> *_states;
    NSString *_key;
}
- (instancetype)initWithFrame:(CGRect)f panel:(CxSettingsViewController *)panel key:(NSString *)key {
    self = [super initWithFrame:f];
    _panel = panel; _key = [key copy];
    _grid = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:[UICollectionViewFlowLayout new]];
    _grid.dataSource = self; _grid.delegate = self; _grid.alwaysBounceVertical = YES;
    [_grid registerClass:[CxStateCard class] forCellWithReuseIdentifier:@"sc"];
    [self addSubview:_grid];
    _empty = Lbl(@"No save states.", Font(14), Gray(), NSTextAlignmentCenter); [self addSubview:_empty];
    [self reloadContent];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    _grid.frame = self.bounds; _empty.frame = CGRectMake(16, H / 2 - 20, W - 32, 40);
    int n = W >= 480 ? 2 : (W >= 270 ? 2 : 1);
    CGFloat w = floor((W - 32 - (n - 1) * 12) / n);
    UICollectionViewFlowLayout *fl = (UICollectionViewFlowLayout *)_grid.collectionViewLayout;
    fl.itemSize = CGSizeMake(w, floor(w * 0.66) + 86); fl.sectionInset = UIEdgeInsetsMake(12, 16, 16, 16);
    fl.minimumInteritemSpacing = 12; fl.minimumLineSpacing = 12;
}
- (void)reloadContent {
    self.backgroundColor = [UIColor clearColor]; _grid.backgroundColor = [UIColor clearColor];
    _states = [CxStates statesForKey:_key] ?: @[];
    _empty.hidden = _states.count > 0;
    [_grid reloadData];
}
- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)s { return (NSInteger)_states.count; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
    CxStateCard *c = [cv dequeueReusableCellWithReuseIdentifier:@"sc" forIndexPath:ip];
    NSDictionary *st = _states[ip.item];
    c.contentView.backgroundColor = CardBG(); c.title.textColor = CxTextColor(); c.thumb.backgroundColor = FieldBG();
    c.title.text = [st[@"kind"] isEqualToString:@"auto"] ? @"Auto Save" : @"General";
    c.sub.text = [NSDateFormatter localizedStringFromDate:CxStateDate(st[@"date"]) dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle];
    NSString *thumb = [st[@"thumb"] isKindOfClass:[NSString class]] ? st[@"thumb"] : nil;
    c.path = thumb; c.thumb.image = nil;
    if (thumb) CxLoadPanelImage(thumb, 400, ^(UIImage *img) { if ([c.path isEqualToString:thumb]) c.thumb.image = img; });
    c.load.tag = ip.item; c.del.tag = ip.item;
    [c.load addTarget:self action:@selector(loadTapped:) forControlEvents:UIControlEventTouchUpInside];
    [c.del addTarget:self action:@selector(deleteTapped:) forControlEvents:UIControlEventTouchUpInside];
    return c;
}
- (void)loadTapped:(UIButton *)b {
    if (b.tag < (NSInteger)_states.count) CxLoadStateFromPanel(_panel, _key, _states[b.tag][@"path"]);
}
- (void)deleteTapped:(UIButton *)b {
    if (b.tag >= (NSInteger)_states.count) return;
    NSString *sid = _states[b.tag][@"id"], *key = _key;
    __weak CxStateGrid *ws = self;
    CxUIConfirm(_panel, @"Delete state?", @"This save state will be deleted.", @"Delete", YES, ^{ [CxStates deleteStateID:sid key:key]; [ws reloadContent]; });
}
@end

@implementation CxStatesPage {
    __weak CxSettingsViewController *_panel;
    UITableView *_table; UILabel *_empty;
    UISegmentedControl *_sort;            // folder list only
    NSArray<NSDictionary *> *_items;      // folders: @{key, name, count, date, size, thumb}; states: @{key, name, state}
    NSString *_key;
}
- (instancetype)initWithFrame:(CGRect)f panel:(CxSettingsViewController *)panel key:(NSString *)key {
    self = [super initWithFrame:f];
    _panel = panel; _key = [key copy];
    _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _table.dataSource = self; _table.delegate = self; _table.rowHeight = 84;
    _table.tableFooterView = [UIView new];
    [self addSubview:_table];
    if (!_key) {
        _sort = [[UISegmentedControl alloc] initWithItems:@[ @"Name", @"Date", @"Size" ]];
        NSUInteger at = [@[ @"name", @"date", @"size" ] indexOfObject:CxString(@"cx.stateSort") ?: @"name"];
        _sort.selectedSegmentIndex = at == NSNotFound ? 0 : (NSInteger)at;
        [_sort addTarget:self action:@selector(sortChanged) forControlEvents:UIControlEventValueChanged];
        [self addSubview:_sort];
    }
    _empty = Lbl(@"No save states yet.\nOpen the in-game menu and choose Save State.", Font(14), Gray(), NSTextAlignmentCenter);
    _empty.numberOfLines = 0; [self addSubview:_empty];
    [self reloadContent];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    CGFloat top = _sort ? 46 : 8;
    _sort.frame = CGRectMake(16, 8, W - 32, 30);
    _table.frame = CGRectMake(0, top, W, H - top);
    _empty.frame = CGRectMake(24, 120, W - 48, 60);
}
- (void)reloadContent {
    self.backgroundColor = [UIColor clearColor];
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *key in (_key ? @[_key] : [CxStates keysWithStates])) {
        CxGame *g = [[CxLibrary shared] gameForKey:key];
        NSString *name = g.displayName.length ? g.displayName : key;
        NSArray<NSDictionary *> *states = [CxStates statesForKey:key];     // newest first
        if (_key) {
            for (NSDictionary *st in states) [items addObject:@{ @"key": key, @"name": name, @"state": st }];
        } else if (states.count) {
            NSString *thumb = @"";
            for (NSDictionary *st in states) if (st[@"thumb"]) { thumb = st[@"thumb"]; break; }
            unsigned long long size = 0;
            NSString *dir = [CxStates directoryForKey:key];
            for (NSString *file in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil])
                size += [[[NSFileManager defaultManager] attributesOfItemAtPath:[dir stringByAppendingPathComponent:file] error:nil] fileSize];
            [items addObject:@{ @"key": key, @"name": name, @"count": @(states.count), @"date": states.firstObject[@"date"], @"size": @(size), @"thumb": thumb }];
        }
    }
    NSInteger order = _sort.selectedSegmentIndex;          // name A-Z, newest first, largest first
    if (!_key) [items sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSComparisonResult r = NSOrderedSame;
        if (order == 1) r = [CxStateDate(b[@"date"]) compare:CxStateDate(a[@"date"])];
        else if (order == 2) r = [b[@"size"] compare:a[@"size"]];
        return r != NSOrderedSame ? r : [a[@"name"] caseInsensitiveCompare:b[@"name"]];
    }];
    _items = items;
    _table.backgroundColor = [UIColor clearColor]; _table.separatorColor = Hairline();
    _table.indicatorStyle = CxIsLight() ? UIScrollViewIndicatorStyleDefault : UIScrollViewIndicatorStyleWhite;
    _empty.hidden = items.count > 0; _empty.textColor = Gray();
    [_table reloadData];
}
- (void)sortChanged {
    CxSet(@"cx.stateSort", @[ @"name", @"date", @"size" ][_sort.selectedSegmentIndex]);
    [self reloadContent];
}
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return (NSInteger)_items.count; }
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    CxStateRow *c = (CxStateRow *)[tv dequeueReusableCellWithIdentifier:@"st"];
    if (!c) { c = [[CxStateRow alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"st"]; [c.deleteButton addTarget:self action:@selector(deleteTapped:) forControlEvents:UIControlEventTouchUpInside]; }
    NSDictionary *it = _items[ip.row], *st = it[@"state"];
    c.backgroundColor = CardBG();
    c.titleLabel.textColor = CxTextColor(); c.subLabel.textColor = Gray();
    c.thumb.backgroundColor = FieldBG();
    NSString *thumbPath;
    if (_key) {
        c.titleLabel.text = [st[@"kind"] isEqualToString:@"auto"] ? @"Auto Save" : @"General";
        c.subLabel.text = [NSDateFormatter localizedStringFromDate:CxStateDate(st[@"date"]) dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle];
        c.accessoryType = UITableViewCellAccessoryNone;
        c.deleteButton.hidden = NO;
        c.deleteButton.tag = ip.row; [c.deleteButton setTitleColor:Red() forState:UIControlStateNormal]; c.deleteButton.backgroundColor = [Red() colorWithAlphaComponent:0.15];
        thumbPath = [st[@"thumb"] isKindOfClass:[NSString class]] ? st[@"thumb"] : nil;
    } else {
        NSUInteger n = [it[@"count"] unsignedIntegerValue];
        c.titleLabel.text = it[@"name"];
        c.subLabel.text = [NSString stringWithFormat:@"%lu state%@  ·  %@  ·  %@", (unsigned long)n, n == 1 ? @"" : @"s",
                           [NSDateFormatter localizedStringFromDate:CxStateDate(it[@"date"]) dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle],
                           [NSByteCountFormatter stringFromByteCount:[it[@"size"] longLongValue] countStyle:NSByteCountFormatterCountStyleFile]];
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        c.deleteButton.hidden = YES;
        thumbPath = [it[@"thumb"] length] ? it[@"thumb"] : nil;
    }
    c.representedPath = thumbPath; c.thumb.image = nil;
    if (thumbPath) CxLoadPanelImage(thumbPath, 200, ^(UIImage *img) { if ([c.representedPath isEqualToString:thumbPath]) c.thumb.image = img; });
    else if (!_key) { CxGame *g = [[CxLibrary shared] gameForKey:it[@"key"]]; c.thumb.image = g ? CxCoverForGame(g) : nil; }
    return c;
}
- (BOOL)tableView:(UITableView *)tv canEditRowAtIndexPath:(NSIndexPath *)ip { return _key == nil; }      // game folders: swipe to delete
- (UITableViewCellEditingStyle)tableView:(UITableView *)tv editingStyleForRowAtIndexPath:(NSIndexPath *)ip {
    return _key ? UITableViewCellEditingStyleNone : UITableViewCellEditingStyleDelete;
}
- (NSString *)tableView:(UITableView *)tv titleForDeleteConfirmationButtonForRowAtIndexPath:(NSIndexPath *)ip { return @"Delete"; }
- (void)tableView:(UITableView *)tv commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)ip {
    if (_key || style != UITableViewCellEditingStyleDelete || ip.row >= (NSInteger)_items.count) return;
    NSString *key = _items[ip.row][@"key"], *name = _items[ip.row][@"name"];
    NSUInteger n = [_items[ip.row][@"count"] unsignedIntegerValue];
    __weak CxStatesPage *ws = self;
    CxUIConfirm(_panel, [NSString stringWithFormat:@"Delete folder “%@”?", name],
                [NSString stringWithFormat:@"All %lu save state%@ of this game will be deleted. This cannot be undone.", (unsigned long)n, n == 1 ? @"" : @"s"], @"Delete Folder", YES, ^{
        for (NSDictionary *st in [CxStates statesForKey:key]) [CxStates deleteStateID:st[@"id"] key:key];
        [[NSFileManager defaultManager] removeItemAtPath:[CxStates directoryForKey:key] error:nil];
        [ws reloadContent];
    });
    [tv setEditing:NO animated:YES];       // the row slides back; the list is redrawn once the person confirms
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    if (_key || ip.row >= (NSInteger)_items.count) return;
    NSString *key = _items[ip.row][@"key"], *name = _items[ip.row][@"name"];
    [_panel pushTitle:name custom:^UIView<CxPanelContent> *(CGSize sz, CxSettingsViewController *pn) {
        return [[CxStateGrid alloc] initWithFrame:CGRectMake(0, 0, sz.width, sz.height) panel:pn key:key];
    }];
}
- (void)deleteTapped:(UIButton *)b {
    if (b.tag < 0 || b.tag >= (NSInteger)_items.count) return;
    NSDictionary *it = _items[b.tag];
    NSString *key = it[@"key"], *sid = it[@"state"][@"id"];
    __weak CxStatesPage *ws = self;
    CxUIConfirm(_panel, @"Delete state?", [NSString stringWithFormat:@"This state of “%@” will be deleted.", it[@"name"]], @"Delete", YES, ^{
        [CxStates deleteStateID:sid key:key];
        [ws reloadContent];
    });
}
@end

static UIView<CxPanelContent> *CxMakeStatesPage(CGSize size, CxSettingsViewController *panel) {
    return [[CxStatesPage alloc] initWithFrame:CGRectMake(0, 0, size.width, size.height) panel:panel key:nil];
}

#pragma mark - Covers page

// Asks before overwriting an existing cover of `game`, then renames `coverPath` to the game's key.
static void CxPanelAssignCover(UIViewController *host, NSString *coverPath, CxGame *game, void (^done)(void)) {
    NSMutableArray *existing = [NSMutableArray arrayWithArray:CxCoverFilesForKey(game.key)];
    [existing removeObject:coverPath];
    void (^doIt)(void) = ^{
        NSError *err = nil;
        if (!CxAssignCover(coverPath, game, &err)) CxUIAlert(host, @"Could not set cover", err.localizedDescription ?: @"The file could not be renamed.");
        if (done) done();
    };
    if (existing.count == 0) { doIt(); return; }
    CxUIConfirm(host, @"Replace cover?", [NSString stringWithFormat:@"“%@” already has a cover. It will be replaced.", game.displayName], @"Replace", YES, doIt);
}

@interface CxCoverItem : UICollectionViewCell
@property (nonatomic, copy) NSString *representedPath;
@property (nonatomic, strong, readonly) UIImageView *thumb;
@property (nonatomic, strong, readonly) UILabel *nameLabel, *gameLabel;
@end
@implementation CxCoverItem
@synthesize thumb = _thumb, nameLabel = _nameLabel, gameLabel = _gameLabel;
- (instancetype)initWithFrame:(CGRect)f {
    self = [super initWithFrame:f];
    self.layer.cornerRadius = 12; self.layer.borderWidth = 2;
    _thumb = [UIImageView new]; _thumb.contentMode = UIViewContentModeScaleAspectFit; _thumb.layer.cornerRadius = 8; _thumb.clipsToBounds = YES;
    _nameLabel = Lbl(nil, BoldFont(11), CxTextColor(), NSTextAlignmentCenter); _nameLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    _gameLabel = Lbl(nil, Font(10), Gray(), NSTextAlignmentCenter);
    for (UIView *v in @[_thumb, _nameLabel, _gameLabel]) [self.contentView addSubview:v];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width, h = self.contentView.bounds.size.height;
    _thumb.frame = CGRectMake(6, 6, w - 12, h - 6 - 36);
    _nameLabel.frame = CGRectMake(4, h - 34, w - 8, 15); _gameLabel.frame = CGRectMake(4, h - 18, w - 8, 13);
}
@end

@interface CxCoversPage : UIView <CxPanelContent, UICollectionViewDataSource, UICollectionViewDelegate>
- (instancetype)initWithFrame:(CGRect)f panel:(CxSettingsViewController *)panel;
@end

@implementation CxCoversPage {
    __weak CxSettingsViewController *_panel;
    UILabel *_count, *_infoTitle, *_infoSub;
    UICollectionView *_grid; UICollectionViewFlowLayout *_layout;
    UIView *_info; UIButton *_choose, *_rename, *_delete;
    NSArray<NSDictionary *> *_files;      // @{path, file, key, game, size}
    NSString *_selPath;
}
- (instancetype)initWithFrame:(CGRect)f panel:(CxSettingsViewController *)panel {
    self = [super initWithFrame:f];
    _panel = panel;
    _count = Lbl(nil, Font(12), Gray(), NSTextAlignmentLeft); [self addSubview:_count];
    _layout = [UICollectionViewFlowLayout new];
    _grid = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:_layout];
    _grid.dataSource = self; _grid.delegate = self; _grid.alwaysBounceVertical = YES; _grid.backgroundColor = [UIColor clearColor];
    [_grid registerClass:[CxCoverItem class] forCellWithReuseIdentifier:@"cv"];
    [self addSubview:_grid];
    _info = [UIView new]; _info.layer.cornerRadius = 14; [self addSubview:_info];
    _infoTitle = Lbl(nil, BoldFont(14), CxTextColor(), NSTextAlignmentLeft); _infoTitle.lineBreakMode = NSLineBreakByTruncatingMiddle; [_info addSubview:_infoTitle];
    _infoSub = Lbl(nil, Font(12), Gray(), NSTextAlignmentLeft); [_info addSubview:_infoSub];
    _choose = PillButton(panel.targetGame ? @"Use for This Game" : @"Choose Game", Blue(), [Blue() colorWithAlphaComponent:0.15], 13);
    _rename = PillButton(@"Rename", Blue(), [Blue() colorWithAlphaComponent:0.15], 13);
    _delete = PillButton(@"Delete File", Red(), [Red() colorWithAlphaComponent:0.15], 13);
    [_choose addTarget:self action:@selector(chooseTapped) forControlEvents:UIControlEventTouchUpInside];
    [_rename addTarget:self action:@selector(renameTapped) forControlEvents:UIControlEventTouchUpInside];
    [_delete addTarget:self action:@selector(deleteTapped) forControlEvents:UIControlEventTouchUpInside];
    for (UIButton *b in @[_choose, _rename, _delete]) [_info addSubview:b];
    [self reloadContent];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, m = 16;
    _count.frame = CGRectMake(m, 6, W - 2 * m, 18);
    _grid.frame = CGRectMake(0, 26, W, H - 26 - 100);
    CGFloat iw = floor((W - 2 * m - 20) / 3.0);
    _layout.itemSize = CGSizeMake(iw, floor(iw * 0.85) + 38);
    _layout.minimumInteritemSpacing = 10; _layout.minimumLineSpacing = 10; _layout.sectionInset = UIEdgeInsetsMake(6, m, 10, m);
    _info.frame = CGRectMake(m, H - 92, W - 2 * m, 84);
    _infoTitle.frame = CGRectMake(14, 8, _info.bounds.size.width - 28, 18); _infoSub.frame = CGRectMake(14, 27, _info.bounds.size.width - 28, 15);
    CGFloat bw = (_info.bounds.size.width - 28 - 16) / 3;
    _choose.frame = CGRectMake(14, 46, bw, 30); _rename.frame = CGRectMake(14 + bw + 8, 46, bw, 30); _delete.frame = CGRectMake(14 + 2 * (bw + 8), 46, bw, 30);
}
- (NSDictionary *)selectedItem { for (NSDictionary *d in _files) if ([d[@"path"] isEqualToString:_selPath]) return d; return nil; }
- (void)reloadContent {
    self.backgroundColor = [UIColor clearColor];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = CxDir(@"covers");
    NSMutableArray *files = [NSMutableArray array];
    for (NSString *f in [fm contentsOfDirectoryAtPath:dir error:nil]) {
        NSString *ext = f.pathExtension.lowercaseString;
        if (![ext isEqualToString:@"jpg"] && ![ext isEqualToString:@"jpeg"] && ![ext isEqualToString:@"png"]) continue;
        NSString *path = [dir stringByAppendingPathComponent:f], *key = f.stringByDeletingPathExtension;
        CxGame *g = [[CxLibrary shared] gameForKey:key];
        [files addObject:@{ @"path": path, @"file": f, @"key": key, @"game": g.displayName ?: @"", @"size": @([[fm attributesOfItemAtPath:path error:nil] fileSize]) }];
    }
    [files sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [a[@"file"] caseInsensitiveCompare:b[@"file"]]; }];
    _files = files;
    if (![self selectedItem]) _selPath = nil;
    _count.text = [NSString stringWithFormat:@"covers folder  ·  %lu file%@", (unsigned long)files.count, files.count == 1 ? @"" : @"s"]; _count.textColor = Gray();
    _info.backgroundColor = CardBG();
    _grid.indicatorStyle = CxIsLight() ? UIScrollViewIndicatorStyleDefault : UIScrollViewIndicatorStyleWhite;
    [_grid reloadData];
    [self updateInfo];
}
- (void)updateInfo {
    NSDictionary *d = [self selectedItem];
    _infoTitle.textColor = CxTextColor(); _infoSub.textColor = Gray();
    _infoTitle.text = d ? d[@"file"] : @"No cover selected";
    _infoSub.text = d ? [NSString stringWithFormat:@"%@  ·  %@", [d[@"game"] length] ? d[@"game"] : @"No game uses this file name",
                         [NSByteCountFormatter stringFromByteCount:[d[@"size"] longLongValue] countStyle:NSByteCountFormatterCountStyleFile]]
                      : @"Tap a cover to choose a game for it, rename it or delete the file.";
    for (UIButton *b in @[_choose, _rename, _delete]) b.enabled = (d != nil);
    [_choose setTitleColor:Blue() forState:UIControlStateNormal]; _choose.backgroundColor = [Blue() colorWithAlphaComponent:0.15];
    [_rename setTitleColor:Blue() forState:UIControlStateNormal]; _rename.backgroundColor = [Blue() colorWithAlphaComponent:0.15];
    [_delete setTitleColor:Red() forState:UIControlStateNormal]; _delete.backgroundColor = [Red() colorWithAlphaComponent:0.15];
}
- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)s { return (NSInteger)_files.count; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
    CxCoverItem *c = [cv dequeueReusableCellWithReuseIdentifier:@"cv" forIndexPath:ip];
    NSDictionary *d = _files[ip.item];
    NSString *path = d[@"path"];
    c.backgroundColor = CardBG();
    c.layer.borderColor = ([path isEqualToString:_selPath] ? Blue() : [UIColor clearColor]).CGColor;
    c.nameLabel.text = d[@"file"]; c.nameLabel.textColor = CxTextColor();
    c.gameLabel.text = [d[@"game"] length] ? d[@"game"] : @"—"; c.gameLabel.textColor = Gray();
    c.thumb.backgroundColor = FieldBG();
    c.representedPath = path; c.thumb.image = nil;
    CxLoadPanelImage(path, 260, ^(UIImage *img) { if ([c.representedPath isEqualToString:path]) c.thumb.image = img; });
    return c;
}
- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
    _selPath = _files[ip.item][@"path"];
    [_grid reloadData];
    [self updateInfo];
}
- (void)chooseTapped {
    NSDictionary *d = [self selectedItem]; if (!d) return;
    NSString *coverPath = d[@"path"];
    __weak CxCoversPage *ws = self; __weak CxSettingsViewController *wp = _panel;
    if (_panel.targetGame) {      // opened from a game's "Choose Cover": assign to that game and close
        CxPanelAssignCover(_panel, coverPath, _panel.targetGame, ^{ [wp dismissViewControllerAnimated:YES completion:nil]; });
        return;
    }
    CxGamePickerViewController *gp = [CxGamePickerViewController new];
    gp.onPick = ^(CxGame *g) {
        CxSettingsViewController *p = wp; if (!p) return;
        CxPanelAssignCover(p, coverPath, g, ^{ CxCoversPage *me = ws; if (me) { me->_selPath = nil; [me reloadContent]; } });
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:gp];
    CxApplyNavBarTheme(nav.navigationBar);
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    [_panel presentViewController:nav animated:YES completion:nil];
}
- (void)renameTapped {
    NSDictionary *d = [self selectedItem]; if (!d) return;
    NSString *path = d[@"path"], *ext = [d[@"file"] pathExtension];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Rename cover" message:@"A cover only shows for the game whose key matches its file name." preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.text = [d[@"file"] stringByDeletingPathExtension]; tf.clearButtonMode = UITextFieldViewModeWhileEditing; }];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    __weak CxCoversPage *ws = self; __weak CxSettingsViewController *wp = _panel;
    [a addAction:[UIAlertAction actionWithTitle:@"Rename" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        CxCoversPage *me = ws; CxSettingsViewController *p = wp; if (!me || !p) return;
        NSString *base = [a.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (!base.length || [base rangeOfString:@"/"].location != NSNotFound) { CxUIAlert(p, @"Invalid name", @"Please enter a file name without slashes."); return; }
        NSString *to = [[path.stringByDeletingLastPathComponent stringByAppendingPathComponent:base] stringByAppendingPathExtension:ext];
        if (![to isEqualToString:path] && [[NSFileManager defaultManager] fileExistsAtPath:to]) { CxUIAlert(p, @"Name in use", @"A file with that name already exists."); return; }
        NSError *err = nil;
        if (![to isEqualToString:path] && ![[NSFileManager defaultManager] moveItemAtPath:path toPath:to error:&err]) { CxUIAlert(p, @"Could not rename", err.localizedDescription); return; }
        CxCoversInvalidate(nil);
        me->_selPath = to; [me reloadContent];
    }]];
    [_panel presentViewController:a animated:YES completion:nil];
}
- (void)deleteTapped {
    NSDictionary *d = [self selectedItem]; if (!d) return;
    NSString *path = d[@"path"];
    __weak CxCoversPage *ws = self; __weak CxSettingsViewController *wp = _panel;
    CxUIConfirm(_panel, [NSString stringWithFormat:@"Delete “%@”?", d[@"file"]], @"The cover file will be deleted. This cannot be undone.", @"Delete File", YES, ^{
        CxCoversPage *me = ws; CxSettingsViewController *p = wp; if (!me || !p) return;
        NSError *err = nil;
        if (![[NSFileManager defaultManager] removeItemAtPath:path error:&err]) { CxUIAlert(p, @"Could not delete", err.localizedDescription); return; }
        CxCoversInvalidate(nil);
        me->_selPath = nil; [me reloadContent];
    });
}
@end

static UIView<CxPanelContent> *CxMakeCoversPage(CGSize size, CxSettingsViewController *panel) {
    return [[CxCoversPage alloc] initWithFrame:CGRectMake(0, 0, size.width, size.height) panel:panel];
}

void CxPresentCheatsPage(UIViewController *host, CxGame *game, void (^changed)(void)) {
    CxSettingsViewController *vc = [CxSettingsViewController new];
    vc.cheatGame = game; vc.cheatsChanged = changed;
    [host presentViewController:vc animated:YES completion:nil];
}

static UIViewController *CxMakeScreenPanel(void) {
    CxSettingsViewController *v = [CxSettingsViewController new];
    v.screenMode = YES;
    v.modalPresentationCapturesStatusBarAppearance = YES;
    return v;
}
void CxPresentScreenPage(UIViewController *host) {
    if (host) [host presentViewController:CxMakeScreenPanel() animated:YES completion:nil];
}
