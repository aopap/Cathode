// CxStates.m - save state files and their thumbnails
#import "CxStates.h"

static NSString *StatesRoot(void) { return CxDir(@"states"); }

@implementation CxStates

+ (NSString *)directoryForKey:(NSString *)key {
    NSString *d = [StatesRoot() stringByAppendingPathComponent:key];
    [[NSFileManager defaultManager] createDirectoryAtPath:d withIntermediateDirectories:YES attributes:nil error:nil];
    return d;
}
+ (NSString *)statePathForID:(NSString *)sid key:(NSString *)key {
    return [[self directoryForKey:key] stringByAppendingPathComponent:[sid stringByAppendingPathExtension:@"state"]];
}
+ (NSString *)thumbPathForID:(NSString *)sid key:(NSString *)key {
    return [[self directoryForKey:key] stringByAppendingPathComponent:[sid stringByAppendingPathExtension:@"jpg"]];
}
+ (NSString *)newIDForKind:(NSString *)kind key:(NSString *)key {
    long t = (long)time(NULL);
    NSString *sid;
    do { sid = [NSString stringWithFormat:@"%@-%ld", kind, t++]; }
    while ([[NSFileManager defaultManager] fileExistsAtPath:[self statePathForID:sid key:key]]);
    return sid;
}
+ (BOOL)writeThumbnail:(UIImage *)image forID:(NSString *)sid key:(NSString *)key {
    if (!image) return NO;
    NSData *d = UIImageJPEGRepresentation(image, 0.7);
    return d && [d writeToFile:[self thumbPathForID:sid key:key] atomically:YES];
}

+ (void)ensureMigrated {
    static dispatch_once_t once;
    dispatch_once(&once, ^{ [self migrateLegacyStates]; });
}

+ (NSArray<NSDictionary *> *)statesForKey:(NSString *)key {
    [self ensureMigrated];
    if (!key.length) return @[];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = [StatesRoot() stringByAppendingPathComponent:key];
    NSMutableArray<NSDictionary *> *out = [NSMutableArray array];
    for (NSString *f in [fm contentsOfDirectoryAtPath:dir error:nil]) {
        if (![f.pathExtension isEqualToString:@"state"]) continue;
        NSString *sid = [f stringByDeletingPathExtension];
        NSString *path = [dir stringByAppendingPathComponent:f];
        NSString *kind = [sid hasPrefix:@"auto-"] ? @"auto" : @"general";
        NSDate *date = nil;
        NSRange dash = [sid rangeOfString:@"-"];
        if (dash.location != NSNotFound) {
            double t = [[sid substringFromIndex:dash.location + 1] doubleValue];
            if (t > 0) date = [NSDate dateWithTimeIntervalSince1970:t];
        }
        if (!date) date = [[fm attributesOfItemAtPath:path error:nil] fileModificationDate] ?: [NSDate date];
        NSString *thumb = [dir stringByAppendingPathComponent:[sid stringByAppendingPathExtension:@"jpg"]];
        NSMutableDictionary *d = [@{ @"id": sid, @"kind": kind, @"path": path, @"date": date } mutableCopy];
        if ([fm fileExistsAtPath:thumb]) d[@"thumb"] = thumb;
        [out addObject:d];
    }
    [out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [b[@"date"] compare:a[@"date"]];
    }];
    return out;
}

+ (NSDictionary *)latestAutoStateForKey:(NSString *)key {
    for (NSDictionary *s in [self statesForKey:key]) if ([s[@"kind"] isEqualToString:@"auto"]) return s;
    return nil;
}

+ (void)deleteStateID:(NSString *)sid key:(NSString *)key {
    if (!sid.length || !key.length) return;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = [StatesRoot() stringByAppendingPathComponent:key];
    [fm removeItemAtPath:[dir stringByAppendingPathComponent:[sid stringByAppendingPathExtension:@"state"]] error:nil];
    [fm removeItemAtPath:[dir stringByAppendingPathComponent:[sid stringByAppendingPathExtension:@"jpg"]] error:nil];
}

+ (void)pruneAutoStatesForKey:(NSString *)key keep:(NSUInteger)keep {
    NSUInteger n = 0;
    for (NSDictionary *s in [self statesForKey:key]) {      // newest first
        if (![s[@"kind"] isEqualToString:@"auto"]) continue;
        if (++n > keep) [self deleteStateID:s[@"id"] key:key];
    }
}

+ (NSArray<NSString *> *)keysWithStates {
    [self ensureMigrated];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = StatesRoot();
    NSMutableArray<NSString *> *keys = [NSMutableArray array];
    for (NSString *k in [fm contentsOfDirectoryAtPath:root error:nil]) {
        if ([k hasPrefix:@"."]) continue;
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:[root stringByAppendingPathComponent:k] isDirectory:&isDir] || !isDir) continue;
        if ([self statesForKey:k].count) [keys addObject:k];
    }
    return keys;
}

// Old layout: states/<key>.st0 (automatic) and .st1 - .st4 (manual), same libretro serialisation format.
+ (void)migrateLegacyStates {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = StatesRoot();
    NSString *flag = [root stringByAppendingPathComponent:@".cx_migrated"];
    if ([fm fileExistsAtPath:flag]) return;
    for (NSString *f in [fm contentsOfDirectoryAtPath:root error:nil]) {
        NSString *ext = f.pathExtension.lowercaseString;
        if (ext.length != 3 || ![ext hasPrefix:@"st"]) continue;
        unichar digit = [ext characterAtIndex:2];
        if (digit < '0' || digit > '4') continue;
        NSString *src = [root stringByAppendingPathComponent:f];
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:src isDirectory:&isDir] || isDir) continue;
        NSString *key = [f stringByDeletingPathExtension];
        if (!key.length) continue;
        NSDate *mt = [[fm attributesOfItemAtPath:src error:nil] fileModificationDate] ?: [NSDate date];
        NSString *kind = (digit == '0') ? @"auto" : @"general";
        long t = (long)[mt timeIntervalSince1970];
        NSString *dst;
        do { dst = [self statePathForID:[NSString stringWithFormat:@"%@-%ld", kind, t] key:key]; t++; }
        while ([fm fileExistsAtPath:dst]);
        [fm moveItemAtPath:src toPath:dst error:nil];
    }
    [@"1" writeToFile:flag atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

@end
