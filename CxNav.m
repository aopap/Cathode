#import "CxNav.h"
#import "Cathode.h"
#import "CxKeyboard.h"
#import "CxControlsView.h"
#import "CxPlayerViewController.h"
#import "CxPlayerMenu.h"

typedef NS_ENUM(int, CxNavAction) {
    CxNavNone = -1, CxNavUp, CxNavDown, CxNavLeft, CxNavRight,      // act on press and repeat
    CxNavOK, CxNavBackA, CxNavDeleteA, CxNavOptionsA, CxNavPrev, CxNavNext, CxNavSearchA, CxNavSettings,
    CxNavCount
};

@interface CxNavigator : NSObject
@end

static CxNavigator *sNav;

@implementation CxNavigator {
    UIView *_ring;
    __weak UIViewController *_top;
    __weak UIView *_view;              // focused control, or
    __weak UIScrollView *_list;        // the table / collection view and
    NSIndexPath *_path;                // the item in it (survives cell reuse)
    BOOL _shown;
    NSMapTable<UIScrollView *, NSIndexPath *> *_last;       // where each list was left
    BOOL _keys[CxNavCount], _pad[CxNavCount], _padWait;     // _padWait: ignore controllers until all is released
    NSTimeInterval _repeatAt[CxNavCount];
}

#pragma mark Where are we

- (UIViewController *)topController {
    UIViewController *vc = [UIApplication sharedApplication].keyWindow.rootViewController;
    while (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed) vc = vc.presentedViewController;
    return vc;
}
static UIView *CxFindClass(UIView *v, Class cls) {
    if ([v isKindOfClass:cls]) return v;
    for (UIView *s in v.subviews) { UIView *f = CxFindClass(s, cls); if (f) return f; }
    return nil;
}
// YES while a game is on screen and owns the input.
- (BOOL)playing {
    UIViewController *t = [self topController];
    return [t isKindOfClass:[CxPlayerViewController class]] && !CxFindClass(t.view, [CxPlayerMenuView class]);
}
static UIView *CxFirstResponder(UIView *v) {
    if (v.isFirstResponder) return v;
    for (UIView *s in v.subviews) { UIView *f = CxFirstResponder(s); if (f) return f; }
    return nil;
}
- (UIView *)editingField {
    UIView *f = CxFirstResponder([UIApplication sharedApplication].keyWindow);
    return [f conformsToProtocol:@protocol(UITextInput)] ? f : nil;
}

#pragma mark Items

static BOOL CxFocusable(UIView *v) { return ![v respondsToSelector:@selector(cxNavFocusable)] || [v cxNavFocusable]; }
static BOOL CxIsCell(UIView *v) { return [v isKindOfClass:[UITableViewCell class]] || [v isKindOfClass:[UICollectionViewCell class]]; }
static UIScrollView *CxListOf(UIView *cell) {
    Class c = [cell isKindOfClass:[UITableViewCell class]] ? [UITableView class] : [UICollectionView class];
    UIView *v = cell.superview;
    while (v && ![v isKindOfClass:c]) v = v.superview;
    return (UIScrollView *)v;
}
static CGRect CxRect(UIView *v) { return [v convertRect:v.bounds toView:nil]; }

