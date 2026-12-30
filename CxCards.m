#import "CxCards.h"
#import "CxControlsView.h"

#pragma mark - Helpers (Shift-JIS title, icon)

NSString *CxSJISString(const uint8_t *p, int n) {
    int len = 0; while (len < n && p[len]) len++;
    NSStringEncoding enc = CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingShiftJIS);
    NSString *t = [[NSString alloc] initWithBytes:p length:len encoding:enc];
    if (t.length) {   // saves are written in full-width letters; show them as normal text
        NSString *h = [t stringByApplyingTransform:NSStringTransformFullwidthToHalfwidth reverse:NO];
        if (h.length) t = h;
    }
    return t.length ? t : @"(untitled)";
}

UIImage *CxCardIconImage(const uint8_t *blk) {   // 16x16 4bpp icon + BGR555 palette, scaled 3x with hard pixels
    const uint8_t *pal = blk + 0x60, *pix = blk + 0x80;
    uint32_t rgba[16];
    for (int i = 0; i < 16; i++) {
        uint16_t c = pal[i * 2] | (pal[i * 2 + 1] << 8);
        if (!c) { rgba[i] = 0; continue; }
        uint32_t r = (c & 31) * 255 / 31, g = ((c >> 5) & 31) * 255 / 31, b = ((c >> 10) & 31) * 255 / 31;
        rgba[i] = r | (g << 8) | (b << 16) | (0xFFu << 24);
    }
    enum { S = 3, W = 16 * S };
    uint32_t out[W * W];
    for (int y = 0; y < 16; y++) for (int x = 0; x < 16; x++) {
        uint8_t byte = pix[y * 8 + x / 2];
        uint32_t px = rgba[(x & 1) ? (byte >> 4) : (byte & 15)];
        for (int dy = 0; dy < S; dy++) for (int dx = 0; dx < S; dx++) out[(y * S + dy) * W + x * S + dx] = px;
    }
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(out, W, W, 8, W * 4, cs, kCGImageAlphaPremultipliedLast);
    CGImageRef cg = CGBitmapContextCreateImage(ctx);
    UIImage *img = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg); CGContextRelease(ctx); CGColorSpaceRelease(cs);
    return img;
}

#pragma mark - Card model

@implementation CxCardSave
@end

#define FRAME 128
#define BLOCK 8192

static void CxFixChecksum(uint8_t *frame) {
    uint8_t x = 0;
    for (int i = 0; i < 127; i++) x ^= frame[i];
    frame[127] = x;
}
static BOOL CxStateIsFree(uint8_t st) { return (st & 0xF0) == 0xA0; }

@implementation CxCard {
    NSMutableData *_d;
    NSArray<CxCardSave *> *_saves;
}
@synthesize path = _path;

+ (NSData *)blankCardData {
    NSMutableData *d = [NSMutableData dataWithLength:CxCardBytes];
    uint8_t *b = d.mutableBytes;
    b[0] = 'M'; b[1] = 'C'; CxFixChecksum(b);                       // header frame (checksum 0x0E)
    for (int i = 1; i <= 15; i++) {                                  // 15 free directory frames
        uint8_t *f = b + i * FRAME;
        f[0] = 0xA0; f[8] = 0xFF; f[9] = 0xFF; CxFixChecksum(f);
    }
    for (int i = 16; i <= 35; i++) {                                 // 20 broken-sector frames: none broken
        uint8_t *f = b + i * FRAME;
        f[0] = f[1] = f[2] = f[3] = 0xFF; CxFixChecksum(f);
    }
    return d;
}

