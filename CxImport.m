// CxImport.m - puts a received file (Wi-Fi Transfer or the web browser) into its folder. Not for the main thread.
#import <UIKit/UIKit.h>
#import "CxImport.h"
#import "CxArchive.h"
#import "CxCovers.h"
#import "CxEngine.h"
#import "Cathode.h"

static BOOL Exists(NSString *p);
NSString *CxImportTempDir(void) {
    NSString *d = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cxupload"];
    static dispatch_once_t once;
    dispatch_once(&once, ^{ [[NSFileManager defaultManager] removeItemAtPath:d error:nil]; });     // leftovers of an earlier run
    [[NSFileManager defaultManager] createDirectoryAtPath:d withIntermediateDirectories:YES attributes:nil error:nil];
    return d;
}
unsigned long long CxImportFreeSpace(void) {
    return [[[NSFileManager defaultManager] attributesOfFileSystemForPath:CxRoot() error:nil][NSFileSystemFreeSize] unsignedLongLongValue];
}
static BOOL Exists(NSString *p) { return [[NSFileManager defaultManager] fileExistsAtPath:p]; }

#pragma mark - Sorting

BOOL CxImportSafeName(NSString *n) {
    return n.length && n.length <= 200 && ![n hasPrefix:@"."] && [n rangeOfString:@"/"].location == NSNotFound;
}
BOOL CxImportIsArchive(NSString *n) { NSString *e = n.pathExtension.lowercaseString; return [e isEqualToString:@"zip"] || [e isEqualToString:@"7z"]; }

// @{ @"dir": full path, @"label": shown on the page }, or nil with *why.
static NSDictionary *Route(NSString *name, unsigned long long size, NSString **why) {
    NSString *ext = name.pathExtension.lowercaseString, *low = name.lowercaseString;
    if (!CxImportSafeName(name)) { *why = @"That file name cannot be used."; return nil; }
    if ([ext isEqualToString:@"bin"] && size == 524288) {
        for (NSString *p in @[ @"scph", @"psxonpsp", @"openbios", @"ps-", @"psx" ])
            if ([low hasPrefix:p]) return @{ @"dir": CxDir(@"system"), @"label": @"BIOS (system)" };
    }
    if ([@[ @"chd", @"cue", @"bin", @"iso", @"img", @"pbp", @"m3u", @"sbi" ] containsObject:ext])
        return @{ @"dir": CxRoot(), @"label": @"Games" };
    if ([@[ @"jpg", @"jpeg", @"png" ] containsObject:ext]) return @{ @"dir": CxDir(@"covers"), @"label": @"Covers" };
    if ([ext isEqualToString:@"mcr"]) {
        __block BOOL busy = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{ busy = CxSuspendedGame() != nil || [[CxEngine shared] isRunning]; });
        if (busy) { *why = [NSString stringWithFormat:@"Exit the game on the %@ before sending a memory card.", CxDeviceName()]; return nil; }
        return @{ @"dir": CxDir(@"cards"), @"label": @"Memory cards" };
    }
    *why = @"Unsupported file type.";
    return nil;
}

// A warning for a cover that matches no game (covers are found by the game's file name or serial).
static NSString *CoverNote(NSString *name) {
    if (![@[ @"jpg", @"jpeg", @"png" ] containsObject:name.pathExtension.lowercaseString]) return nil;
    NSString *base = name.stringByDeletingPathExtension;
    __block BOOL found = NO;
    dispatch_sync(dispatch_get_main_queue(), ^{
        for (CxGame *g in [CxLibrary shared].games)
            if ([g.key caseInsensitiveCompare:base] == NSOrderedSame || [g.serial isEqualToString:base]) found = YES;
    });
    return found ? nil : @"No game with this name yet: a cover must have the same name as its game file.";
}

static void LibraryChanged(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        CxCoversInvalidate(nil);
        [[CxLibrary shared] rescanForced];
    });
}

