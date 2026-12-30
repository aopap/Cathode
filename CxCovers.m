// CxCovers.m - Worker 1
#import "CxCovers.h"
#import "CxLibrary.h"
#import <ImageIO/ImageIO.h>

NSString *const CxCoverDidUpdateNotification = @"CxCoverDidUpdate";

static NSCache *sThumbs;
static NSMutableDictionary *sState;       // key -> @"pending" | @"none"
static NSMutableSet *sDownloading;
static dispatch_queue_t sDecodeQ;
static NSOperationQueue *sNetQ;
static NSObject *sLock;

static void CxCoversInit(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sThumbs = [NSCache new];
        sThumbs.totalCostLimit = 16 * 1024 * 1024;
        sState = [NSMutableDictionary dictionary];
        sDownloading = [NSMutableSet set];
        sDecodeQ = dispatch_queue_create("cathode.covers.decode", DISPATCH_QUEUE_SERIAL);
        sNetQ = [NSOperationQueue new];
        sNetQ.maxConcurrentOperationCount = 2;
        sNetQ.name = @"cathode.covers.net";
        sLock = [NSObject new];
    });
}

static void CxPostCover(NSString *key) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:CxCoverDidUpdateNotification object:key];
    });
}

UIImage *CxThumbnailAtPath(NSString *path, CGFloat maxPixel) {
    if (!path) return nil;
    CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
    if (!src) return nil;
    NSDictionary *opts = @{ (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                            (id)kCGImageSourceCreateThumbnailWithTransform: @YES,
                            (id)kCGImageSourceShouldCacheImmediately: @YES,
                            (id)kCGImageSourceThumbnailMaxPixelSize: @(maxPixel) };
    CGImageRef cg = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opts);
    CFRelease(src);
    if (!cg) return nil;
    UIImage *im = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    return im;
}

static NSString *CxFindCoverFile(NSString *key, NSString *serial) {
    NSString *dir = CxDir(@"covers");
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *base in @[key ?: @"", serial ?: @""]) {
        if (base.length == 0) continue;
        for (NSString *ext in @[@"jpg", @"jpeg", @"png"]) {
            NSString *p = [dir stringByAppendingPathComponent:[base stringByAppendingPathExtension:ext]];
            if ([fm fileExistsAtPath:p]) return p;
        }
    }
    return nil;
}

static NSString *CxSanitizeName(NSString *n) {
    NSMutableString *s = [n mutableCopy];
    for (NSString *c in @[@"&", @"*", @"/", @":", @"`", @"<", @">", @"?", @"\\", @"|", @"\""])
        [s replaceOccurrencesOfString:c withString:@"_" options:0 range:NSMakeRange(0, s.length)];
    return s;
}

// Synchronous (runs on the network operation queue). YES if a valid image was saved to dest.
static BOOL CxFetchBoxart(NSString *name, NSString *dest) {
    NSString *enc = [CxSanitizeName(name) stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLPathAllowedCharacterSet]];
    NSString *urlStr = [NSString stringWithFormat:@"http://thumbnails.libretro.com/Sony%%20-%%20PlayStation/Named_Boxarts/%@.png", enc];
    NSURL *url = [NSURL URLWithString:urlStr];
    if (!url) return NO;
    NSURLRequest *req = [NSURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:20];
    __block NSData *data = nil;
    __block NSInteger status = 0;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        data = d;
        if ([r isKindOfClass:[NSHTTPURLResponse class]]) status = [(NSHTTPURLResponse *)r statusCode];
        dispatch_semaphore_signal(sem);
    }] resume];
    dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
    if (status != 200 || data.length < 256) return NO;
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!src) return NO;
    BOOL valid = CGImageSourceGetCount(src) > 0;
    CFRelease(src);
    if (!valid) return NO;
    return [data writeToFile:dest atomically:YES];
}

static void CxLoadCover(NSString *key, NSString *serial, NSArray *names);

