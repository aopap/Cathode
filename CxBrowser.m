// CxBrowser.m - WKWebView browser and downloader.
#import "CxBrowser.h"
#import <WebKit/WebKit.h>
#import "CxImport.h"
#import "CxWiFi.h"
#import "CxCards.h"
#import "CxControlsView.h"
#import "Cathode.h"
#import "CxPrefs.h"

static NSString *const CxDownloadsChanged = @"CxDownloadsChanged";

#pragma mark - Downloads (live as long as the app)

@interface CxDownloads : NSObject <NSURLSessionDownloadDelegate>
+ (instancetype)shared;
- (void)start:(NSURLRequest *)request name:(NSString *)name;     // name nil = what the server suggests
- (void)cancelAll;
@property (nonatomic, readonly) NSString *status;                // "" when there is nothing to show
@property (nonatomic, readonly) float progress;                  // 0..1, -1 unknown
@property (nonatomic, readonly) BOOL active;
@end

@implementation CxDownloads {
    NSURLSession *_session;
    NSMutableArray<NSURLSessionDownloadTask *> *_tasks;          // main thread only
    NSMutableArray *_questions;                                  // blocks waiting to show an alert
    NSTimer *_pump;
    NSString *_last;                                             // the latest finished message
}

+ (instancetype)shared { static CxDownloads *d; static dispatch_once_t once; dispatch_once(&once, ^{ d = [CxDownloads new]; }); return d; }
- (instancetype)init {
    self = [super init];
    _session = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration defaultSessionConfiguration] delegate:self delegateQueue:[NSOperationQueue mainQueue]];
    _tasks = [NSMutableArray array]; _questions = [NSMutableArray array];
    return self;
}
- (BOOL)active { return _tasks.count > 0; }
- (NSString *)status {
    NSURLSessionDownloadTask *t = _tasks.firstObject;
    if (!t) return _last ?: @"";
    NSString *name = t.taskDescription.length ? t.taskDescription : t.originalRequest.URL.lastPathComponent;
    NSString *s = [NSString stringWithFormat:@"%@  %.1f MB", name, t.countOfBytesReceived / 1048576.0];
    if (_tasks.count > 1) s = [s stringByAppendingFormat:@"  (+%lu more)", (unsigned long)_tasks.count - 1];
    return s;
}
- (float)progress {
    NSURLSessionDownloadTask *t = _tasks.firstObject;
    return (t && t.countOfBytesExpectedToReceive > 0) ? (float)((double)t.countOfBytesReceived / t.countOfBytesExpectedToReceive) : -1;
}
- (void)changed { [[NSNotificationCenter defaultCenter] postNotificationName:CxDownloadsChanged object:nil]; }

- (void)start:(NSURLRequest *)request name:(NSString *)name {
    NSURLSessionDownloadTask *t = [_session downloadTaskWithRequest:request];
    t.taskDescription = name ?: @"";
    [_tasks addObject:t];
    _last = nil;
    [t resume];
    [UIApplication sharedApplication].idleTimerDisabled = YES;
    [self changed];
}
- (void)cancelAll { for (NSURLSessionTask *t in _tasks) [t cancel]; }

