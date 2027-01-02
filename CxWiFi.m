// CxWiFi.m - HTTP server on the local network. Off at launch; once switched on it stays on while the app is in front
// (closed in the background, reopened on return) and keeps the screen awake.
//   GET /                         the page (Resources/wifi.html)
//   GET /check?name=&size=        where the file would go, and whether it is already there
//   PUT /upload?name=&mode=       the file as the request body; mode = ask | replace | skip
//   PUT /finish?token=&mode=      answer to an "ask" for an archive with files that already exist
// PUT and the Host check keep other web sites in the computer's browser from writing to the iPad.
#import "Cathode.h"
#import <UIKit/UIKit.h>
#import "CxWiFi.h"
#import "CxImport.h"
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <unistd.h>

static BOOL gWanted;
static int gListen = -1, gPort;
static dispatch_source_t gAccept, gAwake;
static NSMutableSet<NSNumber *> *gClients;
static NSMutableDictionary<NSString *, NSDictionary *> *gPending;    // token -> @{ path, name }

#pragma mark - HTTP

static BOOL SendAll(int fd, const void *p, size_t n) {
    while (n) { ssize_t w = send(fd, p, n, 0); if (w <= 0) return NO; p = (const char *)p + w; n -= (size_t)w; }
    return YES;
}
static void Reply(int fd, int code, NSString *type, NSData *body) {
    NSString *h = [NSString stringWithFormat:@"HTTP/1.1 %d %@\r\nContent-Type: %@\r\nContent-Length: %lu\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n",
                   code, code == 200 ? @"OK" : @"Error", type, (unsigned long)body.length];
    NSData *hd = [h dataUsingEncoding:NSUTF8StringEncoding];
    if (SendAll(fd, hd.bytes, hd.length)) SendAll(fd, body.bytes, body.length);
}
static void ReplyJSON(int fd, NSDictionary *d) {
    Reply(fd, 200, @"application/json; charset=utf-8", [NSJSONSerialization dataWithJSONObject:d options:0 error:nil] ?: [NSData data]);
}

static NSString *Param(NSString *query, NSString *key) {
    for (NSString *pair in [query componentsSeparatedByString:@"&"]) {
        NSRange r = [pair rangeOfString:@"="];
        if (r.location != NSNotFound && [[pair substringToIndex:r.location] isEqualToString:key])
            return [[pair substringFromIndex:r.location + 1] stringByRemovingPercentEncoding];
    }
    return nil;
}

// Streams `length` body bytes (the first `got` already read) into path; path nil = read and throw away.
static BOOL ReceiveBody(int fd, const char *first, size_t got, unsigned long long length, NSString *path) {
    FILE *f = path ? fopen(path.fileSystemRepresentation, "wb") : NULL;
    BOOL ok = !path || f;
    if (got > length) got = (size_t)length;
    if (f && got && fwrite(first, 1, got, f) != got) ok = NO;
    unsigned long long left = length - got;
    char *buf = malloc(128 * 1024);
    while (left) {
        ssize_t r = recv(fd, buf, left < 128 * 1024 ? (size_t)left : 128 * 1024, 0);
        if (r <= 0) { ok = NO; break; }
        if (f && ok && fwrite(buf, 1, (size_t)r, f) != (size_t)r) ok = NO;
        left -= (unsigned long long)r;
    }
    free(buf);
    if (f && fclose(f)) ok = NO;
    return ok;
}

