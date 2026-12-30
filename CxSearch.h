// CxSearch.h - Worker 1. The ONE search component used by the library (list, grid, mini), the cover manager and the game picker.
//
// It is an icon. Tapping it expands a search field (with a Cancel button) as an overlay that covers the host's bar;
// the host's title and buttons are never touched, so collapsing can only bring them back. Anything that ends the search
// (Cancel, an empty field losing focus, the host disappearing) calls -collapse, which removes the overlay, clears the
// query and reports "" through onChange.
#import <UIKit/UIKit.h>

@interface CxSearch : NSObject
@property (nonatomic, copy) void (^onChange)(NSString *query);     // live text, never nil; @"" after a collapse
@property (nonatomic, copy) void (^onActiveChange)(BOOL active);
@property (nonatomic, copy) NSString *placeholder;
@property (nonatomic, readonly) BOOL active;
@property (nonatomic, readonly, copy) NSString *query;             // @"" when idle

// Overlay covers the navigation bar of host.navigationController (host must be in a navigation controller when expanded).
- (instancetype)initWithHost:(UIViewController *)host;
// Overlay covers a custom bar view (its bottom 44 pt hold the field; anything above, like a status bar inset, is just filled).
- (instancetype)initWithBar:(UIView *)bar;

- (UIBarButtonItem *)barButtonItem;      // the icon for a UINavigationItem; tapping expands
- (UIButton *)iconButton;                // the icon for a custom bar (48 x 44); tapping expands
- (void)expand;
- (void)collapse;                        // safe to call at any time, any number of times
@end
