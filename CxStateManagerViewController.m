#import "CxControlsView.h"
#import "CxStateManagerViewController.h"
#import "CxCards.h"
#import <ImageIO/ImageIO.h>

#pragma mark - Image helpers (small, cached)

static NSCache *CxThumbCache(void) {
    static NSCache *c; static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [NSCache new]; c.countLimit = 60; });
    return c;
}
static UIImage *CxDecodeThumb(NSString *path, CGFloat maxPixels) {   // never decodes the full image
    CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
    if (!src) return nil;
    NSDictionary *o = @{ (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                         (id)kCGImageSourceThumbnailMaxPixelSize: @(maxPixels),
                         (id)kCGImageSourceCreateThumbnailWithTransform: @YES };
    CGImageRef cg = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)o);
    CFRelease(src);
    if (!cg) return nil;
    UIImage *img = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    return img;
}
static UIImage *CxScaledCover(UIImage *img, CGSize box) {
    if (!img) return nil;
    CGFloat k = MIN(box.width / img.size.width, box.height / img.size.height);
    CGSize s = CGSizeMake(floor(img.size.width * k), floor(img.size.height * k));
    UIGraphicsBeginImageContextWithOptions(s, NO, 0);
    [img drawInRect:CGRectMake(0, 0, s.width, s.height)];
    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out;
}
static NSDate *CxStateDate(id v) {
    if ([v isKindOfClass:[NSDate class]]) return v;
    if ([v isKindOfClass:[NSNumber class]]) return [NSDate dateWithTimeIntervalSince1970:[v doubleValue]];
    return nil;
}
static NSString *CxDateText(NSDate *d) {
    if (!d) return @"";
    return [NSDateFormatter localizedStringFromDate:d dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle];
}
static NSString *CxGameName(NSString *key) {
    CxGame *g = [[CxLibrary shared] gameForKey:key];
    return g.displayName.length ? g.displayName : key;
}

#pragma mark - Game list

@implementation CxStateManagerViewController {
    NSArray<NSString *> *_keys;
    NSMutableDictionary<NSString *, UIImage *> *_covers;
}
- (instancetype)init { return [super initWithStyle:UITableViewStylePlain]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Save State Manager";
    CxUIStyleTable(self.tableView);
    self.tableView.rowHeight = 64;
    self.tableView.tableFooterView = [UIView new];
    _covers = [NSMutableDictionary dictionary];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(themeChanged:) name:CxPrefsDidChangeNotification object:nil];
}
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }
- (void)themeChanged:(NSNotification *)n {
    if (!self.isViewLoaded) return;
    CxUIStyleTable(self.tableView); CxUIPrepareController(self);
    [self viewWillAppear:NO];
}
- (void)viewWillAppear:(BOOL)a {
    [super viewWillAppear:a];
    CxUIPrepareController(self);
    NSArray *keys = [CxStates keysWithStates];
    _keys = [keys sortedArrayUsingComparator:^NSComparisonResult(NSString *x, NSString *y) {
        return [CxGameName(x) caseInsensitiveCompare:CxGameName(y)]; }];
    UILabel *l = nil;
    if (!_keys.count) {
        l = [UILabel new]; l.numberOfLines = 0; l.textAlignment = NSTextAlignmentCenter; l.textColor = [UIColor grayColor];
        l.text = @"No save states yet.\nOpen the in-game menu and choose Save State.";
    }
    self.tableView.backgroundView = l;
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return _keys.count; }
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:@"g"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"g"];
    CxUIStyleCell(c);
    NSString *key = _keys[ip.row];
    NSUInteger n = [CxStates statesForKey:key].count;
    c.textLabel.text = CxGameName(key);
    c.detailTextLabel.text = [NSString stringWithFormat:@"%lu state%@", (unsigned long)n, n == 1 ? @"" : @"s"];
    UIImage *cv = _covers[key];
    if (!cv) {
        CxGame *g = [[CxLibrary shared] gameForKey:key];
        cv = g ? CxScaledCover(CxCoverForGame(g), CGSizeMake(44, 56)) : nil;
        if (cv) _covers[key] = cv;
    }
    c.imageView.image = cv;
    c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return c;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    CxGameStatesViewController *vc = [[CxGameStatesViewController alloc] initWithCollectionViewLayout:[UICollectionViewFlowLayout new]];
    vc.gameKey = _keys[ip.row]; vc.gameName = CxGameName(_keys[ip.row]);
    [self.navigationController pushViewController:vc animated:YES];
}
- (BOOL)tableView:(UITableView *)tv canEditRowAtIndexPath:(NSIndexPath *)ip { return YES; }
- (void)tableView:(UITableView *)tv commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)ip {
    if (style != UITableViewCellEditingStyleDelete) return;
    NSString *key = _keys[ip.row];
    __weak CxStateManagerViewController *ws = self;
    CxUIConfirm(self, [NSString stringWithFormat:@"Delete all states of “%@”?", CxGameName(key)], @"This cannot be undone.", @"Delete All", YES, ^{
        for (NSDictionary *s in [CxStates statesForKey:key]) [CxStates deleteStateID:s[@"id"] key:key];
        CxStateManagerViewController *me = ws; if (me) [me viewWillAppear:NO];
    });
}
@end

