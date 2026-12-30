// CxCheatsScreen.m - helpers for the Cheats page. The page itself is part of the settings panel.
#import "CxCheatsScreen.h"
#import "CxEngine.h"
#import "CxCards.h"

// "Category\Title:Note" (DuckStation) -> "Title"
NSString *CxCheatTitle(NSString *full) {
    NSRange r = [full rangeOfString:@"\\"];
    NSString *s = (r.location != NSNotFound && r.location > 0) ? [full substringFromIndex:r.location + 1] : (full ?: @"");
    NSRange c = [s rangeOfString:@":"];
    if (c.location != NSNotFound && c.location > 0) s = [s substringToIndex:c.location];
    return [s stringByReplacingOccurrencesOfString:@"\\" withString:@" - "];
}

NSString *CxCheatsImport(CxGame *game) {
    NSArray<NSString *> *bad = nil; NSString *entry = nil;
    NSMutableArray *names = [NSMutableArray array];
    for (NSString *n in @[ game.title ?: @"", game.key ?: @"" ]) if (n.length) [names addObject:n];
    NSArray<NSDictionary *> *db = CxCheatDBForGame(game.serial, names, &bad, &entry);
    if (!entry) return [NSString stringWithFormat:@"The database has no cheats for %@.", game.serial ?: game.displayName];
    NSMutableArray *items = [(CxCheatsLoad(game.key) ?: @[]) mutableCopy];
    NSMutableSet *have = [NSMutableSet set];
    for (NSDictionary *d in items) if (d[@"code"]) [have addObject:d[@"code"]];
    NSUInteger added = 0, there = 0;
    for (NSDictionary *d in db) {
        if ([have containsObject:d[@"code"]]) { there++; continue; }
        [have addObject:d[@"code"]]; added++;
        [items addObject:@{ @"name": d[@"name"], @"code": d[@"code"], @"enabled": @NO }];
    }
    if (added) CxCheatsSave(game.key, items);
    NSMutableString *m = [NSMutableString stringWithFormat:@"%@\n\nImported: %lu (switched off).", entry, (unsigned long)added];
    if (there) [m appendFormat:@"\nAlready in the list: %lu.", (unsigned long)there];
    if (bad.count) {
        [m appendFormat:@"\n\nNot valid for this core: %lu.", (unsigned long)bad.count];
        for (NSUInteger i = 0; i < bad.count && i < 8; i++) [m appendFormat:@"\n%@", CxCheatTitle(bad[i])];
        if (bad.count > 8) [m appendFormat:@"\n…and %lu more.", (unsigned long)(bad.count - 8)];
    }
    return m;
}

#pragma mark - Edit one cheat (a page of the panel)

@interface CxCheatEditView : UIView
@property (nonatomic, weak) UIViewController *host;
@property (nonatomic, copy) void (^onSave)(NSString *name, NSString *code);
@property (nonatomic, strong) UITextField *name;
@property (nonatomic, strong) UITextView *code;
@property (nonatomic, strong) UILabel *hint;
@property (nonatomic, strong) UIButton *save;
- (void)reloadContent;
@end

@implementation CxCheatEditView
- (void)reloadContent {
    UIColor *card = CxIsLight() ? [UIColor whiteColor] : [UIColor colorWithWhite:0.175 alpha:1];
    _name.backgroundColor = card; _code.backgroundColor = card;
    _name.textColor = CxTextColor(); _code.textColor = CxTextColor();
    _hint.textColor = [CxTextColor() colorWithAlphaComponent:0.55];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width - 32;
    _name.frame = CGRectMake(16, 16, w, 44);
    _code.frame = CGRectMake(16, 72, w, 120);
    _hint.frame = CGRectMake(32, 198, w - 32, 36);
    _save.frame = CGRectMake(16, 242, w, 48);
    CGFloat H = self.bounds.size.height;
    _hint.hidden = H < 300;
    if (H < 300) {                       // phone held sideways
        _name.frame = CGRectMake(16, 8, w, 36);
        _code.frame = CGRectMake(16, 52, w, MAX(40, H - 52 - 56));
        _save.frame = CGRectMake(16, H - 48, w, 40);
    }
}
- (void)saveTapped {
    NSString *name = [_name.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *code = CxCheatNormalize(_code.text);
    if (!code) { CxUIAlert(self.host, @"Invalid code", @"Each line needs 8 + 4 hex digits, for example 8009D0F4 0063."); return; }
    [self endEditing:YES];
    if (self.onSave) self.onSave(name.length ? name : @"Cheat", code);
}
@end

UIView *CxMakeCheatEditView(CGSize size, NSString *name, NSString *code, UIViewController *host, void (^save)(NSString *, NSString *)) {
    CxCheatEditView *v = [[CxCheatEditView alloc] initWithFrame:CGRectMake(0, 0, size.width, size.height)];
    v.host = host; v.onSave = save;
    UITextField *f = [UITextField new];
    f.placeholder = @"Name (e.g. Infinite HP)"; f.text = name; f.autocorrectionType = UITextAutocorrectionTypeNo;
    f.layer.cornerRadius = 10; f.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 14, 1)]; f.leftViewMode = UITextFieldViewModeAlways;
    UITextView *t = [UITextView new];
    t.layer.cornerRadius = 10; t.font = [UIFont fontWithName:@"Menlo" size:16];
    t.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters; t.autocorrectionType = UITextAutocorrectionTypeNo;
    t.text = [code stringByReplacingOccurrencesOfString:@"+" withString:@"\n"];
    f.keyboardAppearance = t.keyboardAppearance = CxIsLight() ? UIKeyboardAppearanceLight : UIKeyboardAppearanceDark;
    UILabel *h = [UILabel new]; h.numberOfLines = 2; h.font = [UIFont systemFontOfSize:12.5];
    h.text = @"One GameShark line per row, like 8009D0F4 0063. Several lines make one cheat.";
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    [b setTitle:@"Save" forState:UIControlStateNormal]; b.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    b.backgroundColor = [UIColor colorWithRed:0 green:0.48 blue:1 alpha:1]; b.layer.cornerRadius = 12;
    [b addTarget:v action:@selector(saveTapped) forControlEvents:UIControlEventTouchUpInside];
    v.name = f; v.code = t; v.hint = h; v.save = b;
    for (UIView *s in @[ f, t, h, b ]) [v addSubview:s];
    [v reloadContent];
    return v;
}
