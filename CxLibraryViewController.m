// CxLibraryViewController.m - Worker 1
#import "CxGameSettings.h"
#import "CxPlayerViewController.h"
#import "CxControlsView.h"
#import "CxLibraryViewController.h"
#import "Cathode.h"
#import "CxLibrary.h"
#import "CxCovers.h"
#import "CxSettingsViewController.h"
#import "CxCoverManagerViewController.h"
#import "CxMiniList.h"
#import "CxSearch.h"
#import "CxNav.h"

UIViewController *CxMakeLibraryVC(void) { return [[CxLibraryViewController alloc] initWithFolder:nil]; }

UINavigationController *CxMakeLibraryNavigation(void) {
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:[[CxLibraryViewController alloc] initWithFolder:nil]];
    CxApplyNavBarTheme(nav.navigationBar);
    return nav;
}

#pragma mark - Formatting

static NSString *CxFmtPlayed(NSTimeInterval t, NSDate *last) {
    if (t <= 0 && !last) return @"";
    long m = (long)(t / 60);
    if (m >= 60) { long h = m / 60; return h == 1 ? @"1 hour" : [NSString stringWithFormat:@"%ld hours", h]; }
    return m == 1 ? @"1 minute" : [NSString stringWithFormat:@"%ld minutes", m];
}
static NSString *CxFmtLast(NSDate *d) {
    if (!d) return @"Never";
    NSCalendar *cal = [NSCalendar currentCalendar];
    if ([cal isDateInToday:d]) return @"Today";
    if ([cal isDateInYesterday:d]) return @"Yesterday";
    static NSDateFormatter *f; static dispatch_once_t once;
    dispatch_once(&once, ^{ f = [NSDateFormatter new]; f.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"]; f.dateFormat = @"MM/dd/yy"; });
    return [f stringFromDate:d];
}
static NSString *CxFmtSize(unsigned long long b) {
    double mb = b / 1048576.0;
    if (mb >= 1024) return [NSString stringWithFormat:@"%.2f GB", mb / 1024.0];
    if (mb >= 1) return [NSString stringWithFormat:@"%.2f MB", mb];
    return [NSString stringWithFormat:@"%.0f KB", b / 1024.0];
}
static NSString *CxFlag(NSString *region) {
    if ([region isEqualToString:@"USA"]) return @"\U0001F1FA\U0001F1F8";
    if ([region isEqualToString:@"Europe"]) return @"\U0001F1EA\U0001F1FA";
    if ([region isEqualToString:@"Japan"]) return @"\U0001F1EF\U0001F1F5";
    if ([region isEqualToString:@"Korea"]) return @"\U0001F1F0\U0001F1F7";
    if ([region isEqualToString:@"Asia"]) return @"\U0001F30F";
    return @"";
}

#pragma mark - Columns

static NSArray<NSString *> *CxAllColumns(void) {
    return @[@"icon", @"serial", @"title", @"year", @"developer", @"publisher", @"genre", @"players", @"timePlayed", @"lastPlayed", @"size", @"region"];
}
static NSString *CxColumnTitle(NSString *c) {
    static NSDictionary *d; static dispatch_once_t once;
    dispatch_once(&once, ^{ d = @{@"icon":@"Icon", @"serial":@"Serial", @"title":@"Title", @"year":@"Year", @"developer":@"Developer",
        @"publisher":@"Publisher", @"genre":@"Genre", @"players":@"Players", @"timePlayed":@"Time Played", @"lastPlayed":@"Last Played",
        @"size":@"Size", @"region":@"Region"}; });
    return d[c] ?: c;
}
static CGFloat CxColumnBase(NSString *c) {
    static NSDictionary *d; static dispatch_once_t once;
    dispatch_once(&once, ^{ d = @{@"icon":@52, @"serial":@104, @"year":@58, @"developer":@150, @"publisher":@150, @"genre":@130,
        @"players":@66, @"timePlayed":@100, @"lastPlayed":@94, @"size":@92, @"region":@64}; });
    return [d[c] doubleValue];
}
static BOOL CxColumnCentered(NSString *c) { return [c isEqualToString:@"icon"] || [c isEqualToString:@"region"]; }

static NSComparisonResult CxCmpNum(double a, double b) { return a < b ? NSOrderedAscending : (a > b ? NSOrderedDescending : NSOrderedSame); }
static NSComparisonResult CxCmpStr(NSString *a, NSString *b) { return [(a ?: @"") localizedCaseInsensitiveCompare:(b ?: @"")]; }
static NSComparisonResult CxCmpGames(CxGame *a, CxGame *b, NSString *col) {
    if ([col isEqualToString:@"serial"]) return CxCmpStr(a.serial, b.serial);
    if ([col isEqualToString:@"year"]) return CxCmpNum(a.year, b.year);
    if ([col isEqualToString:@"developer"]) return CxCmpStr(a.developer, b.developer);
    if ([col isEqualToString:@"publisher"]) return CxCmpStr(a.publisher, b.publisher);
    if ([col isEqualToString:@"genre"]) return CxCmpStr(a.genre, b.genre);
    if ([col isEqualToString:@"players"]) return CxCmpNum(a.players, b.players);
    if ([col isEqualToString:@"timePlayed"]) return CxCmpNum(a.timePlayed, b.timePlayed);
    if ([col isEqualToString:@"lastPlayed"]) return CxCmpNum(a.lastPlayed ? [a.lastPlayed timeIntervalSince1970] : 0, b.lastPlayed ? [b.lastPlayed timeIntervalSince1970] : 0);
    if ([col isEqualToString:@"size"]) return CxCmpNum((double)a.size, (double)b.size);
    if ([col isEqualToString:@"region"]) return CxCmpStr(a.region, b.region);
    return CxCmpStr(a.displayName, b.displayName);     // title, icon
}

#pragma mark - Item

@interface CxItem : NSObject
@property (nonatomic) BOOL isFolder;
@property (nonatomic, copy) NSString *name, *path;
@property (nonatomic, strong) CxGame *game;
@end
@implementation CxItem
@end

#pragma mark - List cell

@interface CxListCell : UITableViewCell
@property (nonatomic, copy) NSArray<NSString *> *columns;
@property (nonatomic, copy) NSArray<NSNumber *> *widths;
- (void)setText:(NSString *)t forColumn:(NSString *)c;
- (void)setIcon:(UIImage *)img tint:(UIColor *)tint;
- (void)applyText:(UIColor *)text titleColor:(UIColor *)titleColor;   // theme colours; titleColor = accent for the last played game
@end

@implementation CxListCell {
    NSMutableDictionary<NSString *, UIView *> *_v;
}
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)rid {
    if ((self = [super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:rid])) {
        _v = [NSMutableDictionary dictionary];
        self.selectionStyle = UITableViewCellSelectionStyleDefault;
        UIView *sel = [UIView new]; sel.backgroundColor = CxSelectionColor();
        self.selectedBackgroundView = sel;
        for (NSString *c in CxAllColumns()) {
            UIView *v;
            if ([c isEqualToString:@"icon"]) {
                UIImageView *iv = [UIImageView new]; iv.contentMode = UIViewContentModeScaleAspectFit; v = iv;
            } else {
                UILabel *l = [UILabel new];
                l.font = [c isEqualToString:@"region"] ? [UIFont systemFontOfSize:22] : [UIFont systemFontOfSize:15];
                l.lineBreakMode = NSLineBreakByTruncatingTail;
                l.textAlignment = CxColumnCentered(c) ? NSTextAlignmentCenter : NSTextAlignmentLeft;
                v = l;
            }
            v.hidden = YES;
            [self.contentView addSubview:v];
            _v[c] = v;
        }
    }
    return self;
}
- (void)setText:(NSString *)t forColumn:(NSString *)c { ((UILabel *)_v[c]).text = t; }
- (void)setIcon:(UIImage *)img tint:(UIColor *)tint {
    UIImageView *iv = (UIImageView *)_v[@"icon"];
    iv.image = img; iv.tintColor = tint;
}
- (void)applyText:(UIColor *)text titleColor:(UIColor *)titleColor {
    for (NSString *c in _v) {
        if ([c isEqualToString:@"icon"]) continue;
        ((UILabel *)_v[c]).textColor = [c isEqualToString:@"title"] ? titleColor : text;
    }
    ((UILabel *)_v[@"title"]).font = (titleColor != text) ? [UIFont boldSystemFontOfSize:15] : [UIFont systemFontOfSize:15];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    for (UIView *v in _v.allValues) v.hidden = YES;
    CGFloat x = 0, h = self.contentView.bounds.size.height;
    for (NSUInteger i = 0; i < _columns.count && i < _widths.count; i++) {
        NSString *c = _columns[i];
        CGFloat w = [_widths[i] doubleValue];
        UIView *v = _v[c];
        if (!v) { x += w; continue; }
        v.hidden = NO;
        if ([c isEqualToString:@"icon"]) v.frame = CGRectMake(x + 10, 5, w - 20, h - 10);
        else v.frame = CGRectMake(x + 6, 0, w - 8, h);
        x += w;
    }
}
@end

#pragma mark - Grid cell

@interface CxGridCell : UICollectionViewCell
@property (nonatomic, strong) UIImageView *cover;
@property (nonatomic, strong) UILabel *caption;
- (void)setMarker:(int)marker;       // 0 none, 1 highlighted (card shows it), 2 last played, 3 suspended
@end
@implementation CxGridCell {
    UILabel *_badge;
}
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        _cover = [UIImageView new];
        _cover.contentMode = UIViewContentModeScaleAspectFit;
        [self.contentView addSubview:_cover];
        _caption = [UILabel new];
        _caption.font = [UIFont systemFontOfSize:11];
        _caption.textAlignment = NSTextAlignmentCenter;
        _caption.numberOfLines = 2;
        [self.contentView addSubview:_caption];
        _badge = [UILabel new];
        _badge.text = @"Suspended"; _badge.font = [UIFont boldSystemFontOfSize:11]; _badge.textColor = [UIColor whiteColor];
        _badge.textAlignment = NSTextAlignmentCenter; _badge.backgroundColor = CxSelectionColor();
        _badge.layer.cornerRadius = 8; _badge.clipsToBounds = YES; _badge.hidden = YES;
        [self.contentView addSubview:_badge];
    }
    return self;
}
- (void)setMarker:(int)marker {
    _badge.hidden = (marker != 3);
    _badge.backgroundColor = CxSelectionColor();
    _cover.layer.borderWidth = marker == 0 ? 0 : (marker >= 2 ? 3 : 2);
    _cover.layer.borderColor = (marker == 3 ? CxSelectionColor() : (marker == 2 ? CxAccentColor() : CxTextColor())).CGColor;
    _cover.backgroundColor = CxIsLight() ? [UIColor colorWithWhite:0.88 alpha:1] : [UIColor colorWithWhite:0.12 alpha:1];
    _caption.textColor = marker == 3 ? CxSelectionColor() : (marker == 2 ? CxAccentColor() : CxTextColor());
    _caption.font = marker >= 2 ? [UIFont boldSystemFontOfSize:11] : [UIFont systemFontOfSize:11];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width;
    _cover.frame = CGRectMake(0, 0, w, w);
    _badge.frame = CGRectMake(8, w - 26, w - 16, 18);
    _caption.frame = CGRectMake(0, w + 3, w, self.contentView.bounds.size.height - w - 3);
}
- (void)setHighlighted:(BOOL)h { [super setHighlighted:h]; self.contentView.alpha = h ? 0.6 : 1.0; }
@end

