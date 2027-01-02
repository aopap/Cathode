#import "Cathode.h"
#import "CxGameSettings.h"
#import "CxPrefs.h"

volatile uint32_t CxPadMask[4];
volatile int16_t  CxAnalog[4][4];

NSString *CxRoot(void) {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES)[0];
    NSString *r = docs;
    [[NSFileManager defaultManager] createDirectoryAtPath:r withIntermediateDirectories:YES attributes:nil error:nil];
    return r;
}
NSString *CxDir(NSString *name) {
    NSString *p = [CxRoot() stringByAppendingPathComponent:name];
    [[NSFileManager defaultManager] createDirectoryAtPath:p withIntermediateDirectories:YES attributes:nil error:nil];
    return p;
}

BOOL CxIsLight(void) { return [CxString(CxPrefTheme) isEqualToString:@"light"]; }
UIColor *CxBackColor(void) { return [UIColor colorWithWhite:CxIsLight() ? 0.95 : 0.08 alpha:1]; }
UIColor *CxCellColor(void) { return [UIColor colorWithWhite:CxIsLight() ? 1.0 : 0.13 alpha:1]; }
UIColor *CxTextColor(void) { return CxIsLight() ? [UIColor blackColor] : [UIColor whiteColor]; }

UIColor *CxFreshBootColor(void) { return [UIColor colorWithRed:0.78 green:0.04 blue:0.04 alpha:1]; }
UIColor *CxResumeColor(void) { return [UIColor colorWithRed:0.10 green:0.46 blue:0.86 alpha:1]; }

void CxRegisterPrefDefaults(void) {
    [[CxPrefStore shared] registerDefaults:@{
        CxPrefViewMode: @"list", CxPrefSortColumn: @"title", CxPrefSortAscending: @YES,
        CxPrefListColumns: @[@"icon", @"serial", @"title", @"year", @"timePlayed", @"lastPlayed", @"size", @"region"],
        CxPrefRememberLast: @YES, CxPrefGridTopBar: @YES, CxPrefTrackPlayTime: @YES, CxPrefAutoSave: @YES,
        CxPrefMixAudio: @YES, CxPrefAudioVolume: @1.0, CxPrefOverlayOpacity: @50, CxPrefSkin: @"fight",
        CxPrefPlayerSource(1): @"touch", CxPrefPlayerSource(2): @"none", CxPrefPlayerSource(3): @"none", CxPrefPlayerSource(4): @"none",
        CxPrefShowMessages: @YES, CxPrefShowFPS: @NO, CxPrefShowSpeed: @NO, CxPrefShowResolution: @NO, CxPrefDiagPosition: @"tl",
        CxPrefCard1Mode: @"pergame", CxPrefCard2Mode: @"none",
        CxPrefTheme: @"dark",
        CxPrefMenuItems: CxDefaultMenuItems() }];
}
NSArray<NSString *> *CxDefaultMenuItems(void) {
    return @[@"saveState", @"loadState", @"disc", @"audio", @"stats", @"skins", @"fastForward", @"opacity", @"resolution"];
}
// "disc" cannot be switched off (the menu shows it only for a game with several discs); older saved lists lack it.
NSArray<NSString *> *CxMenuItems(void) {
    id raw = CxObject(CxPrefMenuItems);
    NSArray *items = [raw isKindOfClass:[NSArray class]] ? raw : CxDefaultMenuItems();
    if ([items containsObject:@"disc"]) return items;
    NSMutableArray *a = [items mutableCopy];
    NSUInteger at = [a indexOfObject:@"loadState"];
    [a insertObject:@"disc" atIndex:at == NSNotFound ? 0 : at + 1];
    return a;
}
// A per-game value (CxGameSettings) hides the global one while its game is in scope.
id CxObject(NSString *key) { return CxScopedValue(key) ?: [[CxPrefStore shared] objectForKey:key]; }
BOOL CxBool(NSString *key) { id v = CxScopedValue(key); return v ? [v boolValue] : [[CxPrefStore shared] boolForKey:key]; }
double CxDouble(NSString *key) { id v = CxScopedValue(key); return v ? [v doubleValue] : [[CxPrefStore shared] doubleForKey:key]; }
NSString *CxString(NSString *key) { id v = CxScopedValue(key); return [v isKindOfClass:[NSString class]] ? v : [[CxPrefStore shared] stringForKey:key]; }
void CxSet(NSString *key, id value) {
    if (!CxScopedStore(key, value)) {
        CxPrefStore *d = [CxPrefStore shared];
        if (value) [d setObject:value forKey:key]; else [d removeObjectForKey:key];
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:CxPrefsDidChangeNotification object:key];
}

@implementation CxGame
@end
