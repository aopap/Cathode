#import "Cathode.h"
#import "CxGameSettings.h"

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
    [[NSUserDefaults standardUserDefaults] registerDefaults:@{
        CxPrefViewMode: @"list", CxPrefSortColumn: @"title", CxPrefSortAscending: @YES,
        CxPrefListColumns: @[@"icon", @"serial", @"title", @"year", @"timePlayed", @"lastPlayed", @"size", @"region"],
        CxPrefRememberLast: @YES, CxPrefGridTopBar: @YES, CxPrefTrackPlayTime: @YES, CxPrefAutoSave: @YES,
        CxPrefMixAudio: @YES, CxPrefAudioVolume: @1.0, CxPrefOverlayOpacity: @50, CxPrefSkin: @"fight",
        CxPrefPlayerSource(1): @"touch", CxPrefPlayerSource(2): @"none", CxPrefPlayerSource(3): @"none", CxPrefPlayerSource(4): @"none",
        CxPrefShowMessages: @YES, CxPrefShowFPS: @NO, CxPrefShowSpeed: @NO, CxPrefShowResolution: @NO, CxPrefDiagPosition: @"tl",
        CxPrefCard1Mode: @"pergame", CxPrefCard2Mode: @"none",
        CxPrefTheme: @"dark",
        CxPrefMenuItems: @[@"saveState", @"loadState", @"cheats", @"fastForward", @"hold", @"screenshot", @"stats", @"audio", @"opacity", @"resolution", @"skins"] }];
}
// A per-game value (CxGameSettings) hides the global one while its game is in scope.
id CxObject(NSString *key) { return CxScopedValue(key) ?: [[NSUserDefaults standardUserDefaults] objectForKey:key]; }
BOOL CxBool(NSString *key) { id v = CxScopedValue(key); return v ? [v boolValue] : [[NSUserDefaults standardUserDefaults] boolForKey:key]; }
double CxDouble(NSString *key) { id v = CxScopedValue(key); return v ? [v doubleValue] : [[NSUserDefaults standardUserDefaults] doubleForKey:key]; }
NSString *CxString(NSString *key) { id v = CxScopedValue(key); return [v isKindOfClass:[NSString class]] ? v : [[NSUserDefaults standardUserDefaults] stringForKey:key]; }
void CxSet(NSString *key, id value) {
    if (!CxScopedStore(key, value)) {
        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        if (value) [d setObject:value forKey:key]; else [d removeObjectForKey:key];
        [d synchronize];
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:CxPrefsDidChangeNotification object:key];
}

@implementation CxGame
@end
