#import "CxControlsView.h"
#import "CxCardEditorViewController.h"
#import "CxCards.h"

#pragma mark - Picker

@implementation CxCardPickerViewController {
    NSArray<NSDictionary *> *_cards;
}
- (instancetype)init { return [super initWithStyle:UITableViewStyleGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Choose Card";
    CxUIStyleTable(self.tableView);
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(themeChanged:) name:CxPrefsDidChangeNotification object:nil];
    [self reload];
}
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }
- (void)themeChanged:(NSNotification *)n { CxUIStyleTable(self.tableView); CxUIPrepareController(self); [self.tableView reloadData]; }
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; CxUIPrepareController(self); }
- (void)reload { _cards = [CxCardFiles allCards]; [self.tableView reloadData]; }
- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)finish:(NSString *)path {
    void (^cb)(NSString *) = self.onPick;
    [self dismissViewControllerAnimated:YES completion:^{ if (cb) cb(path); }];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return 1; }
- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)s { return @"Swipe a card to delete the whole card file."; }
- (void)tableView:(UITableView *)tv willDisplayFooterView:(UIView *)v forSection:(NSInteger)s { CxUIStyleHeaderFooter(v); }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return _cards.count + 1; }
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:@"p"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"p"];
    CxUIStyleCell(c);
    if (ip.row == 0) { c.textLabel.text = @"New Card…"; c.textLabel.textColor = [UIColor colorWithRed:0.2 green:0.55 blue:1 alpha:1]; }
    else c.textLabel.text = _cards[ip.row - 1][@"title"];
    return c;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (ip.row == 0) {
        __weak CxCardPickerViewController *ws = self;
        CxPromptNewCard(self, ^(NSString *path) { [ws finish:path]; });
        return;
    }
    [self finish:_cards[ip.row - 1][@"path"]];
}
- (BOOL)tableView:(UITableView *)tv canEditRowAtIndexPath:(NSIndexPath *)ip { return ip.row > 0; }
- (void)tableView:(UITableView *)tv commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)ip {
    if (style != UITableViewCellEditingStyleDelete || ip.row == 0) return;
    NSDictionary *d = _cards[ip.row - 1];
    __weak CxCardPickerViewController *ws = self;
    CxUIConfirm(self, [NSString stringWithFormat:@"Delete card “%@”?", d[@"title"]], @"The card file and every save on it will be deleted. This cannot be undone.", @"Delete Card", YES, ^{
        CxCardPickerViewController *me = ws; if (!me) return;
        NSString *err = nil;
        if (![CxCardFiles deleteCardAtPath:d[@"path"] error:&err]) CxUIAlert(me, @"Could not delete", err);
        [me reload];
        void (^cb)(NSString *) = me.onDelete; if (cb) cb(d[@"path"]);
    });
    [tv reloadData];   // closes the swipe while the question is shown
}
@end

#pragma mark - Pane (layout only; the editor controller does the work)

@interface CxCardPaneView : UIView
@property (nonatomic, strong) UILabel *titleLabel, *infoLabel;
@property (nonatomic, strong) UIButton *pickButton, *formatButton, *transferButton, *deleteButton, *deleteCardButton;
@property (nonatomic, strong) UITableView *table;
@end