+ (BOOL)createBlankCardAtPath:(NSString *)path {
    [[NSFileManager defaultManager] createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    return [[self blankCardData] writeToFile:path atomically:YES];
}

+ (instancetype)cardWithPath:(NSString *)path error:(NSString **)error {
    NSData *raw = [NSData dataWithContentsOfFile:path];
    if (!raw) { if (error) *error = @"The card file could not be read."; return nil; }
    if (raw.length != CxCardBytes) {
        if (error) *error = [NSString stringWithFormat:@"Not a raw 128 KB memory card (%lu bytes).", (unsigned long)raw.length];
        return nil;
    }
    CxCard *c = [CxCard new];
    c->_path = [path copy];
    c->_d = [raw mutableCopy];
    [c reparse];
    return c;
}

- (BOOL)formatted {
    const uint8_t *b = _d.bytes;
    return b[0] == 'M' && b[1] == 'C';
}

- (NSArray<CxCardSave *> *)saves { return _saves; }

- (int)freeBlocks {
    if (!self.formatted) return 0;
    const uint8_t *b = _d.bytes; int n = 0;
    for (int i = 1; i <= 15; i++) if (CxStateIsFree(b[i * FRAME])) n++;
    return n;
}

- (void)reparse {
    NSMutableArray *out = [NSMutableArray array];
    if (self.formatted) {
        const uint8_t *b = _d.bytes;
        for (int i = 1; i <= 15; i++) {
            const uint8_t *fr = b + i * FRAME;
            if (fr[0] != 0x51) continue;                              // first block of a live save
            NSMutableArray<NSNumber *> *chain = [NSMutableArray arrayWithObject:@(i)];
            int cur = i;
            for (int guard = 0; guard < 15; guard++) {                // follow the links (next = block number - 1)
                const uint8_t *cf = b + cur * FRAME;
                unsigned next = cf[8] | (cf[9] << 8);
                if (next == 0xFFFF || next > 14) break;
                int nb = (int)next + 1;
                if ([chain containsObject:@(nb)]) break;
                [chain addObject:@(nb)]; cur = nb;
            }
            const uint8_t *blk = b + i * BLOCK;
            CxCardSave *s = [CxCardSave new];
            s.firstBlock = i; s.chain = chain; s.blocks = (int)chain.count;
            s.code = [[NSString alloc] initWithBytes:fr + 10 length:strnlen((const char *)fr + 10, 21) encoding:NSASCIIStringEncoding] ?: @"";
            if (blk[0] == 'S' && blk[1] == 'C') { s.title = CxSJISString(blk + 4, 64); s.icon = CxCardIconImage(blk); }
            else s.title = s.code.length ? s.code : @"(unknown data)";
            [out addObject:s];
        }
    }
    _saves = out;
}

- (BOOL)deleteSave:(CxCardSave *)save {
    if (!self.formatted || !save.chain.count) return NO;
    uint8_t *b = _d.mutableBytes;
    for (NSNumber *n in save.chain) {
        int blk = n.intValue;
        if (blk < 1 || blk > 15) continue;
        uint8_t *f = b + blk * FRAME;
        memset(f, 0, FRAME);
        f[0] = 0xA0; f[8] = 0xFF; f[9] = 0xFF; CxFixChecksum(f);
        memset(b + blk * BLOCK, 0, BLOCK);
    }
    [self reparse];
    return YES;
}

- (void)format {
    [_d setData:[CxCard blankCardData]];
    [self reparse];
}

- (BOOL)transferSave:(CxCardSave *)save toCard:(CxCard *)dest error:(NSString **)error {
    NSString *fail = nil;
    if (!dest.formatted) fail = @"The other card is not formatted. Format it first.";
    else if (dest == self || [dest.path isEqualToString:self.path]) fail = @"Both sides show the same card.";
    else {
        for (CxCardSave *e in dest.saves)
            if ([e.code isEqualToString:save.code]) { fail = @"The other card already has a save with the same name."; break; }
    }
    int need = (int)save.chain.count;
    if (!fail && dest.freeBlocks < need)
        fail = [NSString stringWithFormat:@"Not enough space on the other card: this save needs %d block%@ and only %d %@ free.",
                need, need == 1 ? @"" : @"s", dest.freeBlocks, dest.freeBlocks == 1 ? @"is" : @"are"];
    if (fail) { if (error) *error = fail; return NO; }

    uint8_t *db = dest->_d.mutableBytes;
    const uint8_t *sb = _d.bytes;
    int target[15], count = 0;
    for (int i = 1; i <= 15 && count < need; i++) if (CxStateIsFree(db[i * FRAME])) target[count++] = i;
    const uint8_t *first = sb + save.firstBlock * FRAME;
    for (int i = 0; i < need; i++) {
        int src = save.chain[i].intValue, dst = target[i];
        memcpy(db + dst * BLOCK, sb + src * BLOCK, BLOCK);
        uint8_t *f = db + dst * FRAME;
        memset(f, 0, FRAME);
        f[0] = (i == 0) ? 0x51 : (i == need - 1 ? 0x53 : 0x52);
        if (i == 0) {
            uint32_t size = (uint32_t)need * BLOCK;
            f[4] = size & 0xFF; f[5] = (size >> 8) & 0xFF; f[6] = (size >> 16) & 0xFF; f[7] = (size >> 24) & 0xFF;
            memcpy(f + 10, first + 10, 21);
        }
        unsigned next = (i == need - 1) ? 0xFFFF : (unsigned)(target[i + 1] - 1);
        f[8] = next & 0xFF; f[9] = (next >> 8) & 0xFF;
        CxFixChecksum(f);
    }
    [dest reparse];
    return YES;
}

- (BOOL)writeToDisk:(NSString **)error {
    if (CxCardsLocked()) { if (error) *error = @"A game is running. Close it before changing memory cards."; return NO; }
    if (![_d writeToFile:_path atomically:YES]) { if (error) *error = @"The card file could not be written."; return NO; }
    return YES;
}

@end

#pragma mark - Files

@implementation CxCardFiles

+ (NSString *)cleanName:(NSString *)name {
    NSString *n = [[name stringByDeletingPathExtension] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    n = [n lastPathComponent];
    n = [n stringByReplacingOccurrencesOfString:@":" withString:@"-"];
    if ([n hasPrefix:@"."]) n = [n substringFromIndex:1];
    return n;
}

+ (NSString *)pathForName:(NSString *)name {
    NSString *n = [self cleanName:name];
    if (!n.length) return nil;
    return [[CxDir(@"cards") stringByAppendingPathComponent:n] stringByAppendingPathExtension:@"mcr"];
}

+ (NSString *)createCardNamed:(NSString *)name error:(NSString **)error {
    NSString *p = [self pathForName:name];
    if (!p) { if (error) *error = @"Please enter a name."; return nil; }
    if ([[NSFileManager defaultManager] fileExistsAtPath:p]) { if (error) *error = @"A card with that name already exists."; return nil; }
    if (![CxCard createBlankCardAtPath:p]) { if (error) *error = @"The card could not be created."; return nil; }
    return p;
}

+ (NSArray<NSDictionary *> *)allCards {
    NSMutableArray *a = [NSMutableArray array];
    NSString *dir = CxDir(@"cards");
    for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil]) {
        if (![f.pathExtension.lowercaseString isEqualToString:@"mcr"]) continue;
        NSString *name = f.stringByDeletingPathExtension;
        CxGame *g = [[CxLibrary shared] gameForKey:name];
        [a addObject:@{ @"path": [dir stringByAppendingPathComponent:f], @"name": name,
                        @"title": g.displayName.length ? g.displayName : name }];
    }
    return [a sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *x, NSDictionary *y) {
        return [x[@"title"] caseInsensitiveCompare:y[@"title"]]; }];
}