#pragma mark - Pill button (visibly reacts to presses)

@interface CxPillButton : UIButton
@property (nonatomic, strong) UIColor *baseColor;
@end
@implementation CxPillButton
- (void)setHighlighted:(BOOL)h {
    [super setHighlighted:h];
    self.alpha = self.enabled ? (h ? 0.55 : 1.0) : 0.4;
    self.transform = h ? CGAffineTransformMakeScale(0.94, 0.94) : CGAffineTransformIdentity;
}
- (void)setEnabled:(BOOL)e {
    [super setEnabled:e];
    self.alpha = e ? 1.0 : 0.4;
}
@end

#pragma mark - Header card (grid view, v0.4 look)

@interface CxCardView : UICollectionReusableView
@property (nonatomic, copy) void (^onFresh)(void);
@property (nonatomic, copy) void (^onResume)(void);
- (void)setGame:(CxGame *)g resumeTitle:(NSString *)title canResume:(BOOL)can;
@end
@implementation CxCardView {
    UIView *_card; UIImageView *_cover; UILabel *_title, *_time, *_last; CxPillButton *_fresh, *_resume;
}
- (CxPillButton *)pill:(NSString *)t color:(UIColor *)c action:(SEL)a {
    CxPillButton *b = [CxPillButton buttonWithType:UIButtonTypeCustom];
    [b setTitle:t forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:17];
    b.backgroundColor = c; b.baseColor = c; b.layer.cornerRadius = 17;
    [b addTarget:self action:a forControlEvents:UIControlEventTouchUpInside];
    return b;
}
- (UILabel *)label:(CGFloat)size bold:(BOOL)bold {
    UILabel *l = [UILabel new];
    l.font = bold ? [UIFont boldSystemFontOfSize:size] : [UIFont systemFontOfSize:size];
    return l;
}
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        _card = [UIView new];
        _card.layer.cornerRadius = 12; _card.clipsToBounds = YES;
        [self addSubview:_card];
        _cover = [UIImageView new]; _cover.contentMode = UIViewContentModeScaleAspectFit;
        [_card addSubview:_cover];
        _title = [self label:20 bold:NO]; _time = [self label:16 bold:YES]; _last = [self label:16 bold:YES];
        [_card addSubview:_title]; [_card addSubview:_time]; [_card addSubview:_last];
        _fresh = [self pill:@"Fresh Boot" color:CxFreshBootColor() action:@selector(freshTap)];
        _resume = [self pill:@"Resume State" color:CxResumeColor() action:@selector(resumeTap)];
        [_card addSubview:_fresh]; [_card addSubview:_resume];
    }
    return self;
}
- (void)freshTap { if (_onFresh) _onFresh(); }
- (void)resumeTap { if (_onResume) _onResume(); }
- (void)setGame:(CxGame *)g resumeTitle:(NSString *)title canResume:(BOOL)can {
    self.backgroundColor = CxBackColor();
    _card.backgroundColor = CxCellColor();
    _cover.backgroundColor = CxAltRowColor();
    for (UILabel *l in @[_title, _time, _last]) l.textColor = CxTextColor();
    _title.text = g.displayName;
    NSString *t = CxFmtPlayed(g.timePlayed, g.lastPlayed);
    _time.text = [NSString stringWithFormat:@"Time Played: %@", t.length ? t : @"-"];
    _last.text = [NSString stringWithFormat:@"Last Played: %@", CxFmtLast(g.lastPlayed)];
    UIImage *cv = CxCoverForGame(g);
    _cover.image = cv ?: CxLibraryIcon(@"disc", 52);
    _cover.contentMode = cv ? UIViewContentModeScaleAspectFit : UIViewContentModeCenter;
    _cover.tintColor = CxSecondaryTextColor();
    [_resume setTitle:title forState:UIControlStateNormal];
    _resume.enabled = can;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _card.frame = CGRectInset(self.bounds, 12, 8);
    CGFloat h = _card.bounds.size.height, w = _card.bounds.size.width;
    _cover.frame = CGRectMake(0, 0, h, h);
    CGFloat x = h + 16;
    _title.frame = CGRectMake(x, 18, w - x - 340, 28);
    _time.frame = CGRectMake(x, 54, w - x - 340, 22);
    _last.frame = CGRectMake(x, 82, w - x - 340, 22);
    _resume.frame = CGRectMake(w - 160, (h - 34) / 2, 148, 34);
    _fresh.frame = CGRectMake(w - 160 - 12 - 140, (h - 34) / 2, 140, 34);
    if (CxIsPhone()) {                  // cover on the left, text beside it, the two buttons underneath
        CGFloat cw = 92, tx = cw + 10, bw = floor((w - tx - 18) / 2);
        _cover.frame = CGRectMake(0, 0, cw, h);
        _title.frame = CGRectMake(tx, 8, w - tx - 8, 24);
        _time.frame = CGRectMake(tx, 34, w - tx - 8, 18);
        _last.frame = CGRectMake(tx, 54, w - tx - 8, 18);
        _fresh.frame = CGRectMake(tx, h - 42, bw, 32);
        _resume.frame = CGRectMake(tx + bw + 8, h - 42, bw, 32);
        for (UIButton *b in @[ _fresh, _resume ]) { b.titleLabel.adjustsFontSizeToFitWidth = YES; b.titleLabel.font = [UIFont systemFontOfSize:14]; }
    }
}
@end