static BOOL MoveInPlace(NSString *from, NSString *to) {       // replaces an existing file in one step
    [[NSFileManager defaultManager] createDirectoryAtPath:to.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    return rename(from.fileSystemRepresentation, to.fileSystemRepresentation) == 0;
}

static NSString *Numbered(NSString *path, int n) {          // "Game.bin" -> "Game (2).bin"
    NSString *name = [NSString stringWithFormat:@"%@ (%d)", path.lastPathComponent.stringByDeletingPathExtension, n];
    return [path.stringByDeletingLastPathComponent stringByAppendingPathComponent:[name stringByAppendingPathExtension:path.pathExtension]];
}
static void Relink(NSString *file, NSString *ext, NSDictionary<NSString *, NSString *> *renamed) {
    BOOL cue = [ext isEqualToString:@"cue"], m3u = [ext isEqualToString:@"m3u"];
    if (!cue && !m3u) return;
    NSStringEncoding enc = NSUTF8StringEncoding;
    NSString *text = [NSString stringWithContentsOfFile:file encoding:enc error:nil];
    if (!text) text = [NSString stringWithContentsOfFile:file encoding:(enc = NSISOLatin1StringEncoding) error:nil];
    if (!text) return;
    NSMutableArray *lines = [[text componentsSeparatedByString:@"\n"] mutableCopy];
    for (NSUInteger i = 0; i < lines.count; i++) {
        NSString *l = lines[i], *bare = [l stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        for (NSString *old in renamed) {
            if (cue) {
                l = [l stringByReplacingOccurrencesOfString:[NSString stringWithFormat:@"\"%@\"", old] withString:[NSString stringWithFormat:@"\"%@\"", renamed[old]]];
                l = [l stringByReplacingOccurrencesOfString:[NSString stringWithFormat:@"FILE %@ ", old] withString:[NSString stringWithFormat:@"FILE \"%@\" ", renamed[old]]];
            } else if ([bare isEqualToString:old]) l = renamed[old];
        }
        lines[i] = l;
    }
    [[lines componentsJoinedByString:@"\n"] writeToFile:file atomically:YES encoding:enc error:nil];
}

// Unpacks an uploaded archive. Returns the reply for the page; @"conflicts" means it is waiting for an answer.
static NSDictionary *ImportArchive(NSString *path, NSString *name, NSString *mode) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *err = nil;
    NSArray *entries = CxArchiveList(path, &err);
    if (!entries) return @{ @"error": err ?: @"The archive could not be read." };

    // a skin is an archive with an info.json: its whole folder goes to skins/<name>
    NSString *skinRoot = nil;
    for (NSDictionary *e in entries) {
        NSString *n = e[@"name"];
        if ([n.lastPathComponent caseInsensitiveCompare:@"info.json"] == NSOrderedSame && ![n hasPrefix:@"__MACOSX"]) { skinRoot = n.stringByDeletingLastPathComponent; break; }
    }
    NSString *skinName = skinRoot.length ? skinRoot.lastPathComponent : name.stringByDeletingPathExtension;
    NSString *skinDir = skinRoot && CxImportSafeName(skinName) ? [CxDir(@"skins") stringByAppendingPathComponent:skinName] : nil;
    if (skinRoot && !skinDir) return @{ @"error": @"The skin's folder name cannot be used." };

    NSMutableDictionary<NSNumber *, NSString *> *plan = [NSMutableDictionary dictionary];
    NSMutableArray *skipped = [NSMutableArray array], *conflicts = [NSMutableArray array], *notes = [NSMutableArray array];
    NSMutableSet *taken = [NSMutableSet set];
    unsigned long long total = 0;
    for (NSDictionary *e in entries) {
        NSString *n = e[@"name"], *base = n.lastPathComponent, *dest = nil;
        if ([n hasPrefix:@"__MACOSX"] || [base hasPrefix:@"."]) continue;
        unsigned long long size = [e[@"size"] unsignedLongLongValue];
        if (skinDir) {
            NSString *prefix = skinRoot.length ? [skinRoot stringByAppendingString:@"/"] : @"";
            if (prefix.length && ![n hasPrefix:prefix]) continue;
            NSString *rel = [n substringFromIndex:prefix.length];
            BOOL ok = YES;
            for (NSString *part in [rel componentsSeparatedByString:@"/"]) if (!CxImportSafeName(part)) ok = NO;
            if (ok) dest = [skinDir stringByAppendingPathComponent:rel];
        } else {
            NSString *why = nil;
            NSDictionary *r = Route(base, size, &why);
            if (!r) { [skipped addObject:[NSString stringWithFormat:@"%@: %@", base, why]]; continue; }
            dest = [r[@"dir"] stringByAppendingPathComponent:base];
            NSString *note = CoverNote(base);
            if (note) [notes addObject:[NSString stringWithFormat:@"%@: %@", base, note]];
        }
        if (!dest || [taken containsObject:dest.lowercaseString]) { [skipped addObject:[base stringByAppendingString:@": duplicate or bad name"]]; continue; }
        [taken addObject:dest.lowercaseString];
        plan[e[@"index"]] = dest; total += size;
        if (!skinDir && Exists(dest)) [conflicts addObject:base];
    }
    if (skinDir && Exists(skinDir)) [conflicts addObject:[@"skin " stringByAppendingString:skinName]];
    if (!plan.count) return @{ @"error": @"Nothing in the archive can be used.", @"skipped": skipped };

    if (conflicts.count && [mode isEqualToString:@"ask"]) return @{ @"conflicts": conflicts };
    if (conflicts.count && [mode isEqualToString:@"skip"]) {
        if (skinDir) return @{ @"saved": @[], @"skipped": conflicts };
        for (NSNumber *k in [plan allKeys])
            if (Exists(plan[k])) { [skipped addObject:[plan[k].lastPathComponent stringByAppendingString:@": already there"]]; [plan removeObjectForKey:k]; }
    }
    NSMutableDictionary<NSString *, NSString *> *renamed = [NSMutableDictionary dictionary];     // old file name -> new
    if (conflicts.count && [mode isEqualToString:@"rename"]) {
        if (skinDir) {
            NSString *fresh = nil; int n = 2;
            do { fresh = [NSString stringWithFormat:@"%@ (%d)", skinName, n++]; } while (Exists([CxDir(@"skins") stringByAppendingPathComponent:fresh]));
            NSString *to = [CxDir(@"skins") stringByAppendingPathComponent:fresh];
            for (NSNumber *k in [plan allKeys]) plan[k] = [to stringByAppendingPathComponent:[plan[k] substringFromIndex:skinDir.length + 1]];
            skinDir = to; skinName = fresh;
        } else {
            for (int n = 2; ; n++) {
                BOOL clash = NO;
                for (NSNumber *k in plan) if (Exists(Numbered(plan[k], n))) clash = YES;
                if (clash) continue;
                for (NSNumber *k in [plan allKeys]) {
                    NSString *to = Numbered(plan[k], n);
                    renamed[plan[k].lastPathComponent] = to.lastPathComponent;
                    plan[k] = to;
                }
                break;
            }
        }
    }
    if (total + (20ull << 20) > CxImportFreeSpace()) return @{ @"error": [NSString stringWithFormat:@"Not enough free space on the %@ to unpack this.", CxDeviceName()] };

    // unpack next to nothing first, so a damaged archive leaves no half files behind
    NSString *stage = [CxImportTempDir() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
    [fm createDirectoryAtPath:stage withIntermediateDirectories:YES attributes:nil error:nil];
    NSMutableDictionary *staged = [NSMutableDictionary dictionary];
    for (NSNumber *k in plan) staged[k] = [stage stringByAppendingPathComponent:k.stringValue];
    if (!CxArchiveExtract(path, staged, &err)) { [fm removeItemAtPath:stage error:nil]; return @{ @"error": err ?: @"Unpacking failed." }; }
    if (renamed.count)
        for (NSNumber *k in plan) Relink(staged[k], plan[k].pathExtension.lowercaseString, renamed);
    if (skinDir) [fm removeItemAtPath:skinDir error:nil];
    NSMutableArray *saved = [NSMutableArray array];
    for (NSNumber *k in plan) {
        if (MoveInPlace(staged[k], plan[k])) [saved addObject:plan[k].lastPathComponent];
        else [skipped addObject:[plan[k].lastPathComponent stringByAppendingString:@": could not be saved"]];
    }
    [fm removeItemAtPath:stage error:nil];
    LibraryChanged();
    if (skinDir) return @{ @"saved": @[ [@"skin " stringByAppendingString:skinName] ], @"skipped": skipped };
    return @{ @"saved": saved, @"skipped": skipped, @"notes": notes };
}


#pragma mark - Public

static dispatch_queue_t Queue(void) {                 // one import at a time
    static dispatch_queue_t q; static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("cx.import", NULL); });
    return q;
}