static void Upload(int fd, NSString *query, const char *first, size_t got, unsigned long long length) {
    NSString *name = Param(query, @"name"), *mode = Param(query, @"mode") ?: @"ask", *why = nil;
    NSDictionary *check = CxImportCheck(name, length);
    if (check[@"error"]) why = check[@"error"];
    else if (length + (20ull << 20) > CxImportFreeSpace()) why = [NSString stringWithFormat:@"Not enough free space on the %@.", CxDeviceName()];
    if (why) { ReceiveBody(fd, first, got, length, nil); ReplyJSON(fd, @{ @"error": why }); return; }

    NSString *token = [[NSUUID UUID] UUIDString];
    NSString *tmp = [CxImportTempDir() stringByAppendingPathComponent:token];
    if (!ReceiveBody(fd, first, got, length, tmp)) {
        [[NSFileManager defaultManager] removeItemAtPath:tmp error:nil];
        ReplyJSON(fd, @{ @"error": @"The transfer was interrupted." }); return;
    }
    NSDictionary *result = CxImportFile(tmp, name, mode);
    if (result[@"conflicts"]) {
        @synchronized (gPending) { gPending[token] = @{ @"path": tmp, @"name": name }; }
        result = @{ @"conflicts": result[@"conflicts"], @"token": token };
    }
    ReplyJSON(fd, result);
}

static void Finish(int fd, NSString *query) {
    NSString *token = Param(query, @"token"), *mode = Param(query, @"mode");
    NSDictionary *p = nil;
    @synchronized (gPending) { if (token) { p = gPending[token]; [gPending removeObjectForKey:token]; } }
    if (!p) { ReplyJSON(fd, @{ @"error": @"That upload has expired. Send the file again." }); return; }
    if ([@[ @"replace", @"skip", @"rename" ] containsObject:mode ?: @""]) { ReplyJSON(fd, CxImportFile(p[@"path"], p[@"name"], mode)); return; }
    [[NSFileManager defaultManager] removeItemAtPath:p[@"path"] error:nil];
    ReplyJSON(fd, @{ @"saved": @[], @"skipped": @[ p[@"name"] ] });
}

static void Serve(int fd) {
    char head[16 * 1024];
    size_t used = 0; char *end = NULL;
    while (!end && used < sizeof(head) - 1) {
        ssize_t r = recv(fd, head + used, sizeof(head) - 1 - used, 0);
        if (r <= 0) return;
        used += (size_t)r; head[used] = 0;
        end = strstr(head, "\r\n\r\n");
    }
    if (!end) return;
    size_t headLen = (size_t)(end - head) + 4;
    NSString *h = [[NSString alloc] initWithBytes:head length:headLen encoding:NSUTF8StringEncoding];
    NSArray<NSString *> *lines = [h componentsSeparatedByString:@"\r\n"];
    NSArray<NSString *> *first = [lines.firstObject componentsSeparatedByString:@" "];
    if (first.count < 2) return;
    NSString *method = first[0], *target = first[1], *host = @"", *query = @"";
    unsigned long long length = 0; BOOL expect = NO;
    for (NSString *l in lines) {
        NSString *low = l.lowercaseString;
        if ([low hasPrefix:@"content-length:"]) length = strtoull([l substringFromIndex:15].UTF8String, NULL, 10);
        else if ([low hasPrefix:@"host:"]) host = [[l substringFromIndex:5] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        else if ([low hasPrefix:@"expect:"]) expect = YES;
    }
    NSRange q = [target rangeOfString:@"?"];
    if (q.location != NSNotFound) { query = [target substringFromIndex:q.location + 1]; target = [target substringToIndex:q.location]; }
    // only requests addressed to the iPad by number
    if (!host.length || !isdigit([host characterAtIndex:0])) { Reply(fd, 403, @"text/plain", [NSData data]); return; }

    if ([method isEqualToString:@"GET"] && [target isEqualToString:@"/"]) {
        NSString *html = [NSString stringWithContentsOfFile:[[NSBundle mainBundle] pathForResource:@"wifi" ofType:@"html"] encoding:NSUTF8StringEncoding error:nil];
        NSData *page = [[html stringByReplacingOccurrencesOfString:@"{{device}}" withString:CxDeviceName()] dataUsingEncoding:NSUTF8StringEncoding];
        Reply(fd, page ? 200 : 404, @"text/html; charset=utf-8", page ?: [NSData data]);
    } else if ([method isEqualToString:@"GET"] && [target isEqualToString:@"/check"]) {
        unsigned long long size = strtoull((Param(query, @"size") ?: @"0").UTF8String, NULL, 10);
        ReplyJSON(fd, CxImportCheck(Param(query, @"name"), size));
    } else if ([method isEqualToString:@"PUT"] && [target isEqualToString:@"/upload"]) {
        if (expect) SendAll(fd, "HTTP/1.1 100 Continue\r\n\r\n", 25);
        Upload(fd, query, head + headLen, used - headLen, length);
    } else if ([method isEqualToString:@"PUT"] && [target isEqualToString:@"/finish"]) {
        Finish(fd, query);
    } else Reply(fd, 404, @"text/plain", [NSData data]);
}

#pragma mark - On and off

static void Close(void) {
    if (gAccept) { dispatch_source_cancel(gAccept); gAccept = nil; }      // the cancel handler closes the socket
    gListen = -1;
    @synchronized (gClients) { for (NSNumber *n in gClients) shutdown(n.intValue, SHUT_RDWR); }
}

static BOOL Open(void) {
    if (gListen >= 0) return YES;
    int fd = socket(AF_INET, SOCK_STREAM, 0), yes = 1;
    if (fd < 0) return NO;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof yes);
    BOOL bound = NO;
    for (int port = 8080; port < 8090 && !bound; port++) {
        struct sockaddr_in a = { 0 };
        a.sin_len = sizeof a; a.sin_family = AF_INET; a.sin_port = htons(port); a.sin_addr.s_addr = htonl(INADDR_ANY);
        if (bind(fd, (struct sockaddr *)&a, sizeof a) == 0) { bound = YES; gPort = port; }
    }
    if (!bound || listen(fd, 8) != 0) { close(fd); return NO; }
    gListen = fd;
    gAccept = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)fd, 0, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0));
    dispatch_source_set_event_handler(gAccept, ^{
        int c = accept(fd, NULL, NULL);
        if (c < 0) return;
        int on = 1; struct timeval tv = { 30, 0 };
        setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on);
        setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
        setsockopt(c, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof tv);
        @synchronized (gClients) { [gClients addObject:@(c)]; }
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{ @autoreleasepool {
            Serve(c);
            @synchronized (gClients) { [gClients removeObject:@(c)]; close(c); }
        } });
    });
    dispatch_source_set_cancel_handler(gAccept, ^{ close(fd); });
    dispatch_resume(gAccept);
    return YES;
}