#pragma mark - Launch prompt (Resume State / Resume Game, Fresh Boot)

@interface CxLaunchPrompt : UIViewController
@property (nonatomic, copy) NSString *gameName, *resumeTitle;
@property (nonatomic, copy) void (^onResume)(void);
@property (nonatomic, copy) void (^onFresh)(void);
@end
@implementation CxLaunchPrompt {
    UIView *_panel;
}
- (instancetype)initWithNibName:(NSString *)n bundle:(NSBundle *)b {
    if ((self = [super initWithNibName:n bundle:b])) {
        self.modalPresentationStyle = UIModalPresentationOverFullScreen;
        self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    }
    return self;
}
- (CxPillButton *)pill:(NSString *)t color:(UIColor *)c action:(SEL)a y:(CGFloat)y {
    CxPillButton *b = [CxPillButton buttonWithType:UIButtonTypeCustom];
    [b setTitle:t forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:18];
    b.backgroundColor = c; b.baseColor = c; b.layer.cornerRadius = 22;
    b.frame = CGRectMake(24, y, 312, 44);
    [b addTarget:self action:a forControlEvents:UIControlEventTouchUpInside];
    [_panel addSubview:b];
    return b;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.5];
    UIButton *dim = [UIButton buttonWithType:UIButtonTypeCustom];
    dim.frame = self.view.bounds; dim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [dim addTarget:self action:@selector(cancel) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:dim];

    CGSize sz = self.view.bounds.size;
    _panel = [[UIView alloc] initWithFrame:CGRectMake(floor((sz.width - 360) / 2), floor((sz.height - 250) / 2), 360, 250)];
    if (CxIsPhone() && sz.width < 376) _panel.transform = CGAffineTransformMakeScale((sz.width - 16) / 360, (sz.width - 16) / 360);
    _panel.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    _panel.backgroundColor = CxCellColor();
    _panel.layer.cornerRadius = 14; _panel.clipsToBounds = YES;
    [self.view addSubview:_panel];

    UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(20, 16, 320, 52)];
    t.text = self.gameName; t.numberOfLines = 2; t.textAlignment = NSTextAlignmentCenter;
    t.font = [UIFont boldSystemFontOfSize:18]; t.textColor = CxTextColor();
    [_panel addSubview:t];
    [self pill:self.resumeTitle ?: @"Resume State" color:CxResumeColor() action:@selector(resumeTap) y:80];
    [self pill:@"Fresh Boot" color:CxFreshBootColor() action:@selector(freshTap) y:134];
    UIButton *c = [UIButton buttonWithType:UIButtonTypeCustom];
    c.frame = CGRectMake(24, 192, 312, 44);
    [c setTitle:@"Cancel" forState:UIControlStateNormal];
    [c setTitleColor:CxTextColor() forState:UIControlStateNormal];
    c.titleLabel.font = [UIFont systemFontOfSize:17];
    [c addTarget:self action:@selector(cancel) forControlEvents:UIControlEventTouchUpInside];
    [_panel addSubview:c];
}
- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)resumeTap { void (^cb)(void) = self.onResume; [self dismissViewControllerAnimated:YES completion:^{ if (cb) cb(); }]; }
- (void)freshTap { void (^cb)(void) = self.onFresh; [self dismissViewControllerAnimated:YES completion:^{ if (cb) cb(); }]; }
@end

void CxPresentLaunchPrompt(UIViewController *from, CxGame *g, NSString *resumeTitle, void (^onResume)(void), void (^onFresh)(void)) {
    CxLaunchPrompt *p = [CxLaunchPrompt new];
    p.gameName = g.displayName; p.resumeTitle = resumeTitle; p.onResume = onResume; p.onFresh = onFresh;
    [from presentViewController:p animated:YES completion:nil];
}

#pragma mark - Library view controller

static NSString *const kCell = @"cell", *const kGrid = @"grid", *const kCard = @"card";

@interface CxLibraryViewController () <UITableViewDataSource, UITableViewDelegate, UICollectionViewDataSource,
                                       UICollectionViewDelegateFlowLayout>
@end

@implementation CxLibraryViewController {
    NSString *_folder;
    NSArray<CxItem *> *_items;
    NSArray<NSString *> *_columns;
    NSArray<NSNumber *> *_widths;
    CGFloat _lastWidth;
    UITableView *_table;
    UIView *_headerRow;
    UICollectionView *_grid;
    UIRefreshControl *_tableRefresh, *_gridRefresh;
    UILabel *_empty;
    CxSearch *_search;
    BOOL _showCard, _coverDirty;
    NSString *_searchText;
    NSString *_selectedKey;                // game tapped in grid view; drives the header card
    CxGame *_cardGame;
    CxMiniListViewController *_mini;       // the mini view (CxPrefViewMode == mini), embedded as a child
}

- (instancetype)initWithFolder:(NSString *)f {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _folder = f.length ? [f copy] : CxRoot();
    }
    return self;
}

