// CxCoverManagerViewController.m - Worker 1
#import "CxCoverManagerViewController.h"
#import "Cathode.h"
#import "CxCovers.h"
#import "CxLibrary.h"
#import "CxSearch.h"

UIViewController *CxMakeCoverManagerVC(void) { return [[CxCoverManagerViewController alloc] initWithStyle:UITableViewStylePlain]; }

static void CxCoverAlert(UIViewController *host, NSString *title, NSString *msg) {
    UIAlertController *e = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [e addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [host presentViewController:e animated:YES completion:nil];
}

// Asks before overwriting an existing cover of `game`, then assigns `coverPath` to it.
static void CxConfirmAssign(UIViewController *host, NSString *coverPath, CxGame *game) {
    NSMutableArray *existing = [NSMutableArray arrayWithArray:CxCoverFilesForKey(game.key)];
    [existing removeObject:coverPath];
    void (^doIt)(void) = ^{
        NSError *err = nil;
        if (!CxAssignCover(coverPath, game, &err)) CxCoverAlert(host, @"Could not set cover", err.localizedDescription ?: @"The file could not be renamed.");
    };
    if (existing.count == 0) { doIt(); return; }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Replace cover?"
        message:[NSString stringWithFormat:@"\"%@\" already has a cover. It will be replaced.", game.displayName] preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Replace" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) { doIt(); }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [host presentViewController:a animated:YES completion:nil];
}

static UINavigationController *CxThemedNav(UIViewController *root) {
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:root];
    CxApplyNavBarTheme(nav.navigationBar);
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    return nav;
}

void CxPresentChooseCover(UIViewController *host, CxGame *game) {
    if (!host || !game) return;
    CxCoverPickerViewController *p = [CxCoverPickerViewController new];
    __weak UIViewController *wh = host;
    p.onPick = ^(NSString *path) { if (wh) CxConfirmAssign(wh, path, game); };
    [host presentViewController:CxThemedNav(p) animated:YES completion:nil];
}

#pragma mark - Cell

@interface CxCoverCell : UITableViewCell
@property (nonatomic, copy) NSString *representedPath;
@end
@implementation CxCoverCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)rid {
    return [super initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:rid];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.imageView.frame = CGRectMake(12, 6, 60, 60);
    self.imageView.contentMode = UIViewContentModeScaleAspectFit;
    CGFloat x = 84, w = self.contentView.bounds.size.width - x - 8;
    self.textLabel.frame = CGRectMake(x, 12, w, 24);
    self.detailTextLabel.frame = CGRectMake(x, 38, w, 20);
}
@end

@implementation CxCoverListBase {
    NSCache *_thumbs;
    dispatch_queue_t _q;
    CxSearch *_search;
    NSArray<NSString *> *_allFiles;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    _thumbs = [NSCache new];
    _thumbs.totalCostLimit = 4 * 1024 * 1024;
    _q = dispatch_queue_create("cathode.covermgr.thumbs", DISPATCH_QUEUE_SERIAL);
    self.tableView.rowHeight = 72;
    [self.tableView registerClass:[CxCoverCell class] forCellReuseIdentifier:@"c"];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(covers:) name:CxCoverDidUpdateNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(prefs:) name:CxPrefsDidChangeNotification object:nil];
    _search = [[CxSearch alloc] initWithHost:self];
    _search.placeholder = @"Search covers";
    __weak typeof(self) ws = self;
    _search.onChange = ^(NSString *q) { [ws applyFilter]; };
    self.navigationItem.rightBarButtonItem = [_search barButtonItem];
    [self applyTheme];
    [self reloadFiles];
}
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }
- (UIStatusBarStyle)preferredStatusBarStyle { return CxIsLight() ? UIStatusBarStyleDefault : UIStatusBarStyleLightContent; }
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; [_search collapse]; }

- (void)applyFilter {
    NSString *q = [_search.query lowercaseString];
    if (q.length == 0) self.files = _allFiles;
    else {
        NSMutableArray *m = [NSMutableArray array];
        for (NSString *n in _allFiles) if ([[n lowercaseString] rangeOfString:q].location != NSNotFound) [m addObject:n];
        self.files = m;
    }
    [self.tableView reloadData];
}