static BOOL CxInScroll(UIView *v) {
    for (UIView *s = v.superview; s; s = s.superview) if ([s isKindOfClass:[UIScrollView class]]) return YES;
    return NO;
}
// Not covered by something else. Items scrolled out of view count: focusing them scrolls them in.
static BOOL CxReachable(UIView *v) {
    UIWindow *w = v.window; if (!w) return NO;
    CGRect r = CxRect(v);
    if (r.size.width < 4 || r.size.height < 4) return NO;
    CGPoint c = CGPointMake(CGRectGetMidX(r), CGRectGetMidY(r));
    if (!CGRectContainsPoint(w.bounds, c)) return CxInScroll(v);
    UIView *hit = [w hitTest:c withEvent:nil];
    return hit == v || [hit isDescendantOfView:v];
}
static void CxCollect(UIView *v, NSMutableArray *out, BOOL alert) {
    if (v.hidden || v.alpha < 0.05) return;
    if (alert) {                     // alert and action sheet buttons are private views
        if ([NSStringFromClass([v class]) rangeOfString:@"AlertControllerActionView"].location != NSNotFound) {
            if (v.window) [out addObject:v];
            return;
        }
    } else {
        if (!v.userInteractionEnabled) return;
        if (CxIsCell(v) || [v isKindOfClass:[UIControl class]] || ([v isKindOfClass:[UITextView class]] && ((UITextView *)v).editable)) {
            BOOL enabled = ![v isKindOfClass:[UIControl class]] || ((UIControl *)v).enabled;
            if (enabled && CxFocusable(v) && CxReachable(v)) [out addObject:v];
            return;
        }
    }
    for (UIView *s in v.subviews) CxCollect(s, out, alert);
}
- (NSArray<UIView *> *)items {
    UIViewController *t = [self topController];
    NSMutableArray *a = [NSMutableArray array];
    CxCollect(t.view, a, [t isKindOfClass:[UIAlertController class]]);
    return a;
}

#pragma mark Focus

static BOOL CxOnScreen(UIView *v) {          // in a window, and no hidden ancestor (a settings page under a sub-page)
    if (!v.window) return NO;
    for (; v; v = v.superview) if (v.hidden) return NO;
    return YES;
}
- (UIView *)focused {
    if (_list) {
        if (!CxOnScreen(_list)) return nil;
        if ([_list isKindOfClass:[UITableView class]]) return [(UITableView *)_list cellForRowAtIndexPath:_path];
        return [(UICollectionView *)_list cellForItemAtIndexPath:_path];
    }
    return (_view && CxOnScreen(_view)) ? _view : nil;
}
- (void)focus:(UIView *)v {
    _list = nil; _path = nil; _view = v;
    if (CxIsCell(v)) {
        UIScrollView *l = CxListOf(v);
        NSIndexPath *ip = [l isKindOfClass:[UITableView class]] ? [(UITableView *)l indexPathForCell:(UITableViewCell *)v]
                                                              : [(UICollectionView *)l indexPathForCell:(UICollectionViewCell *)v];
        if (ip) {
            _list = l; _path = ip;
            if (!_last) _last = [NSMapTable weakToStrongObjectsMapTable];
            [_last setObject:ip forKey:l];
        }
    }
    for (UIView *s = v.superview; s; s = s.superview)
        if ([s isKindOfClass:[UIScrollView class]]) [(UIScrollView *)s scrollRectToVisible:CGRectInset([v convertRect:v.bounds toView:s], 0, -8) animated:NO];
    [self placeRing];
}
- (UIView *)defaultItem {
    UIView *best = nil; CGFloat score = CGFLOAT_MAX;
    for (UIView *v in [self items]) {
        CGRect r = CxRect(v);
        CGFloat s = r.origin.y * 10 + r.origin.x;
        if (!CxIsCell(v)) s += 1e6;                                          // list items first
        if (!CGRectIntersectsRect(r, v.window.bounds)) s += 1e7;
        if (s < score) { score = s; best = v; }
    }
    if (best && CxIsCell(best)) {                                            // back to where this list was left
        UIScrollView *l = CxListOf(best);
        NSIndexPath *ip = [_last objectForKey:l];
        UIView *old = !ip ? nil : [l isKindOfClass:[UITableView class]] ? (UIView *)[(UITableView *)l cellForRowAtIndexPath:ip]
                                                                        : [(UICollectionView *)l cellForItemAtIndexPath:ip];
        if (old && CxFocusable(old)) return old;
    }
    return best;
}
- (void)placeRing {
    UIView *v = _shown ? [self focused] : nil;
    if (!v || [self playing]) { _ring.hidden = YES; return; }
    if (!_ring) {
        _ring = [UIView new];
        _ring.userInteractionEnabled = NO;
        _ring.layer.borderWidth = 3; _ring.layer.cornerRadius = 8;
        _ring.layer.borderColor = [UIColor colorWithRed:1.0 green:0.72 blue:0.1 alpha:1].CGColor;
        _ring.layer.zPosition = 10000;
    }
    UIWindow *w = v.window;
    if (_ring.superview != w) [w addSubview:_ring];
    [w bringSubviewToFront:_ring];
    _ring.frame = CGRectIntersection(CGRectInset([v convertRect:v.bounds toView:w], -2, -2), w.bounds);
    _ring.hidden = CGRectIsEmpty(_ring.frame);
}