#pragma mark - One game's states

@interface CxMgrStateCell : UICollectionViewCell
@property (nonatomic, strong) UIImageView *thumb;
@property (nonatomic, strong) UILabel *dateLabel, *emptyLabel;
@property (nonatomic, copy) NSString *thumbPath;
@end
@implementation CxMgrStateCell
- (instancetype)initWithFrame:(CGRect)f {
    self = [super initWithFrame:f];
    _thumb = [UIImageView new];
    _thumb.contentMode = UIViewContentModeScaleAspectFit; _thumb.backgroundColor = [UIColor colorWithWhite:0.14 alpha:1];
    _thumb.layer.cornerRadius = 6; _thumb.clipsToBounds = YES;
    [self.contentView addSubview:_thumb];
    _emptyLabel = [UILabel new];
    _emptyLabel.text = @"No preview"; _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.textColor = [UIColor colorWithWhite:0.45 alpha:1]; _emptyLabel.font = [UIFont systemFontOfSize:13];
    [self.contentView addSubview:_emptyLabel];
    _dateLabel = [UILabel new];
    _dateLabel.textAlignment = NSTextAlignmentCenter; _dateLabel.font = [UIFont systemFontOfSize:13];
    _dateLabel.textColor = [UIColor colorWithWhite:0.7 alpha:1];
    [self.contentView addSubview:_dateLabel];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.contentView.bounds.size.width, H = self.contentView.bounds.size.height;
    _thumb.frame = CGRectMake(0, 0, W, H - 26);
    _emptyLabel.frame = _thumb.frame;
    _dateLabel.frame = CGRectMake(0, H - 22, W, 20);
}
@end

@interface CxMgrStateHeader : UICollectionReusableView
@property (nonatomic, strong) UILabel *label;
@end
@implementation CxMgrStateHeader
- (instancetype)initWithFrame:(CGRect)f {
    self = [super initWithFrame:f];
    _label = [UILabel new];
    _label.font = [UIFont boldSystemFontOfSize:17]; _label.textColor = [UIColor whiteColor];
    [self addSubview:_label];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _label.frame = CGRectMake(20, 10, self.bounds.size.width - 40, 24);
}
@end

