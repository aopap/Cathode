// CxLibrary.m - Worker 1
#import "CxGameSettings.h"
#import "CxLibrary.h"
#import "CxSerial.h"
#import "CxGameDB.h"
#import <objc/runtime.h>
#include <sys/stat.h>

#pragma mark - Helpers

BOOL CxIsReservedFolderName(NSString *name) {
    static NSSet *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [NSSet setWithObjects:@"system", @"states", @"covers", @"cards", @"cheats", @"cache", @"skins", nil]; });
    return [s containsObject:[name lowercaseString]];
}

@implementation CxGame (CxLibraryExtras)
- (NSInteger)players { return [objc_getAssociatedObject(self, @selector(players)) integerValue]; }
- (void)setPlayers:(NSInteger)p { objc_setAssociatedObject(self, @selector(players), @(p), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
@end

static void CxWritePlist(id obj, NSString *path) {
    NSData *d = [NSPropertyListSerialization dataWithPropertyList:obj format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    if (d) [d writeToFile:path atomically:YES];
}
static id CxReadPlist(NSString *path) {
    NSData *d = [NSData dataWithContentsOfFile:path];
    if (!d) return nil;
    return [NSPropertyListSerialization propertyListWithData:d options:NSPropertyListMutableContainersAndLeaves format:NULL error:nil];
}
static NSString *CxCachePath(NSString *name) { return [CxDir(@"cache") stringByAppendingPathComponent:name]; }

static NSString *CxRel(NSString *root, NSString *path) {
    NSString *pre = [root stringByAppendingString:@"/"];
    return [path hasPrefix:pre] ? [path substringFromIndex:pre.length] : path;
}

// Sum of sizes and newest mtime of the given files. NO if any file is missing.
static BOOL CxSig(NSArray<NSString *> *files, unsigned long long *size, long long *mtime) {
    unsigned long long sum = 0; long long mt = 0;
    for (NSString *f in files) {
        struct stat st;
        if (stat(f.fileSystemRepresentation, &st) != 0) return NO;
        sum += (unsigned long long)st.st_size;
        if ((long long)st.st_mtime > mt) mt = (long long)st.st_mtime;
    }
    *size = sum; *mtime = mt;
    return YES;
}

static NSString *CxFP(NSString *name, unsigned long long size, long long mt) {
    return [NSString stringWithFormat:@"%@|%llu|%lld", name, size, mt];
}

static BOOL CxIsDir(NSString *p) { struct stat st; return stat(p.fileSystemRepresentation, &st) == 0 && S_ISDIR(st.st_mode); }

static void CxCollect(NSString *dir, int level, NSMutableArray *out) {
    if (level > 6) return;
    static NSSet *exts; static dispatch_once_t once;
    dispatch_once(&once, ^{ exts = [NSSet setWithObjects:@"cue", @"chd", @"iso", @"img", @"pbp", @"m3u", @"bin", @"n64", @"z64", @"v64", nil]; });
    for (NSString *n in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil]) {
        if ([n hasPrefix:@"."]) continue;
        NSString *full = [dir stringByAppendingPathComponent:n];
        if (CxIsDir(full)) {
            if (level == 0 && CxIsReservedFolderName(n)) continue;
            CxCollect(full, level + 1, out);
        } else if ([exts containsObject:[n.pathExtension lowercaseString]]) {
            [out addObject:full];
        }
    }
}


#pragma mark - Theme helpers (shared by the library, mini list, cover manager)

UIColor *CxAltRowColor(void) { return [UIColor colorWithWhite:CxIsLight() ? 0.93 : 0.17 alpha:1]; }
UIColor *CxAccentColor(void) {
    return CxIsLight() ? [UIColor colorWithRed:0.05 green:0.38 blue:0.80 alpha:1] : [UIColor colorWithRed:0.40 green:0.68 blue:1.0 alpha:1];
}
UIColor *CxSelectionColor(void) { return [UIColor colorWithRed:0.18 green:0.44 blue:0.76 alpha:1]; }
UIColor *CxSecondaryTextColor(void) { return [UIColor colorWithWhite:0.5 alpha:1]; }
UIColor *CxLineColor(void) { return [UIColor colorWithWhite:CxIsLight() ? 0.80 : 0.25 alpha:1]; }
UIColor *CxHeaderColor(void) { return [UIColor colorWithWhite:CxIsLight() ? 0.86 : 0.22 alpha:1]; }

void CxApplyNavBarTheme(UINavigationBar *bar) {
    if (!bar) return;
    bar.barStyle = CxIsLight() ? UIBarStyleDefault : UIBarStyleBlack;
    bar.translucent = NO;
    bar.barTintColor = CxCellColor();
    bar.tintColor = CxTextColor();
    bar.titleTextAttributes = @{ NSForegroundColorAttributeName: CxTextColor() };
}

// Small template icons drawn in code (no image assets needed). Base design is 26x26.
UIImage *CxLibraryIcon(NSString *kind, CGFloat S) {
    static NSMutableDictionary *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });
    NSString *ck = [NSString stringWithFormat:@"%@%d", kind, (int)S];
    UIImage *hit = cache[ck];
    if (hit) return hit;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(S, S), NO, 0);
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGContextScaleCTM(c, S / 26.0, S / 26.0);
    [[UIColor whiteColor] set];
    if ([kind isEqualToString:@"list"]) {
        for (int i = 0; i < 3; i++) {
            CGFloat y = 5 + i * 7;
            CGContextFillRect(c, CGRectMake(3, y, 4, 3));
            CGContextFillRect(c, CGRectMake(10, y, 13, 3));
        }
    } else if ([kind isEqualToString:@"grid"]) {
        CGFloat xs[2] = {4, 14};
        for (int r = 0; r < 2; r++) for (int q = 0; q < 2; q++)
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(xs[q], xs[r], 8, 8) cornerRadius:1.5] fill];
    } else if ([kind isEqualToString:@"search"]) {
        UIBezierPath *ring = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(4, 4, 13, 13)];
        ring.lineWidth = 2.4; [ring stroke];
        UIBezierPath *h = [UIBezierPath bezierPath];
        [h moveToPoint:CGPointMake(15.5, 15.5)]; [h addLineToPoint:CGPointMake(22.5, 22.5)];
        h.lineWidth = 3; h.lineCapStyle = kCGLineCapRound; [h stroke];
    } else if ([kind isEqualToString:@"folder"] || [kind isEqualToString:@"folderplus"]) {
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(2, 7, 22, 15) cornerRadius:2] fill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(2, 4, 10, 6) cornerRadius:1.5] fill];
        if ([kind isEqualToString:@"folderplus"]) {
            CGContextSetBlendMode(c, kCGBlendModeClear);
            CGContextFillRect(c, CGRectMake(12, 11, 2, 9));
            CGContextFillRect(c, CGRectMake(8.5, 14.5, 9, 2));
        }
    } else if ([kind isEqualToString:@"gear"]) {
        CGContextTranslateCTM(c, 13, 13);
        for (int i = 0; i < 8; i++) {
            CGContextSaveGState(c);
            CGContextRotateCTM(c, i * M_PI / 4);
            CGContextFillRect(c, CGRectMake(-2, -11.5, 4, 5));
            CGContextRestoreGState(c);
        }
        CGContextFillEllipseInRect(c, CGRectMake(-7.5, -7.5, 15, 15));
        CGContextSetBlendMode(c, kCGBlendModeClear);
        CGContextFillEllipseInRect(c, CGRectMake(-3.2, -3.2, 6.4, 6.4));
    } else if ([kind isEqualToString:@"mini"]) {
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(3, 4, 10, 18) cornerRadius:1.5] fill];
        UIBezierPath *r = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(15, 5, 8, 16) cornerRadius:1.5];
        r.lineWidth = 1.8; [r stroke];
    } else {   // disc
        UIBezierPath *o = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(3, 3, 20, 20)];
        o.lineWidth = 2.4; [o stroke];
        UIBezierPath *i = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(9.5, 9.5, 7, 7)];
        i.lineWidth = 2.4; [i stroke];
    }
    UIImage *im = [UIGraphicsGetImageFromCurrentImageContext() imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    UIGraphicsEndImageContext();
    cache[ck] = im;
    return im;
}