- (void)applyTheme {
    self.tableView.backgroundColor = CxBackColor();
    self.tableView.separatorColor = CxLineColor();
    CxApplyNavBarTheme(self.navigationController.navigationBar);
    [self setNeedsStatusBarAppearanceUpdate];
}
- (void)prefs:(NSNotification *)n {
    if (![n.object isEqual:CxPrefTheme]) return;
    [self applyTheme];
    [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self applyTheme]; [self reloadFiles]; }
- (void)covers:(NSNotification *)n { if (n.object == nil) [self reloadFiles]; }

- (void)reloadFiles {
    NSMutableArray *a = [NSMutableArray array];
    NSSet *exts = [NSSet setWithObjects:@"jpg", @"jpeg", @"png", nil];
    for (NSString *n in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:CxDir(@"covers") error:nil])
        if (![n hasPrefix:@"."] && [exts containsObject:[n.pathExtension lowercaseString]]) [a addObject:n];
    _allFiles = [a sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    [_thumbs removeAllObjects];
    [self applyFilter];
}
- (NSString *)pathAt:(NSInteger)i { return [CxDir(@"covers") stringByAppendingPathComponent:self.files[i]]; }

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    if (self.files.count == 0) {
        UILabel *l = [UILabel new];
        l.text = @"No cover images yet.\nCovers are downloaded automatically, or copy .jpg / .png files into the covers folder.";
        l.numberOfLines = 0; l.textAlignment = NSTextAlignmentCenter;
        l.textColor = CxSecondaryTextColor(); l.font = [UIFont systemFontOfSize:15];
        l.frame = CGRectMake(0, 0, tv.bounds.size.width, 120);
        tv.backgroundView = l;
    } else tv.backgroundView = nil;
    return (NSInteger)self.files.count;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    CxCoverCell *cell = [tv dequeueReusableCellWithIdentifier:@"c" forIndexPath:ip];
    NSString *path = [self pathAt:ip.row];
    cell.backgroundColor = (ip.row % 2) ? CxAltRowColor() : CxCellColor();
    cell.textLabel.textColor = CxTextColor();
    cell.textLabel.font = [UIFont systemFontOfSize:16];
    cell.textLabel.text = self.files[ip.row];
    unsigned long long sz = [[[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil] fileSize];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%.0f KB", sz / 1024.0];
    cell.detailTextLabel.textColor = CxSecondaryTextColor();
    cell.representedPath = path;
    UIImage *t = [_thumbs objectForKey:path];
    cell.imageView.image = t;
    if (!t) {
        dispatch_async(_q, ^{
            UIImage *im = CxThumbnailAtPath(path, 128);
            if (!im) return;
            dispatch_async(dispatch_get_main_queue(), ^{
                [self->_thumbs setObject:im forKey:path cost:(NSUInteger)(im.size.width * im.size.height * 4)];
                if ([cell.representedPath isEqualToString:path]) { cell.imageView.image = im; [cell setNeedsLayout]; }
            });
        });
    }
    return cell;
}
@end

#pragma mark - Cover manager

@implementation CxCoverManagerViewController

- (void)viewDidLoad { [super viewDidLoad]; self.title = @"Covers"; }

- (BOOL)tableView:(UITableView *)tv canEditRowAtIndexPath:(NSIndexPath *)ip { return YES; }

- (void)tableView:(UITableView *)tv commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)ip {
    if (style != UITableViewCellEditingStyleDelete) return;
    [[NSFileManager defaultManager] removeItemAtPath:[self pathAt:ip.row] error:nil];
    CxCoversInvalidate(nil);
    [self reloadFiles];
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    NSString *name = self.files[ip.row];
    NSString *path = [self pathAt:ip.row];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:name message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) ws = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"Choose Game" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [ws chooseGameForCover:path]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Rename" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [ws renameCover:name]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    UIView *cell = [tv cellForRowAtIndexPath:ip] ?: tv;       // iPad: action sheets need an anchor
    sheet.popoverPresentationController.sourceView = cell;
    sheet.popoverPresentationController.sourceRect = cell.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)chooseGameForCover:(NSString *)path {
    CxGamePickerViewController *p = [CxGamePickerViewController new];
    __weak typeof(self) ws = self;
    p.onPick = ^(CxGame *g) { if (ws) CxConfirmAssign(ws, path, g); };
    [self presentViewController:CxThemedNav(p) animated:YES completion:nil];
}

