// CxGameDB.m - Worker 1
#import "CxGameDB.h"
#include <sys/stat.h>

@implementation CxGameInfo
@end

@implementation CxGameDB {
    NSDictionary *_db;
}

+ (instancetype)shared {
    static CxGameDB *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [CxGameDB new]; });
    return s;
}

+ (NSString *)bundledPlistPath {
    return [[NSBundle mainBundle] pathForResource:@"gamedb" ofType:@"plist"];
}

+ (NSString *)stamp {
    NSString *p = [self bundledPlistPath];
    struct stat st;
    if (!p || stat(p.fileSystemRepresentation, &st) != 0) return @"";
    return [NSString stringWithFormat:@"%lld-%lld", (long long)st.st_size, (long long)st.st_mtime];
}

- (CxGameInfo *)infoForSerial:(NSString *)serial {
    if (serial.length == 0) return nil;
    NSArray *row = nil;
    @synchronized (self) {
        if (!_db) {
            NSString *p = [CxGameDB bundledPlistPath];
            _db = p ? [NSDictionary dictionaryWithContentsOfFile:p] : nil;
            if (!_db) _db = @{};
        }
        id r = _db[[serial uppercaseString]];
        if ([r isKindOfClass:[NSArray class]] && [r count] >= 6) row = r;
    }
    if (!row) return nil;
    CxGameInfo *i = [CxGameInfo new];
    i.name = [row[0] isKindOfClass:[NSString class]] ? row[0] : @"";
    i.developer = [row[1] isKindOfClass:[NSString class]] ? row[1] : @"";
    i.publisher = [row[2] isKindOfClass:[NSString class]] ? row[2] : @"";
    i.genre = [row[3] isKindOfClass:[NSString class]] ? row[3] : @"";
    i.year = [row[4] respondsToSelector:@selector(integerValue)] ? [row[4] integerValue] : 0;
    i.maxPlayers = [row[5] respondsToSelector:@selector(integerValue)] ? [row[5] integerValue] : 0;
    return i;
}

- (void)unload { @synchronized (self) { _db = nil; } }

@end

NSString *CxRegionForSerial(NSString *serial, NSString *name) {
    static NSDictionary *map; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary *m = [NSMutableDictionary dictionary];
        for (NSString *p in @[@"SLUS", @"SCUS"]) m[p] = @"USA";
        for (NSString *p in @[@"SLES", @"SCES", @"SCED", @"SLED"]) m[p] = @"Europe";
        for (NSString *p in @[@"SLPS", @"SLPM", @"SCPS", @"SCPM", @"PAPX"]) m[p] = @"Japan";
        for (NSString *p in @[@"SCAJ", @"SLAJ"]) m[p] = @"Asia";
        for (NSString *p in @[@"SLKA", @"SCKA"]) m[p] = @"Korea";
        map = m;
    });
    if (serial.length >= 4) {
        NSString *r = map[[[serial substringToIndex:4] uppercaseString]];
        if (r) return r;
    }
    if (name.length) {
        NSArray *tags = @[@[@"(USA", @"USA"], @[@"(Japan", @"Japan"], @[@"(Europe", @"Europe"], @[@"(Asia", @"Asia"],
                          @[@"(Korea", @"Korea"], @[@"(UK", @"Europe"], @[@"(France", @"Europe"], @[@"(Germany", @"Europe"],
                          @[@"(Spain", @"Europe"], @[@"(Italy", @"Europe"], @[@"(Australia", @"Europe"]];
        for (NSArray *t in tags)
            if ([name rangeOfString:t[0]].location != NSNotFound) return t[1];
    }
    return nil;
}