#pragma mark Moving

// The item of `from` lying best in direction a: nearest along it, least off to the side.
static NSInteger CxNearest(CGRect f, NSArray<NSValue *> *rects, CxNavAction a) {
    NSInteger best = NSNotFound; CGFloat score = CGFLOAT_MAX;
    BOOL vertical = a == CxNavUp || a == CxNavDown;
    CGFloat sign = (a == CxNavDown || a == CxNavRight) ? 1 : -1;
    for (NSUInteger i = 0; i < rects.count; i++) {
        CGRect r = rects[i].CGRectValue;
        CGFloat along = sign * (vertical ? CGRectGetMidY(r) - CGRectGetMidY(f) : CGRectGetMidX(r) - CGRectGetMidX(f));
        if (along < 2) continue;
        CGFloat gap = vertical ? MAX(0, MAX(r.origin.x - CGRectGetMaxX(f), f.origin.x - CGRectGetMaxX(r)))
                               : MAX(0, MAX(r.origin.y - CGRectGetMaxY(f), f.origin.y - CGRectGetMaxY(r)));
        CGFloat side = vertical ? fabs(CGRectGetMidX(r) - CGRectGetMidX(f)) : fabs(CGRectGetMidY(r) - CGRectGetMidY(f));
        if (!vertical && gap > 0) continue;                                  // left / right stay in the row
        CGFloat s = along + gap * 3 + side * 0.1;
        if (s < score) { score = s; best = (NSInteger)i; }
    }
    return best;
}
// Up / down through table rows, including rows that have no cell yet.
- (BOOL)stepTable:(UITableView *)t by:(int)step {
    NSInteger s = _path.section, r = _path.row;
    for (;;) {
        r += step;
        while (r < 0 || r >= [t numberOfRowsInSection:s]) {
            s += step;
            if (s < 0 || s >= t.numberOfSections) return NO;
            r = step > 0 ? 0 : [t numberOfRowsInSection:s] - 1;
        }
        NSIndexPath *ip = [NSIndexPath indexPathForRow:r inSection:s];
        [t scrollToRowAtIndexPath:ip atScrollPosition:UITableViewScrollPositionNone animated:NO];
        [t layoutIfNeeded];
        UITableViewCell *c = [t cellForRowAtIndexPath:ip];
        if (c && CxFocusable(c)) { [self focus:c]; return YES; }
    }
}
- (BOOL)moveInCollection:(UICollectionView *)cv direction:(CxNavAction)a {
    NSMutableArray *paths = [NSMutableArray array], *rects = [NSMutableArray array];
    for (NSInteger s = 0; s < cv.numberOfSections; s++)
        for (NSInteger i = 0; i < [cv numberOfItemsInSection:s]; i++) {
            NSIndexPath *ip = [NSIndexPath indexPathForItem:i inSection:s];
            [paths addObject:ip];
            [rects addObject:[NSValue valueWithCGRect:[cv.collectionViewLayout layoutAttributesForItemAtIndexPath:ip].frame]];
        }
    CGRect from = [cv.collectionViewLayout layoutAttributesForItemAtIndexPath:_path].frame;
    NSInteger n = CxNearest(from, rects, a);
    if (n == NSNotFound) return NO;
    [cv scrollRectToVisible:CGRectInset([rects[n] CGRectValue], 0, -8) animated:NO];
    [cv layoutIfNeeded];
    UICollectionViewCell *c = [cv cellForItemAtIndexPath:paths[n]];
    if (c) [self focus:c];
    return c != nil;
}
- (void)move:(CxNavAction)a {
    UIView *cur = [self focused];
    if (!cur) {
        if (_list) {      // scrolled away by hand: bring it back
            if ([_list isKindOfClass:[UITableView class]]) [(UITableView *)_list scrollToRowAtIndexPath:_path atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
            [_list layoutIfNeeded];
            cur = [self focused];
        }
        [self focus:cur ?: [self defaultItem]];
        return;
    }
    BOOL vertical = a == CxNavUp || a == CxNavDown;
    int step = (a == CxNavDown || a == CxNavRight) ? 1 : -1;
    if (!vertical) {
        if ([cur respondsToSelector:@selector(cxNavAdjust:)] && [cur cxNavAdjust:step]) return;
        if ([self adjustControl:cur step:step]) return;
    }
    UIScrollView *list = _list;
    if (list && vertical && [list isKindOfClass:[UITableView class]] && [self stepTable:(UITableView *)list by:step]) return;
    if (list && [list isKindOfClass:[UICollectionView class]] && [self moveInCollection:(UICollectionView *)list direction:a]) return;

    NSMutableArray *views = [NSMutableArray array], *rects = [NSMutableArray array];
    for (UIView *v in [self items]) {
        if (v == cur || (list && CxIsCell(v) && CxListOf(v) == list)) continue;
        [views addObject:v]; [rects addObject:[NSValue valueWithCGRect:CxRect(v)]];
    }
    NSInteger n = CxNearest(CxRect(cur), rects, a);
    if (n != NSNotFound) { [self focus:views[n]]; return; }
    if (vertical && list) {       // nothing beyond the list: scroll to its very end, a header there may appear
        CGFloat max = MAX(-list.contentInset.top, list.contentSize.height + list.contentInset.bottom - list.bounds.size.height);
        [list setContentOffset:CGPointMake(list.contentOffset.x, step < 0 ? -list.contentInset.top : max) animated:NO];
        [self placeRing];
    }
}

#pragma mark Acting

- (BOOL)adjustControl:(UIView *)v step:(int)step {
    if ([v isKindOfClass:[UISlider class]]) {
        UISlider *s = (UISlider *)v;
        s.value = s.value + step * (s.maximumValue - s.minimumValue) / 20;
        [s sendActionsForControlEvents:UIControlEventValueChanged];
        [s sendActionsForControlEvents:UIControlEventTouchUpInside];
        return YES;
    }
    if ([v isKindOfClass:[UISegmentedControl class]]) {
        UISegmentedControl *s = (UISegmentedControl *)v;
        NSInteger i = s.selectedSegmentIndex + step;
        if (i >= 0 && i < (NSInteger)s.numberOfSegments) { s.selectedSegmentIndex = i; [s sendActionsForControlEvents:UIControlEventValueChanged]; }
        return YES;
    }
    return NO;
}
- (NSArray<UIAlertAction *> *)actionsOf:(UIAlertController *)a view:(UIView *)v {
    NSMutableArray *found = [NSMutableArray array];
    NSMutableArray<UIView *> *todo = [NSMutableArray arrayWithObject:v];
    while (todo.count) {
        UIView *x = todo.lastObject; [todo removeLastObject];
        if ([x isKindOfClass:[UILabel class]])
            for (UIAlertAction *act in a.actions) if ([act.title isEqualToString:((UILabel *)x).text]) [found addObject:act];
        [todo addObjectsFromArray:x.subviews];
    }
    return found;
}
- (void)runAction:(UIAlertAction *)act of:(UIAlertController *)a {
    if (!act.enabled) return;
    void (^handler)(UIAlertAction *) = nil;
    @try { handler = [act valueForKey:@"handler"]; } @catch (NSException *e) { return; }
    [a.presentingViewController dismissViewControllerAnimated:YES completion:^{
        (void)a;                                   // keeps the text fields alive for the handler
        if (handler) handler(act);
    }];
}
static UISwitch *CxSwitchIn(UIView *v) { return (UISwitch *)CxFindClass(v, [UISwitch class]); }
- (void)activate:(UIView *)v {
    UIViewController *t = [self topController];
    if ([t isKindOfClass:[UIAlertController class]]) {
        UIAlertAction *act = [self actionsOf:(UIAlertController *)t view:v].firstObject;
        if (act) [self runAction:act of:(UIAlertController *)t];
        return;
    }
    if ([v respondsToSelector:@selector(cxNavActivate)] && [v cxNavActivate]) return;
    if (CxIsCell(v)) {
        UISwitch *sw = CxSwitchIn(v);
        if (sw) { [self activate:sw]; return; }
        UIScrollView *l = CxListOf(v);
        if ([l isKindOfClass:[UITableView class]]) {
            UITableView *tv = (UITableView *)l;
            NSIndexPath *ip = [tv indexPathForCell:(UITableViewCell *)v];
            if (!ip) return;
            [tv selectRowAtIndexPath:ip animated:NO scrollPosition:UITableViewScrollPositionNone];
            if ([tv.delegate respondsToSelector:@selector(tableView:didSelectRowAtIndexPath:)]) [tv.delegate tableView:tv didSelectRowAtIndexPath:ip];
        } else {
            UICollectionView *cv = (UICollectionView *)l;
            NSIndexPath *ip = [cv indexPathForCell:(UICollectionViewCell *)v];
            if (ip && [cv.delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)]) [cv.delegate collectionView:cv didSelectItemAtIndexPath:ip];
        }
    } else if ([v isKindOfClass:[UISwitch class]]) {
        UISwitch *s = (UISwitch *)v;
        [s setOn:!s.on animated:YES];
        [s sendActionsForControlEvents:UIControlEventValueChanged];
    } else if ([v isKindOfClass:[UITextField class]] || [v isKindOfClass:[UITextView class]]) {
        [v becomeFirstResponder];
    } else if ([v isKindOfClass:[UIControl class]]) {
        UIControl *c = (UIControl *)v;
        [c sendActionsForControlEvents:UIControlEventTouchDown];
        [c sendActionsForControlEvents:UIControlEventTouchUpInside];
    }
}
// Delete (square) and options (triangle) of a table row that offers swipe actions.
- (void)rowAction:(UIView *)v destructive:(BOOL)destructive {
    if (![v isKindOfClass:[UITableViewCell class]]) return;
    UITableView *tv = (UITableView *)CxListOf(v);
    NSIndexPath *ip = [tv indexPathForCell:(UITableViewCell *)v];
    id<UITableViewDelegate> d = tv.delegate;
    if (!ip) return;
    if ([d respondsToSelector:@selector(tableView:editActionsForRowAtIndexPath:)]) {
        for (UITableViewRowAction *a in [d tableView:tv editActionsForRowAtIndexPath:ip]) {
            if ((a.style == UITableViewRowActionStyleDestructive) != destructive) continue;
            @try {
                void (^h)(UITableViewRowAction *, NSIndexPath *) = [a valueForKey:@"handler"];
                if (h) h(a, ip);
            } @catch (NSException *e) {}
            return;
        }
    } else if (destructive && [tv.dataSource respondsToSelector:@selector(tableView:commitEditingStyle:forRowAtIndexPath:)]) {
        if ([tv.dataSource respondsToSelector:@selector(tableView:canEditRowAtIndexPath:)] && ![tv.dataSource tableView:tv canEditRowAtIndexPath:ip]) return;
        [tv.dataSource tableView:tv commitEditingStyle:UITableViewCellEditingStyleDelete forRowAtIndexPath:ip];
    }
}
static UIViewController *CxContent(UIViewController *t) {
    return [t isKindOfClass:[UINavigationController class]] ? ((UINavigationController *)t).topViewController : t;
}
static void CxPressBarItem(UIBarButtonItem *i) {
    if (i.action) [[UIApplication sharedApplication] sendAction:i.action to:i.target from:i forEvent:nil];
}
- (void)back {
    UIView *field = [self editingField];
    UIViewController *t = [self topController], *vc = CxContent(t);
    if ([t isKindOfClass:[UIAlertController class]]) {
        UIAlertController *a = (UIAlertController *)t;
        UIAlertAction *cancel = a.actions.count == 1 ? a.actions.firstObject : nil;
        for (UIAlertAction *x in a.actions) if (x.style == UIAlertActionStyleCancel) cancel = x;
        if (cancel) [self runAction:cancel of:a]; else [a.presentingViewController dismissViewControllerAnimated:YES completion:nil];
        return;
    }
    if (field) { [field resignFirstResponder]; return; }
    if ([vc respondsToSelector:@selector(cxNavBack)] && [vc cxNavBack]) return;
    if ([t isKindOfClass:[CxPlayerViewController class]]) { [(CxPlayerViewController *)t performSelector:@selector(toggleMenu)]; return; }
    if (vc.navigationController.viewControllers.count > 1) { [vc.navigationController popViewControllerAnimated:YES]; return; }
    if (vc.navigationItem.leftBarButtonItem) { CxPressBarItem(vc.navigationItem.leftBarButtonItem); return; }
    if (t.presentingViewController) [t dismissViewControllerAnimated:YES completion:nil];
}
- (void)cycle:(int)step {
    UIView *cur = _shown ? [self focused] : nil;
    if (cur && [cur respondsToSelector:@selector(cxNavAdjust:)] && [cur cxNavAdjust:step]) return;
    if (cur && [self adjustControl:cur step:step]) return;
    // otherwise a tab bar: a segmented control in a table header
    NSMutableArray<UIView *> *todo = [NSMutableArray arrayWithObject:[self topController].view];
    while (todo.count) {
        UIView *x = todo.firstObject; [todo removeObjectAtIndex:0];
        if (x.hidden) continue;
        if ([x isKindOfClass:[UITableView class]]) {
            UIView *h = ((UITableView *)x).tableHeaderView;
            for (UIView *s in h.subviews) {
                if ([s respondsToSelector:@selector(cxNavAdjust:)] && [s cxNavAdjust:step]) return;
                if ([self adjustControl:s step:step]) return;
            }
        }
        [todo addObjectsFromArray:x.subviews];
    }
}
- (void)openSettings {
    UIViewController *vc = CxContent([self topController]);
    if ([vc respondsToSelector:@selector(openSettings)]) [vc performSelector:@selector(openSettings)];
}
- (void)perform:(CxNavAction)a {
    UIViewController *t = [self topController], *vc = CxContent(t);
    if (t.isBeingPresented || t.isBeingDismissed) return;
    if (a == CxNavBackA) { [self back]; return; }
    if (a == CxNavSearchA) { if ([vc respondsToSelector:@selector(cxNavSearch)]) [vc cxNavSearch]; return; }
    if (a == CxNavSettings) { [self openSettings]; return; }
    if (a == CxNavPrev || a == CxNavNext) { [self cycle:a == CxNavNext ? 1 : -1]; [self placeRing]; return; }
    if (!_shown) {                       // the first press only shows where the focus is
        _shown = YES;
        [self focus:[self focused] ?: [self defaultItem]];
        return;
    }
    if (a <= CxNavRight) { [self move:a]; return; }
    UIView *v = [self focused];
    if (!v) { [self focus:[self defaultItem]]; return; }
    if (a == CxNavOK) [self activate:v];
    else if (a == CxNavDeleteA || a == CxNavOptionsA) {
        BOOL del = a == CxNavDeleteA;
        SEL sel = del ? @selector(cxNavDelete:) : @selector(cxNavOptions:);
        if ([v respondsToSelector:sel] && (del ? [v cxNavDelete:v] : [v cxNavOptions:v])) return;
        if ([vc respondsToSelector:sel] && (del ? [vc cxNavDelete:v] : [vc cxNavOptions:v])) return;
        [self rowAction:v destructive:del];
    }
}