- (void)renameCover:(NSString *)oldName {
    NSString *ext = oldName.pathExtension;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Rename Cover"
        message:@"Name it after the game's file name or serial so it is picked up." preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.text = [oldName stringByDeletingPathExtension]; tf.clearButtonMode = UITextFieldViewModeWhileEditing; }];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *wa = a;
    [a addAction:[UIAlertAction actionWithTitle:@"Rename" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *n = [wa.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (n.length == 0 || [n rangeOfString:@"/"].location != NSNotFound) return;
        NSString *src = [CxDir(@"covers") stringByAppendingPathComponent:oldName];
        NSString *dst = [CxDir(@"covers") stringByAppendingPathComponent:[n stringByAppendingPathExtension:ext]];
        if ([dst isEqualToString:src]) return;
        NSError *err = nil;
        if ([[NSFileManager defaultManager] fileExistsAtPath:dst] || ![[NSFileManager defaultManager] moveItemAtPath:src toPath:dst error:&err]) {
            CxCoverAlert(self, @"Could not rename", err.localizedDescription ?: @"A file with that name already exists.");
            return;
        }
        CxCoversInvalidate(nil);
        [self reloadFiles];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

@end

#pragma mark - Cover picker

@implementation CxCoverPickerViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Choose Cover";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];
}
- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    NSString *p = [self pathAt:ip.row];
    void (^cb)(NSString *) = self.onPick;
    [self dismissViewControllerAnimated:YES completion:^{ if (cb) cb(p); }];
}
@end

#pragma mark - Game picker

@implementation CxGamePickerViewController {
    NSArray<CxGame *> *_all, *_shown;
    CxSearch *_search;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Choose Game";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];
    _all = [[CxLibrary shared].games sortedArrayUsingComparator:^NSComparisonResult(CxGame *a, CxGame *b) {
        return [a.displayName localizedCaseInsensitiveCompare:b.displayName];
    }];
    _shown = _all;
    _search = [[CxSearch alloc] initWithHost:self];
    _search.placeholder = @"Search name or serial";
    __weak typeof(self) ws = self;
    _search.onChange = ^(NSString *q) { [ws filter]; };
    self.navigationItem.rightBarButtonItem = [_search barButtonItem];
    self.tableView.rowHeight = 48;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(prefs:) name:CxPrefsDidChangeNotification object:nil];
    [self applyTheme];
}
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }
- (UIStatusBarStyle)preferredStatusBarStyle { return CxIsLight() ? UIStatusBarStyleDefault : UIStatusBarStyleLightContent; }
- (void)applyTheme {
    self.tableView.backgroundColor = CxBackColor();
    self.tableView.separatorColor = CxLineColor();
    CxApplyNavBarTheme(self.navigationController.navigationBar);
}
- (void)prefs:(NSNotification *)n { if ([n.object isEqual:CxPrefTheme]) { [self applyTheme]; [self.tableView reloadData]; } }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self applyTheme]; }
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; [_search collapse]; }
- (void)cancel { [_search collapse]; [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)filter {
    NSString *q = [_search.query lowercaseString];
    if (q.length == 0) { _shown = _all; }
    else {
        NSMutableArray *m = [NSMutableArray array];
        for (CxGame *g in _all)
            if ([[g.displayName lowercaseString] rangeOfString:q].location != NSNotFound || [[g.serial lowercaseString] rangeOfString:q].location != NSNotFound) [m addObject:g];
        _shown = m;
    }
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return (NSInteger)_shown.count; }
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:@"g"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"g"];
    CxGame *g = _shown[ip.row];
    c.backgroundColor = (ip.row % 2) ? CxAltRowColor() : CxCellColor();
    c.textLabel.textColor = CxTextColor();
    c.textLabel.text = g.displayName;
    c.detailTextLabel.textColor = CxSecondaryTextColor();
    c.detailTextLabel.text = g.serial ?: @"";
    return c;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    CxGame *g = _shown[ip.row];
    void (^cb)(CxGame *) = self.onPick;
    [_search collapse];
    [self dismissViewControllerAnimated:YES completion:^{ if (cb) cb(g); }];
}
@end