@implementation CxCardPaneView
- (void)applyTheme {
    self.backgroundColor = CxUIBackground();
    _titleLabel.textColor = CxUISecondaryText(); _infoLabel.textColor = CxUISecondaryText();
    CxUIStyleTable(_table); [_table reloadData];
}
- (UIButton *)button {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.titleLabel.font = [UIFont systemFontOfSize:15];
    [self addSubview:b];
    return b;
}
- (instancetype)initWithFrame:(CGRect)f {
    self = [super initWithFrame:f];
    self.backgroundColor = CxUIBackground();
    _titleLabel = [UILabel new]; _titleLabel.font = [UIFont boldSystemFontOfSize:12]; _titleLabel.textColor = CxUISecondaryText();
    [self addSubview:_titleLabel];
    _pickButton = [self button]; _pickButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    _pickButton.titleLabel.font = [UIFont boldSystemFontOfSize:17]; _pickButton.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _formatButton = [self button]; [_formatButton setTitle:@"Format" forState:UIControlStateNormal];
    [_formatButton setTitleColor:[UIColor colorWithRed:1 green:0.35 blue:0.3 alpha:1] forState:UIControlStateNormal];
    _infoLabel = [UILabel new]; _infoLabel.font = [UIFont systemFontOfSize:13]; _infoLabel.textColor = CxUISecondaryText();
    [self addSubview:_infoLabel];
    _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    CxUIStyleTable(_table); _table.rowHeight = 56; _table.tableFooterView = [UIView new];
    [self addSubview:_table];
    _transferButton = [self button];
    _deleteCardButton = [self button]; [_deleteCardButton setTitle:@"Delete Card" forState:UIControlStateNormal];
    _deleteCardButton.titleLabel.font = [UIFont systemFontOfSize:13];
    [_deleteCardButton setTitleColor:[UIColor colorWithRed:1 green:0.35 blue:0.3 alpha:1] forState:UIControlStateNormal];
    _deleteButton = [self button]; [_deleteButton setTitle:@"Delete" forState:UIControlStateNormal];
    [_deleteButton setTitleColor:[UIColor colorWithRed:1 green:0.35 blue:0.3 alpha:1] forState:UIControlStateNormal];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    _titleLabel.frame = CGRectMake(14, 6, W - 28, 16);
    _pickButton.frame = CGRectMake(10, 22, W - 110, 32);
    _formatButton.frame = CGRectMake(W - 90, 22, 80, 32);
    _infoLabel.frame = CGRectMake(14, 56, W - 130, 18);
    _deleteCardButton.frame = CGRectMake(W - 110, 53, 100, 24);
    _deleteCardButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentRight;
    _table.frame = CGRectMake(0, 80, W, H - 80 - 48);
    _transferButton.frame = CGRectMake(10, H - 44, W * 0.62, 40);
    _deleteButton.frame = CGRectMake(W - 90, H - 44, 80, 40);
}
@end

#pragma mark - Editor

@implementation CxCardEditorViewController {
    NSArray<CxCardPaneView *> *_panes;
    NSString *_paths[2];
    CxCard *_cards[2];
    NSString *_errors[2];
    UILabel *_banner;
    UIView *_divider;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Memory Card Editor";
    self.view.backgroundColor = CxUIBackground();
    _banner = [UILabel new]; _banner.textAlignment = NSTextAlignmentCenter; _banner.font = [UIFont systemFontOfSize:14];
    _banner.textColor = [UIColor whiteColor]; _banner.backgroundColor = [UIColor colorWithRed:0.6 green:0.3 blue:0.05 alpha:1];
    _banner.text = @"A game is running. Memory cards are read-only until you close it.";
    [self.view addSubview:_banner];
    NSMutableArray *panes = [NSMutableArray array];
    for (int s = 0; s < 2; s++) {
        CxCardPaneView *p = [[CxCardPaneView alloc] initWithFrame:CGRectZero];
        p.titleLabel.text = s == 0 ? @"CARD 1" : @"CARD 2";
        p.table.tag = s; p.table.dataSource = self; p.table.delegate = self;
        for (UIButton *b in @[p.pickButton, p.formatButton, p.transferButton, p.deleteButton]) b.tag = s;
        [p.pickButton addTarget:self action:@selector(pickCard:) forControlEvents:UIControlEventTouchUpInside];
        [p.formatButton addTarget:self action:@selector(formatCard:) forControlEvents:UIControlEventTouchUpInside];
        [p.transferButton addTarget:self action:@selector(transferSave:) forControlEvents:UIControlEventTouchUpInside];
        [p.deleteButton addTarget:self action:@selector(deleteSave:) forControlEvents:UIControlEventTouchUpInside];
        p.deleteCardButton.tag = s;
        [p.deleteCardButton addTarget:self action:@selector(deleteWholeCard:) forControlEvents:UIControlEventTouchUpInside];
        [p.transferButton setTitle:s == 0 ? @"  Copy to Card 2" : @"  Copy to Card 1" forState:UIControlStateNormal];
        [p.transferButton setImage:CxArrowImage(s == 0 ? 3 : 2, 14, [UIColor whiteColor]) forState:UIControlStateNormal];
        p.transferButton.contentHorizontalAlignment = s == 0 ? UIControlContentHorizontalAlignmentLeft : UIControlContentHorizontalAlignmentLeft;
        [self.view addSubview:p];
        [panes addObject:p];
    }
    _panes = panes;
    _divider = [UIView new]; _divider.backgroundColor = [UIColor colorWithWhite:0.3 alpha:1];
    [self.view addSubview:_divider];
    [self chooseInitialCards];
    for (int s = 0; s < 2; s++) [self reloadSide:s];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(themeChanged:) name:CxPrefsDidChangeNotification object:nil];
}
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }
- (void)themeChanged:(NSNotification *)n {
    self.view.backgroundColor = CxUIBackground();
    _divider.backgroundColor = CxIsLight() ? [UIColor colorWithWhite:0.78 alpha:1] : [UIColor colorWithWhite:0.3 alpha:1];
    for (CxCardPaneView *p in _panes) [p applyTheme];
    CxUIPrepareController(self);
}

- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; CxUIPrepareController(self); [self.view setNeedsLayout]; [self updateButtons]; }

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;
    CGFloat top = 0;
    BOOL locked = CxCardsLocked();
    _banner.hidden = !locked;
    CGFloat by = locked ? 30 : 0;
    _banner.frame = CGRectMake(0, top, W, by);
    CGFloat y = top + by, h = H - y, half = floor(W / 2);
    _panes[0].frame = CGRectMake(0, y, half, h);
    _panes[1].frame = CGRectMake(half + 1, y, W - half - 1, h);
    _divider.frame = CGRectMake(half, y, 1, h);
    if (CxIsPhone() && H > W) {
        CGFloat hh = floor(h / 2);
        _panes[0].frame = CGRectMake(0, y, W, hh);
        _panes[1].frame = CGRectMake(0, y + hh + 1, W, h - hh - 1);
        _divider.frame = CGRectMake(0, y + hh, W, 1);
    }
}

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

- (void)reloadSide:(int)s {
    CxCardPaneView *pane = _panes[s];
    _cards[s] = nil; _errors[s] = nil;
    if (_paths[s]) {
        NSString *err = nil;
        _cards[s] = [CxCard cardWithPath:_paths[s] error:&err];
        _errors[s] = err;
    }
    NSString *name = _paths[s] ? [CxCardFiles displayNameForPath:_paths[s]] : @"Choose a card…";
    [pane.pickButton setTitle:[name stringByAppendingString:@"  ▾"] forState:UIControlStateNormal];
    CxCard *c = _cards[s];
    if (!_paths[s]) pane.infoLabel.text = @"No card selected";
    else if (!c) pane.infoLabel.text = _errors[s] ?: @"Card could not be read";
    else if (!c.formatted) pane.infoLabel.text = @"Unformatted card. Use Format to prepare it.";
    else pane.infoLabel.text = [NSString stringWithFormat:@"%d of 15 blocks free", c.freeBlocks];
    pane.formatButton.enabled = (c != nil);
    [pane.table reloadData];
    [self updateButtons];
}

- (void)updateButtons {
    BOOL locked = CxCardsLocked();
    for (int s = 0; s < 2; s++) {
        CxCardPaneView *p = _panes[s];
        BOOL sel = [p.table indexPathForSelectedRow] != nil;
        p.deleteButton.enabled = sel && !locked;
        p.transferButton.enabled = sel && _cards[1 - s] != nil && !locked;
        p.formatButton.enabled = _cards[s] != nil && !locked;
        p.deleteCardButton.enabled = _paths[s] != nil && !locked;
    }
}

- (BOOL)checkUnlocked {
    if (!CxCardsLocked()) return YES;
    CxUIAlert(self, @"Game is running", @"Close the running game before changing memory cards.");
    return NO;
}
- (CxCardSave *)selectedSaveOnSide:(int)s {
    NSIndexPath *ip = [_panes[s].table indexPathForSelectedRow];
    if (!ip || !_cards[s] || ip.row >= (NSInteger)_cards[s].saves.count) return nil;
    return _cards[s].saves[ip.row];
}

#pragma mark Actions

- (void)pickCard:(UIButton *)b {
    int s = (int)b.tag;
    CxCardPickerViewController *pv = [CxCardPickerViewController new];
    __weak CxCardEditorViewController *ws = self;
    pv.onDelete = ^(NSString *path) {
        CxCardEditorViewController *me = ws; if (!me) return;
        for (int i = 0; i < 2; i++) if ([me->_paths[i] isEqualToString:path]) { me->_paths[i] = nil; [me reloadSide:i]; }
    };
    pv.onPick = ^(NSString *path) {
        CxCardEditorViewController *me = ws; if (!me) return;
        me->_paths[s] = path;
        [me reloadSide:s];
    };
    UINavigationController *nc = [[UINavigationController alloc] initWithRootViewController:pv];
    nc.modalPresentationStyle = UIModalPresentationFormSheet;
    [self presentViewController:nc animated:YES completion:nil];
}