- (void)URLSession:(NSURLSession *)s downloadTask:(NSURLSessionDownloadTask *)t didWriteData:(int64_t)b totalBytesWritten:(int64_t)w totalBytesExpectedToWrite:(int64_t)e {
    [UIApplication sharedApplication].idleTimerDisabled = YES;
    [self changed];
}
- (void)URLSession:(NSURLSession *)s downloadTask:(NSURLSessionDownloadTask *)t didFinishDownloadingToURL:(NSURL *)location {
    NSInteger code = [t.response isKindOfClass:[NSHTTPURLResponse class]] ? ((NSHTTPURLResponse *)t.response).statusCode : 200;
    NSString *name = t.taskDescription.length ? t.taskDescription : t.response.suggestedFilename;
    name = [name stringByReplacingOccurrencesOfString:@"/" withString:@"_"] ?: @"download";
    if (code >= 300) { [self tell:[NSString stringWithFormat:@"%@: the server answered %ld.", name, (long)code] title:@"Download failed"]; return; }
    // the system deletes `location` when this method returns
    NSString *tmp = [CxImportTempDir() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
    if (![[NSFileManager defaultManager] moveItemAtPath:location.path toPath:tmp error:nil]) { [self tell:name title:@"Download could not be saved"]; return; }
    [self file:tmp as:name mode:@"ask"];
}
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)t didCompleteWithError:(NSError *)error {
    [_tasks removeObject:(NSURLSessionDownloadTask *)t];
    if (error && error.code != NSURLErrorCancelled) [self tell:error.localizedDescription title:@"Download failed"];
    if (!_tasks.count && !CxWiFiIsOn()) [UIApplication sharedApplication].idleTimerDisabled = NO;
    [self changed];
}

// Sorts a finished file; asks first when the name is taken.
- (void)file:(NSString *)tmp as:(NSString *)name mode:(NSString *)mode {
    _last = [NSString stringWithFormat:@"Saving %@…", name];
    [self changed];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        unsigned long long size = [[[NSFileManager defaultManager] attributesOfItemAtPath:tmp error:nil] fileSize];
        NSDictionary *check = CxImportCheck(name, size);
        NSDictionary *result = nil;
        if (check[@"error"]) { result = @{ @"error": check[@"error"] }; [[NSFileManager defaultManager] removeItemAtPath:tmp error:nil]; }
        else if ([check[@"exists"] boolValue] && [mode isEqualToString:@"ask"]) result = @{ @"taken": check[@"suggestion"], @"folder": check[@"folder"] };
        else result = CxImportFile(tmp, name, mode);
        dispatch_async(dispatch_get_main_queue(), ^{ [self report:result tmp:tmp name:name]; });
    });
}
- (void)report:(NSDictionary *)r tmp:(NSString *)tmp name:(NSString *)name {
    _last = nil;
    if (r[@"taken"]) [self askSingle:tmp name:name folder:r[@"folder"] suggestion:r[@"taken"]];
    else if (r[@"conflicts"]) [self askArchive:tmp name:name conflicts:r[@"conflicts"]];
    else if (r[@"error"]) [self tell:[NSString stringWithFormat:@"%@: %@", name, r[@"error"]] title:@"Download not saved"];
    else {
        NSArray *saved = r[@"saved"], *skipped = r[@"skipped"], *notes = r[@"notes"];
        _last = saved.count ? [NSString stringWithFormat:@"Saved %@", saved.count == 1 ? saved[0] : [NSString stringWithFormat:@"%lu files from %@", (unsigned long)saved.count, name]] : @"Nothing was changed";
        CxShowMessage(_last);
        NSMutableArray *more = [NSMutableArray arrayWithArray:skipped ?: @[]];
        [more addObjectsFromArray:notes ?: @[]];
        if (more.count) [self tell:[[more subarrayWithRange:NSMakeRange(0, MIN((NSUInteger)8, more.count))] componentsJoinedByString:@"\n"] title:_last];
    }
    [self changed];
}

#pragma mark Questions