#pragma mark - CxLibrary

@implementation CxLibrary {
    NSArray<CxGame *> *_games;
    NSDictionary<NSString *, CxGame *> *_byKey;
    NSDictionary *_cache;                    // touched only on _queue (and init)
    dispatch_queue_t _queue;
    BOOL _scanning, _pending;                // main thread only
    NSMutableDictionary *_play;              // key -> @{t: seconds, d: NSDate}   (guarded by self)
    NSMutableDictionary *_names;             // key -> display name               (guarded by self)
    NSMutableDictionary *_starts;            // key -> NSDate of recordPlayStart  (guarded by self)
    BOOL _force;                             // main thread: the next scan result is announced even if nothing changed
}

+ (instancetype)shared {
    static CxLibrary *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [CxLibrary new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _queue = dispatch_queue_create("cathode.library.scan", DISPATCH_QUEUE_SERIAL);
        _starts = [NSMutableDictionary dictionary];
        id p = CxReadPlist(CxCachePath(@"playtime.plist"));
        _play = [p isKindOfClass:[NSMutableDictionary class]] ? p : [NSMutableDictionary dictionary];
        id n = CxReadPlist(CxCachePath(@"names.plist"));
        _names = [n isKindOfClass:[NSMutableDictionary class]] ? n : [NSMutableDictionary dictionary];
        id c = CxReadPlist(CxCachePath(@"library.plist"));
        _cache = ([c isKindOfClass:[NSDictionary class]] && [c[@"v"] intValue] == 1) ? c : @{};
        NSArray *games = [self gamesFromEntries:_cache[@"entries"] root:CxRoot() checkExists:YES];
        [self applyUserDataTo:games];
        [self publish:games notify:NO];
        // Tracking switched off = nothing stays recorded (the Settings screen warns about this).
        __weak CxLibrary *ws = self;
        [[NSNotificationCenter defaultCenter] addObserverForName:CxPrefsDidChangeNotification object:nil queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *n) {
            if ([n.object isEqual:CxPrefTrackPlayTime] && !CxBool(CxPrefTrackPlayTime)) [ws clearPlayTimes];
        }];
    }
    return self;
}

