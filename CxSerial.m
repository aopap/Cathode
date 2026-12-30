// CxSerial.m - Worker 1
#import "CxSerial.h"
#import "Cathode.h"
#include <dlfcn.h>
#include <fcntl.h>
#include <unistd.h>
#include <stdlib.h>
#include <string.h>

#if CX_BUNDLED_LIBCHDR
#include "chd.h"      // from pcsx_rearmed/deps/libchdr/include/libchdr (see NOTES_worker1.md)
#endif

#pragma mark - libchdr bridge (dlsym from the core first, bundled copy as fallback)

// Mirror of the first fields of libchdr's chd_header (stable across libchdr versions).
typedef struct { uint32_t length, version, flags; uint32_t compression[4]; uint32_t hunkbytes, totalhunks; } CxChdHdr;
typedef int          (*CxChdOpenFn)(const char *, int, void *, void **);
typedef void         (*CxChdCloseFn)(void *);
typedef const void  *(*CxChdHeaderFn)(void *);
typedef int          (*CxChdReadFn)(void *, uint32_t, void *);

static CxChdOpenFn   s_chdOpen;
static CxChdCloseFn  s_chdClose;
static CxChdHeaderFn s_chdHeader;
static CxChdReadFn   s_chdRead;

static BOOL CxChdTryHandle(void *h) {
    if (!h) return NO;
    CxChdOpenFn o = (CxChdOpenFn)dlsym(h, "chd_open");
    CxChdCloseFn c = (CxChdCloseFn)dlsym(h, "chd_close");
    CxChdHeaderFn g = (CxChdHeaderFn)dlsym(h, "chd_get_header");
    CxChdReadFn r = (CxChdReadFn)dlsym(h, "chd_read");
    if (o && c && g && r) { s_chdOpen = o; s_chdClose = c; s_chdHeader = g; s_chdRead = r; return YES; }
    return NO;
}

static BOOL CxChdAvailable(void) {
    static dispatch_once_t once;
    static BOOL ok = NO;
    dispatch_once(&once, ^{
        if (CxChdTryHandle(RTLD_DEFAULT)) { ok = YES; return; }
        NSBundle *b = [NSBundle mainBundle];
        NSMutableArray *dirs = [NSMutableArray array];
        if (b.bundlePath) [dirs addObject:b.bundlePath];
        if (b.resourcePath) [dirs addObject:b.resourcePath];
        if (b.bundlePath) [dirs addObject:[b.bundlePath stringByAppendingPathComponent:@"Frameworks"]];
        [dirs addObject:CxDir(@"system")];
        NSFileManager *fm = [NSFileManager defaultManager];
        for (NSString *d in dirs) {
            for (NSString *n in @[@"pcsx_rearmed_libretro.dylib", @"pcsx_rearmed_libretro_ios.dylib"]) {
                NSString *p = [d stringByAppendingPathComponent:n];
                if (![fm fileExistsAtPath:p]) continue;
                void *h = dlopen(p.fileSystemRepresentation, RTLD_LAZY | RTLD_LOCAL);
                if (CxChdTryHandle(h)) { ok = YES; return; }
            }
        }
#if CX_BUNDLED_LIBCHDR
        s_chdOpen = (CxChdOpenFn)chd_open;
        s_chdClose = (CxChdCloseFn)chd_close;
        s_chdHeader = (CxChdHeaderFn)chd_get_header;
        s_chdRead = (CxChdReadFn)chd_read;
        ok = YES;
#endif
    });
    return ok;
}

#pragma mark - Sector-level image access (raw files and CHD)

typedef struct {
    int fd;                       // raw file
    void *chd;                    // CHD handle
    BOOL isChd;
    uint32_t hunkBytes, framesPerHunk, totalHunks;
    uint8_t *hunk;
    long long hunkNum;
    uint32_t secSize;             // physical sector size (2048, 2352 or 2448 for CHD)
    uint32_t dataOff;             // offset of the 2048 user bytes inside a physical sector
} CxImg;