- (void)tell:(NSString *)message title:(NSString *)title {
    [self ask:^(UIViewController *host) { CxUIAlert(host, title, message); }];
}
- (void)ask:(void (^)(UIViewController *))question {
    [_questions addObject:[question copy]];
    if (!_pump) _pump = [NSTimer scheduledTimerWithTimeInterval:0.6 target:self selector:@selector(nextQuestion) userInfo:nil repeats:YES];
}
- (void)nextQuestion {
    if (!_questions.count) { [_pump invalidate]; _pump = nil; return; }
    UIViewController *top = [UIApplication sharedApplication].delegate.window.rootViewController;
    while (top.presentedViewController) top = top.presentedViewController;
    // not over another alert, a closing screen or a game
    if ([top isKindOfClass:[UIAlertController class]] || top.isBeingDismissed || top.isBeingPresented
        || [NSStringFromClass(top.class) isEqualToString:@"CxPlayerViewController"]) return;
    void (^q)(UIViewController *) = _questions.firstObject;
    [_questions removeObjectAtIndex:0];
    q(top);
}
- (void)discard:(NSString *)tmp { [[NSFileManager defaultManager] removeItemAtPath:tmp error:nil]; }

- (void)askSingle:(NSString *)tmp name:(NSString *)name folder:(NSString *)folder suggestion:(NSString *)suggestion {
    [self ask:^(UIViewController *host) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"Already on the %@", CxDeviceName()]
            message:[NSString stringWithFormat:@"%@ is already in %@. Replace it, or save under another name?", name, folder] preferredStyle:UIAlertControllerStyleAlert];
        [a addTextFieldWithConfigurationHandler:^(UITextField *f) { f.text = suggestion; }];
        __weak UIAlertController *wa = a;
        [a addAction:[UIAlertAction actionWithTitle:@"Save with this name" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            NSString *n = wa.textFields.firstObject.text;
            [self file:tmp as:n.length ? n : suggestion mode:@"ask"];      // asks again if that one is taken too
        }]];
        [a addAction:[UIAlertAction actionWithTitle:@"Replace" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) { [self file:tmp as:name mode:@"replace"]; }]];
        [a addAction:[UIAlertAction actionWithTitle:@"Skip" style:UIAlertActionStyleCancel handler:^(UIAlertAction *x) { [self discard:tmp]; }]];
        [host presentViewController:a animated:YES completion:nil];
    }];
}
- (void)askArchive:(NSString *)tmp name:(NSString *)name conflicts:(NSArray *)conflicts {
    [self ask:^(UIViewController *host) {
        NSString *list = [[conflicts subarrayWithRange:NSMakeRange(0, MIN((NSUInteger)6, conflicts.count))] componentsJoinedByString:@"\n"];
        UIAlertController *a = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"Already on the %@", CxDeviceName()] message:list preferredStyle:UIAlertControllerStyleAlert];
        for (NSArray *c in @[ @[ @"Keep both (add a number)", @"rename" ], @[ @"Replace", @"replace" ], @[ @"Skip these", @"skip" ] ])
            [a addAction:[UIAlertAction actionWithTitle:c[0] style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self file:tmp as:name mode:c[1]]; }]];
        [host presentViewController:a animated:YES completion:nil];
    }];
}
@end

#pragma mark - Browser

@interface CxBrowserVC : UIViewController <WKNavigationDelegate, WKUIDelegate, UITextFieldDelegate>
@end

@implementation CxBrowserVC {
    WKWebView *_web;
    UIView *_top, *_bottom, *_start, *_strip;
    UITextField *_address;
    UIButton *_close, *_reload, *_back, *_forward, *_home, *_save, *_stop;
    UILabel *_status;
    UIProgressView *_load, *_dl;
    NSMutableArray<UIButton *> *_tiles, *_edits;
    NSString *_mime;                 // of the page shown
    NSTimer *_tick;
}

- (BOOL)prefersStatusBarHidden { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskAll; }