- (BOOL)isRoot { return [_folder isEqualToString:CxRoot()]; }
// CxPrefViewMode: list | grid | mini. Folders (non-root) cannot be mini, so they show a list.
- (NSString *)viewMode {
    NSString *m = CxString(CxPrefViewMode);
    if ([m isEqualToString:@"grid"]) return @"grid";
    if ([m isEqualToString:@"mini"] && [self isRoot]) return @"mini";
    return @"list";
}
- (BOOL)isList { return [[self viewMode] isEqualToString:@"list"]; }
- (BOOL)isGrid { return [[self viewMode] isEqualToString:@"grid"]; }
- (BOOL)isMiniMode { return [[self viewMode] isEqualToString:@"mini"]; }
- (UIStatusBarStyle)preferredStatusBarStyle { return CxIsLight() ? UIStatusBarStyleDefault : UIStatusBarStyleLightContent; }

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }

#pragma mark Lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(playRequested:) name:CxPlayGameNotification object:nil];
    self.edgesForExtendedLayout = UIRectEdgeNone;
    self.title = [self isRoot] ? @"Cathode" : [_folder lastPathComponent];

    _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _table.dataSource = self; _table.delegate = self;
    _table.separatorStyle = UITableViewCellSeparatorStyleNone;
    _table.rowHeight = 40;
    [_table registerClass:[CxListCell class] forCellReuseIdentifier:kCell];
    [self.view addSubview:_table];

    _headerRow = [UIView new];
    [self.view addSubview:_headerRow];

    UICollectionViewFlowLayout *lay = [UICollectionViewFlowLayout new];
    lay.minimumInteritemSpacing = 10; lay.minimumLineSpacing = 12;
    lay.sectionInset = UIEdgeInsetsMake(10, 12, 14, 12);
    if ([lay respondsToSelector:@selector(setSectionHeadersPinToVisibleBounds:)]) lay.sectionHeadersPinToVisibleBounds = YES;
    _grid = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:lay];
    _grid.dataSource = self; _grid.delegate = self;
    _grid.alwaysBounceVertical = YES;
    [_grid registerClass:[CxGridCell class] forCellWithReuseIdentifier:kGrid];
    [_grid registerClass:[CxCardView class] forSupplementaryViewOfKind:UICollectionElementKindSectionHeader withReuseIdentifier:kCard];
    [self.view addSubview:_grid];
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longPress:)];
    lp.minimumPressDuration = 0.5;
    [_grid addGestureRecognizer:lp];

    _tableRefresh = [UIRefreshControl new]; _gridRefresh = [UIRefreshControl new];
    for (UIRefreshControl *r in @[_tableRefresh, _gridRefresh])
        [r addTarget:self action:@selector(pullRefresh) forControlEvents:UIControlEventValueChanged];
    // UIScrollView.refreshControl only exists on iOS 10+; on iOS 9 the control is added as a subview.
    if ([_table respondsToSelector:@selector(setRefreshControl:)]) {
        [_table performSelector:@selector(setRefreshControl:) withObject:_tableRefresh];
        [_grid performSelector:@selector(setRefreshControl:) withObject:_gridRefresh];
    }
    else { [_table addSubview:_tableRefresh]; [_grid addSubview:_gridRefresh]; }

    _empty = [UILabel new];
    _empty.numberOfLines = 0; _empty.textAlignment = NSTextAlignmentCenter; _empty.font = [UIFont systemFontOfSize:17];
    [self.view addSubview:_empty];

    _search = [[CxSearch alloc] initWithHost:self];
    _search.placeholder = @"Search name or serial";
    __weak typeof(self) ws = self;
    _search.onChange = ^(NSString *q) { [ws searchChanged:q]; };

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(libraryChanged:) name:CxLibraryDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(endRefresh) name:CxLibraryScanDidFinishNotification object:nil];
    [nc addObserver:self selector:@selector(prefsChanged:) name:CxPrefsDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(coverUpdated:) name:CxCoverDidUpdateNotification object:nil];
    [nc addObserver:self selector:@selector(sessionChanged) name:CxSessionDidChangeNotification object:nil];
    if ([self isRoot]) [nc addObserver:self selector:@selector(appActive) name:UIApplicationDidBecomeActiveNotification object:nil];

    [self applyTheme];
    [self applyNavItems];
    [self applyMiniMode];
    [self rebuild];
    if ([self isRoot]) [[CxLibrary shared] rescan];     // cache is already on screen; this only looks at new/changed files
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:[self isMiniMode] animated:NO];
    [self applyTheme];
    [self applyNavItems];
    [self applyMiniMode];
    [self rebuild];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [_search collapse];       // never leave the search overlay behind when another screen takes over
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b = self.view.bounds;
    BOOL mini = (_mini != nil);
    BOOL list = [self isList];
    _headerRow.frame = CGRectMake(0, 0, b.size.width, 30);
    _table.frame = CGRectMake(0, 30, b.size.width, b.size.height - 30);
    _grid.frame = b;
    _empty.frame = CGRectMake(60, 120, b.size.width - 120, 160);
    _headerRow.hidden = mini || !list; _table.hidden = mini || !list; _grid.hidden = mini || list;
    if (mini) { _empty.hidden = YES; _mini.view.frame = b; }
    if (fabs(b.size.width - _lastWidth) > 0.5) {
        _lastWidth = b.size.width;
        [self recomputeColumns];
        [_grid.collectionViewLayout invalidateLayout];
        [_table reloadData];
    }
}

#pragma mark Theme

- (void)applyTheme {
    if (!self.isViewLoaded) return;
    self.view.backgroundColor = CxBackColor();
    _table.backgroundColor = CxBackColor();
    _grid.backgroundColor = CxBackColor();
    _headerRow.backgroundColor = CxHeaderColor();
    _empty.textColor = CxSecondaryTextColor();
    _tableRefresh.tintColor = CxTextColor(); _gridRefresh.tintColor = CxTextColor();
    CxApplyNavBarTheme(self.navigationController.navigationBar);
    [self setNeedsStatusBarAppearanceUpdate];
}

#pragma mark Mini view (CxPrefViewMode == mini)

- (void)applyMiniMode {
    if (!self.isViewLoaded) return;
    BOOL want = [self isMiniMode];
    if (want && !_mini) {
        [_search collapse];
        CxMiniListViewController *m = [CxMiniListViewController new];
        m.libraryMode = YES;
        __weak typeof(self) ws = self;
        m.resumePresenter = self;
        m.onPick = ^(CxGame *g) { [ws launchGame:g]; };
        m.onViewButton = ^{ [ws cycleView]; };
        [self addChildViewController:m];
        m.view.frame = self.view.bounds;
        m.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self.view addSubview:m.view];
        [m didMoveToParentViewController:self];
        _mini = m;
        [m slideIn];
        [self.navigationController setNavigationBarHidden:YES animated:NO];     // the panel has its own bar
    } else if (!want && _mini) {
        [_mini willMoveToParentViewController:nil];
        [_mini.view removeFromSuperview];
        [_mini removeFromParentViewController];
        _mini = nil;
        [self.navigationController setNavigationBarHidden:NO animated:NO];
        [self applyNavItems];
    }
    [self.view setNeedsLayout];
}

#pragma mark Nav bar