@implementation CxGameStatesViewController {
    NSMutableArray<NSDictionary *> *_sections;   // @{@"title", @"items"}
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.gameName;
    self.collectionView.backgroundColor = CxUIBackground();
    self.collectionView.alwaysBounceVertical = YES;
    UICollectionViewFlowLayout *fl = (UICollectionViewFlowLayout *)self.collectionViewLayout;
    fl.itemSize = CGSizeMake(210, 176); fl.minimumInteritemSpacing = 16; fl.minimumLineSpacing = 16;
    fl.sectionInset = UIEdgeInsetsMake(4, 20, 16, 20); fl.headerReferenceSize = CGSizeMake(0, 40);
    if (CxIsPhone()) { fl.itemSize = CGSizeMake(136, 128); fl.minimumInteritemSpacing = 10; fl.minimumLineSpacing = 10; fl.sectionInset = UIEdgeInsetsMake(4, 12, 12, 12); }
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(themeChanged:) name:CxPrefsDidChangeNotification object:nil];
    [self.collectionView registerClass:[CxMgrStateCell class] forCellWithReuseIdentifier:@"c"];
    [self.collectionView registerClass:[CxMgrStateHeader class] forSupplementaryViewOfKind:UICollectionElementKindSectionHeader withReuseIdentifier:@"h"];
}
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; CxUIPrepareController(self); [self reload]; }
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }
- (void)themeChanged:(NSNotification *)n {
    if (!self.isViewLoaded) return;
    self.collectionView.backgroundColor = CxUIBackground();
    CxUIPrepareController(self);
    [self.collectionView reloadData];
}
- (void)reload {
    NSMutableArray *autos = [NSMutableArray array], *gen = [NSMutableArray array];
    for (NSDictionary *s in [CxStates statesForKey:self.gameKey]) [([s[@"kind"] isEqualToString:@"auto"] ? autos : gen) addObject:s];
    _sections = [NSMutableArray array];
    if (autos.count) [_sections addObject:@{ @"title": @"Auto Save", @"items": autos }];
    if (gen.count) [_sections addObject:@{ @"title": @"General", @"items": gen }];
    UILabel *l = nil;
    if (!_sections.count) {
        l = [UILabel new]; l.text = @"No states for this game."; l.textAlignment = NSTextAlignmentCenter; l.textColor = [UIColor grayColor];
    }
    self.collectionView.backgroundView = l;
    [self.collectionView reloadData];
}
- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)cv { return _sections.count; }
- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)s { return [_sections[s][@"items"] count]; }
- (UICollectionReusableView *)collectionView:(UICollectionView *)cv viewForSupplementaryElementOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)ip {
    CxMgrStateHeader *h = [cv dequeueReusableSupplementaryViewOfKind:kind withReuseIdentifier:@"h" forIndexPath:ip];
    h.label.text = _sections[ip.section][@"title"];
    h.label.textColor = CxTextColor();
    return h;
}
- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
    CxMgrStateCell *c = [cv dequeueReusableCellWithReuseIdentifier:@"c" forIndexPath:ip];
    NSDictionary *s = _sections[ip.section][@"items"][ip.item];
    NSString *path = [s[@"thumb"] isKindOfClass:[NSString class]] ? s[@"thumb"] : nil;
    c.dateLabel.text = CxDateText(CxStateDate(s[@"date"]));
    c.dateLabel.textColor = CxUISecondaryText();
    c.thumb.backgroundColor = CxUICellColor();
    c.thumbPath = path;
    UIImage *cached = path ? [CxThumbCache() objectForKey:path] : nil;
    c.thumb.image = cached;
    c.emptyLabel.hidden = (path != nil);
    if (path && !cached) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            UIImage *img = CxDecodeThumb(path, 420);
            if (img) [CxThumbCache() setObject:img forKey:path];
            dispatch_async(dispatch_get_main_queue(), ^{
                if ([c.thumbPath isEqualToString:path]) { c.thumb.image = img; c.emptyLabel.hidden = (img != nil); }
            });
        });
    }
    return c;
}
- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
    NSDictionary *s = _sections[ip.section][@"items"][ip.item];
    NSString *when = CxDateText(CxStateDate(s[@"date"]));
    NSString *kind = [s[@"kind"] isEqualToString:@"auto"] ? @"auto save" : @"state";
    __weak CxGameStatesViewController *ws = self;
    CxUIConfirm(self, @"Delete state?", [NSString stringWithFormat:@"The %@ from %@ will be deleted.", kind, when.length ? when : @"an unknown date"], @"Delete", YES, ^{
        CxGameStatesViewController *me = ws; if (!me) return;
        [CxStates deleteStateID:s[@"id"] key:me.gameKey];
        [me reload];
        if (!me->_sections.count) [me.navigationController popViewControllerAnimated:YES];
    });
}
@end

UIViewController *CxMakeStateManagerVC(void) { return [CxStateManagerViewController new]; }
