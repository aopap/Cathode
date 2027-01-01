// CxMiniList.m - Worker 1
#import "CxMiniList.h"
#import "CxLibrary.h"
#import "CxSearch.h"


UIViewController *CxMakeMiniListVC(NSString *currentKey, void (^onPick)(CxGame *g), void (^onClose)(void)) {
    CxMiniListViewController *vc = [CxMiniListViewController new];
    vc.currentKey = currentKey;
    vc.onPick = onPick;
    vc.onClose = onClose;
    return vc;
}

static const CGFloat kPanelW = 320, kBarH = 44;

@interface CxMiniListViewController () <UITableViewDataSource, UITableViewDelegate>
@end

@implementation CxMiniListViewController {
    UIView *_backdropHost;            // library mode: black + blurred last frame, or the skin
    UIImageView *_backdrop;
    CxControlsView *_skin;
    UIButton *_clear;                 // full-screen tap target behind the panel
    UIView *_panel, *_bar;
    UIButton *_gear, *_viewBtn, *_searchBtn;
    UITableView *_table;
    CxSearch *_search;
    NSArray<CxGame *> *_shown;
    NSString *_query;
    BOOL _slidIn, _closing;
}

- (instancetype)initWithNibName:(NSString *)n bundle:(NSBundle *)b {
    if ((self = [super initWithNibName:n bundle:b])) self.modalPresentationStyle = UIModalPresentationOverFullScreen;
    return self;
}

- (UIStatusBarStyle)preferredStatusBarStyle { return (self.libraryMode && CxIsLight()) ? UIStatusBarStyleDefault : UIStatusBarStyleLightContent; }
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }

- (CGFloat)topInset { return self.libraryMode ? [UIApplication sharedApplication].statusBarFrame.size.height : 20; }     // 0 when the status bar is hidden

- (UIButton *)iconButton:(NSString *)kind action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    [b setImage:CxLibraryIcon(kind, 26) forState:UIControlStateNormal];
    b.frame = CGRectMake(0, 0, 48, kBarH);
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = self.libraryMode ? [UIColor blackColor] : [UIColor clearColor];
    CGRect full = self.view.bounds;
    UIViewAutoresizing flex = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

    if (self.libraryMode) {
        _backdropHost = [[UIView alloc] initWithFrame:full];
        _backdropHost.autoresizingMask = flex; _backdropHost.backgroundColor = [UIColor blackColor];
        _backdropHost.clipsToBounds = YES;
        _backdrop = [[UIImageView alloc] initWithFrame:full];
        _backdrop.autoresizingMask = flex; _backdrop.contentMode = UIViewContentModeScaleAspectFill; _backdrop.clipsToBounds = YES;
        [_backdropHost addSubview:_backdrop];
        _skin = [[CxControlsView alloc] initWithFrame:full];
        _skin.autoresizingMask = flex;
        _skin.userInteractionEnabled = NO;             // only drawn, never touched
        [_backdropHost addSubview:_skin];
        [self.view addSubview:_backdropHost];
    }
    _clear = [UIButton buttonWithType:UIButtonTypeCustom];
    _clear.frame = full; _clear.autoresizingMask = flex;
    [_clear addTarget:self action:@selector(backgroundTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_clear];

    _panel = [[UIView alloc] initWithFrame:CGRectMake(self.libraryMode ? -kPanelW : 0, 0, kPanelW, full.size.height)];   // library mode slides in
    _panel.autoresizingMask = UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_panel];

    CGFloat top = [self topInset];
    _bar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kPanelW, top + kBarH)];
    [_panel addSubview:_bar];
    _gear = [self iconButton:@"gear" action:@selector(openSettings)];
    _gear.frame = CGRectMake(2, top, 48, kBarH);
    [_bar addSubview:_gear];

    _search = [[CxSearch alloc] initWithBar:_bar];
    _search.placeholder = @"Search";
    __weak typeof(self) ws = self;
    _search.onChange = ^(NSString *q) { [ws searchChanged:q]; };
    _searchBtn = [_search iconButton];
    if (self.onViewButton) {
        _viewBtn = [self iconButton:@"list" action:@selector(viewTapped)];     // next view after mini is the list
        _viewBtn.frame = CGRectMake(kPanelW - 50, top, 48, kBarH);
        _searchBtn.frame = CGRectMake(kPanelW - 98, top, 48, kBarH);
        [_bar addSubview:_viewBtn];
    } else {
        _searchBtn.frame = CGRectMake(kPanelW - 50, top, 48, kBarH);
    }
    [_bar addSubview:_searchBtn];

    CGFloat y = top + kBarH;
    _table = [[UITableView alloc] initWithFrame:CGRectMake(0, y, kPanelW, _panel.bounds.size.height - y) style:UITableViewStylePlain];
    _table.autoresizingMask = flex;
    _table.dataSource = self; _table.delegate = self; _table.rowHeight = 44;
    [_panel addSubview:_table];

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(libraryChanged) name:CxLibraryDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(prefsChanged:) name:CxPrefsDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(sessionChanged) name:CxSessionDidChangeNotification object:nil];
    [self applyTheme];
    [self refreshBackdrop];
    [self refreshCurrent];
    [self reload];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self applyTheme];
    [self refreshBackdrop];
    [self refreshCurrent];
    [self reload];
}

- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; [self slideIn]; [self scrollToCurrent]; }

#pragma mark Slide in / out (library mode)

- (void)slideIn {
    if (!self.libraryMode || _slidIn || !self.isViewLoaded) return;
    _slidIn = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
            CGRect f = self->_panel.frame; f.origin.x = 0; self->_panel.frame = f;
        } completion:nil];
    });
}