// Gear on the left; on the right, left to right: search, then the one view button (list -> grid -> mini -> list).
// Search never touches these items: its overlay covers the bar, so the title and buttons cannot go missing.
- (void)applyNavItems {
    if (!self.isViewLoaded) return;
    UINavigationItem *ni = self.navigationItem;
    ni.titleView = nil;
    ni.title = [self isRoot] ? @"Cathode" : [_folder lastPathComponent];
    ni.hidesBackButton = NO;
    UIBarButtonItem *gear = [[UIBarButtonItem alloc] initWithImage:CxLibraryIcon(@"gear", 26) style:UIBarButtonItemStylePlain target:self action:@selector(openSettings)];
    NSString *mode = [self viewMode];
    NSString *nextIcon = [mode isEqualToString:@"list"] ? @"grid" : ([mode isEqualToString:@"grid"] ? @"mini" : @"list");
    UIBarButtonItem *toggle = [[UIBarButtonItem alloc] initWithImage:CxLibraryIcon(nextIcon, 26) style:UIBarButtonItemStylePlain target:self action:@selector(cycleView)];
    ni.leftBarButtonItems = @[gear];
    ni.leftItemsSupplementBackButton = ![self isRoot];       // keep the back button inside folders
    ni.rightBarButtonItems = @[toggle, [_search barButtonItem]];      // first = rightmost
}

- (void)cycleView {
    NSString *mode = [self viewMode];
    if (![self isRoot]) { CxSet(CxPrefViewMode, [mode isEqualToString:@"list"] ? @"grid" : @"list"); return; }
    CxSet(CxPrefViewMode, [mode isEqualToString:@"list"] ? @"grid" : ([mode isEqualToString:@"grid"] ? @"mini" : @"list"));
}

- (void)openSettings {
    [_search collapse];
    [self presentViewController:CxMakeSettingsVC() animated:YES completion:nil];      // a floating panel: always modal
}

- (void)searchChanged:(NSString *)q { _searchText = q; [self rebuild]; }

#pragma mark Notifications

- (void)appActive { [[CxLibrary shared] rescan]; }

- (void)pullRefresh {
    CxCoversRetryFailed();
    [[CxLibrary shared] rescanForced];          // the person asked: redraw even if no game changed (new empty folders...)
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self endRefresh]; });
}
- (void)endRefresh { [_tableRefresh endRefreshing]; [_gridRefresh endRefreshing]; }

- (void)libraryChanged:(NSNotification *)n { [self rebuild]; }
- (void)sessionChanged { [self rebuild]; }

- (void)prefsChanged:(NSNotification *)n {
    static NSSet *keys; static dispatch_once_t once;
    dispatch_once(&once, ^{ keys = [NSSet setWithObjects:CxPrefViewMode, CxPrefSortColumn, CxPrefSortAscending, CxPrefListColumns,
                                    CxPrefRememberLast, CxPrefAutoSave, CxPrefLastGameKey, CxPrefTrackPlayTime,
                                    CxPrefTheme, CxPrefGridTopBar, nil]; });
    if ([n.object isKindOfClass:[NSString class]] && ![keys containsObject:n.object]) return;
    [self applyTheme];
    [self applyMiniMode];
    [self applyNavItems];
    [self recomputeColumns];
    [self rebuild];
    [self.view setNeedsLayout];
}

- (void)coverUpdated:(NSNotification *)n {
    if (_coverDirty) return;
    _coverDirty = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self->_coverDirty = NO;
        [self refreshVisible];
    });
}

- (void)refreshVisible {
    if (!self.isViewLoaded) return;
    for (UITableViewCell *c in _table.visibleCells) {
        NSIndexPath *ip = [_table indexPathForCell:c];
        if (ip && ip.row < (NSInteger)_items.count) [self configureListCell:(CxListCell *)c row:ip.row];
    }
    for (UICollectionViewCell *c in _grid.visibleCells) {
        NSIndexPath *ip = [_grid indexPathForCell:c];
        if (ip && ip.item < (NSInteger)_items.count) [self configureGridCell:(CxGridCell *)c item:_items[ip.item]];
    }
    NSArray *hv = [_grid visibleSupplementaryViewsOfKind:UICollectionElementKindSectionHeader];
    for (CxCardView *v in hv) [self configureCard:v];
}

#pragma mark Data

- (void)recomputeColumns {
    NSMutableArray *cols = [NSMutableArray array];
    id raw = CxObject(CxPrefListColumns);
    NSSet *allowed = [NSSet setWithArray:CxAllColumns()];
    if ([raw isKindOfClass:[NSArray class]])
        for (id c in raw) if ([c isKindOfClass:[NSString class]] && [allowed containsObject:c] && ![cols containsObject:c]) [cols addObject:c];
    if (![cols containsObject:@"title"]) [cols addObject:@"title"];
    CGFloat total = self.isViewLoaded ? self.view.bounds.size.width : 1024;
    if (total < 100) total = 1024;
    if (CxIsPhone()) {                  // only as many columns as leave the title readable, in the chosen order
        CGFloat used = 170;
        for (NSString *c in [cols copy]) {
            if ([c isEqualToString:@"title"]) continue;
            if (used + CxColumnBase(c) > total) [cols removeObject:c]; else used += CxColumnBase(c);
        }
    }
    _columns = cols;
    CGFloat fixed = 0;
    for (NSString *c in cols) fixed += CxColumnBase(c);
    CGFloat titleW = total - fixed, scale = 1;
    if (titleW < 170) { titleW = 170; scale = (total - 170) / MAX(fixed, 1); }
    NSMutableArray *w = [NSMutableArray array];
    for (NSString *c in cols) [w addObject:@([c isEqualToString:@"title"] ? titleW : floor(CxColumnBase(c) * scale))];
    _widths = w;
    [self rebuildHeaderRow];
}

- (void)rebuildHeaderRow {
    for (UIView *v in [_headerRow.subviews copy]) [v removeFromSuperview];
    NSString *sortCol = CxString(CxPrefSortColumn) ?: @"title";
    BOOL asc = CxBool(CxPrefSortAscending);
    CGFloat x = 0;
    for (NSUInteger i = 0; i < _columns.count; i++) {
        NSString *c = _columns[i];
        CGFloat w = [_widths[i] doubleValue];
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.frame = CGRectMake(x, 0, w, 30);
        b.tag = (NSInteger)i;
        NSString *t = CxColumnTitle(c);
        if ([c isEqualToString:sortCol]) t = [t stringByAppendingString:asc ? @" \u25B2" : @" \u25BC"];
        [b setTitle:t forState:UIControlStateNormal];
        [b setTitleColor:CxTextColor() forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:14];
        b.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        b.contentHorizontalAlignment = CxColumnCentered(c) ? UIControlContentHorizontalAlignmentCenter : UIControlContentHorizontalAlignmentLeft;
        b.contentEdgeInsets = UIEdgeInsetsMake(0, CxColumnCentered(c) ? 0 : 6, 0, 2);
        [b addTarget:self action:@selector(headerTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_headerRow addSubview:b];
        UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(x + w - 1, 4, 1, 22)];
        sep.backgroundColor = CxLineColor();
        [_headerRow addSubview:sep];
        x += w;
    }
}

- (void)headerTapped:(UIButton *)b {
    NSString *c = _columns[(NSUInteger)b.tag];
    if ([c isEqualToString:(CxString(CxPrefSortColumn) ?: @"title")]) {
        CxSet(CxPrefSortAscending, @(!CxBool(CxPrefSortAscending)));
    } else {
        CxSet(CxPrefSortColumn, c);
        CxSet(CxPrefSortAscending, @YES);
    }
}