BOOL CxWiFiIsOn(void) { return gWanted; }

BOOL CxWiFiSetOn(BOOL on) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gClients = [NSMutableSet set]; gPending = [NSMutableDictionary dictionary];
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *x) { Close(); }];
        [nc addObserverForName:UIApplicationWillEnterForegroundNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *x) { if (gWanted) Open(); }];
    });
    if (on && !Open()) return NO;
    gWanted = on;
    if (on && !gAwake) {                        // the player changes this setting too, so it is re-asserted while on
        gAwake = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_timer(gAwake, DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC, NSEC_PER_SEC);
        dispatch_source_set_event_handler(gAwake, ^{ [UIApplication sharedApplication].idleTimerDisabled = YES; });
        dispatch_resume(gAwake);
    } else if (!on) {
        Close();
        if (gAwake) { dispatch_source_cancel(gAwake); gAwake = nil; [UIApplication sharedApplication].idleTimerDisabled = NO; }
    }
    return YES;
}

NSString *CxWiFiAddress(void) {
    struct ifaddrs *list = NULL;
    NSString *ip = nil;
    if (getifaddrs(&list) != 0) return nil;
    for (struct ifaddrs *i = list; i; i = i->ifa_next) {
        if (!i->ifa_addr || i->ifa_addr->sa_family != AF_INET || strcmp(i->ifa_name, "en0")) continue;
        char buf[INET_ADDRSTRLEN];
        if (inet_ntop(AF_INET, &((struct sockaddr_in *)(void *)i->ifa_addr)->sin_addr, buf, sizeof buf)) ip = @(buf);
    }
    freeifaddrs(list);
    return ip ? [NSString stringWithFormat:@"http://%@:%d", ip, gPort ?: 8080] : nil;
}