#pragma mark Accessors

- (NSArray<CxGame *> *)games { @synchronized (self) { return _games ?: @[]; } }
- (CxGame *)gameForKey:(NSString *)key {
    if (!key) return nil;
    @synchronized (self) { return _byKey[key]; }
}
- (CxGame *)lastPlayedGame {
    if (!CxBool(CxPrefRememberLast)) return nil;
    return [self gameForKey:CxString(CxPrefLastGameKey)];
}

- (void)publish:(NSArray<CxGame *> *)games notify:(BOOL)notify {
    NSMutableDictionary *by = [NSMutableDictionary dictionaryWithCapacity:games.count];
    for (CxGame *g in games) if (g.key && !by[g.key]) by[g.key] = g;
    @synchronized (self) { _games = games; _byKey = by; }
    if (notify) [[NSNotificationCenter defaultCenter] postNotificationName:CxLibraryDidChangeNotification object:self];
}

- (void)postChange {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:CxLibraryDidChangeNotification object:self];
    });
}

#pragma mark Games from cache entries

- (NSArray<CxGame *> *)gamesFromEntries:(NSDictionary *)entries root:(NSString *)root checkExists:(BOOL)check {
    NSMutableArray *out = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *rel in [[entries allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        NSDictionary *e = entries[rel];
        NSString *abs = [root stringByAppendingPathComponent:rel];
        if (check && ![fm fileExistsAtPath:abs]) continue;
        NSString *key = [[rel lastPathComponent] stringByDeletingPathExtension];
        if ([seen containsObject:key]) continue;          // same file name in two folders: first one wins (see NOTES)
        [seen addObject:key];
        CxGame *g = [CxGame new];
        g.path = abs;
        g.key = key;
        g.serial = e[@"ser"];
        g.size = [e[@"sz"] unsignedLongLongValue];
        g.region = e[@"rg"];
        NSArray *m = e[@"m"];
        if (m.count >= 6) {
            if ([m[0] length]) g.title = m[0];
            if ([m[1] length]) g.developer = m[1];
            if ([m[2] length]) g.publisher = m[2];
            if ([m[3] length]) g.genre = m[3];
            g.year = [m[4] integerValue];
            g.players = [m[5] integerValue];
        }
        g.displayName = g.title.length ? g.title : key;
        [out addObject:g];
    }
    return out;
}

- (void)applyUserDataTo:(NSArray<CxGame *> *)games {
    @synchronized (self) {
        for (CxGame *g in games) {
            NSString *n = _names[g.key];
            g.displayName = n.length ? n : (g.title.length ? g.title : g.key);
            NSDictionary *p = CxBool(CxPrefTrackPlayTime) ? _play[g.key] : nil;
            g.timePlayed = [p[@"t"] doubleValue];
            g.lastPlayed = p[@"d"];
        }
    }
}

#pragma mark Scanning

- (void)rescanForced {
    dispatch_async(dispatch_get_main_queue(), ^{ self->_force = YES; [self rescan]; });
}

// One text line per game, sorted: equal text = nothing a list or grid shows has changed.
- (NSString *)signatureOf:(NSArray<CxGame *> *)games {
    NSMutableArray *lines = [NSMutableArray arrayWithCapacity:games.count];
    for (CxGame *g in games)
        [lines addObject:[NSString stringWithFormat:@"%@|%@|%@|%@|%@|%@|%@|%@|%@|%ld|%llu|%.0f|%.0f", g.key, g.path, g.displayName, g.serial ?: @"",
                          g.title ?: @"", g.developer ?: @"", g.publisher ?: @"", g.genre ?: @"", g.region ?: @"", (long)g.year, g.size,
                          g.timePlayed, g.lastPlayed.timeIntervalSince1970]];
    [lines sortUsingSelector:@selector(compare:)];
    return [lines componentsJoinedByString:@"\n"];
}

- (void)rescan {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_scanning) { self->_pending = YES; return; }
        self->_scanning = YES;
        dispatch_async(self->_queue, ^{
            NSArray *games = [self performScan];
            dispatch_async(dispatch_get_main_queue(), ^{
                [self applyUserDataTo:games];
                BOOL force = self->_force; self->_force = NO;
                if (force || ![[self signatureOf:games] isEqualToString:[self signatureOf:self.games]])
                    [self publish:games notify:YES];       // unchanged library: keep what is on screen
                [[NSNotificationCenter defaultCenter] postNotificationName:CxLibraryScanDidFinishNotification object:self];
                self->_scanning = NO;
                if (self->_pending) { self->_pending = NO; [self rescan]; }
            });
        });
    });
}

