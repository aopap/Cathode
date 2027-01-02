// CxArchive.m - zip through zlib, 7z through the LZMA SDK (lzma/, public domain, Igor Pavlov).
// The SDK's own SzArEx_Extract unpacks a whole solid block into memory, which a 700 MB game would not survive on a
// 512 MB iPad, so the 7z data is decoded here as a stream.
#define Z7_DECL_Int32_AS_long    // UInt32 must match the one Apple's headers define
#import "Cathode.h"
#import "CxArchive.h"
#import <zlib.h>
#include <sys/stat.h>
#include "lzma/7z.h"
#include "lzma/7zCrc.h"
#include "lzma/LzmaDec.h"
#include "lzma/Lzma2Dec.h"

#define CHUNK (256 * 1024)
#define MAX_DICT (128u << 20)

static void *SzA(ISzAllocPtr p, size_t n) { (void)p; return n ? malloc(n) : NULL; }
static void SzF(ISzAllocPtr p, void *a) { (void)p; free(a); }
static const ISzAlloc gAlloc = { SzA, SzF };

static uint32_t LE16(const uint8_t *p) { return p[0] | p[1] << 8; }
static uint32_t LE32(const uint8_t *p) { return p[0] | p[1] << 8 | p[2] << 16 | (uint32_t)p[3] << 24; }

static BOOL Is7z(NSString *path) {
    FILE *f = fopen(path.fileSystemRepresentation, "rb");
    if (!f) return NO;
    uint8_t h[6] = {0}; size_t n = fread(h, 1, 6, f); fclose(f);
    static const uint8_t sig[6] = { '7', 'z', 0xBC, 0xAF, 0x27, 0x1C };
    return n == 6 && !memcmp(h, sig, 6);
}

#pragma mark - zip

// Calls visit for every entry of the central directory.
static BOOL ZipWalk(FILE *f, NSString **error, BOOL (^visit)(uint32_t index, NSString *name, uint32_t method, uint32_t crc, uint32_t csize, uint32_t usize, uint32_t offset)) {
    fseeko(f, 0, SEEK_END);
    off_t len = ftello(f), tail = len < 65557 ? len : 65557;
    NSMutableData *t = [NSMutableData dataWithLength:(NSUInteger)tail];
    fseeko(f, len - tail, SEEK_SET);
    const uint8_t *p = t.bytes;
    if (tail < 22 || fread(t.mutableBytes, 1, (size_t)tail, f) != (size_t)tail) { *error = @"Not a zip file."; return NO; }
    off_t i = tail - 22;
    while (i >= 0 && LE32(p + i) != 0x06054b50) i--;
    if (i < 0) { *error = @"Not a zip file, or it is incomplete."; return NO; }
    uint32_t count = LE16(p + i + 10), dirSize = LE32(p + i + 12), dirOff = LE32(p + i + 16);
    if (count == 0xFFFF || dirOff == 0xFFFFFFFF) { *error = @"Zip64 archives are not supported. Use .7z or a smaller zip."; return NO; }
    if (dirSize > (4u << 20) || (off_t)dirOff + dirSize > len) { *error = @"The zip directory is damaged."; return NO; }
    NSMutableData *d = [NSMutableData dataWithLength:dirSize];
    fseeko(f, dirOff, SEEK_SET);
    if (fread(d.mutableBytes, 1, dirSize, f) != dirSize) { *error = @"The zip directory is damaged."; return NO; }
    const uint8_t *e = d.bytes;
    uint32_t pos = 0;
    for (uint32_t n = 0; n < count; n++) {
        if (pos + 46 > dirSize || LE32(e + pos) != 0x02014b50) { *error = @"The zip directory is damaged."; return NO; }
        uint32_t flags = LE16(e + pos + 8), nl = LE16(e + pos + 28), xl = LE16(e + pos + 30), cl = LE16(e + pos + 32);
        if (pos + 46 + nl > dirSize) { *error = @"The zip directory is damaged."; return NO; }
        NSString *name = [[NSString alloc] initWithBytes:e + pos + 46 length:nl encoding:NSUTF8StringEncoding]
                      ?: [[NSString alloc] initWithBytes:e + pos + 46 length:nl encoding:NSISOLatin1StringEncoding];
        if (flags & 1) { *error = @"Password protected archives are not supported."; return NO; }
        if (!visit(n, name, LE16(e + pos + 10), LE32(e + pos + 16), LE32(e + pos + 20), LE32(e + pos + 24), LE32(e + pos + 42))) return NO;
        pos += 46 + nl + xl + cl;
    }
    return YES;
}