// The header card shows the HIGHLIGHTED game: the one tapped in grid view, else the suspended game, else the last played game.
- (void)updateCard {
    CxGame *g = nil;
    BOOL searching = [[_searchText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] length] > 0;
    if ([self isGrid] && !searching) {
        CxLibrary *lib = [CxLibrary shared];
        g = _selectedKey ? [lib gameForKey:_selectedKey] : nil;
        if (!g) { CxGame *s = CxSuspendedGame(); g = s ? [lib gameForKey:s.key] : nil; }
        if (!g) g = [lib lastPlayedGame];
    }
    _cardGame = g;
    _showCard = (g != nil) && CxBool(CxPrefGridTopBar);
}

- (void)rebuild {
    if (!self.isViewLoaded) return;
    if (!_columns) [self recomputeColumns]; else [self rebuildHeaderRow];
    CxLibrary *lib = [CxLibrary shared];
    NSString *q = [[_searchText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
    NSString *sortCol = CxString(CxPrefSortColumn) ?: @"title";
    BOOL asc = CxBool(CxPrefSortAscending);

    NSMutableArray<CxGame *> *games = [NSMutableArray array];
    NSMutableArray<CxItem *> *items = [NSMutableArray array];
    if (q.length) {
        for (CxGame *g in lib.games)
            if ([[g.displayName lowercaseString] rangeOfString:q].location != NSNotFound ||
                [[g.serial lowercaseString] rangeOfString:q].location != NSNotFound ||
                [[g.key lowercaseString] rangeOfString:q].location != NSNotFound) [games addObject:g];
    } else {
        NSFileManager *fm = [NSFileManager defaultManager];
        NSArray *names = [[fm contentsOfDirectoryAtPath:_folder error:nil] sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
        for (NSString *n in names) {
            if ([n hasPrefix:@"."]) continue;
            if ([self isRoot] && CxIsReservedFolderName(n)) continue;
            NSString *full = [_folder stringByAppendingPathComponent:n];
            BOOL isDir = NO;
            if (![fm fileExistsAtPath:full isDirectory:&isDir] || !isDir) continue;
            CxItem *it = [CxItem new]; it.isFolder = YES; it.name = n; it.path = full;
            [items addObject:it];
        }
        for (CxGame *g in lib.games)
            if ([[g.path stringByDeletingLastPathComponent] isEqualToString:_folder]) [games addObject:g];
    }
    [games sortUsingComparator:^NSComparisonResult(CxGame *a, CxGame *b) {
        NSComparisonResult r = CxCmpGames(a, b, sortCol);
        if (r == NSOrderedSame) return [a.displayName localizedCaseInsensitiveCompare:b.displayName];
        return asc ? r : (NSComparisonResult)(-r);
    }];
    for (CxGame *g in games) { CxItem *it = [CxItem new]; it.game = g; it.name = g.displayName; it.path = g.path; [items addObject:it]; }
    _items = items;

    [self updateCard];
    _empty.hidden = (items.count > 0) || (_mini != nil);
    _empty.text = q.length ? @"No matches." : @"No games here yet.\nCopy .cue / .chd / .iso files into the app's Documents folder, then pull down to refresh.";
    [_table reloadData];
    [_grid.collectionViewLayout invalidateLayout];
    [_grid reloadData];
}

- (BOOL)isSuspended:(CxGame *)g {
    CxGame *s = CxSuspendedGame();
    return s && g && [s.key isEqualToString:g.key];
}
// Resume Game = the suspended session of this very game; Resume State = its newest auto state.
- (NSString *)resumeTitleFor:(CxGame *)g { return [self isSuspended:g] ? @"Resume Game" : @"Resume State"; }
- (BOOL)canResume:(CxGame *)g {
    return [self isSuspended:g] || (CxBool(CxPrefAutoSave) && [CxStates latestAutoStateForKey:g.key] != nil);
}

- (BOOL)isLastPlayed:(CxGame *)g {
    CxGame *last = [[CxLibrary shared] lastPlayedGame];
    return last && [last.key isEqualToString:g.key];
}

#pragma mark List

- (NSString *)textForColumn:(NSString *)c game:(CxGame *)g {
    if ([c isEqualToString:@"serial"]) return g.serial ?: @"";
    if ([c isEqualToString:@"title"]) return g.displayName ?: @"";
    if ([c isEqualToString:@"year"]) return g.year > 0 ? [NSString stringWithFormat:@"%ld", (long)g.year] : @"";
    if ([c isEqualToString:@"developer"]) return g.developer ?: @"";
    if ([c isEqualToString:@"publisher"]) return g.publisher ?: @"";
    if ([c isEqualToString:@"genre"]) return g.genre ?: @"";
    if ([c isEqualToString:@"players"]) return g.players > 0 ? [NSString stringWithFormat:@"%ld", (long)g.players] : @"";
    if ([c isEqualToString:@"timePlayed"]) return CxFmtPlayed(g.timePlayed, g.lastPlayed);
    if ([c isEqualToString:@"lastPlayed"]) return CxFmtLast(g.lastPlayed);
    if ([c isEqualToString:@"size"]) return CxFmtSize(g.size);
    if ([c isEqualToString:@"region"]) return CxFlag(g.region);
    return @"";
}

- (void)configureListCell:(CxListCell *)cell row:(NSInteger)row {
    CxItem *it = _items[row];
    cell.columns = _columns; cell.widths = _widths;
    BOOL sus = !it.isFolder && [self isSuspended:it.game];            // the suspended game is marked blue, like the mini list
    cell.backgroundColor = sus ? CxSelectionColor() : ((row % 2) ? CxAltRowColor() : CxCellColor());
    UIColor *text = sus ? [UIColor whiteColor] : CxTextColor();
    [cell applyText:text titleColor:(!sus && !it.isFolder && [self isLastPlayed:it.game]) ? CxAccentColor() : text];
    for (NSString *c in _columns) {
        if ([c isEqualToString:@"icon"]) {
            if (it.isFolder) [cell setIcon:CxLibraryIcon(@"folder", 28) tint:[UIColor colorWithRed:0.95 green:0.72 blue:0.25 alpha:1]];
            else {
                UIImage *cv = CxCoverForGame(it.game);
                [cell setIcon:(cv ?: CxLibraryIcon(@"disc", 28)) tint:text];
            }
        } else if (it.isFolder) {
            [cell setText:([c isEqualToString:@"title"] ? it.name : @"") forColumn:c];
        } else {
            [cell setText:[self textForColumn:c game:it.game] forColumn:c];
        }
    }
    [cell setNeedsLayout];
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return (NSInteger)_items.count; }

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    CxListCell *cell = [tv dequeueReusableCellWithIdentifier:kCell forIndexPath:ip];
    [self configureListCell:cell row:ip.row];
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    [self openItem:_items[ip.row]];
}

- (BOOL)tableView:(UITableView *)tv canEditRowAtIndexPath:(NSIndexPath *)ip { return YES; }
- (void)tableView:(UITableView *)tv commitEditingStyle:(UITableViewCellEditingStyle)s forRowAtIndexPath:(NSIndexPath *)ip {}

- (NSArray<UITableViewRowAction *> *)tableView:(UITableView *)tv editActionsForRowAtIndexPath:(NSIndexPath *)ip {
    CxItem *it = _items[ip.row];
    __weak typeof(self) ws = self;
    UITableViewRowAction *del = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleDestructive title:@"Delete" handler:^(UITableViewRowAction *a, NSIndexPath *p) {
        [tv setEditing:NO animated:YES]; [ws confirmDelete:it];
    }];
    UITableViewRowAction *ren = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleNormal title:@"Rename" handler:^(UITableViewRowAction *a, NSIndexPath *p) {
        [tv setEditing:NO animated:YES]; [ws promptRename:it];
    }];
    ren.backgroundColor = [UIColor colorWithRed:0.10 green:0.46 blue:0.86 alpha:1];
    if (it.isFolder) return @[del, ren];
    UITableViewRowAction *cv = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleNormal title:@"Choose Cover" handler:^(UITableViewRowAction *a, NSIndexPath *p) {
        [tv setEditing:NO animated:YES]; CxPresentCoversForGame(ws, it.game);
    }];
    cv.backgroundColor = [UIColor colorWithRed:0.30 green:0.62 blue:0.35 alpha:1];
    NSString *title = CxGameSettingsExist(it.game.key) ? @"Edit Game Settings" : @"Create Game Settings";
    UITableViewRowAction *gs = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleNormal title:title handler:^(UITableViewRowAction *a, NSIndexPath *p) {
        [tv setEditing:NO animated:YES]; CxPresentGameSettings(ws, it.game);
    }];
    gs.backgroundColor = [UIColor colorWithWhite:0.45 alpha:1];
    return @[del, gs, cv, ren];
}

