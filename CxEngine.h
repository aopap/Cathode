// CxEngine.h - host-side API of the libretro engine, used by CxPlayerViewController.
// The public contract (CxEngine class, option list) is declared in Cathode.h; this header only adds
// what the player needs. No UI lives in CxEngine.
#import "Cathode.h"

@interface CxEngine (Host)

// Loads the core, registers audio/video/input, loads the game, restores memory cards, sets controller
// devices and cheats, starts audio. A nil game (BIOS shell) is no longer supported and returns an error.
// Returns nil on success, otherwise a message for the user. Call from the main thread.
- (NSString *)startGame:(CxGame *)gameOrNil;
- (NSString *)runningKey;            // key of the game last started (its cheats list)
// Saves cards, stops audio, unloads and deinits the core. The emulation thread must have finished.
- (void)stopGame;
- (BOOL)isRunning;

// Called from the emulation thread only.
- (void)runFrame;     // applies pending controller-device changes, then retro_run
- (void)paceFrame;    // audio-based pacing (skipped while fast forward is on)

// Emulation must be paused (not inside runFrame) for these.
- (BOOL)saveStateToPath:(NSString *)path;
- (BOOL)loadStateFromPath:(NSString *)path;
- (void)saveCards;                    // copies card 1 (SAVE_RAM) and card 2 (shared file) back to their files

- (void)reactivateAudio;              // after an interruption / becoming active
- (void)suspendAudio;                 // Show Game List: pause the queue, release the audio session
- (void)resumeAudio;
- (void)releaseVideoBuffers;          // memory warning while suspended
- (void)setFastForward:(BOOL)on;      // skips pacing and mutes audio
- (BOOL)fastForward;

// Hold Buttons (filter on CxPadMask, works for touch, MFi and keyboard): arm, then the next button(s) pressed stay
// pressed until releaseHold. The player calls releaseHold whenever the menu opens.
- (BOOL)analogOnForPort:(int)port;    // last known analog mode of that DualShock (our toggles, corrected by the core's notice)
- (void)toggleAnalogPort:(int)port;   // switch the DualShock on that port between digital and analog (pad bit 16 does the same)
- (void)armHold;
- (void)releaseHold;
- (BOOL)holdActive;                   // armed or something latched

- (BOOL)dynarecAvailable;             // the system lets us make code executable (else the interpreter is forced)

- (float)aspect;
- (unsigned)videoWidth;               // last video size reported by the core
- (unsigned)videoHeight;
- (double)coreFPS;                    // fps the core reports (about 60 or 50)
- (uint32_t)frameCount;               // frames emulated since start

// Last video frame as an image with the correct aspect ratio. maxWidth <= 0 means native height.
- (UIImage *)frameImageMaxWidth:(CGFloat)maxWidth;

// Disc swapping. Titles are empty for a one-disc game. Call insertDisc only while the emulation is paused.
- (NSArray<NSString *> *)discTitles;
- (NSInteger)discIndex;
- (BOOL)insertDisc:(NSInteger)index;

- (int)gameFPS;              // frames the game drew in the last second, as the core counts them; -1 unknown
- (NSString *)cdBuffer;      // "read/size" of the CD read-ahead buffer while "Show CD Buffer" is on, else nil
- (UIImage *)previewImage;    // the paused game drawn with the current settings, without moving it on
- (void)refreshOptions;      // the running core reads its options again
- (BOOL)supportsCheats;               // core exports retro_cheat_reset / retro_cheat_set
- (void)applyCheats:(NSArray<NSDictionary *> *)cheats;   // resets and sets the enabled ones

@end

// Video frame access for the GL view. Returns NULL (lock released) when there is no frame yet.
// Always pair a non-NULL return with CxEngineUnlockFrame. consumed = YES clears the "fresh" flag.
FOUNDATION_EXPORT const uint16_t *CxEngineLockFrame(unsigned *w, unsigned *h, BOOL *fresh);
FOUNDATION_EXPORT void CxEngineUnlockFrame(BOOL consumed);

// Cheats: Documents/PS1/cache/cheats/<key>.plist, an array of @{@"name", @"code", @"enabled"(NSNumber BOOL)}.
FOUNDATION_EXPORT NSArray<NSDictionary *> *CxCheatsLoad(NSString *key);
FOUNDATION_EXPORT void CxCheatsSave(NSString *key, NSArray<NSDictionary *> *list);
// Turns user text (lines, spaces, or "+" separated) into "8009D0F4 0063+800A1234 00FF"; nil if invalid.
FOUNDATION_EXPORT BOOL CxCheatsOn(NSString *key);                          // per game "Enable Cheats"
FOUNDATION_EXPORT void CxCheatsSetOn(NSString *key, BOOL on);
FOUNDATION_EXPORT NSArray<NSDictionary *> *CxCheatsActive(NSString *key);   // the list, or nothing when switched off
#define CxOptionChangedNotification @"CxOptionChangedNotification"
// Picture shape and overscan crop (Screen).
FOUNDATION_EXPORT void CxCropInsets(float *top, float *bottom, float *left, float *right);   // fractions of the frame
FOUNDATION_EXPORT float CxViewAspect(float coreAspect, CGSize box);
FOUNDATION_EXPORT BOOL CxDetectCrop(void);             // measures the current frame's black border; NO if it cannot
FOUNDATION_EXPORT NSString *CxCheatNormalize(NSString *raw);