#pragma mark Input

static CxNavAction CxActionForKey(int c) {
    switch (c) {
        case 82: return CxNavUp;    case 81: return CxNavDown;   case 80: return CxNavLeft;   case 79: return CxNavRight;
        case 40: case 88: return CxNavOK;
        case 41: return CxNavBackA;
        case 42: case 76: return CxNavDeleteA;      // Backspace, Delete
        case 16: return CxNavOptionsA;              // M
        case 20: return CxNavPrev;                  // Q
        case 8:  return CxNavNext;                  // E
        case 9:  return CxNavSearchA;               // F
        case 22: return CxNavSettings;              // S
        default: return CxNavNone;
    }
}
- (BOOL)key:(int)code down:(BOOL)down {
    CxNavAction a = CxActionForKey(code);
    if (a == CxNavNone) return NO;
    if (!down) { _keys[a] = NO; return NO; }                     // releases always reach the game pads
    if ([CxKeyboard shared].captureHandler) return NO;           // the setup screen wants this key
    if ([self playing]) {
        if (a != CxNavBackA) return NO;
        if (_keys[a]) return YES;        // still held from closing the menu: a repeat must not reopen it
        [(CxPlayerViewController *)[self topController] performSelector:@selector(toggleMenu)];
        _keys[a] = YES;
        return YES;
    }
    if ([self editingField]) {                                   // typing: only Esc, and Return in an alert
        UIViewController *t = [self topController];
        if (a == CxNavBackA) [self back];
        else if (a == CxNavOK && [t isKindOfClass:[UIAlertController class]]) {
            for (UIAlertAction *x in [((UIAlertController *)t).actions reverseObjectEnumerator])
                if (x.style != UIAlertActionStyleCancel) { [self runAction:x of:(UIAlertController *)t]; break; }
        }
        return NO;
    }
    if (_keys[a]) return YES;                                    // hardware repeat: we do our own
    _keys[a] = YES;
    _repeatAt[a] = CACurrentMediaTime() + 0.4;
    [self perform:a];
    return YES;
}

