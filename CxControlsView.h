// CxControlsView.h - extras around the contract class declared in Cathode.h. Worker 3.
// (The CxControlsView @interface itself lives in Cathode.h; do not redeclare it.)
#import <UIKit/UIKit.h>
#import "Cathode.h"

// Posted (main thread) when an MFi controller connects or disconnects.
#define CxControllersDidChangeNotification @"CxControllersDidChange"

// @"touch" | @"controller" | @"keyboard" | @"none" for player 1...4, with the contract defaults applied.
FOUNDATION_EXPORT NSString *CxPlayerSource(int player);
// Name of the MFi controller currently assigned to this player (nil = none connected / player is not a controller player).
FOUNDATION_EXPORT NSString *CxControllerNameForPlayer(int player);
// Number of CxControlsView instances currently in a window (used to detect a running game).
FOUNDATION_EXPORT NSInteger CxControlsViewsOnScreen(void);

// Controller button setup: while capturing, the next button / stick direction pressed on any connected MFi controller is
// reported once (element id, see CxKeyboard elementIDs) and does not reach the game. NO when no controller is connected.
FOUNDATION_EXPORT BOOL CxControllerCaptureStart(void (^handler)(NSString *element));
FOUNDATION_EXPORT void CxControllerCaptureStop(void);
FOUNDATION_EXPORT BOOL CxControllerCaptureActive(void);

// Where the game picture goes inside a view of this size: the whole view in landscape; in portrait (with on-screen controls
// for Player 1) the part above the skin's controls band.
FOUNDATION_EXPORT CGRect CxGameRectForSize(CGSize size);

// Vector arrow. dir: 0 up, 1 down, 2 left, 3 right.
FOUNDATION_EXPORT UIImage *CxArrowImage(int dir, CGFloat size, UIColor *color);

// iPhone and iPod touch. Skins may carry "iphone" (16:9 screens) and "iphone_narrow" (4s) sections; iPad uses the top level.
FOUNDATION_EXPORT BOOL CxIsPhone(void);
FOUNDATION_EXPORT NSString *CxDeviceVariant(void);           // nil on iPad
FOUNDATION_EXPORT NSDictionary *CxSkinSection(NSDictionary *info);   // this device's part of an info.json

// Layout editor helpers. Button art: page 1 normal, page 2 pressed. CxSkinAssetPath looks in the skin folder, then the bundled buttons.
FOUNDATION_EXPORT UIImage *CxSkinButtonImage(NSString *path, size_t page, CGSize size);
FOUNDATION_EXPORT NSString *CxSkinAssetPath(NSString *dir, NSString *file);
// The loaded info of the skin in use (keys: name, layout, pLayout, pdf, pPdf, flat, dir) or nil.
FOUNDATION_EXPORT NSDictionary *CxCurrentSkinInfo(void);

// Posted by the on-screen controls when the skin's "menu" button is tapped. userInfo is an NSMutableDictionary:
// an observer that opens the player menu sets userInfo[@"handled"] = @YES. If nobody does, the controls press the
// player's own MENU / RESUME button (found among their sibling views) instead.
#define CxControlsMenuRequestNotification @"CxControlsMenuRequest"

// EVERY skin is a folder with info.json and the landscape iPad PDF: bundle skins/<name> and Documents/skins/<name>
// (Documents wins). Built-in skins ship in Resources/skins. each: @{@"id": @"skin:<folder>", @"title": name}
FOUNDATION_EXPORT NSArray<NSDictionary *> *CxAvailableSkins(void);

// Preview picture of a skin id (@"fight", @"platformer", @"novel" or @"skin:<folder>") for the skin picker; nil if it cannot be drawn.
FOUNDATION_EXPORT UIImage *CxSkinPreviewImage(NSString *skinID, CGSize size);   // renders if needed (any thread)
FOUNDATION_EXPORT UIImage *CxSkinPreviewCached(NSString *skinID, CGSize size);  // only what is already rendered, else nil

// Launch helpers (AppDelegate): copy bundled skin folders to Documents/skins (never overwriting a folder that exists),
// and rewrite the old CxPrefSkin values fight / platformer / novel to their skin folder ids.
FOUNDATION_EXPORT void CxInstallBundledSkins(void);
FOUNDATION_EXPORT void CxMigrateSkinPref(void);

// The skin id in use right now ("skin:<folder>"), with the old fight / platformer / novel values already mapped.
FOUNDATION_EXPORT NSString *CxCurrentSkinID(void);