#pragma mark Grid

- (void)configureGridCell:(CxGridCell *)cell item:(CxItem *)it {
    cell.caption.text = it.name;
    int marker = 0;
    if (it.isFolder) {
        cell.cover.image = CxLibraryIcon(@"folder", 96);
        cell.cover.tintColor = [UIColor colorWithRed:0.95 green:0.72 blue:0.25 alpha:1];
        cell.cover.contentMode = UIViewContentModeCenter;
    } else {
        UIImage *cv = CxCoverForGame(it.game);
        cell.cover.contentMode = cv ? UIViewContentModeScaleAspectFit : UIViewContentModeCenter;
        cell.cover.image = cv ?: CxLibraryIcon(@"disc", 64);
        cell.cover.tintColor = CxSecondaryTextColor();
        if ([self isSuspended:it.game]) marker = 3;
        else if ([self isLastPlayed:it.game]) marker = 2;
        else if (_cardGame && [_cardGame.key isEqualToString:it.game.key]) marker = 1;
    }
    [cell setMarker:marker];
}

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)s { return (NSInteger)_items.count; }

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
    CxGridCell *cell = [cv dequeueReusableCellWithReuseIdentifier:kGrid forIndexPath:ip];
    [self configureGridCell:cell item:_items[ip.item]];
    return cell;
}

- (CGSize)collectionView:(UICollectionView *)cv layout:(UICollectionViewLayout *)l sizeForItemAtIndexPath:(NSIndexPath *)ip {
    int n = !CxIsPhone() ? 4 : (cv.bounds.size.width > cv.bounds.size.height ? 5 : 3);
    CGFloat w = floor((cv.bounds.size.width - 24 - (n - 1) * 10) / n);
    return CGSizeMake(w, w + 34);
}

- (UIEdgeInsets)collectionView:(UICollectionView *)cv layout:(UICollectionViewLayout *)l insetForSectionAtIndex:(NSInteger)s {
    return UIEdgeInsetsMake(_showCard ? 0 : 10, 12, 14, 12);      // without the card the covers keep a top margin
}
- (CGSize)collectionView:(UICollectionView *)cv layout:(UICollectionViewLayout *)l referenceSizeForHeaderInSection:(NSInteger)s {
    return _showCard ? CGSizeMake(cv.bounds.size.width, 148) : CGSizeZero;
}

- (UICollectionReusableView *)collectionView:(UICollectionView *)cv viewForSupplementaryElementOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)ip {
    CxCardView *v = [cv dequeueReusableSupplementaryViewOfKind:kind withReuseIdentifier:kCard forIndexPath:ip];
    [self configureCard:v];
    return v;
}

// Shows the highlighted game and (re)binds both buttons to it, so they only ever act on the game shown.
- (void)configureCard:(CxCardView *)v {
    CxGame *g = _cardGame;
    if (!g) { v.onFresh = nil; v.onResume = nil; return; }
    [v setGame:g resumeTitle:[self resumeTitleFor:g] canResume:[self canResume:g]];
    __weak typeof(self) ws = self;
    v.onFresh = ^{ [ws freshBoot:g]; };
    v.onResume = ^{ [ws resume:g]; };
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
    CxItem *it = _items[ip.item];
    if (it.isFolder) { [self openItem:it]; return; }
    // With the top card on, the first tap only selects; tapping the game shown in the card opens the menu.
    // With the card off (or hidden by a search) one tap is enough.
    BOOL searching = [[_searchText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] length] > 0;
    BOOL open = !CxBool(CxPrefGridTopBar) || searching || (_cardGame && [_cardGame.key isEqualToString:it.game.key]);
    [self selectGame:it.game];
    if (open) [self launchGame:it.game];
}

- (void)selectGame:(CxGame *)g {
    BOOL had = _showCard;
    _selectedKey = g.key;
    [self updateCard];
    if (had != _showCard) { [_grid.collectionViewLayout invalidateLayout]; [_grid reloadData]; }
    else [self refreshVisible];
}

