// CxGameSettings.h - per-game overrides of some preferences and core options.
// A game's settings hold only what was changed for it; everything else follows the global value.
// The "scope" says whose values CxObject/CxSet and the core options see:
//   an open settings panel (one game, or global) wins over the running game.
#import <Foundation/Foundation.h>

BOOL CxGameSettingsExist(NSString *gameKey);
void CxGameSettingsCreate(NSString *gameKey);
void CxGameSettingsDelete(NSString *gameKey);
void CxGameSettingsReplaceValue(NSString *key, id oldValue, id newValue);   // in every game; newValue nil = remove it

void CxScopeSetRunning(NSString *gameKey);                      // nil = no game is running
void CxScopeBeginPanel(const void *owner, NSString *gameKey);   // gameKey nil = the global settings
void CxScopeEndPanel(const void *owner);                        // ignored unless owner holds the panel scope
NSString *CxScopeKey(void);                                     // game whose settings apply now, nil = global only

// Used by CxObject/CxSet and the engine. Keys that cannot be set per game are never taken.
id   CxScopedValue(NSString *key);                  // the override, or nil
BOOL CxScopedStore(NSString *key, id value);        // YES = stored as an override (nil value removes it)