// Returns the cache entry for a disc image: reused if size+mtime are unchanged, otherwise (re)parsed.
- (NSDictionary *)entryForPath:(NSString *)path root:(NSString *)root old:(NSDictionary *)old byFP:(NSDictionary *)byFP {
    NSString *rel = CxRel(root, path);
    NSDictionary *o = old[rel];
    if (o) {
        NSArray *rf = o[@"files"];
        NSMutableArray *abs = [NSMutableArray array];
        if (rf.count) { for (NSString *r in rf) [abs addObject:[root stringByAppendingPathComponent:r]]; }
        else [abs addObject:path];
        unsigned long long sum; long long mt;
        if (CxSig(abs, &sum, &mt) && sum == [o[@"sz"] unsignedLongLongValue] && mt == [o[@"mt"] longLongValue]) return o;
    }
    NSArray *files = CxImageFilesForPath(path);
    unsigned long long sum; long long mt;
    if (files.count == 0 || !CxSig(files, &sum, &mt)) return nil;
    NSMutableDictionary *e = [NSMutableDictionary dictionary];
    e[@"sz"] = @(sum);
    e[@"mt"] = @(mt);
    if (files.count > 1) {
        NSMutableArray *rf = [NSMutableArray array];
        for (NSString *f in files) [rf addObject:CxRel(root, f)];
        e[@"files"] = rf;
    }
    // A moved/renamed folder or file looks "new" by path but has the same name+size+mtime: reuse its parsed data.
    NSDictionary *twin = o ? nil : byFP[CxFP([path lastPathComponent], sum, mt)];
    if (twin) {
        for (NSString *k in @[@"ser", @"m", @"rg"]) if (twin[k]) e[k] = twin[k];
    } else {
        NSString *ser = CxSerialForPath(path);          // the only expensive step
        if (ser) e[@"ser"] = ser;
    }
    return e;
}

