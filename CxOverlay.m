// CxOverlay.m
#import "CxOverlay.h"
#import "CxEngine.h"
#import <QuartzCore/QuartzCore.h>

static __weak CxOverlay *gActive;

void CxShowMessage(NSString *text) {
    if (!text.length) return;
    NSString *t = [text copy];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!CxBool(CxPrefShowMessages)) return;
        [gActive showMessage:t];
    });
}

static UILabel *MakeLabel(CGFloat size, BOOL bold) {
    UILabel *l = [UILabel new];
    l.font = bold ? [UIFont boldSystemFontOfSize:size] : [UIFont systemFontOfSize:size];
    l.textColor = [UIColor whiteColor];
    l.backgroundColor = [UIColor colorWithWhite:0 alpha:0.6];
    l.layer.cornerRadius = 6; l.clipsToBounds = YES;
    l.numberOfLines = 0;
    return l;
}

@implementation CxOverlay {
    UILabel *_stats, *_msg, *_ff;
    NSTimer *_timer;
    uint32_t _lastFrames; CFTimeInterval _lastTime;
    NSUInteger _msgToken;
}

+ (CxOverlay *)activeOverlay { return gActive; }

- (instancetype)initWithFrame:(CGRect)f {
    self = [super initWithFrame:f];
    if (!self) return nil;
    self.userInteractionEnabled = NO;
    self.backgroundColor = [UIColor clearColor];
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

    _stats = MakeLabel(12, YES); _stats.textAlignment = NSTextAlignmentLeft; _stats.hidden = YES;
    _msg = MakeLabel(17, YES); _msg.textAlignment = NSTextAlignmentCenter; _msg.alpha = 0;
    _ff = MakeLabel(18, YES); _ff.text = @">>"; _ff.textAlignment = NSTextAlignmentCenter; _ff.hidden = YES;
    [self addSubview:_stats]; [self addSubview:_msg]; [self addSubview:_ff];
    return self;
}

- (void)start {
    gActive = self;
    _lastFrames = [[CxEngine shared] frameCount]; _lastTime = CACurrentMediaTime();
    [_timer invalidate];
    _timer = [NSTimer timerWithTimeInterval:1.0 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(prefsChanged:) name:CxPrefsDidChangeNotification object:nil];
    [self tick];
}
- (void)stop {
    [_timer invalidate]; _timer = nil;
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    if (gActive == self) gActive = nil;
}
- (void)dealloc { [_timer invalidate]; [[NSNotificationCenter defaultCenter] removeObserver:self]; }

- (void)prefsChanged:(NSNotification *)n { [self tick]; [self setNeedsLayout]; }

- (void)tick {
    CxEngine *e = [CxEngine shared];
    uint32_t f = [e frameCount]; CFTimeInterval now = CACurrentMediaTime();
    double dt = now - _lastTime;
    double fps = dt > 0.05 ? (double)(uint32_t)(f - _lastFrames) / dt : 0;
    if (dt > 0.05) { _lastFrames = f; _lastTime = now; }

    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    if (CxBool(CxPrefShowFPS)) {          // the game's own frame rate, counted by the core
        int g = [e gameFPS];
        [lines addObject:g >= 0 ? [NSString stringWithFormat:@"FPS %d", g] : @"FPS --"];
    }
    if ([e cdBuffer]) [lines addObject:[@"CD " stringByAppendingString:[e cdBuffer]]];
    if (CxBool(CxPrefShowSpeed)) {
        double cf = [e coreFPS];
        [lines addObject:[NSString stringWithFormat:@"Speed %.0f%%", cf > 0 ? fps / cf * 100.0 : 0.0]];
    }
    if (CxBool(CxPrefShowResolution) && [e videoWidth])
        [lines addObject:[NSString stringWithFormat:@"%ux%u", [e videoWidth], [e videoHeight]]];
    if (lines.count) { _stats.text = [@" " stringByAppendingString:[lines componentsJoinedByString:@" \n "]]; _stats.hidden = NO; }
    else _stats.hidden = YES;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width;
    if (!_stats.hidden) {
        CGSize s = [_stats sizeThatFits:CGSizeMake(200, 200)];
        s.width += 12; s.height += 6;
        BOOL right = [CxString(CxPrefDiagPosition) isEqualToString:@"tr"];
        _stats.frame = CGRectMake(right ? W - s.width - 10 : 10, 10, s.width, s.height);
    }
    CGSize m = [_msg sizeThatFits:CGSizeMake(W - 80, 80)];
    _msg.frame = CGRectMake((W - (m.width + 28)) / 2, 62, m.width + 28, m.height + 14);
    _ff.frame = CGRectMake(W / 2 + 54, 14, 44, 34);
}

- (void)showMessage:(NSString *)text {
    NSUInteger token = ++_msgToken;
    _msg.text = text;
    [_msg.layer removeAllAnimations];
    _msg.alpha = 1;
    [self setNeedsLayout]; [self layoutIfNeeded];
    __weak CxOverlay *w = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        CxOverlay *s = w;
        if (!s || s->_msgToken != token) return;
        [UIView animateWithDuration:0.4 animations:^{ s->_msg.alpha = 0; }];
    });
}
- (void)setFastForwardBadge:(BOOL)on { _ff.hidden = !on; }

@end