- (UIButton *)button:(NSString *)t action:(SEL)a in:(UIView *)v {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:t forState:UIControlStateNormal]; b.titleLabel.font = [UIFont systemFontOfSize:16];
    [b addTarget:self action:a forControlEvents:UIControlEventTouchUpInside];
    [v addSubview:b];
    return b;
}
- (NSArray<NSString *> *)bookmarks {
    NSArray *a = [[CxPrefStore shared] arrayForKey:@"cx.web.bookmarks"];
    return a.count == 3 ? a : @[ @"", @"", @"" ];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    UIColor *bar = CxIsLight() ? [UIColor colorWithWhite:0.97 alpha:1] : [UIColor colorWithWhite:0.13 alpha:1];
    self.view.backgroundColor = bar;
    _web = [[WKWebView alloc] initWithFrame:CGRectZero configuration:[WKWebViewConfiguration new]];
    _web.navigationDelegate = self; _web.UIDelegate = self; _web.allowsBackForwardNavigationGestures = YES;
    [self.view addSubview:_web];
    _start = [UIView new]; _start.backgroundColor = CxIsLight() ? [UIColor colorWithWhite:0.93 alpha:1] : [UIColor colorWithWhite:0.07 alpha:1];
    [self.view addSubview:_start];
    _tiles = [NSMutableArray array]; _edits = [NSMutableArray array];
    for (int i = 0; i < 4; i++) {        // 0 = last opened, 1-3 = bookmarks
        UIButton *t = [UIButton buttonWithType:UIButtonTypeCustom];
        t.backgroundColor = bar; t.layer.cornerRadius = 14; t.tag = i;
        t.titleLabel.numberOfLines = 3; t.titleLabel.textAlignment = NSTextAlignmentCenter; t.titleLabel.font = [UIFont systemFontOfSize:15];
        t.titleEdgeInsets = UIEdgeInsetsMake(8, 12, 8, 12);
        [t setTitleColor:CxTextColor() forState:UIControlStateNormal];
        [t addTarget:self action:@selector(tileTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_start addSubview:t]; [_tiles addObject:t];
        if (i) { UIButton *e = [self button:@"Edit" action:@selector(editTapped:) in:_start]; e.tag = i; [_edits addObject:e]; }
    }

    _top = [UIView new]; _top.backgroundColor = bar; [self.view addSubview:_top];
    _close = [self button:@"Close" action:@selector(close) in:_top];
    _reload = [self button:@"Reload" action:@selector(reload) in:_top];
    _address = [UITextField new];
    _address.borderStyle = UITextBorderStyleRoundedRect; _address.placeholder = @"Address or search";
    _address.keyboardType = UIKeyboardTypeWebSearch; _address.returnKeyType = UIReturnKeyGo;
    _address.autocapitalizationType = UITextAutocapitalizationTypeNone; _address.autocorrectionType = UITextAutocorrectionTypeNo;
    _address.clearButtonMode = UITextFieldViewModeWhileEditing; _address.delegate = self;
    [_top addSubview:_address];
    _load = [UIProgressView new]; [_top addSubview:_load];

    _bottom = [UIView new]; _bottom.backgroundColor = bar; [self.view addSubview:_bottom];
    _back = [self button:@"" action:@selector(goBack) in:_bottom];
    _forward = [self button:@"" action:@selector(goForward) in:_bottom];
    [_back setImage:CxArrowImage(2, 22, [UIColor blackColor]) forState:UIControlStateNormal];
    [_forward setImage:CxArrowImage(3, 22, [UIColor blackColor]) forState:UIControlStateNormal];
    _home = [self button:@"Start Page" action:@selector(showStart) in:_bottom];
    _save = [self button:@"Save Image" action:@selector(saveImage) in:_bottom];

    _strip = [UIView new]; _strip.backgroundColor = bar; [self.view addSubview:_strip];
    _status = [UILabel new]; _status.font = [UIFont systemFontOfSize:13]; _status.textColor = CxTextColor(); _status.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [_strip addSubview:_status];
    _dl = [UIProgressView new]; [_strip addSubview:_dl];
    _stop = [self button:@"Cancel" action:@selector(cancelDownloads) in:_strip];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refresh) name:CxDownloadsChanged object:nil];
    [self showStart];
    [self refresh];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _tick = [NSTimer scheduledTimerWithTimeInterval:0.25 target:self selector:@selector(refresh) userInfo:nil repeats:YES];
}
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; [_tick invalidate]; _tick = nil; }
- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    _web.navigationDelegate = nil; _web.UIDelegate = nil;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height, y = self.topLayoutGuide.length;
    _top.frame = CGRectMake(0, y, W, 48);
    _close.frame = CGRectMake(6, 6, 60, 36); _reload.frame = CGRectMake(W - 76, 6, 70, 36);
    _address.frame = CGRectMake(72, 8, W - 154, 32);
    _load.frame = CGRectMake(0, 46, W, 2);
    _bottom.frame = CGRectMake(0, H - 46, W, 46);
    _back.frame = CGRectMake(12, 4, 60, 38); _forward.frame = CGRectMake(84, 4, 60, 38);
    _home.frame = CGRectMake(W / 2 - 60, 4, 120, 38); _save.frame = CGRectMake(W - 132, 4, 120, 38);
    CGFloat stripH = _strip.hidden ? 0 : 36;
    _strip.frame = CGRectMake(0, H - 46 - stripH, W, stripH);
    _status.frame = CGRectMake(14, 2, W - 110, 26); _dl.frame = CGRectMake(14, 30, W - 110, 2); _stop.frame = CGRectMake(W - 82, 2, 70, 32);
    _web.frame = CGRectMake(0, y + 48, W, H - y - 48 - 46 - stripH);
    _start.frame = _web.frame;
    if (CxIsPhone()) {
        _close.frame = CGRectMake(4, 6, 52, 36); _reload.frame = CGRectMake(W - 64, 6, 62, 36);
        _address.frame = CGRectMake(60, 8, W - 128, 32);
        _back.frame = CGRectMake(4, 4, 44, 38); _forward.frame = CGRectMake(52, 4, 44, 38);
        _home.frame = CGRectMake(W / 2 - 50, 4, 100, 38); _save.frame = CGRectMake(W - 104, 4, 100, 38);
        BOOL low = _start.bounds.size.height < 300;             // sideways: one row of four
        int cols = low ? 4 : 2;
        CGFloat pw = floor((W - 12 * (cols + 1)) / cols), ph = low ? 90 : 84, rows = low ? 1 : 2;
        CGFloat top = MAX(12, (_start.bounds.size.height - rows * (ph + 36)) / 2);
        for (int i = 0; i < 4; i++) {
            CGRect f = CGRectMake(12 + (i % cols) * (pw + 12), top + (i / cols) * (ph + 36), pw, ph);
            _tiles[i].frame = f;
            if (i) _edits[i - 1].frame = CGRectMake(f.origin.x, CGRectGetMaxY(f), pw, 30);
        }
        return;
    }
    // four tiles in two columns
    CGFloat tw = MIN(280, (W - 60) / 2), th = 120, x0 = (W - tw * 2 - 20) / 2, y0 = MAX(20, _start.bounds.size.height / 2 - th - 40);
    for (int i = 0; i < 4; i++) {
        CGRect f = CGRectMake(x0 + (i % 2) * (tw + 20), y0 + (i / 2) * (th + 52), tw, th);
        _tiles[i].frame = f;
        if (i) _edits[i - 1].frame = CGRectMake(f.origin.x, CGRectGetMaxY(f) + 2, tw, 30);
    }
}