- (NSArray<CxGame *> *)performScan {
    @autoreleasepool {
        NSString *root = CxRoot();
        NSDictionary *old = _cache[@"entries"] ?: @{};
        NSString *stamp = [CxGameDB stamp];
        BOOL stampChanged = ![stamp isEqualToString:(_cache[@"stamp"] ?: @"")];

        NSMutableDictionary *byFP = [NSMutableDictionary dictionary];
        for (NSString *rel in old) {
            NSDictionary *e = old[rel];
            byFP[CxFP([rel lastPathComponent], [e[@"sz"] unsignedLongLongValue], [e[@"mt"] longLongValue])] = e;
        }

        NSMutableArray *cands = [NSMutableArray array];
        CxCollect(root, 0, cands);
        NSMutableArray *primary = [NSMutableArray array], *secondary = [NSMutableArray array];
        NSMutableSet *cueBases = [NSMutableSet set];
        for (NSString *p in cands) {
            NSString *ext = [p.pathExtension lowercaseString];
            if ([ext isEqualToString:@"bin"] || [ext isEqualToString:@"img"] || [ext isEqualToString:@"iso"]) [secondary addObject:p];
            else [primary addObject:p];
            if ([ext isEqualToString:@"cue"]) [cueBases addObject:[[p stringByDeletingPathExtension] lowercaseString]];
        }

        NSMutableDictionary *entries = [NSMutableDictionary dictionary];
        NSMutableSet *claimed = [NSMutableSet set];
        for (NSString *p in primary) {
            NSDictionary *e = [self entryForPath:p root:root old:old byFP:byFP];
            if (!e) continue;
            entries[CxRel(root, p)] = e;
            if ([[p.pathExtension lowercaseString] isEqualToString:@"cue"])
                for (NSString *rf in e[@"files"]) [claimed addObject:[root stringByAppendingPathComponent:rf]];
        }
        for (NSString *p in secondary) {
            if ([claimed containsObject:p] || [cueBases containsObject:[[p stringByDeletingPathExtension] lowercaseString]]) continue;
            NSDictionary *e = [self entryForPath:p root:root old:old byFP:byFP];
            if (e) entries[CxRel(root, p)] = e;
        }

        // Metadata from gamedb: only when something is new or the bundled db changed.
        BOOL needDB = stampChanged;
        if (!needDB) for (NSString *rel in entries) if (!entries[rel][@"m"]) { needDB = YES; break; }
        if (needDB) {
            CxGameDB *db = [CxGameDB shared];
            for (NSString *rel in [entries allKeys]) {
                NSDictionary *e = entries[rel];
                if (!stampChanged && e[@"m"]) continue;
                NSMutableDictionary *ne = [e mutableCopy];
                CxGameInfo *info = [db infoForSerial:e[@"ser"]];
                ne[@"m"] = info ? @[info.name ?: @"", info.developer ?: @"", info.publisher ?: @"", info.genre ?: @"",
                                    @(info.year), @(info.maxPlayers)] : @[];
                NSString *key = [[rel lastPathComponent] stringByDeletingPathExtension];
                NSString *rg = CxRegionForSerial(e[@"ser"], info.name.length ? info.name : key);
                if (rg) ne[@"rg"] = rg; else [ne removeObjectForKey:@"rg"];
                entries[rel] = ne;
            }
            [db unload];
        }

        NSDictionary *newCache = @{ @"v": @1, @"stamp": stamp ?: @"", @"entries": entries };
        if (![newCache isEqualToDictionary:_cache]) CxWritePlist(newCache, CxCachePath(@"library.plist"));
        _cache = newCache;
        return [self gamesFromEntries:entries root:root checkExists:NO];
    }
}

#pragma mark Play time

- (void)savePlayLocked { CxWritePlist(_play, CxCachePath(@"playtime.plist")); }

- (void)recordPlayStart:(CxGame *)g {
    if (!g.key) return;
    CxSet(CxPrefLastGameKey, g.key);
    if (!CxBool(CxPrefTrackPlayTime)) return;
    NSDate *now = [NSDate date];
    @synchronized (self) {
        _starts[g.key] = now;
        NSDictionary *p = _play[g.key];
        _play[g.key] = @{ @"t": @([p[@"t"] doubleValue]), @"d": now };
        [self savePlayLocked];
    }
    g.lastPlayed = now;
    CxGame *cur = [self gameForKey:g.key];
    if (cur) cur.lastPlayed = now;
    [self postChange];
}

- (void)recordPlayEnd:(CxGame *)g {
    if (!g.key) return;
    NSDate *now = [NSDate date];
    double total = 0;
    @synchronized (self) {
        NSDate *start = _starts[g.key];
        if (!start) return;
        [_starts removeObjectForKey:g.key];
        if (!CxBool(CxPrefTrackPlayTime)) return;
        double elapsed = [now timeIntervalSinceDate:start];
        if (elapsed < 0) elapsed = 0;
        total = [_play[g.key][@"t"] doubleValue] + elapsed;
        _play[g.key] = @{ @"t": @(total), @"d": now };
        [self savePlayLocked];
    }
    g.timePlayed = total; g.lastPlayed = now;
    CxGame *cur = [self gameForKey:g.key];
    if (cur) { cur.timePlayed = total; cur.lastPlayed = now; }
    [self postChange];
}