static BOOL CxPadButton(id pad, NSString *name) {      // buttons only newer iOS versions have (Select)
    if (![pad respondsToSelector:NSSelectorFromString(name)]) return NO;
    GCControllerButtonInput *b = [pad valueForKey:name];
    return b.pressed;
}
- (void)pollPads {
    BOOL now[CxNavCount] = { NO };
    for (GCController *c in [GCController controllers]) {
        GCExtendedGamepad *e = c.extendedGamepad;
        GCGamepad *g = e ? nil : c.gamepad;
        GCControllerDirectionPad *d = e ? e.dpad : g.dpad;
        float x = e ? e.leftThumbstick.xAxis.value : 0, y = e ? e.leftThumbstick.yAxis.value : 0;
        now[CxNavUp]    |= d.up.pressed    || y > 0.6f;
        now[CxNavDown]  |= d.down.pressed  || y < -0.6f;
        now[CxNavLeft]  |= d.left.pressed  || x < -0.6f;
        now[CxNavRight] |= d.right.pressed || x > 0.6f;
        now[CxNavOK]       |= (e ? e.buttonA : g.buttonA).pressed;
        now[CxNavBackA]    |= (e ? e.buttonB : g.buttonB).pressed;
        now[CxNavDeleteA]  |= (e ? e.buttonX : g.buttonX).pressed;
        now[CxNavOptionsA] |= (e ? e.buttonY : g.buttonY).pressed;
        now[CxNavPrev]     |= (e ? e.leftShoulder : g.leftShoulder).pressed;
        now[CxNavNext]     |= (e ? e.rightShoulder : g.rightShoulder).pressed;
        now[CxNavSearchA]  |= CxPadButton(e, @"buttonOptions");
        if (!c.controllerPausedHandler && !CxControllerCaptureActive())       // controllers no game pad has taken
            c.controllerPausedHandler = ^(GCController *ctl) { CxNavPause(ctl); };
    }
    BOOL any = NO;
    for (int i = 0; i < CxNavCount; i++) any |= now[i];
    if (CxControllerCaptureActive() || [self playing]) { _padWait = YES; return; }
    if (_padWait) { if (any) return; _padWait = NO; memset(_pad, 0, sizeof(_pad)); }

    NSTimeInterval t = CACurrentMediaTime();
    for (int i = 0; i < CxNavCount; i++) {
        BOOL was = _pad[i];
        _pad[i] = now[i];
        if (i <= CxNavRight) {                                  // directions: on press, then repeating
            if (now[i] && !was) { _repeatAt[i] = t + 0.4; [self perform:i]; }
        } else if (was && !now[i]) {                            // buttons: on release, so a game resumed by it never sees it
            [self perform:i];
            if ([self playing]) { _padWait = YES; return; }
        }
    }
}
- (void)tick {
    if ([UIApplication sharedApplication].applicationState != UIApplicationStateActive) {
        memset(_keys, 0, sizeof(_keys)); _padWait = YES;
        return;
    }
    UIViewController *t = [self topController];
    if (t != _top) { _top = t; _view = nil; _list = nil; _path = nil; }
    [self pollPads];
    NSTimeInterval now = CACurrentMediaTime();
    for (int i = 0; i <= CxNavRight; i++)
        if ((_keys[i] || _pad[i]) && now >= _repeatAt[i] && ![self playing]) { _repeatAt[i] = now + 0.1; [self perform:i]; }
    if (_list && !CxOnScreen(_list)) { _list = nil; _path = nil; _view = nil; }
    if (_shown && ![self focused] && !_list && ![self playing]) [self focus:[self defaultItem]];
    [self placeRing];
}
- (void)start {
    CADisplayLink *l = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick)];
    l.frameInterval = 2;
    [l addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}