static BOOL CxImgPhys(CxImg *im, unsigned long long sector, uint32_t off, void *buf, uint32_t len) {
    if (!im->isChd) {
        off_t pos = (off_t)(sector * (unsigned long long)im->secSize + off);
        ssize_t n = pread(im->fd, buf, len, pos);
        return n == (ssize_t)len;
    }
    if (off + len > 2448) return NO;
    unsigned long long hn = sector / im->framesPerHunk;
    if (hn >= im->totalHunks) return NO;
    if (im->hunkNum != (long long)hn) {
        if (s_chdRead(im->chd, (uint32_t)hn, im->hunk) != 0) return NO;
        im->hunkNum = (long long)hn;
    }
    memcpy(buf, im->hunk + (size_t)(sector % im->framesPerHunk) * 2448 + off, len);
    return YES;
}

// Reads from the 2048-byte user-data view of the disc (LBA + byte offset).
static BOOL CxImgRead(CxImg *im, unsigned long long lba, uint32_t off, void *buf, uint32_t len) {
    uint8_t *p = (uint8_t *)buf;
    while (len > 0) {
        unsigned long long l = lba + off / 2048;
        uint32_t o = off % 2048;
        uint32_t n = 2048 - o;
        if (n > len) n = len;
        if (!CxImgPhys(im, l, im->dataOff + o, p, n)) return NO;
        p += n; len -= n; off += n;
    }
    return YES;
}

static void CxImgDetect(CxImg *im) {
    static const uint8_t sync[12] = {0x00,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0x00};
    im->secSize = im->isChd ? 2448 : 2048;
    im->dataOff = 0;
    uint8_t h[16];
    if (!CxImgPhys(im, 0, 0, h, 16)) return;
    if (memcmp(h, sync, 12) == 0) {
        if (!im->isChd) im->secSize = 2352;
        im->dataOff = (h[15] == 2) ? 24 : 16;     // MODE2 -> 24, MODE1 -> 16
    }
}

static BOOL CxImgOpen(CxImg *im, NSString *path, BOOL chd) {
    memset(im, 0, sizeof(*im));
    im->fd = -1;
    im->hunkNum = -1;
    if (chd) {
        if (!CxChdAvailable()) return NO;
        void *c = NULL;
        if (s_chdOpen(path.fileSystemRepresentation, 1 /* CHD_OPEN_READ */, NULL, &c) != 0 || !c) return NO;
        const CxChdHdr *h = (const CxChdHdr *)s_chdHeader(c);
        if (!h || h->hunkbytes == 0 || (h->hunkbytes % 2448) != 0) { s_chdClose(c); return NO; }
        im->hunk = (uint8_t *)malloc(h->hunkbytes);
        if (!im->hunk) { s_chdClose(c); return NO; }
        im->chd = c;
        im->isChd = YES;
        im->hunkBytes = h->hunkbytes;
        im->framesPerHunk = h->hunkbytes / 2448;
        im->totalHunks = h->totalhunks;
    } else {
        im->fd = open(path.fileSystemRepresentation, O_RDONLY);
        if (im->fd < 0) return NO;
    }
    CxImgDetect(im);
    return YES;
}

static void CxImgClose(CxImg *im) {
    if (im->fd >= 0) close(im->fd);
    if (im->chd && s_chdClose) s_chdClose(im->chd);
    if (im->hunk) free(im->hunk);
    memset(im, 0, sizeof(*im));
    im->fd = -1;
}

#pragma mark - Serial helpers

NSString *CxNormalizeSerial(NSString *name) {
    NSString *s = [[name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] uppercaseString];
    NSRange semi = [s rangeOfString:@";"];
    if (semi.location != NSNotFound) s = [s substringToIndex:semi.location];
    if (s.length == 0) return nil;
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"^[A-Z]{4}[_-][0-9]{3}\\.[0-9]{2}$" options:0 error:nil];
    if ([re numberOfMatchesInString:s options:0 range:NSMakeRange(0, s.length)] == 1) {
        NSString *t = [s stringByReplacingOccurrencesOfString:@"." withString:@""];
        t = [t stringByReplacingOccurrencesOfString:@"_" withString:@"-"];
        return t;      // SLUS-00776
    }
    NSMutableString *out = [NSMutableString string];
    for (NSUInteger i = 0; i < s.length; i++) {
        unichar c = [s characterAtIndex:i];
        if ((c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')) [out appendFormat:@"%C", c];
    }
    if (out.length == 0) return nil;
    NSRegularExpression *re2 = [NSRegularExpression regularExpressionWithPattern:@"^[A-Z]{4}[0-9]{5}$" options:0 error:nil];
    if ([re2 numberOfMatchesInString:out options:0 range:NSMakeRange(0, out.length)] == 1)
        return [NSString stringWithFormat:@"%@-%@", [out substringToIndex:4], [out substringFromIndex:4]];
    return out;
}

static uint32_t CxLE32(const uint8_t *p) { return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24); }

