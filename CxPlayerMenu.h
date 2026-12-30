// CxPlayerMenu.h - in-player menu, paused-screen shade, state pickers and cheat screens
#import "Cathode.h"

#pragma mark - Menu overlay

@protocol CxPlayerMenuDelegate <NSObject>
- (void)menuOpenStates:(BOOL)saving;
- (void)menuOpenCheats;
- (void)menuChangeDisc;
- (void)menuOpenScreen;
- (void)menuOpenSkins;                       // opens the Skins page of the settings (skin list, Edit Layout)
- (void)menuFastForwardChanged:(BOOL)on;
- (void)menuHoldArm;                       // the next button pressed latches (engine filter)
- (void)menuScreenshot;
- (void)menuShowGameList;                  // red, always first: suspends the game and shows the library view in use
- (void)menuExitGame;                      // red, always last: auto-save, end the session, back to the list
- (void)menuOpacityTracking:(BOOL)on;      // the Opacity slider is held: show the skin
- (void)menuClose;                         // resume the game
@end

// 478 pt panel under the skin's MENU button (player_menu.png): Show Game List, then the items of CxPrefMenuItems in
// order (tiles three per row, last row centred; "audio" = Volume slider, "opacity" = Opacity slider), then Exit Game.
// Colours follow CxBackColor / CxCellColor / CxTextColor and refresh on CxPrefsDidChangeNotification.
@interface CxPlayerMenuView : UIView
@property (nonatomic, weak) id<CxPlayerMenuDelegate> delegate;
@property (nonatomic) BOOL fastForwardOn;                  // lit state of the Fast Forward tile
- (CGSize)phoneDesignSize:(BOOL)wide;
@end

// Black bars where the picture does not reach. Used behind the menu and the mini game list.

#pragma mark - Save / Load state screens

@protocol CxStatePickerActions <NSObject>
- (BOOL)pickerSaveNew;                          // new general state from the paused game
- (BOOL)pickerOverwrite:(NSDictionary *)state;  // an entry of +[CxStates statesForKey:]
- (BOOL)pickerLoad:(NSDictionary *)state;
- (void)pickerFinished:(NSString *)message;     // close all menu UI, resume, show message (may be nil)
@end

// Both return a styled navigation controller meant to be presented from the player.
FOUNDATION_EXPORT UINavigationController *CxMakeStatePickerNav(CxGame *game, BOOL saving, id<CxStatePickerActions> actions);