- (void)refresh {
    CxDownloads *d = [CxDownloads shared];
    BOOL hide = d.status.length == 0;
    if (hide != _strip.hidden) { _strip.hidden = hide; [self.view setNeedsLayout]; }
    _status.text = d.status;
    _stop.hidden = !d.active; _dl.hidden = d.progress < 0; _dl.progress = MAX(0, d.progress);
    _load.hidden = !_web.isLoading; _load.progress = (float)_web.estimatedProgress;
    [_reload setTitle:_web.isLoading ? @"Stop" : @"Reload" forState:UIControlStateNormal];
    _back.enabled = _web.canGoBack || (!_start.hidden && _web.URL); _forward.enabled = _start.hidden && _web.canGoForward;
    _save.hidden = !(_start.hidden && [_mime hasPrefix:@"image/"]);
}

#pragma mark Start page

- (void)showStart {
    [_address resignFirstResponder];
    NSString *last = [[CxPrefStore shared] stringForKey:@"cx.web.last"];
    NSArray *bm = [self bookmarks];
    [_tiles[0] setTitle:[NSString stringWithFormat:@"Last opened\n%@", last.length ? last : @"Nothing yet"] forState:UIControlStateNormal];
    for (int i = 1; i < 4; i++)
        [_tiles[i] setTitle:[bm[i - 1] length] ? bm[i - 1] : [NSString stringWithFormat:@"Bookmark %d\nTap to add a link", i] forState:UIControlStateNormal];
    _start.hidden = NO;
}
- (void)tileTapped:(UIButton *)b {
    NSString *url = b.tag ? [self bookmarks][b.tag - 1] : [[CxPrefStore shared] stringForKey:@"cx.web.last"];
    if (url.length) [self open:url];
    else if (b.tag) [self editTapped:b];
}
- (void)editTapped:(UIButton *)b {
    NSInteger i = b.tag - 1;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Bookmark" message:@"Type or paste the link. Leave empty to clear it." preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f) {
        f.text = [self bookmarks][i]; f.placeholder = @"https://"; f.keyboardType = UIKeyboardTypeURL;
        f.autocapitalizationType = UITextAutocapitalizationTypeNone; f.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    __weak UIAlertController *wa = a;
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSMutableArray *bm = [[self bookmarks] mutableCopy];
        bm[i] = [wa.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        [[CxPrefStore shared] setObject:bm forKey:@"cx.web.bookmarks"];
        [self showStart];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

#pragma mark Navigation

- (void)open:(NSString *)text {
    NSString *t = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!t.length) return;
    NSURL *u = nil;
    if ([t rangeOfString:@"://"].location != NSNotFound) u = [NSURL URLWithString:t];
    else if ([t rangeOfString:@" "].location == NSNotFound && [t rangeOfString:@"."].location != NSNotFound) u = [NSURL URLWithString:[@"http://" stringByAppendingString:t]];
    if (!u) u = [NSURL URLWithString:[@"https://duckduckgo.com/html/?q=" stringByAppendingString:[t stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet alphanumericCharacterSet]]]];
    _start.hidden = YES; _mime = nil;
    _address.text = u.absoluteString;
    [_web loadRequest:[NSURLRequest requestWithURL:u]];
}
- (BOOL)textFieldShouldReturn:(UITextField *)f { [f resignFirstResponder]; [self open:f.text]; return YES; }
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)reload { if (_web.isLoading) [_web stopLoading]; else [_web reload]; }
- (void)goBack { if (!_start.hidden) _start.hidden = YES; else [_web goBack]; [self refresh]; }
- (void)goForward { [_web goForward]; }
- (void)cancelDownloads { [[CxDownloads shared] cancelAll]; }