- (void)hide { _shown = NO; _ring.hidden = YES; }
- (BOOL)pause:(GCController *)c {
    GCExtendedGamepad *e = c.extendedGamepad;
    BOOL l1 = e ? e.leftShoulder.pressed : c.gamepad.leftShoulder.pressed;
    BOOL r1 = e ? e.rightShoulder.pressed : c.gamepad.rightShoulder.pressed;
    BOOL menuCombo = r1 || CxPadButton(e, @"buttonOptions");      // R1 + Pause, or Select + Start where Select exists
    UIViewController *t = [self topController];
    if ([t isKindOfClass:[CxPlayerViewController class]]) {
        if ([self playing] && !menuCombo) return NO;
        [(CxPlayerViewController *)t performSelector:@selector(toggleMenu)];
    } else if (l1) {
        [self perform:CxNavSearchA];
    } else {
        [self perform:CxNavSettings];
    }
    _padWait = YES;                   // the held shoulder button must not act when released
    return YES;
}
@end

void CxNavStart(void) { if (!sNav) { sNav = [CxNavigator new]; [sNav start]; } }
BOOL CxNavKey(int code, BOOL down) { return [sNav key:code down:down]; }
void CxNavTouched(void) { [sNav hide]; }
BOOL CxNavPause(GCController *c) { return [sNav pause:c]; }