static BOOL ZipUnpackOne(FILE *f, uint32_t method, uint32_t crc, uint32_t csize, uint32_t usize, uint32_t offset, NSString *dest, NSString **error) {
    uint8_t h[30];
    fseeko(f, offset, SEEK_SET);
    if (fread(h, 1, 30, f) != 30 || LE32(h) != 0x04034b50) { *error = @"The zip file is damaged."; return NO; }
    fseeko(f, (off_t)offset + 30 + LE16(h + 26) + LE16(h + 28), SEEK_SET);
    if (method != 0 && method != 8) { *error = @"This zip uses a compression method that is not supported (use Deflate)."; return NO; }
    FILE *o = fopen(dest.fileSystemRepresentation, "wb");
    if (!o) { *error = @"Could not write the file."; return NO; }
    uint8_t *in = malloc(CHUNK), *out = malloc(CHUNK);
    z_stream z; memset(&z, 0, sizeof z);
    BOOL ok = (method == 0 || inflateInit2(&z, -MAX_WBITS) == Z_OK);
    uint32_t left = csize, sum = (uint32_t)crc32(0, NULL, 0); uint64_t total = 0; int state = Z_OK;
    while (ok && left) {
        size_t n = left < CHUNK ? left : CHUNK;
        if (fread(in, 1, n, f) != n) { ok = NO; break; }
        left -= (uint32_t)n;
        if (method == 0) { ok = fwrite(in, 1, n, o) == n; sum = (uint32_t)crc32(sum, in, (uInt)n); total += n; continue; }
        z.next_in = in; z.avail_in = (uInt)n;
        do {
            z.next_out = out; z.avail_out = CHUNK;
            state = inflate(&z, Z_NO_FLUSH);
            if (state != Z_OK && state != Z_STREAM_END && state != Z_BUF_ERROR) { ok = NO; break; }
            size_t got = CHUNK - z.avail_out;
            if (got && fwrite(out, 1, got, o) != got) { ok = NO; break; }
            sum = (uint32_t)crc32(sum, out, (uInt)got); total += got;
        } while (z.avail_out == 0);
    }
    if (method == 8) inflateEnd(&z);
    free(in); free(out);
    if (fclose(o)) ok = NO;
    if (ok && (total != usize || sum != crc)) ok = NO;
    if (!ok) *error = [NSString stringWithFormat:@"Unpacking failed: the archive is damaged or the %@ is out of space.", CxDeviceName()];
    return ok;
}

#pragma mark - 7z

typedef struct { ISeekInStream vt; FILE *f; } CxSeek;
static SRes SeekRead(ISeekInStreamPtr p, void *buf, size_t *size) {
    CxSeek *s = (CxSeek *)(void *)p;
    *size = fread(buf, 1, *size, s->f);
    return ferror(s->f) ? SZ_ERROR_READ : SZ_OK;
}
static SRes SeekSeek(ISeekInStreamPtr p, Int64 *pos, ESzSeek origin) {
    CxSeek *s = (CxSeek *)(void *)p;
    if (fseeko(s->f, (off_t)*pos, origin == SZ_SEEK_SET ? SEEK_SET : (origin == SZ_SEEK_CUR ? SEEK_CUR : SEEK_END))) return SZ_ERROR_READ;
    *pos = ftello(s->f);
    return SZ_OK;
}