- (void)slideOutThen:(void (^)(void))done {
    _slidIn = NO;
    [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
        CGRect f = self->_panel.frame; f.origin.x = -kPanelW; self->_panel.frame = f;
    } completion:^(BOOL fin) { if (done) done(); }];
}
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; [_search collapse]; }

#pragma mark Theme / data

- (void)applyTheme {
    if (!self.isViewLoaded) return;
    _panel.backgroundColor = CxBackColor();
    _bar.backgroundColor = CxCellColor();
    _table.backgroundColor = CxBackColor();
    _table.separatorColor = CxLineColor();
    for (UIButton *b in @[_gear, _searchBtn]) b.tintColor = CxTextColor();
    _viewBtn.tintColor = CxTextColor();
    [self setNeedsStatusBarAppearanceUpdate];
}

- (void)refreshBackdrop {
    if (!self.libraryMode || !self.isViewLoaded) return;
    UIImage *img = CxSuspendedBackdrop();
    if (img) { _backdrop.image = img; _backdrop.hidden = NO; _skin.hidden = YES; }
    else { _backdrop.image = nil; _backdrop.hidden = YES; _skin.hidden = NO; [_skin applyPrefs]; }
}

- (void)refreshCurrent {
    if (!self.libraryMode) return;
    CxGame *sus = CxSuspendedGame();
    self.currentKey = sus ? sus.key : CxString(CxPrefLastGameKey);
}

- (void)sessionChanged {
    [self refreshBackdrop]; [self refreshCurrent]; [_table reloadData];
    if (self.libraryMode && CxSuspendedGame()) {          // suspended again: the panel is shown again
        _closing = NO;
        CGRect f = _panel.frame;
        if (f.origin.x != 0) { f.origin.x = 0; _panel.frame = f; }
    }
}

- (void)prefsChanged:(NSNotification *)n {
    NSString *k = [n.object isKindOfClass:[NSString class]] ? n.object : nil;
    if (k == nil || [k isEqualToString:CxPrefSkin] || [k hasPrefix:@"cx.player"] || [k isEqualToString:CxPrefOverlayOpacity]) [_skin applyPrefs];
    if (k == nil || [k isEqualToString:CxPrefTheme] || [k isEqualToString:CxPrefLastGameKey]) {
        [self refreshCurrent];
        [self applyTheme];
        [_table reloadData];
    }
}

- (void)libraryChanged { [self reload]; }

- (void)reload {
    if (!self.isViewLoaded) return;
    NSArray *all = [[CxLibrary shared].games sortedArrayUsingComparator:^NSComparisonResult(CxGame *a, CxGame *b) {
        return [a.displayName localizedCaseInsensitiveCompare:b.displayName];
    }];
    NSString *q = [[_query stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
    if (q.length) {
        NSMutableArray *m = [NSMutableArray array];
        for (CxGame *g in all)
            if ([[g.displayName lowercaseString] rangeOfString:q].location != NSNotFound ||
                [[g.serial lowercaseString] rangeOfString:q].location != NSNotFound ||
                [[g.key lowercaseString] rangeOfString:q].location != NSNotFound) [m addObject:g];
        all = m;
    }
    _shown = all;
    [_table reloadData];
}

- (void)searchChanged:(NSString *)q { _query = q; [self reload]; }

- (void)scrollToCurrent {
    if (!self.currentKey || _query.length) return;
    for (NSUInteger i = 0; i < _shown.count; i++)
        if ([_shown[i].key isEqualToString:self.currentKey]) {
            [_table scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:(NSInteger)i inSection:0] atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
            break;
        }
}

#pragma mark Buttons

- (UIViewController *)rootPresenter {
    UIViewController *p = self;
    while (p.parentViewController) p = p.parentViewController;
    return p;
}

- (void)backgroundTapped {
    [_search collapse];
    if (self.libraryMode) {
        if (!CxSuspendedGame() || _closing) return;       // nothing to go back to
        _closing = YES;
        [self slideOutThen:^{ CxResumeSuspended(self.resumePresenter ?: [self rootPresenter]); }];   // slide out, then resume
        return;
    }
    if (self.onClose) self.onClose();
}

- (void)viewTapped { [_search collapse]; if (self.onViewButton) self.onViewButton(); }

- (void)cxNavSearch { [_search expand]; }
- (BOOL)cxNavBack {
    if (_search.active) [_search collapse]; else [self backgroundTapped];
    return YES;
}
- (void)openSettings {
    [_search collapse];
    [[self rootPresenter] presentViewController:CxMakeSettingsVC() animated:YES completion:nil];     // Settings is a floating panel: always modal
}

#pragma mark Table

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return (NSInteger)_shown.count; }

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:@"m"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"m"];
    CxGame *g = _shown[ip.row];
    BOOL cur = self.currentKey && [g.key isEqualToString:self.currentKey];
    c.textLabel.text = g.displayName;
    c.textLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    c.textLabel.font = cur ? [UIFont systemFontOfSize:16] : [UIFont boldSystemFontOfSize:16];
    c.textLabel.textColor = cur ? [UIColor whiteColor] : CxTextColor();
    c.backgroundColor = cur ? CxSelectionColor() : CxCellColor();
    UIView *sel = [UIView new]; sel.backgroundColor = CxSelectionColor();
    c.selectedBackgroundView = sel;
    return c;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    CxGame *g = _shown[ip.row];
    [_search collapse];
    if (self.onPick) self.onPick(g);
}

@end