static NSString *CxBootFileFromCnf(NSString *cnf) {
    for (NSString *raw in [cnf componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
        NSRange eq = [raw rangeOfString:@"="];
        if (eq.location == NSNotFound) continue;
        NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
        NSString *key = [[[raw substringToIndex:eq.location] stringByTrimmingCharactersInSet:ws] uppercaseString];
        if (![key isEqualToString:@"BOOT"]) continue;              // not BOOT2 etc.
        NSString *val = [[raw substringFromIndex:eq.location + 1] stringByTrimmingCharactersInSet:ws];
        NSRange colon = [val rangeOfString:@":"];
        if (colon.location != NSNotFound) val = [val substringFromIndex:colon.location + 1];   // cdrom: / cdrom0:
        NSRange slash = [val rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"\\/"] options:NSBackwardsSearch];
        if (slash.location != NSNotFound) val = [val substringFromIndex:slash.location + 1];
        val = [val stringByTrimmingCharactersInSet:ws];
        if (val.length) return val;
    }
    return nil;
}

static NSString *CxSerialFromImage(CxImg *im) {
    uint8_t pvd[2048];
    if (!CxImgRead(im, 16, 0, pvd, 2048)) return nil;
    if (pvd[0] != 1 || memcmp(pvd + 1, "CD001", 5) != 0) return nil;
    uint32_t rootLba = CxLE32(pvd + 156 + 2);
    uint32_t rootSize = CxLE32(pvd + 156 + 10);
    if (rootSize == 0) return nil;
    if (rootSize > 128 * 1024) rootSize = 128 * 1024;
    uint8_t *dir = (uint8_t *)malloc(rootSize);
    if (!dir) return nil;
    NSString *result = nil;
    if (CxImgRead(im, rootLba, 0, dir, rootSize)) {
        uint32_t pos = 0;
        while (pos < rootSize) {
            uint8_t len = dir[pos];
            if (len == 0) { pos = (pos / 2048 + 1) * 2048; continue; }   // records never cross sectors
            if (pos + len > rootSize || len < 34) break;
            uint8_t nl = dir[pos + 32];
            if (nl > 0 && pos + 33 + nl <= rootSize) {
                NSString *n = [[NSString alloc] initWithBytes:dir + pos + 33 length:nl encoding:NSISOLatin1StringEncoding];
                if ([[n uppercaseString] hasPrefix:@"SYSTEM.CNF"]) {
                    uint32_t ext = CxLE32(dir + pos + 2), sz = CxLE32(dir + pos + 10);
                    if (sz > 4096) sz = 4096;
                    if (sz > 0) {
                        uint8_t *buf = (uint8_t *)calloc(sz + 1, 1);
                        if (buf) {
                            if (CxImgRead(im, ext, 0, buf, sz)) {
                                NSString *txt = [[NSString alloc] initWithBytes:buf length:sz encoding:NSISOLatin1StringEncoding];
                                NSString *boot = CxBootFileFromCnf(txt);
                                if (boot) result = CxNormalizeSerial(boot);
                            }
                            free(buf);
                        }
                    }
                    break;
                }
            }
            pos += len;
        }
    }
    free(dir);
    return result;
}

#pragma mark - cue / m3u parsing

static NSString *CxReadText(NSString *path) {
    NSData *d = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
    if (!d || d.length > (1 << 20)) return nil;
    NSString *s = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
    if (!s) s = [[NSString alloc] initWithData:d encoding:NSISOLatin1StringEncoding];
    if ([s hasPrefix:@"\uFEFF"]) s = [s substringFromIndex:1];
    return s;
}

static NSString *CxResolve(NSString *dir, NSString *name) {
    name = [name stringByReplacingOccurrencesOfString:@"\\" withString:@"/"];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *full = [dir stringByAppendingPathComponent:name];
    if ([fm fileExistsAtPath:full]) return full;
    NSString *last = name.lastPathComponent;
    full = [dir stringByAppendingPathComponent:last];
    if ([fm fileExistsAtPath:full]) return full;
    for (NSString *f in [fm contentsOfDirectoryAtPath:dir error:nil])
        if ([f caseInsensitiveCompare:last] == NSOrderedSame) return [dir stringByAppendingPathComponent:f];
    return nil;
}