- (void)deleteWholeCard:(UIButton *)b {
    int s = (int)b.tag;
    if (!_paths[s] || ![self checkUnlocked]) return;
    NSString *path = _paths[s];
    __weak CxCardEditorViewController *ws = self;
    CxUIConfirm(self, [NSString stringWithFormat:@"Delete card “%@”?", [CxCardFiles displayNameForPath:path]],
                @"The whole card file and every save on it will be deleted. This cannot be undone.", @"Delete Card", YES, ^{
        CxCardEditorViewController *me = ws; if (!me) return;
        NSString *err = nil;
        if (![CxCardFiles deleteCardAtPath:path error:&err]) { CxUIAlert(me, @"Could not delete", err); return; }
        for (int i = 0; i < 2; i++) if ([me->_paths[i] isEqualToString:path]) { me->_paths[i] = nil; [me reloadSide:i]; }
    });
}

- (void)formatCard:(UIButton *)b {
    int s = (int)b.tag;
    if (!_cards[s] || ![self checkUnlocked]) return;
    __weak CxCardEditorViewController *ws = self;
    CxUIConfirm(self, @"Format card?", @"Every save on this card will be erased. This cannot be undone.", @"Format", YES, ^{
        CxCardEditorViewController *me = ws; if (!me || !me->_cards[s]) return;
        [me->_cards[s] format];
        NSString *err = nil;
        if (![me->_cards[s] writeToDisk:&err]) CxUIAlert(me, @"Could not format", err);
        [me reloadSide:s];
    });
}

- (void)deleteSave:(UIButton *)b { [self confirmDeleteOnSide:(int)b.tag save:[self selectedSaveOnSide:(int)b.tag]]; }

- (void)confirmDeleteOnSide:(int)s save:(CxCardSave *)save {
    if (!save || ![self checkUnlocked]) return;
    __weak CxCardEditorViewController *ws = self;
    NSString *msg = [NSString stringWithFormat:@"This frees %d block%@ on this card.", save.blocks, save.blocks == 1 ? @"" : @"s"];
    CxUIConfirm(self, [NSString stringWithFormat:@"Delete “%@”?", save.title], msg, @"Delete", YES, ^{
        CxCardEditorViewController *me = ws; if (!me || !me->_cards[s]) return;
        [me->_cards[s] deleteSave:save];
        NSString *err = nil;
        if (![me->_cards[s] writeToDisk:&err]) CxUIAlert(me, @"Could not delete", err);
        [me reloadSide:s];
    });
}

- (void)transferSave:(UIButton *)b {
    int s = (int)b.tag, o = 1 - s;
    CxCardSave *save = [self selectedSaveOnSide:s];
    if (!save || !_cards[s] || !_cards[o] || ![self checkUnlocked]) return;
    NSString *err = nil;
    if ([_paths[0] isEqualToString:_paths[1]]) { CxUIAlert(self, @"Cannot copy", @"Both sides show the same card."); return; }
    if (![_cards[s] transferSave:save toCard:_cards[o] error:&err]) { CxUIAlert(self, @"Cannot copy", err); return; }
    if (![_cards[o] writeToDisk:&err]) { CxUIAlert(self, @"Could not write the other card", err); [self reloadSide:o]; return; }
    [self reloadSide:o];
    CxUIAlert(self, @"Copied", [NSString stringWithFormat:@"“%@” was copied to Card %d.", save.title, o + 1]);
}

#pragma mark Table

- (CxCard *)cardForTable:(UITableView *)tv { return _cards[tv.tag == 1 ? 1 : 0]; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)sec {
    CxCard *c = [self cardForTable:tv];
    if (!c) return 0;
    return c.saves.count;
}
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:@"s"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"s"];
    CxUIStyleCell(c);
    CxCardSave *s = [self cardForTable:tv].saves[ip.row];
    c.textLabel.text = s.title;
    c.detailTextLabel.text = [NSString stringWithFormat:@"%@  -  %d block%@", s.code, s.blocks, s.blocks == 1 ? @"" : @"s"];
    c.imageView.image = s.icon;
    c.imageView.layer.magnificationFilter = kCAFilterNearest;
    return c;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip { [self updateButtons]; }
- (BOOL)tableView:(UITableView *)tv canEditRowAtIndexPath:(NSIndexPath *)ip { return !CxCardsLocked(); }
- (void)tableView:(UITableView *)tv commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)ip {
    if (style != UITableViewCellEditingStyleDelete) return;
    int s = tv.tag == 1 ? 1 : 0;
    [self confirmDeleteOnSide:s save:_cards[s].saves[ip.row]];
}
- (UIView *)tableView:(UITableView *)tv viewForFooterInSection:(NSInteger)s {
    return nil;
}

@end

UIViewController *CxMakeCardEditorVC(void) { return [CxCardEditorViewController new]; }