- (void)longPress:(UILongPressGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateBegan) return;
    NSIndexPath *ip = [_grid indexPathForItemAtPoint:[gr locationInView:_grid]];
    if (ip) [self showMenuFor:_items[ip.item] from:[_grid cellForItemAtIndexPath:ip] in:_grid];
}
- (void)showMenuFor:(CxItem *)it from:(UIView *)cell in:(UIView *)list {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:it.name message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) ws = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"Rename" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [ws promptRename:it]; }]];
    if (!it.isFolder) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"Choose Cover" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { CxPresentCoversForGame(ws, it.game); }]];
        NSString *gs = CxGameSettingsExist(it.game.key) ? @"Edit Game Settings" : @"Create Game Settings";
        [sheet addAction:[UIAlertAction actionWithTitle:gs style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { CxPresentGameSettings(ws, it.game); }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [ws confirmDelete:it]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    // iPad: action sheets must be anchored to a view or UIKit throws.
    sheet.popoverPresentationController.sourceView = cell ?: list;
    sheet.popoverPresentationController.sourceRect = cell ? cell.bounds : CGRectMake(CGRectGetMidX(list.bounds), CGRectGetMidY(list.bounds), 1, 1);
    [self presentViewController:sheet animated:YES completion:nil];
}

#pragma mark Controller / keyboard navigation

- (CxItem *)itemForCell:(UIView *)v {
    NSInteger i = NSNotFound;
    for (UIView *s = v.superview; s && i == NSNotFound; s = s.superview) {
        if (s != _table && s != _grid) continue;        // not the mini list's table: its rows are not _items
        if ([v isKindOfClass:[UITableViewCell class]] && [s isKindOfClass:[UITableView class]]) {
            NSIndexPath *ip = [(UITableView *)s indexPathForCell:(UITableViewCell *)v];
            if (ip) i = ip.row;
        } else if ([v isKindOfClass:[UICollectionViewCell class]] && [s isKindOfClass:[UICollectionView class]]) {
            NSIndexPath *ip = [(UICollectionView *)s indexPathForCell:(UICollectionViewCell *)v];
            if (ip) i = ip.item;
        }
    }
    return (i != NSNotFound && i < (NSInteger)_items.count) ? _items[i] : nil;
}
- (BOOL)cxNavOptions:(UIView *)focused {
    CxItem *it = [self itemForCell:focused];
    if (it) [self showMenuFor:it from:focused in:focused.superview];
    return YES;
}
- (BOOL)cxNavDelete:(UIView *)focused {
    CxItem *it = [self itemForCell:focused];
    if (it) [self confirmDelete:it];
    return YES;
}
- (void)cxNavSearch { if (_mini) [_mini cxNavSearch]; else [_search expand]; }
- (BOOL)cxNavBack {
    if (_mini) return [_mini cxNavBack];
    if (!_search.active) return NO;
    [_search collapse];
    return YES;
}

#pragma mark Actions

- (void)message:(NSString *)title text:(NSString *)text {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)openItem:(CxItem *)it {
    if (it.isFolder) {
        [self.navigationController pushViewController:[[CxLibraryViewController alloc] initWithFolder:it.path] animated:YES];
        return;
    }
    [self launchGame:it.game];
}

// Tapping a game: if it can be resumed (suspended session or an auto state) ask Resume / Fresh Boot, else just boot it.
- (void)launchGame:(CxGame *)g {
    if (![self canResume:g]) { [self startGame:g resume:NO]; return; }
    if (self.presentedViewController) return;
    [_search collapse];
    CxLaunchPrompt *p = [CxLaunchPrompt new];
    p.gameName = g.displayName;
    p.resumeTitle = [self resumeTitleFor:g];
    __weak typeof(self) ws = self;
    p.onResume = ^{ [ws resume:g]; };
    p.onFresh = ^{ [ws freshBoot:g]; };
    [self presentViewController:p animated:YES completion:nil];
}

- (void)freshBoot:(CxGame *)g { [self startGame:g resume:NO]; }       // startGame ends any suspended session first

- (void)resume:(CxGame *)g {
    if ([self isSuspended:g]) {
        if (self.presentedViewController) return;
        [_search collapse];
        if (_mini) [_mini slideOutThen:^{ CxResumeSuspended(self); }]; else CxResumeSuspended(self);
        return;
    }
    [self startGame:g resume:YES];       // newest auto state
}

- (void)playRequested:(NSNotification *)n {       // from Settings, after its panel has closed
    CxGame *g = n.userInfo[@"game"];
    if (g) [self startGame:g resume:NO];
}

- (void)startGame:(CxGame *)g resume:(BOOL)resume {
    if (self.presentedViewController) return;
    if (_mini) {                                   // the mini list always slides out of the way first
        __weak typeof(self) ws = self;
        [_mini slideOutThen:^{ [ws startGame:g resume:resume animated:NO]; }];
        return;
    }
    [self startGame:g resume:resume animated:YES];
}

- (void)startGame:(CxGame *)g resume:(BOOL)resume animated:(BOOL)anim {
    if (self.presentedViewController) return;
    [_search collapse];
    _selectedKey = nil;                        // after playing, the card goes back to the highlighted default
    if (CxSuspendedGame()) CxEndSuspended();   // launching another game, or a Fresh Boot, ends the suspended session first
    CxSet(CxPrefLastGameKey, g.key);
    UIViewController *vc = CxMakePlayerVC(g, resume);     // the player does recordPlayStart/End
    vc.modalPresentationStyle = UIModalPresentationFullScreen;
    // The library can be presented on top of the (now ended) player. Go back to the bottom of the stack, drop what is
    // above it without animation, and present the new player from there so no dead player stays underneath.
    UIViewController *root = self;
    while (root.presentingViewController) root = root.presentingViewController;
    if (root != self && root.presentedViewController) {
        [root dismissViewControllerAnimated:NO completion:^{ [root presentViewController:vc animated:anim completion:nil]; }];
    } else {
        [self presentViewController:vc animated:anim completion:nil];
    }
}

- (void)promptText:(NSString *)title message:(NSString *)msg initial:(NSString *)initial action:(NSString *)action done:(void (^)(NSString *))done {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.text = initial; tf.clearButtonMode = UITextFieldViewModeWhileEditing; }];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *wa = a;
    [a addAction:[UIAlertAction actionWithTitle:action style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        done([wa.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]);
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

static BOOL CxValidFolderName(NSString *n) {
    return n.length > 0 && [n rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"/\\:"]].location == NSNotFound && ![n hasPrefix:@"."];
}

- (void)promptRename:(CxItem *)it {
    if (it.isFolder) {
        [self promptText:@"Rename Folder" message:nil initial:it.name action:@"Rename" done:^(NSString *n) {
            if (!CxValidFolderName(n) || ([self isRoot] && CxIsReservedFolderName(n))) { [self message:@"Invalid name" text:@"Please choose a different folder name."]; return; }
            if ([n isEqualToString:it.name]) return;
            NSString *dst = [[it.path stringByDeletingLastPathComponent] stringByAppendingPathComponent:n];
            NSError *err = nil;
            if ([[NSFileManager defaultManager] fileExistsAtPath:dst] || ![[NSFileManager defaultManager] moveItemAtPath:it.path toPath:dst error:&err]) {
                [self message:@"Could not rename" text:err.localizedDescription ?: @"A folder with that name already exists."];
                return;
            }
            [[CxLibrary shared] rescan];
            [self rebuild];
        }];
        return;
    }
    [self promptText:@"Rename" message:@"Changes the name shown in the library only. Leave empty to restore the original name."
             initial:it.game.displayName action:@"Rename" done:^(NSString *n) {
        [[CxLibrary shared] renameGame:it.game to:n];
        [self rebuild];
    }];
}

- (void)confirmDelete:(CxItem *)it {
    if (it.isFolder) {
        NSFileManager *fm = [NSFileManager defaultManager];
        BOOL empty = YES;
        for (NSString *n in [fm contentsOfDirectoryAtPath:it.path error:nil]) if (![n hasPrefix:@"."]) { empty = NO; break; }
        if (!empty) { [self message:@"Folder is not empty" text:@"Move or delete the games inside it first."]; return; }
        UIAlertController *a = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"Delete folder \"%@\"?", it.name] message:nil preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
            [fm removeItemAtPath:it.path error:nil]; [self rebuild];
        }]];
        [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:a animated:YES completion:nil];
        return;
    }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"Delete \"%@\"?", it.name]
                                                               message:@"This removes the game's disc image files from the device."
                                                        preferredStyle:UIAlertControllerStyleAlert];
    void (^doDelete)(BOOL) = ^(BOOL saves) {
        NSError *err = nil;
        if (![[CxLibrary shared] deleteGame:it.game withSaves:saves error:&err]) [self message:@"Could not delete" text:err.localizedDescription ?: @"The delete failed."];
        else [self rebuild];
    };
    [a addAction:[UIAlertAction actionWithTitle:@"Delete game only" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) { doDelete(NO); }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Delete game, saves and states" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) { doDelete(YES); }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

@end