// Asks the page for the browser's identity and cookies, then downloads outside the web view.
- (void)download:(NSURL *)url name:(NSString *)name {
    NSURL *page = _web.URL;
    [_web evaluateJavaScript:@"[navigator.userAgent, document.cookie]" completionHandler:^(id v, NSError *e) {
        NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:url];
        if ([v isKindOfClass:[NSArray class]] && [v count] == 2) {
            [r setValue:v[0] forHTTPHeaderField:@"User-Agent"];
            if ([page.host isEqualToString:url.host] && [v[1] length]) [r setValue:v[1] forHTTPHeaderField:@"Cookie"];
        }
        if ([page.scheme hasPrefix:@"http"] && ![page isEqual:url]) [r setValue:page.absoluteString forHTTPHeaderField:@"Referer"];
        [[CxDownloads shared] start:r name:name];
    }];
}
- (void)saveImage {
    NSURL *url = _web.URL;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Save Image" message:@"To use it as a cover, give it the same name as the game file." preferredStyle:UIAlertControllerStyleAlert];
    NSString *name = url.lastPathComponent.length ? url.lastPathComponent : @"cover.jpg";
    if (![@[ @"jpg", @"jpeg", @"png" ] containsObject:name.pathExtension.lowercaseString])
        name = [name stringByAppendingPathExtension:[_mime isEqualToString:@"image/png"] ? @"png" : @"jpg"];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f) { f.text = name; }];
    __weak UIAlertController *wa = a;
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *n = wa.textFields.firstObject.text;
        [self download:url name:n.length ? n : name];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)webView:(WKWebView *)w decidePolicyForNavigationAction:(WKNavigationAction *)act decisionHandler:(void (^)(WKNavigationActionPolicy))decide {
    NSString *s = act.request.URL.scheme.lowercaseString;
    decide([@[ @"http", @"https", @"about" ] containsObject:s ?: @""] ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}
- (void)webView:(WKWebView *)w decidePolicyForNavigationResponse:(WKNavigationResponse *)resp decisionHandler:(void (^)(WKNavigationResponsePolicy))decide {
    NSURLResponse *r = resp.response;
    NSString *disposition = [r isKindOfClass:[NSHTTPURLResponse class]] ? ((NSHTTPURLResponse *)r).allHeaderFields[@"Content-Disposition"] : nil;
    NSString *ext = r.suggestedFilename.pathExtension.lowercaseString, *urlExt = r.URL.pathExtension.lowercaseString;
    NSArray *files = @[ @"chd", @"cue", @"bin", @"iso", @"img", @"pbp", @"m3u", @"sbi", @"mcr", @"zip", @"7z" ];
    BOOL isPage = [r.MIMEType hasPrefix:@"text/html"];
    BOOL download = !resp.canShowMIMEType || [disposition.lowercaseString hasPrefix:@"attachment"]
                    || (!isPage && ([files containsObject:ext ?: @""] || [files containsObject:urlExt ?: @""]));
    if (download && resp.forMainFrame) {
        decide(WKNavigationResponsePolicyCancel);
        [self download:r.URL name:nil];
        return;
    }
    if (resp.forMainFrame) _mime = r.MIMEType;
    decide(WKNavigationResponsePolicyAllow);
}
// links that want a new window open here
- (WKWebView *)webView:(WKWebView *)w createWebViewWithConfiguration:(WKWebViewConfiguration *)c forNavigationAction:(WKNavigationAction *)act windowFeatures:(WKWindowFeatures *)f {
    if (!act.targetFrame) [w loadRequest:act.request];
    return nil;
}
- (void)webView:(WKWebView *)w didFinishNavigation:(WKNavigation *)n {
    if ([w.URL.scheme hasPrefix:@"http"]) {
        [[CxPrefStore shared] setObject:w.URL.absoluteString forKey:@"cx.web.last"];
        if (!_address.isFirstResponder) _address.text = w.URL.absoluteString;
    }
}
- (void)failed:(NSError *)e {
    if (e.code == NSURLErrorCancelled || e.code == 102) return;      // 102: we turned the page into a download
    CxUIAlert(self, @"The page could not be opened", e.localizedDescription);
}
- (void)webView:(WKWebView *)w didFailProvisionalNavigation:(WKNavigation *)n withError:(NSError *)e { [self failed:e]; }
- (void)webView:(WKWebView *)w didFailNavigation:(WKNavigation *)n withError:(NSError *)e { [self failed:e]; }
@end

UIViewController *CxMakeBrowser(void) {
    CxBrowserVC *v = [CxBrowserVC new];
    v.modalPresentationStyle = UIModalPresentationOverFullScreen;
    return v;
}