typedef struct { CxSeek in; CLookToRead2 look; CSzArEx db; Byte *buf; BOOL open; } CxSz;
static void SzCloseArc(CxSz *a) {
    if (a->open) SzArEx_Free(&a->db, &gAlloc);
    if (a->in.f) fclose(a->in.f);
    free(a->buf); free(a);
}
static CxSz *SzOpenArc(NSString *path, NSString **error) {
    static dispatch_once_t once; dispatch_once(&once, ^{ CrcGenerateTable(); });
    CxSz *a = calloc(1, sizeof *a);
    a->in.f = fopen(path.fileSystemRepresentation, "rb");
    a->in.vt.Read = SeekRead; a->in.vt.Seek = SeekSeek;
    a->buf = malloc(CHUNK);
    LookToRead2_CreateVTable(&a->look, False);
    a->look.buf = a->buf; a->look.bufSize = CHUNK; a->look.realStream = &a->in.vt;
    LookToRead2_INIT(&a->look);
    SzArEx_Init(&a->db);
    if (!a->in.f || SzArEx_Open(&a->db, &a->look.vt, &gAlloc, &gAlloc) != SZ_OK) {
        *error = @"This .7z could not be read (damaged, password protected or an unsupported header)."; SzCloseArc(a); return NULL;
    }
    a->open = YES;
    return a;
}
static NSString *SzName(const CSzArEx *db, UInt32 i) {
    size_t n = SzArEx_GetFileNameUtf16(db, i, NULL);
    NSMutableData *d = [NSMutableData dataWithLength:n * 2];
    SzArEx_GetFileNameUtf16(db, i, d.mutableBytes);
    return n > 1 ? [NSString stringWithCharacters:d.bytes length:n - 1] : @"";
}

// Takes the decoded bytes of one folder (solid block) and cuts them into its files.
typedef struct { const CSzArEx *db; UInt32 folder, file; UInt64 left; UInt32 crc; FILE *out; BOOL failed; } CxSplit;
static void SplitNext(CxSplit *s, NSDictionary *dest) {            // open the next file of this folder
    for (s->file++; s->file < s->db->NumFiles; s->file++) {
        if (s->db->FileToFolder[s->file] != s->folder || SzArEx_IsDir(s->db, s->file)) continue;
        s->left = SzArEx_GetFileSize(s->db, s->file); s->crc = CRC_INIT_VAL;
        NSString *p = dest[@(s->file)];
        s->out = p ? fopen(p.fileSystemRepresentation, "wb") : NULL;
        if (p && !s->out) s->failed = YES;
        return;
    }
    s->left = 0;
}
static void SplitFinish(CxSplit *s) {
    if (s->out && fclose(s->out)) s->failed = YES;
    s->out = NULL;
    if (s->file < s->db->NumFiles && SzBitWithVals_Check(&s->db->CRCs, s->file) && CRC_GET_DIGEST(s->crc) != s->db->CRCs.Vals[s->file]) s->failed = YES;
}
static void SplitPut(CxSplit *s, NSDictionary *dest, const Byte *p, size_t n) {
    while (n && !s->failed && s->file < s->db->NumFiles) {
        size_t take = s->left < n ? (size_t)s->left : n;
        if (s->out && fwrite(p, 1, take, s->out) != take) s->failed = YES;
        s->crc = CrcUpdate(s->crc, p, take);
        p += take; n -= take; s->left -= take;
        while (!s->left && s->file < s->db->NumFiles && !s->failed) { SplitFinish(s); SplitNext(s, dest); }
    }
}

