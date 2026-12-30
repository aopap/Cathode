// CxSettingsViewController.h - floating settings panel (UIKit, styled after briefs/settings_template.html and
// briefs/memory_states_covers.html). Worker 3.
// CxMakeSettingsVC() (Cathode.h) returns the panel. Present it directly (it is OverFullScreen with a dimmed backdrop,
// so the library shows through). Pushed on, or wrapped in, a navigation controller it hides the bar and uses a flat
// backdrop; Done closes it in every case. The Memory Card Editor, Save State Manager and Covers are pages inside it.
#import <UIKit/UIKit.h>
#import "Cathode.h"

@interface CxSettingsViewController : UIViewController
@property (nonatomic, strong) CxGame *targetGame;   // set: opens on the Covers page, where a cover is chosen for this game
@property (nonatomic) BOOL openSkins;                // set: opens on the Skins page (from the player menu)
@property (nonatomic, strong) CxGame *cheatGame;    // set: opens on the Cheats page of this game (from the player menu)
@property (nonatomic, copy) void (^cheatsChanged)(void);   // the running game has to take the list again
@end

// The per-game settings window of `game` (library context menu). Creates the game's settings if it has none.
FOUNDATION_EXPORT void CxPresentGameSettings(UIViewController *host, CxGame *game);

// The Screen page: aspect ratio, overscan and centering over a live picture.
FOUNDATION_EXPORT void CxPresentScreenPage(UIViewController *host);

// The settings panel opened on the Cheats page of `game` (the Cheats tile in the player menu).
FOUNDATION_EXPORT void CxPresentCheatsPage(UIViewController *host, CxGame *game, void (^changed)(void));

// Shows the Covers page of the settings panel to pick a cover for `game` (used by "Choose Cover" in the library).
FOUNDATION_EXPORT void CxPresentCoversForGame(UIViewController *host, CxGame *game);
// Shows the settings panel opened on its Skins page (used by the Skins tile in the player menu).
FOUNDATION_EXPORT void CxPresentSkinsPage(UIViewController *host);