static NSString *Suggestion(NSString *dir, NSString *name) {
    for (int n = 2; ; n++) {
        NSString *p = Numbered([dir stringByAppendingPathComponent:name], n);
        if (!Exists(p)) return p.lastPathComponent;
    }
}

NSDictionary *CxImportCheck(NSString *name, unsigned long long size) {
    if (!name.length || !CxImportSafeName(name)) return @{ @"error": @"That file name cannot be used." };
    if (CxImportIsArchive(name)) return @{ @"folder": @"Unpack and sort", @"exists": @NO };
    NSString *why = nil;
    NSDictionary *r = Route(name, size, &why);
    if (!r) return @{ @"error": why ?: @"Unsupported file." };
    BOOL there = Exists([r[@"dir"] stringByAppendingPathComponent:name]);
    return @{ @"folder": r[@"label"], @"exists": @(there), @"suggestion": there ? Suggestion(r[@"dir"], name) : name };
}

NSDictionary *CxImportFile(NSString *path, NSString *name, NSString *mode) {
    __block NSDictionary *result = nil;
    dispatch_sync(Queue(), ^{ @autoreleasepool {
        NSFileManager *fm = [NSFileManager defaultManager];
        if (CxImportIsArchive(name)) {
            result = ImportArchive(path, name, mode);
            if (!result[@"conflicts"]) [fm removeItemAtPath:path error:nil];      // unpacked: the archive is not kept
            return;
        }
        NSString *why = nil;
        NSDictionary *r = CxImportSafeName(name) ? Route(name, [[fm attributesOfItemAtPath:path error:nil] fileSize], &why) : nil;
        NSString *dest = [r[@"dir"] stringByAppendingPathComponent:name];
        if (!r) result = @{ @"error": why ?: @"That file name cannot be used." };
        else if (Exists(dest) && ![mode isEqualToString:@"replace"]) result = @{ @"error": [NSString stringWithFormat:@"That file is already on the %@.", CxDeviceName()] };
        else if (MoveInPlace(path, dest)) {
            NSString *note = CoverNote(name);
            result = @{ @"saved": @[ name ], @"folder": r[@"label"], @"notes": note ? @[ note ] : @[] };
            LibraryChanged();
        } else result = @{ @"error": @"The file could not be saved." };
        [fm removeItemAtPath:path error:nil];
    } });
    return result;
}