static BOOL SzDecodeFolder(CxSz *a, UInt32 fo, NSDictionary *dest, NSString **error) {
    const CSzAr *db = &a->db.db;
    const Byte *coders = db->CodersData + db->FoCodersOffsets[fo];
    CSzData sd = { coders, db->FoCodersOffsets[fo + 1] - db->FoCodersOffsets[fo] };
    CSzFolder folder;
    if (SzGetNextFolderItem(&folder, &sd) != SZ_OK) { *error = @"The .7z is damaged."; return NO; }
    UInt32 method = folder.Coders[0].MethodID;
    if (folder.NumCoders != 1 || (method != 0 && method != 0x21 && method != 0x030101)) {
        *error = @"This .7z uses a filter or method that is not supported. Compress it with LZMA2 and no filters."; return NO;
    }
    const Byte *props = coders + folder.Coders[0].PropsOffset;
    UInt32 pi = db->FoStartPackStreamIndex[fo];
    UInt64 start = a->db.dataPos + db->PackPositions[pi], packLeft = db->PackPositions[pi + 1] - db->PackPositions[pi];
    UInt64 unpackLeft = SzAr_GetFolderUnpackSize(db, fo);

    CLzmaDec l1; CLzma2Dec l2; LzmaDec_CONSTRUCT(&l1); Lzma2Dec_CONSTRUCT(&l2);
    if (method == 0x030101) {                       // LZMA: never allocate a dictionary larger than the data
        Byte pr[5]; memcpy(pr, props, 5);
        UInt32 dict = LE32(pr + 1);
        if (dict > unpackLeft) dict = unpackLeft < 4096 ? 4096 : (UInt32)unpackLeft;
        if (dict > MAX_DICT) { *error = [NSString stringWithFormat:@"The .7z dictionary is too large for this %@. Compress it with 64 MB or less.", CxDeviceName()]; return NO; }
        memcpy(pr + 1, &dict, 4);
        if (LzmaDec_Allocate(&l1, pr, 5, &gAlloc) != SZ_OK) { *error = @"Not enough memory to unpack."; return NO; }
        LzmaDec_Init(&l1);
    } else if (method == 0x21) {
        Byte prop = props[0];
        while (prop > 0 && ((UInt64)(2 | ((prop - 1) & 1)) << ((prop - 1) / 2 + 11)) >= unpackLeft) prop--;
        UInt64 dict = prop >= 40 ? 0xFFFFFFFFu : ((UInt64)(2 | (prop & 1)) << (prop / 2 + 11));
        if (dict > MAX_DICT) { *error = [NSString stringWithFormat:@"The .7z dictionary is too large for this %@. Compress it with 64 MB or less.", CxDeviceName()]; return NO; }
        if (Lzma2Dec_Allocate(&l2, prop, &gAlloc) != SZ_OK) { *error = @"Not enough memory to unpack."; return NO; }
        Lzma2Dec_Init(&l2);
    }

    CxSplit s = { &a->db, fo, (UInt32)-1, 0, CRC_INIT_VAL, NULL, NO };
    SplitNext(&s, dest);
    while (!s.left && s.file < a->db.NumFiles && !s.failed) { SplitFinish(&s); SplitNext(&s, dest); }   // empty files

    Byte *in = malloc(CHUNK), *out = malloc(CHUNK);
    size_t have = 0, used = 0;
    BOOL ok = fseeko(a->in.f, (off_t)start, SEEK_SET) == 0;
    while (ok && unpackLeft && !s.failed) {
        if (used == have && packLeft) {
            have = fread(in, 1, packLeft < CHUNK ? (size_t)packLeft : CHUNK, a->in.f); used = 0;
            if (!have) { ok = NO; break; }
            packLeft -= have;
        }
        SizeT outLen = unpackLeft < CHUNK ? (SizeT)unpackLeft : CHUNK, inLen = have - used;
        ELzmaStatus status;
        SRes r = SZ_OK;
        if (method == 0x030101) r = LzmaDec_DecodeToBuf(&l1, out, &outLen, in + used, &inLen, LZMA_FINISH_ANY, &status);
        else if (method == 0x21) r = Lzma2Dec_DecodeToBuf(&l2, out, &outLen, in + used, &inLen, LZMA_FINISH_ANY, &status);
        else { outLen = inLen = inLen < outLen ? inLen : outLen; memcpy(out, in + used, outLen); }
        if (r != SZ_OK || (!inLen && !outLen)) { ok = NO; break; }
        used += inLen; unpackLeft -= outLen;
        SplitPut(&s, dest, out, outLen);
    }
    free(in); free(out);
    if (s.out) fclose(s.out);
    if (method == 0x030101) LzmaDec_Free(&l1, &gAlloc);
    if (method == 0x21) Lzma2Dec_Free(&l2, &gAlloc);
    if (!ok || s.failed) { *error = [NSString stringWithFormat:@"Unpacking failed: the archive is damaged or the %@ is out of space.", CxDeviceName()]; return NO; }
    return YES;
}

