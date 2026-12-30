// CxCheatDB.m - reads cheats for one game out of the bundled DuckStation cheat file (chtdb.txt, about 4 MB).
// The file is memory-mapped and indexed once; only the entry of the game being asked for is parsed.
// Many serials have several entries (one per disc revision, hacks, demos), so the entry is chosen by serial AND title.
#import "Cathode.h"
#import "CxEngine.h"

static NSData *gDB;
static NSMutableArray<NSDictionary *> *gEntries;                      // @{ a, b: byte range, t: title line }
static NSMutableDictionary<NSString *, NSMutableArray *> *gMain;      // serial from a ":" line -> entry indexes, file order
static NSMutableDictionary<NSString *, NSMutableArray *> *gAlso;      // serial only named in the title line

static NSString *CxDBText(NSUInteger a, NSUInteger len) {
    NSData *d = [gDB subdataWithRange:NSMakeRange(a, len)];
    return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: [[NSString alloc] initWithData:d encoding:NSISOLatin1StringEncoding];
}
static void CxDBAdd(NSMutableDictionary *d, NSString *serial, NSUInteger entry) {
    NSMutableArray *a = d[serial];
    if (!a) d[serial] = a = [NSMutableArray array];
    if (![a containsObject:@(entry)]) [a addObject:@(entry)];
}

static void CxCheatDBOpen(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *p = [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:@"chtdb.txt"];
        gDB = [NSData dataWithContentsOfFile:p options:NSDataReadingMappedIfSafe error:nil];
        gEntries = [NSMutableArray array]; gMain = [NSMutableDictionary dictionary]; gAlso = [NSMutableDictionary dictionary];
        NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"[A-Z]{4}-[0-9]{5}" options:0 error:nil];
        const char *b = gDB.bytes; NSUInteger n = gDB.length, i = 0;
        NSUInteger start = 0; NSString *title = nil;
        while (i <= n) {
            const char *nl = i < n ? memchr(b + i, '\n', n - i) : NULL;
            NSUInteger e = nl ? (NSUInteger)(nl - b) : n;
            BOOL header = i < n && e - i >= 3 && b[i] == ';' && b[i + 1] == ' ' && b[i + 2] == '[';
            if (header || i == n) {
                if (title) [gEntries addObject:@{ @"a": @(start), @"b": @(i), @"t": title }];
                if (i == n) break;
                start = i; title = CxDBText(i, e - i) ?: @"";
                for (NSTextCheckingResult *m in [re matchesInString:title options:0 range:NSMakeRange(0, title.length)])
                    CxDBAdd(gAlso, [title substringWithRange:m.range], gEntries.count);
            } else if (title && e > i && b[i] == ':') {
                NSString *s = [CxDBText(i + 1, e - i - 1) stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                if (s.length) CxDBAdd(gMain, s.uppercaseString, gEntries.count);
            }
            i = e < n ? e + 1 : n;
        }
    });
}

// "; [ Tomb Raider (USA, v1.6) (2000) (Eidos) {SLUS-00152} <traid> ]" -> "Tomb Raider (USA, v1.6) (2000) (Eidos)"
static NSString *CxEntryName(NSString *header) {
    NSString *s = [header stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([s hasPrefix:@"; ["]) s = [s substringFromIndex:3];
    NSRange r = [s rangeOfString:@"{"];
    if (r.location != NSNotFound) s = [s substringToIndex:r.location];
    else if ([s hasSuffix:@"]"]) s = [s substringToIndex:s.length - 1];
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
}
// The title without anything in brackets, as lower case letters and digits.
static NSString *CxBaseTitle(NSString *s) {
    NSRange r = [s rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"(["]];
    if (r.location != NSNotFound && r.location > 0) s = [s substringToIndex:r.location];
    return [[s.lowercaseString componentsSeparatedByCharactersInSet:[[NSCharacterSet alphanumericCharacterSet] invertedSet]] componentsJoinedByString:@""];
}
// Same title counts most; then what the game's own names have in brackets (region, "v1.1", "Rev 1", "Disc 2").
static int CxEntryScore(NSString *entry, NSArray<NSString *> *names) {
    int score = 0;
    NSString *low = entry.lowercaseString, *base = CxBaseTitle(entry);
    for (NSString *name in names) {
        if (base.length && [CxBaseTitle(name) isEqualToString:base]) score += 100;
        NSArray *parts = [name.lowercaseString componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"()[],"]];
        for (NSUInteger i = 1; i < parts.count; i++) {
            NSString *t = [parts[i] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if (t.length > 1 && [low rangeOfString:t].location != NSNotFound) score += 10;
        }
    }
    return score;
}

NSArray<NSDictionary *> *CxCheatDBForGame(NSString *serial, NSArray<NSString *> *names, NSArray<NSString *> **skipped, NSString **entryName) {
    NSMutableArray<NSString *> *bad = [NSMutableArray array];
    if (skipped) *skipped = bad;
    if (entryName) *entryName = nil;
    CxCheatDBOpen();
    NSArray *candidates = nil;
    if (serial.length) candidates = gMain[serial.uppercaseString] ?: gAlso[serial.uppercaseString];
    else {                                                   // no serial: only an entry with exactly this title
        NSMutableArray *a = [NSMutableArray array];
        for (NSUInteger i = 0; i < gEntries.count; i++) {
            NSString *base = CxBaseTitle(CxEntryName(gEntries[i][@"t"]));
            for (NSString *name in names) if (base.length && [CxBaseTitle(name) isEqualToString:base]) { [a addObject:@(i)]; break; }
        }
        candidates = a;
    }
    NSDictionary *entry = nil; int best = -1;
    for (NSNumber *x in candidates) {                        // a tie keeps the first one, which is the newest revision
        NSDictionary *c = gEntries[x.unsignedIntegerValue];
        int s = CxEntryScore(CxEntryName(c[@"t"]), names);
        if (s > best) { best = s; entry = c; }
    }
    if (!entry) return @[];
    if (entryName) *entryName = CxEntryName(entry[@"t"]);
    NSString *text = CxDBText([entry[@"a"] unsignedIntegerValue], [entry[@"b"] unsignedIntegerValue] - [entry[@"a"] unsignedIntegerValue]);
    NSMutableArray *out = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    __block NSString *name = nil; NSMutableArray<NSString *> *lines = [NSMutableArray array];
    void (^finish)(void) = ^{
        if (name.length && lines.count) {
            NSString *code = CxCheatNormalize([lines componentsJoinedByString:@"\n"]);
            if (!code) { [bad addObject:name]; }            // lines that are not "XXXXXXXX YYYY": DuckStation-only code types
            else if (![seen containsObject:code]) { [seen addObject:code]; [out addObject:@{ @"name": name, @"code": code }]; }
        }
        name = nil; [lines removeAllObjects];
    };
    for (NSString *raw in [text componentsSeparatedByString:@"\n"]) {
        NSString *l = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (!l.length || [l hasPrefix:@";"] || [l hasPrefix:@":"]) continue;
        if ([l hasPrefix:@"#"]) { finish(); name = [[l substringFromIndex:1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]; }
        else if (name) [lines addObject:l];
    }
    finish();
    return out;
}