- (void)clearPlayTimes {
    @synchronized (self) {
        [_play removeAllObjects];
        [_starts removeAllObjects];
        [[NSFileManager defaultManager] removeItemAtPath:CxCachePath(@"playtime.plist") error:nil];
    }
    void (^zero)(void) = ^{
        for (CxGame *g in self.games) { g.timePlayed = 0; g.lastPlayed = nil; }
        [[NSNotificationCenter defaultCenter] postNotificationName:CxLibraryDidChangeNotification object:self];
    };
    if ([NSThread isMainThread]) zero(); else dispatch_async(dispatch_get_main_queue(), zero);
}

@end

void CxClearPlayTime(void) { [[CxLibrary shared] clearPlayTimes]; }

#pragma mark - Management

@implementation CxLibrary (Manage)

- (void)renameGame:(CxGame *)g to:(NSString *)name {
    if (!g.key) return;
    NSString *n = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    @synchronized (self) {
        if (n.length) _names[g.key] = n; else [_names removeObjectForKey:g.key];
        CxWritePlist(_names, CxCachePath(@"names.plist"));
    }
    NSString *shown = n.length ? n : (g.title.length ? g.title : g.key);
    g.displayName = shown;
    CxGame *cur = [self gameForKey:g.key];
    if (cur) cur.displayName = shown;
    [self postChange];
}

- (BOOL)deleteGame:(CxGame *)g withSaves:(BOOL)saves error:(NSError **)err {
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *f in CxImageFilesForPath(g.path)) {
        if (![fm removeItemAtPath:f error:err]) return NO;
        NSString *base = f.stringByDeletingPathExtension;               // "Game.sbi", and "Game_1.sbi"... for multi-disc .pbp
        [fm removeItemAtPath:[base stringByAppendingPathExtension:@"sbi"] error:nil];
        for (int i = 1; i <= 8; i++) [fm removeItemAtPath:[base stringByAppendingFormat:@"_%d.sbi", i] error:nil];
    }
    if (saves && g.key.length) {
        [fm removeItemAtPath:[CxDir(@"states") stringByAppendingPathComponent:g.key] error:nil];
        CxGameSettingsDelete(g.key);
        NSString *shared = [@"shared:" stringByAppendingString:g.key];
        if (![CxString(CxPrefCard1Mode) isEqualToString:shared] && ![CxString(CxPrefCard2Mode) isEqualToString:shared])
            [fm removeItemAtPath:[CxDir(@"cards") stringByAppendingPathComponent:[g.key stringByAppendingPathExtension:@"mcr"]] error:nil];
    }
    @synchronized (self) {
        [_play removeObjectForKey:g.key]; [_names removeObjectForKey:g.key];
        CxWritePlist(_play, CxCachePath(@"playtime.plist"));
        CxWritePlist(_names, CxCachePath(@"names.plist"));
    }
    NSMutableArray *rest = [NSMutableArray array];
    for (CxGame *x in self.games) if (![x.path isEqualToString:g.path]) [rest addObject:x];
    [self publish:rest notify:YES];
    if ([CxString(CxPrefLastGameKey) isEqualToString:g.key]) CxSet(CxPrefLastGameKey, nil);
    [self rescan];
    return YES;
}

- (BOOL)moveGame:(CxGame *)g toFolder:(NSString *)dest error:(NSError **)err {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *files = CxImageFilesForPath(g.path);
    if ([[g.path stringByDeletingLastPathComponent] isEqualToString:dest]) return YES;
    for (NSString *f in files) {
        NSString *to = [dest stringByAppendingPathComponent:[f lastPathComponent]];
        if ([fm fileExistsAtPath:to]) {
            if (err) *err = [NSError errorWithDomain:@"Cathode" code:1
                                            userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"\"%@\" already exists in that folder.", [f lastPathComponent]]}];
            return NO;
        }
    }
    for (NSString *f in files) {
        NSString *to = [dest stringByAppendingPathComponent:[f lastPathComponent]];
        if (![fm moveItemAtPath:f toPath:to error:err]) return NO;
        if ([f isEqualToString:g.path]) g.path = to;
    }
    [self postChange];
    [self rescan];
    return YES;
}

@end

#pragma mark - Contract free functions are in CxLibraryViewController.m / CxCovers.m / CxCoverManagerViewController.m
