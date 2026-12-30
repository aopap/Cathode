// CxKeyboard.h - Bluetooth keyboard as a controller: key events, profiles, setup screen. Worker 3.
#import <UIKit/UIKit.h>
#import "Cathode.h"

@interface CxKeyboard : NSObject
+ (instancetype)shared;
+ (NSArray<NSString *> *)actionIDs;                       // d-pad, sticks, face buttons, shoulders, select, start
+ (NSString *)titleForAction:(NSString *)action;
+ (NSString *)nameForKeyCode:(int)code;                   // HID usage id -> "A", "Space", "Left Arrow"...
+ (NSDictionary<NSString *, NSNumber *> *)defaultMapping;

// Profiles live in CxPrefKeyProfiles (name -> {action id -> HID key code}); the profile each player uses is in
// CxPrefKeyProfile ({"1": name, ...}).
- (NSArray<NSString *> *)profileNames;                    // sorted, never empty
- (NSDictionary<NSString *, NSNumber *> *)mappingForProfile:(NSString *)name;   // complete: gaps filled from the defaults
- (void)setMapping:(NSDictionary<NSString *, NSNumber *> *)mapping forProfile:(NSString *)name;   // creates the profile if new
- (void)deleteProfileNamed:(NSString *)name;
- (NSString *)profileForPlayer:(int)player;               // 1...4
- (void)setProfile:(NSString *)name forPlayer:(int)player;

// Controller (MFi) button profiles: same idea, but each action maps to one controller element id (see elementIDs).
// An empty string means "not assigned".
+ (NSArray<NSString *> *)elementIDs;                      // a b x y l1 r1 l2 r2 dUp dDown dLeft dRight, left / right stick directions
+ (NSString *)nameForElement:(NSString *)element;         // "A", "L2", "D-Pad Up", "Left Stick Left"...; "—" for none
+ (NSDictionary<NSString *, NSString *> *)defaultControllerMapping;
+ (int)bitForAction:(NSString *)action;                   // RETRO_PAD_* / CX_PAD_* bit, -1 for stick directions
- (NSArray<NSString *> *)controllerProfileNames;
- (NSDictionary<NSString *, NSString *> *)controllerMappingForProfile:(NSString *)name;
- (void)setControllerMapping:(NSDictionary<NSString *, NSString *> *)mapping forProfile:(NSString *)name;
- (void)deleteControllerProfileNamed:(NSString *)name;
- (NSString *)controllerProfileForPlayer:(int)player;
- (void)setControllerProfile:(NSString *)name forPlayer:(int)player;

// While set, the next key-down goes to this block (once) and does not reach the game. Used by the setup screen.
@property (nonatomic, copy) void (^captureHandler)(int keyCode);

- (void)reloadMapping;                                    // call after source / profile prefs change (done automatically)
- (void)releaseAll;                                       // zero the pads of keyboard players
- (void)handleKeyCode:(int)code down:(BOOL)down;          // called by CxApplication
@end

// main.m uses this class when it exists. iOS 9 key events have no key-up in UIKeyCommand, so it reads the private
// _isKeyDown / _keyCode of the event passed to handleKeyUIEvent: (jailbreak only) and always calls super.
@interface CxApplication : UIApplication
@end

@interface CxKeyboardSetupViewController : UIViewController
@property (nonatomic) int player;                         // 1...4
@end
FOUNDATION_EXPORT UIViewController *CxMakeKeyboardSetupVC(int player);