#pragma mark - Both

NSArray<NSDictionary *> *CxArchiveList(NSString *path, NSString **error) {
    NSMutableArray *list = [NSMutableArray array];
    if (Is7z(path)) {
        CxSz *a = SzOpenArc(path, error);
        if (!a) return nil;
        for (UInt32 i = 0; i < a->db.NumFiles; i++)
            if (!SzArEx_IsDir(&a->db, i)) [list addObject:@{ @"index": @(i), @"name": SzName(&a->db, i), @"size": @(SzArEx_GetFileSize(&a->db, i)) }];
        SzCloseArc(a);
        return list;
    }
    FILE *f = fopen(path.fileSystemRepresentation, "rb");
    if (!f) { *error = @"Could not open the archive."; return nil; }
    BOOL ok = ZipWalk(f, error, ^BOOL(uint32_t i, NSString *name, uint32_t m, uint32_t crc, uint32_t cs, uint32_t us, uint32_t off) {
        if (name.length && ![name hasSuffix:@"/"]) [list addObject:@{ @"index": @(i), @"name": name, @"size": @(us) }];
        return YES;
    });
    fclose(f);
    return ok ? list : nil;
}

BOOL CxArchiveExtract(NSString *path, NSDictionary<NSNumber *, NSString *> *destinations, NSString **error) {
    if (Is7z(path)) {
        CxSz *a = SzOpenArc(path, error);
        if (!a) return NO;
        BOOL ok = YES;
        for (NSNumber *k in destinations) {         // files without data have no folder
            UInt32 i = k.unsignedIntValue;
            if (a->db.FileToFolder[i] == (UInt32)-1) [[NSData data] writeToFile:destinations[k] atomically:NO];
        }
        for (UInt32 fo = 0; fo < a->db.db.NumFolders && ok; fo++) {
            BOOL wanted = NO;
            for (NSNumber *k in destinations) if (a->db.FileToFolder[k.unsignedIntValue] == fo) wanted = YES;
            if (wanted) ok = SzDecodeFolder(a, fo, destinations, error);
        }
        SzCloseArc(a);
        return ok;
    }
    FILE *f = fopen(path.fileSystemRepresentation, "rb");
    if (!f) { *error = @"Could not open the archive."; return NO; }
    __block NSString *failure = nil;
    BOOL ok = ZipWalk(f, error, ^BOOL(uint32_t i, NSString *name, uint32_t m, uint32_t crc, uint32_t cs, uint32_t us, uint32_t off) {
        NSString *dest = destinations[@(i)];
        if (!dest) return YES;
        off_t here = ftello(f);
        NSString *e = nil;
        BOOL done = ZipUnpackOne(f, m, crc, cs, us, off, dest, &e);
        fseeko(f, here, SEEK_SET);
        if (!done) failure = e;
        return done;
    });
    if (failure) *error = failure;
    fclose(f);
    return ok;
}
