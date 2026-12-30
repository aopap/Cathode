// CxSearch.m - Worker 1
#import "CxSearch.h"
#import "CxLibrary.h"

@class CxSearch, CxSearchOverlay;

@interface CxSearch () <UITextFieldDelegate>
- (void)overlayLeftWindow:(CxSearchOverlay *)o;
@end

@interface CxSearchOverlay : UIView
@property (nonatomic, weak) CxSearch *owner;
@property (nonatomic, strong) UITextField *field;
@property (nonatomic, strong) UIButton *cancel;
@end

@implementation CxSearchOverlay
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = MIN(44, self.bounds.size.height), y = self.bounds.size.height - h, w = self.bounds.size.width;
    CGFloat cw = 72;
    self.cancel.frame = CGRectMake(w - cw - 4, y, cw, h);
    self.field.frame = CGRectMake(12, y + (h - 30) / 2, w - cw - 4 - 12 - 4, 30);
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window) [self.owner overlayLeftWindow:self];   // container went away: never leave state behind
}
@end

@implementation CxSearch {
    __weak UIViewController *_host;
    __weak UIView *_bar;
    CxSearchOverlay *_overlay;
    BOOL _active;
    NSString *_query;
}

- (instancetype)initWithHost:(UIViewController *)host {
    if ((self = [super init])) { _host = host; _query = @""; _placeholder = @"Search"; }
    return self;
}
- (instancetype)initWithBar:(UIView *)bar {
    if ((self = [super init])) { _bar = bar; _query = @""; _placeholder = @"Search"; }
    return self;
}

- (BOOL)active { return _active; }
- (NSString *)query { return _query ?: @""; }

- (UIBarButtonItem *)barButtonItem {
    return [[UIBarButtonItem alloc] initWithImage:CxLibraryIcon(@"search", 26) style:UIBarButtonItemStylePlain target:self action:@selector(expand)];
}

- (UIButton *)iconButton {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = CGRectMake(0, 0, 48, 44);
    [b setImage:CxLibraryIcon(@"search", 26) forState:UIControlStateNormal];
    [b addTarget:self action:@selector(expand) forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)expand {
    if (_active) { [_overlay.field becomeFirstResponder]; return; }
    UIView *container = nil; CGRect frame = CGRectZero;
    if (_host) {
        UINavigationController *nav = _host.navigationController;
        if (!nav || nav.navigationBarHidden) return;
        container = nav.view;
        frame = [container convertRect:nav.navigationBar.bounds fromView:nav.navigationBar];
    } else if (_bar) {
        container = _bar; frame = _bar.bounds;
    }
    if (!container) return;

    CxSearchOverlay *o = [[CxSearchOverlay alloc] initWithFrame:frame];
    o.owner = self;
    o.backgroundColor = CxCellColor();
    o.autoresizingMask = UIViewAutoresizingFlexibleWidth;

    UITextField *f = [[UITextField alloc] init];
    f.delegate = self;
    f.backgroundColor = CxAltRowColor();
    f.textColor = CxTextColor();
    f.font = [UIFont systemFontOfSize:16];
    f.layer.cornerRadius = 8; f.clipsToBounds = YES;
    f.autocorrectionType = UITextAutocorrectionTypeNo;
    f.autocapitalizationType = UITextAutocapitalizationTypeNone;
    f.returnKeyType = UIReturnKeySearch;
    f.clearButtonMode = UITextFieldViewModeWhileEditing;
    f.keyboardAppearance = CxIsLight() ? UIKeyboardAppearanceDefault : UIKeyboardAppearanceDark;
    f.attributedPlaceholder = [[NSAttributedString alloc] initWithString:(_placeholder ?: @"Search")
                                                              attributes:@{ NSForegroundColorAttributeName: CxSecondaryTextColor() }];
    UIImageView *mag = [[UIImageView alloc] initWithImage:CxLibraryIcon(@"search", 18)];
    mag.tintColor = CxSecondaryTextColor();
    mag.contentMode = UIViewContentModeCenter;
    mag.frame = CGRectMake(0, 0, 30, 30);
    f.leftView = mag; f.leftViewMode = UITextFieldViewModeAlways;
    [f addTarget:self action:@selector(textChanged:) forControlEvents:UIControlEventEditingChanged];
    [o addSubview:f];
    o.field = f;

    UIButton *c = [UIButton buttonWithType:UIButtonTypeCustom];
    [c setTitle:@"Cancel" forState:UIControlStateNormal];
    [c setTitleColor:CxTextColor() forState:UIControlStateNormal];
    c.titleLabel.font = [UIFont systemFontOfSize:16];
    [c addTarget:self action:@selector(collapse) forControlEvents:UIControlEventTouchUpInside];
    [o addSubview:c];
    o.cancel = c;

    _overlay = o;
    _active = YES;
    o.alpha = 0;
    [container addSubview:o];
    [UIView animateWithDuration:0.15 animations:^{ o.alpha = 1; }];
    [f becomeFirstResponder];
    if (_onActiveChange) _onActiveChange(YES);
}

- (void)collapse {
    if (!_active) return;
    _active = NO;
    CxSearchOverlay *o = _overlay;
    _overlay = nil;
    _query = @"";
    o.field.text = nil;
    [o endEditing:YES];
    o.userInteractionEnabled = NO;
    [UIView animateWithDuration:0.15 animations:^{ o.alpha = 0; } completion:^(BOOL fin) { [o removeFromSuperview]; }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [o removeFromSuperview]; });   // belt and braces
    if (_onChange) _onChange(@"");
    if (_onActiveChange) _onActiveChange(NO);
}

- (void)overlayLeftWindow:(CxSearchOverlay *)o {
    if (_active && o == _overlay) [self collapse];
}

- (void)textChanged:(UITextField *)f {
    _query = f.text ?: @"";
    if (_onChange) _onChange(_query);
}

- (BOOL)textFieldShouldReturn:(UITextField *)f { [f resignFirstResponder]; return YES; }

- (BOOL)textFieldShouldClear:(UITextField *)f {
    dispatch_async(dispatch_get_main_queue(), ^{ [self textChanged:f]; });
    return YES;
}

- (void)textFieldDidEndEditing:(UITextField *)f {
    if (_active && (f.text.length == 0)) [self collapse];     // nothing typed and focus left: back to the icon
}

@end