+ (NSString *)displayNameForPath:(NSString *)path {
    NSString *key = path.lastPathComponent.stringByDeletingPathExtension;
    CxGame *g = [[CxLibrary shared] gameForKey:key];
    return g.displayName.length ? g.displayName : key;
}

+ (BOOL)deleteCardAtPath:(NSString *)path error:(NSString **)error {
    if (CxCardsLocked()) { if (error) *error = @"A game is running. Close it before deleting memory cards."; return NO; }
    NSError *e = nil;
    if (![[NSFileManager defaultManager] removeItemAtPath:path error:&e]) {
        if (error) *error = e.localizedDescription ?: @"The card could not be deleted.";
        return NO;
    }
    NSString *name = path.lastPathComponent.stringByDeletingPathExtension;
    NSString *mode = [@"shared:" stringByAppendingString:name];
    if ([CxString(CxPrefCard1Mode) isEqualToString:mode]) CxSet(CxPrefCard1Mode, @"pergame");   // back to the defaults
    if ([CxString(CxPrefCard2Mode) isEqualToString:mode]) CxSet(CxPrefCard2Mode, @"none");
    return YES;
}

@end

#pragma mark - Contract: CxCardPath

// Where a port's card should be, without creating anything.
static NSString *CxResolveCardPath(int port, CxGame *g) {
    NSString *mode = CxString(port == 0 ? CxPrefCard1Mode : CxPrefCard2Mode);
    if ([mode hasPrefix:@"shared:"]) {
        NSString *p = [CxCardFiles pathForName:[mode substringFromIndex:7]];
        if (p && [[NSFileManager defaultManager] fileExistsAtPath:p]) return p;
        // the chosen card is gone: fall through to the default for this port
    }
    if (port != 0) return nil;                                       // card 2 default = none
    NSString *key = g.key.length ? g.key : @"_bios";                 // BIOS shell (no game) gets its own card
    // "(Disc 2)" and later use the card of "(Disc 1)", unless they already have their own
    NSRange tag = [key rangeOfString:@"\\(Disc [2-9]\\)" options:NSRegularExpressionSearch | NSCaseInsensitiveSearch];
    NSString *own = [[CxDir(@"cards") stringByAppendingPathComponent:key] stringByAppendingPathExtension:@"mcr"];
    if (tag.location != NSNotFound && ![[NSFileManager defaultManager] fileExistsAtPath:own])
        key = [key stringByReplacingCharactersInRange:NSMakeRange(tag.location + tag.length - 2, 1) withString:@"1"];
    return [[CxDir(@"cards") stringByAppendingPathComponent:key] stringByAppendingPathExtension:@"mcr"];
}