static void CxParseCue(NSString *cue, NSArray **files, NSString **firstData) {
    NSMutableArray *all = [NSMutableArray array];
    NSString *cur = nil, *data = nil;
    NSString *dir = [cue stringByDeletingLastPathComponent];
    NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    for (NSString *raw in [(CxReadText(cue) ?: @"") componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
        NSString *l = [raw stringByTrimmingCharactersInSet:ws];
        NSString *u = [l uppercaseString];
        if ([u hasPrefix:@"FILE "]) {
            NSString *rest = [[l substringFromIndex:5] stringByTrimmingCharactersInSet:ws];
            NSString *name;
            if ([rest hasPrefix:@"\""]) {
                NSRange e = [rest rangeOfString:@"\"" options:0 range:NSMakeRange(1, rest.length - 1)];
                name = (e.location != NSNotFound) ? [rest substringWithRange:NSMakeRange(1, e.location - 1)] : [rest substringFromIndex:1];
            } else {
                NSRange sp = [rest rangeOfCharacterFromSet:ws];
                name = (sp.location != NSNotFound) ? [rest substringToIndex:sp.location] : rest;
            }
            cur = CxResolve(dir, name);
            if (cur && ![all containsObject:cur]) [all addObject:cur];
        } else if ([u hasPrefix:@"TRACK "] && !data && cur) {
            if ([u rangeOfString:@"AUDIO"].location == NSNotFound) data = cur;
        }
    }
    if (files) *files = all;
    if (firstData) *firstData = data;
}

static NSString *CxFirstM3UEntry(NSString *m3u) {
    NSString *dir = [m3u stringByDeletingLastPathComponent];
    NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    for (NSString *raw in [(CxReadText(m3u) ?: @"") componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
        NSString *l = [raw stringByTrimmingCharactersInSet:ws];
        if (l.length == 0 || [l hasPrefix:@"#"]) continue;
        return CxResolve(dir, l);
    }
    return nil;
}

#pragma mark - Public

static NSString *CxSerialDepth(NSString *path, int depth) {
    if (depth > 3 || path.length == 0) return nil;
    NSString *ext = [path.pathExtension lowercaseString];
    if ([ext isEqualToString:@"cue"]) {
        NSArray *files = nil; NSString *data = nil;
        CxParseCue(path, &files, &data);
        NSString *target = data ?: files.firstObject;
        if (!target) return nil;
        return CxSerialDepth(target, depth + 1);
    }
    if ([ext isEqualToString:@"m3u"]) {
        NSString *e = CxFirstM3UEntry(path);
        return e ? CxSerialDepth(e, depth + 1) : nil;
    }
    BOOL chd = [ext isEqualToString:@"chd"];
    if (!chd && !([ext isEqualToString:@"bin"] || [ext isEqualToString:@"img"] || [ext isEqualToString:@"iso"])) return nil;
    CxImg im;
    if (!CxImgOpen(&im, path, chd)) return nil;
    NSString *s = CxSerialFromImage(&im);
    CxImgClose(&im);
    return s;
}

NSString *CxSerialForPath(NSString *path) { @autoreleasepool { return CxSerialDepth(path, 0); } }

static void CxFilesDepth(NSString *path, int depth, NSMutableArray *out) {
    if (depth > 3 || !path) return;
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:path]) return;
    if (![out containsObject:path]) [out addObject:path];
    NSString *ext = [path.pathExtension lowercaseString];
    if ([ext isEqualToString:@"cue"]) {
        NSArray *files = nil;
        CxParseCue(path, &files, NULL);
        for (NSString *f in files) if (![out containsObject:f]) [out addObject:f];
    } else if ([ext isEqualToString:@"m3u"]) {
        NSString *dir = [path stringByDeletingLastPathComponent];
        NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
        for (NSString *raw in [(CxReadText(path) ?: @"") componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
            NSString *l = [raw stringByTrimmingCharactersInSet:ws];
            if (l.length == 0 || [l hasPrefix:@"#"]) continue;
            CxFilesDepth(CxResolve(dir, l), depth + 1, out);
        }
    }
}

NSArray<NSString *> *CxImageFilesForPath(NSString *path) {
    NSMutableArray *out = [NSMutableArray array];
    @autoreleasepool { CxFilesDepth(path, 0, out); }
    return out;
}