static void CxStartDownload(NSString *key, NSString *serial, NSArray *names) {
    @synchronized (sLock) {
        if ([sDownloading containsObject:key]) return;
        [sDownloading addObject:key];
    }
    [sNetQ addOperationWithBlock:^{
        NSString *dest = [CxDir(@"covers") stringByAppendingPathComponent:[key stringByAppendingPathExtension:@"png"]];
        BOOL ok = NO;
        for (NSString *n in names) if (CxFetchBoxart(n, dest)) { ok = YES; break; }
        @synchronized (sLock) {
            [sDownloading removeObject:key];
            if (!ok) sState[key] = @"none";
        }
        if (ok) CxLoadCover(key, serial, names);
    }];
}

static void CxLoadCover(NSString *key, NSString *serial, NSArray *names) {
    dispatch_async(sDecodeQ, ^{
        NSString *file = CxFindCoverFile(key, serial);
        if (!file) {
            // Only download if no downloaded file was just saved (CxFindCoverFile would have found it).
            CxStartDownload(key, serial, names);
            return;
        }
        UIImage *im = CxThumbnailAtPath(file, 320);
        @synchronized (sLock) {
            if (im) {
                [sThumbs setObject:im forKey:key cost:(NSUInteger)(im.size.width * im.size.height * 4)];
                [sState removeObjectForKey:key];
            } else {
                sState[key] = @"none";
            }
        }
        if (im) CxPostCover(key);
    });
}

UIImage *CxCoverForGame(CxGame *g) {
    CxCoversInit();
    NSString *key = g.key;
    if (key.length == 0) return nil;
    UIImage *im = [sThumbs objectForKey:key];
    if (im) return im;
    NSString *serial = g.serial;
    NSMutableArray *names = [NSMutableArray array];
    if (g.title.length) [names addObject:g.title];                       // gamedb (Redump) name first
    if (![names containsObject:key]) [names addObject:key];              // then the file base name
    @synchronized (sLock) {
        if (sState[key]) return nil;          // pending or known-missing
        sState[key] = @"pending";
    }
    CxLoadCover(key, serial, names);
    return nil;
}

void CxCoversRetryFailed(void) {
    CxCoversInit();
    @synchronized (sLock) {
        for (NSString *k in [sState allKeys]) if ([sState[k] isEqualToString:@"none"]) [sState removeObjectForKey:k];
    }
    CxPostCover(nil);
}

void CxCoversInvalidate(NSString *key) {
    CxCoversInit();
    @synchronized (sLock) {
        if (key) { [sThumbs removeObjectForKey:key]; [sState removeObjectForKey:key]; }
        else { [sThumbs removeAllObjects]; [sState removeAllObjects]; }
    }
    CxPostCover(key);
}

NSArray<NSString *> *CxCoverFilesForKey(NSString *key) {
    NSMutableArray *out = [NSMutableArray array];
    if (key.length == 0) return out;
    NSString *dir = CxDir(@"covers");
    for (NSString *ext in @[@"jpg", @"jpeg", @"png"]) {
        NSString *p = [dir stringByAppendingPathComponent:[key stringByAppendingPathExtension:ext]];
        if ([[NSFileManager defaultManager] fileExistsAtPath:p]) [out addObject:p];
    }
    return out;
}

BOOL CxAssignCover(NSString *coverPath, CxGame *g, NSError **err) {
    if (coverPath.length == 0 || g.key.length == 0) return NO;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *ext = [[coverPath pathExtension] lowercaseString];
    if (ext.length == 0) ext = @"png";
    NSString *dest = [CxDir(@"covers") stringByAppendingPathComponent:[g.key stringByAppendingPathExtension:ext]];
    if ([coverPath isEqualToString:dest]) return YES;
    for (NSString *old in CxCoverFilesForKey(g.key))
        if (![old isEqualToString:coverPath]) [fm removeItemAtPath:old error:nil];
    BOOL ok = [fm moveItemAtPath:coverPath toPath:dest error:err];
    CxCoversInvalidate(nil);
    return ok;
}