NSString *CxCardPath(int port, CxGame *g) {
    if (port < 0 || port > 1) return nil;
    NSString *path = CxResolveCardPath(port, g);
    if (!path) return nil;
    if (port == 1) {                                                 // never hand the same file to both ports
        NSString *p0 = CxResolveCardPath(0, g);
        if (p0 && [p0 caseInsensitiveCompare:path] == NSOrderedSame) return nil;
    }
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) [CxCard createBlankCardAtPath:path];
    return path;
}

#pragma mark - Running-game check and name prompt

BOOL CxCardsLocked(void) {
    if (CxControlsViewsOnScreen() > 0) return YES;   // a game is on screen
    return CxSuspendedGame() != nil;                 // or suspended in the background (its controls are off screen)
}

void CxPromptNewCard(UIViewController *host, void (^done)(NSString *path)) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"New Card" message:@"Name for the new, empty memory card."
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.placeholder = @"Card name"; tf.autocapitalizationType = UITextAutocapitalizationTypeWords; }];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Create" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *err = nil;
        NSString *p = [CxCardFiles createCardNamed:a.textFields.firstObject.text error:&err];
        if (p) { if (done) done(p); return; }
        UIAlertController *e = [UIAlertController alertControllerWithTitle:@"Could not create card" message:err preferredStyle:UIAlertControllerStyleAlert];
        [e addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
        [host presentViewController:e animated:YES completion:nil];
    }]];
    [host presentViewController:a animated:YES completion:nil];
}

#pragma mark - Theme-aware UI helpers

UIColor *CxUIBackground(void) { return CxBackColor(); }
UIColor *CxUICellColor(void) { return CxCellColor(); }
UIColor *CxUISecondaryText(void) { return CxIsLight() ? [UIColor colorWithWhite:0.42 alpha:1] : [UIColor colorWithWhite:0.62 alpha:1]; }

void CxUIStyleTable(UITableView *tv) {
    tv.backgroundColor = CxBackColor();
    tv.separatorColor = CxIsLight() ? [UIColor colorWithWhite:0.80 alpha:1] : [UIColor colorWithWhite:0.26 alpha:1];
    tv.backgroundView = nil;
    tv.indicatorStyle = CxIsLight() ? UIScrollViewIndicatorStyleDefault : UIScrollViewIndicatorStyleWhite;
}
void CxUIStyleCell(UITableViewCell *c) {
    c.backgroundColor = CxCellColor();
    c.textLabel.textColor = CxTextColor();
    c.detailTextLabel.textColor = CxUISecondaryText();
    UIView *sel = [UIView new]; sel.backgroundColor = CxIsLight() ? [UIColor colorWithWhite:0.86 alpha:1] : [UIColor colorWithWhite:0.26 alpha:1];
    c.selectedBackgroundView = sel;
}
void CxUIStyleHeaderFooter(UIView *v) {
    if ([v isKindOfClass:[UITableViewHeaderFooterView class]]) ((UITableViewHeaderFooterView *)v).textLabel.textColor = CxUISecondaryText();
}

@interface UIViewController (CxDone)
- (void)cx_dismissSelf;
@end
@implementation UIViewController (CxDone)
- (void)cx_dismissSelf { [self.navigationController dismissViewControllerAnimated:YES completion:nil]; }
@end

void CxUIPrepareController(UIViewController *vc) {
    UINavigationController *nc = vc.navigationController;
    if (!nc) return;
    BOOL light = CxIsLight();
    nc.navigationBar.barStyle = light ? UIBarStyleDefault : UIBarStyleBlack;
    nc.navigationBar.translucent = NO;
    nc.navigationBar.barTintColor = light ? [UIColor colorWithWhite:0.97 alpha:1] : [UIColor colorWithWhite:0.1 alpha:1];
    nc.navigationBar.tintColor = light ? [UIColor colorWithRed:0 green:0.48 blue:1 alpha:1] : [UIColor whiteColor];
    nc.navigationBar.titleTextAttributes = @{ NSForegroundColorAttributeName: CxTextColor() };
    if (nc.viewControllers.firstObject == vc && nc.presentingViewController && !vc.navigationItem.rightBarButtonItem)
        vc.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:vc action:@selector(cx_dismissSelf)];
}

void CxUIAlert(UIViewController *host, NSString *title, NSString *message) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [host presentViewController:a animated:YES completion:nil];
}

void CxUIConfirm(UIViewController *host, NSString *title, NSString *message, NSString *actionTitle, BOOL destructive, void (^go)(void)) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:actionTitle style:destructive ? UIAlertActionStyleDestructive : UIAlertActionStyleDefault
                                        handler:^(UIAlertAction *x) { if (go) go(); }]];
    [host presentViewController:a animated:YES completion:nil];
}
