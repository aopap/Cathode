#import "CxGameSettings.h"
#import "Cathode.h"

static NSString *const CxStoreKey = @"cx.gameSettings";   // game key -> { pref or core option key -> value }

static NSMutableDictionary *gAll;       // guarded by CxLock (the emulation thread reads it)
static NSString *gRunning, *gPanel;
static const void *gOwner;              // the panel that set gPanel, NULL = none

static NSObject *CxLock(void) {
    static NSObject *lock; static dispatch_once_t once;
    dispatch_once(&once, ^{
        lock = [NSObject new];
        NSDictionary *saved = [[NSUserDefaults standardUserDefaults] dictionaryForKey:CxStoreKey];
        gAll = saved ? [saved mutableCopy] : [NSMutableDictionary dictionary];
    });
    return lock;
}
static void CxStore(void) {     // caller holds CxLock
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setObject:gAll forKey:CxStoreKey];
    [d synchronize];
}
static NSString *CxActive(void) { return gOwner ? gPanel : gRunning; }   // caller holds CxLock

static BOOL CxCanBePerGame(NSString *key) {
    static NSSet *prefs; static NSArray *options; static dispatch_once_t once;
    dispatch_once(&once, ^{
        prefs = [NSSet setWithArray:@[ @"cx.aspect", @"cx.cropMode", @"cx.cropT", @"cx.cropB", @"cx.cropL", @"cx.cropR",
            CxPrefSkin, @"cx.stickTouchOn", @"cx.analogStart", @"cx.stickSensitivity", @"cx.stickDeadZone",
            @"cx.stickPrecise", @"cx.multitapPort", CxPrefKeyProfile, CxPrefPadProfile, CxPrefRegion ]];
        options = @[ @"neon_enhancement_enable", @"frameskip", @"neon_interlace", @"show_overscan", @"screen_centering", @"_region", @"analog_axis_modifier" ];
    });
    if ([prefs containsObject:key] || [key hasPrefix:@"cx.player"]) return YES;
    if (![key hasPrefix:@"pcsx_rearmed_"]) return NO;
    for (NSString *part in options) if ([key rangeOfString:part].location != NSNotFound) return YES;
    return NO;
}

// The controls, the engine and the player re-read their settings. The "cx.player" prefix makes the engine and the
// mini list react, while the library (which only rebuilds for its own keys) stays as it is.
static void CxScopeChanged(void) {
    [[NSNotificationCenter defaultCenter] postNotificationName:CxPrefsDidChangeNotification object:@"cx.player.scope"];
}

BOOL CxGameSettingsExist(NSString *gameKey) {
    if (!gameKey) return NO;
    @synchronized (CxLock()) { return gAll[gameKey] != nil; }
}
void CxGameSettingsCreate(NSString *gameKey) {
    if (!gameKey) return;
    @synchronized (CxLock()) { if (!gAll[gameKey]) { gAll[gameKey] = @{}; CxStore(); } }
}
void CxGameSettingsDelete(NSString *gameKey) {
    if (!gameKey) return;
    @synchronized (CxLock()) { [gAll removeObjectForKey:gameKey]; CxStore(); }
    CxScopeChanged();
}
void CxGameSettingsReplaceValue(NSString *key, id oldValue, id newValue) {
    @synchronized (CxLock()) {
        for (NSString *game in [gAll allKeys]) {
            if (![gAll[game][key] isEqual:oldValue]) continue;
            NSMutableDictionary *d = [gAll[game] mutableCopy];
            d[key] = newValue;
            gAll[game] = d;
        }
        CxStore();
    }
}

void CxScopeSetRunning(NSString *gameKey) {
    BOOL changed;
    @synchronized (CxLock()) {
        NSString *was = CxActive();
        gRunning = [gameKey copy];
        changed = was != CxActive() && (gAll[was ?: @""] || gAll[CxActive() ?: @""]);
    }
    if (changed) CxScopeChanged();
}
void CxScopeBeginPanel(const void *owner, NSString *gameKey) {
    @synchronized (CxLock()) { gOwner = owner; gPanel = [gameKey copy]; }
    CxScopeChanged();
}
void CxScopeEndPanel(const void *owner) {
    @synchronized (CxLock()) {
        if (gOwner != owner) return;
        gOwner = NULL; gPanel = nil;
    }
    CxScopeChanged();
}
NSString *CxScopeKey(void) {
    @synchronized (CxLock()) {
        NSString *k = CxActive();
        return (k && gAll[k]) ? k : nil;
    }
}

id CxScopedValue(NSString *key) {
    if (!CxCanBePerGame(key)) return nil;
    @synchronized (CxLock()) {
        NSString *k = CxActive();
        return k ? gAll[k][key] : nil;
    }
}
BOOL CxScopedStore(NSString *key, id value) {
    if (!CxCanBePerGame(key)) return NO;
    @synchronized (CxLock()) {
        NSString *k = CxActive();
        if (!k || !gAll[k]) return NO;
        NSMutableDictionary *d = [gAll[k] mutableCopy];
        if (value) d[key] = value; else [d removeObjectForKey:key];
        gAll[k] = d;
        CxStore();
    }
    return YES;
}
