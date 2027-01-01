// CxEngine.m - libretro host (core loader, options, video, audio, input, cards, states, cheats). No UI.
#import "CxEngine.h"
#import "CxGameSettings.h"
#include <math.h>
#import "CxStates.h"
#import "CxBios.h"
#import "CxHW.h"
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import "CxPrefs.h"
#include <dlfcn.h>
#include <pthread.h>
#include <unistd.h>
#include <sys/mman.h>
#include <stdarg.h>
#include <stdio.h>

// ---- libretro bits that libretro_min.h does not have (guarded in case the integrator extends the header) ----
#ifndef RETRO_DEVICE_ANALOG
#define RETRO_DEVICE_ANALOG 5
#endif
#define CX_DEVICE_MASK            0xff
#define CX_INDEX_ANALOG_LEFT      0
#define CX_INDEX_ANALOG_RIGHT     1
#define CX_INDEX_ANALOG_BUTTON    2
#define CX_ID_JOYPAD_MASK         256
#define CX_ENV_GET_INPUT_BITMASKS 51
#define CX_ENV_SET_MESSAGE        6
#define CX_ENV_SET_MESSAGE_EXT    60
#define CX_ENV_GET_LOG_INTERFACE  27
struct cx_log_callback { void (*log)(int level, const char *fmt, ...); };
#define CX_PAD_ANALOG_TOGGLE      (1u << 16)    // pad bit 16 (from CxControlsView / MFi): toggle DualShock analog mode
#define CX_COMBO_L3R3             ((1u << 14) | (1u << 15))   // RETRO_DEVICE_ID_JOYPAD_L3 | _R3

#pragma mark - Core table

static struct {
    void *h;
    void (*set_env)(retro_environment_t);
    void (*set_video)(retro_video_refresh_t);
    void (*set_audio)(retro_audio_sample_t);
    void (*set_audio_batch)(retro_audio_sample_batch_t);
    void (*set_poll)(retro_input_poll_t);
    void (*set_state)(retro_input_state_t);
    void (*init)(void);
    void (*deinit)(void);
    void (*run)(void);
    void (*unload)(void);
    bool (*load)(const struct retro_game_info *);
    void (*av_info)(struct retro_system_av_info *);
    void *(*mem_data)(unsigned);
    size_t (*mem_size)(unsigned);
    size_t (*ser_size)(void);
    bool (*ser)(void *, size_t);
    bool (*unser)(const void *, size_t);
    // optional
    void (*set_port_dev)(unsigned, unsigned);
    void (*cheat_reset)(void);
    void (*cheat_set)(unsigned, bool, const char *);
} C;

static char *gSystemDir, *gSaveDir;
static float gAspect = 4.0f / 3.0f;
static double gCoreFPS = 60.0;
static volatile bool gGameLoaded, gInited, gFastForward, gDevicesDirty;
static volatile int gGameFPS = -1, gCDHave, gCDSize;
static volatile bool gPreviewing;
// The core's disc controls (RETRO_ENVIRONMENT_SET_DISK_CONTROL_INTERFACE, command 13).
typedef struct {
    bool (*set_eject)(bool ejected);
    bool (*get_eject)(void);
    unsigned (*get_index)(void);
    bool (*set_index)(unsigned index);
    unsigned (*get_count)(void);
    bool (*replace)(unsigned index, const struct retro_game_info *info);
    bool (*add)(void);
} CxDiskControl;
static CxDiskControl gDisk;
static volatile uint32_t gFrames;
static volatile int gGain = 256;            // 0..256 fixed point (8 bits)
static CxGame *gGame;
static BOOL gHaveCheatPtrs;
static int gJit = -1;                   // -1 unknown, 1 executable memory works, 0 blocked
static BOOL gN64;                       // which core C points at
BOOL CxIsN64Path(NSString *path) {
    return [@[@"n64", @"z64", @"v64"] containsObject:path.pathExtension.lowercaseString];
}
// Starting values for this iPad; anything saved in options.plist wins.
static NSString *DefaultValue(NSString *key) {
    if ([key isEqualToString:@"parallel-n64-cpucore"]) return @"dynamic_recompiler";
    if ([key isEqualToString:@"parallel-n64-gfxplugin"]) return @"rice";
    if ([key isEqualToString:@"parallel-n64-screensize"]) return @"640x480";
    return nil;
}

#pragma mark - Paths and card files

static NSString *SaveDirPath(void) { return CxDir(@"cards"); }   // for the core's own files
static NSString *SystemDirPath(void) { return CxDir(@"system"); }
static NSString *OptionsPath(void) { return [CxRoot() stringByAppendingPathComponent:@"options.plist"]; }

static NSString *gCard1Path, *gCard2Path;   // nil = no card in that port
static NSData *gCard1Snap, *gCard2Snap;     // what we last copied in / out
#define CARD2_NAME @"pcsx-card2.mcd"        // the core opens <save dir>/pcsx-card%d.mcd for a "shared" card (libretro.c load_memcards)

#pragma mark - Core options (SET_VARIABLES), stored in PS1/options.plist (same format as v2)

static NSObject *gOptLock;
static NSMutableArray<NSString *> *gOptKeys;
static NSMutableArray *gKeep;
static NSMutableDictionary<NSString *, NSString *> *gOptLabel, *gOptSaved;
static NSMutableDictionary<NSString *, NSArray<NSString *> *> *gOptValues;
static NSMutableDictionary<NSString *, NSData *> *gCStrings;
static volatile bool gOptDirty;
// DualShock analog toggle state (used by the environment callback below and by poll_cb)
static volatile int gAnalogToggle[4];     // frames left to present exactly L3+R3
static uint32_t gAnalogPrev[4];
static volatile bool gAnalogOn[4];        // last known mode (our own toggles; the core's "ANALOG ON/OFF" notice corrects it)
static volatile int gAnalogLastPort;      // the notice has no port: it belongs to the pad we toggled last
static volatile int gAnalogStart[4];      // frames until this pad is switched to analog after a fresh start (0 = nothing planned)
static volatile bool gAnalogVerify[4];    // after the automatic switch: if the core says OFF, switch once more


static void OptionsInit(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gOptLock = [NSObject new];
        gOptKeys = [NSMutableArray array]; gKeep = [NSMutableArray array];
        gOptLabel = [NSMutableDictionary dictionary]; gOptValues = [NSMutableDictionary dictionary];
        gCStrings = [NSMutableDictionary dictionary];
        gOptSaved = [NSMutableDictionary dictionaryWithContentsOfFile:OptionsPath()] ?: [NSMutableDictionary dictionary];
    });
}

// First value of the option that equals (exact = YES) or contains (exact = NO) one of the needles, in needle order.
static NSString *PickValue(NSString *key, NSArray<NSString *> *needles, BOOL exact) {
    NSArray<NSString *> *vals = gOptValues[key];
    for (NSString *n0 in needles) {
        NSString *n = n0.lowercaseString;
        for (NSString *v in vals) {
            NSString *l = v.lowercaseString;
            if (exact ? [l isEqualToString:n] : ([l rangeOfString:n].location != NSNotFound)) return v;
        }
    }
    return nil;
}

// Options the app controls itself. They are forced here and hidden from optionList.
// The core's boot logo option is hidden too: it follows the BIOS page's intro switch. BIOS and region stay user options.
static BOOL IsForcedKey(NSString *key) {
    return [key isEqualToString:@"pcsx_rearmed_show_bios_bootlogo"]
        || [key hasPrefix:@"pcsx_rearmed_memcard"]
        || [key rangeOfString:@"multitap"].location != NSNotFound
        || [key hasPrefix:@"pcsx_rearmed_display_"]
        || [key isEqualToString:@"pcsx_rearmed_analog_combo"]
        || (gJit == 0 && [key isEqualToString:@"pcsx_rearmed_drc"]);
}
// Caller holds gOptLock (gOptValues is read).
// Values from libretro_core_options.h: memcard1 libretro|serial|shared|none, memcard2 serial|shared|none,
// multitap disabled|port 1|port 2|ports 1 and 2.
static NSString *ForcedValue(NSString *key) {
    if ([key isEqualToString:@"pcsx_rearmed_show_bios_bootlogo"])      // only shows with a real BIOS; read when a game starts
        return PickValue(key, CxBool(CxPrefBiosIntro) ? @[@"enabled", @"on"] : @[@"disabled", @"off"], YES);
    if ([key isEqualToString:@"pcsx_rearmed_memcard1"])
        return gCard1Path ? PickValue(key, @[@"libretro"], YES) : PickValue(key, @[@"none"], YES);
    if ([key isEqualToString:@"pcsx_rearmed_memcard2"])
        return gCard2Path ? PickValue(key, @[@"shared"], YES) : PickValue(key, @[@"none"], YES);
    if ([key isEqualToString:@"pcsx_rearmed_analog_combo"])      // our ANALOG button injects exactly this combo
        return PickValue(key, @[@"l3+r3"], YES);
    if ([key isEqualToString:@"pcsx_rearmed_multitap"]) {              // chosen under On Screen Controls
        NSInteger m = (NSInteger)CxDouble(@"cx.multitapPort");
        return PickValue(key, m == 1 ? @[@"port 1"] : (m == 2 ? @[@"port 2"] : @[@"disabled"]), YES);
    }
    // the core's FPS counter and notices feed the stats overlay; "extra" adds the CD read-ahead buffer figure
    if ([key isEqualToString:@"pcsx_rearmed_display_fps_v2"])
        return PickValue(key, CxBool(@"cx.showCDBuffer") ? @[@"extra"] : @[@"enabled"], YES);
    if ([key isEqualToString:@"pcsx_rearmed_display_info"])
        return PickValue(key, @[@"enabled"], YES);
    if (gJit == 0 && [key isEqualToString:@"pcsx_rearmed_drc"])
        return PickValue(key, @[@"disabled"], YES);
    return nil;
}
static NSString *OptionValue(NSString *key) {
    OptionsInit();
    @synchronized (gOptLock) {
        NSArray<NSString *> *vals = gOptValues[key];
        if (!vals.count) return nil;
        NSString *want = ForcedValue(key) ?: CxScopedValue(key) ?: gOptSaved[key] ?: DefaultValue(key);
        if (want.length && [key rangeOfString:@"screen_centering_"].location != NSNotFound) return want;
        NSUInteger i = want ? [vals indexOfObject:want] : NSNotFound;
        return vals[i == NSNotFound ? 0 : i];
    }
}
static const char *Persist(NSString *s) {   // C string that stays valid forever
    OptionsInit();
    @synchronized (gOptLock) {
        NSData *d = gCStrings[s];
        if (!d) { const char *u = s.UTF8String; d = [NSData dataWithBytes:u length:strlen(u) + 1]; gCStrings[s] = d; }
        return (const char *)d.bytes;
    }
}
static void ParseVariables(const struct retro_variable *v) {
    OptionsInit();
    @synchronized (gOptLock) {
        [gKeep addObject:[gOptValues copy]];
        [gOptKeys removeAllObjects]; [gOptLabel removeAllObjects]; [gOptValues removeAllObjects];
        for (; v && v->key; v++) {
            NSString *k = [NSString stringWithUTF8String:v->key];
            NSString *spec = v->value ? [NSString stringWithUTF8String:v->value] : @"";
            NSRange r = [spec rangeOfString:@";"];
            NSString *label = r.location == NSNotFound ? k : [spec substringToIndex:r.location];
            NSString *opts = r.location == NSNotFound ? spec :
                [[spec substringFromIndex:r.location + 1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            NSArray<NSString *> *vals = [opts componentsSeparatedByString:@"|"];
            if (!vals.count || !k.length) continue;
            [gOptKeys addObject:k]; gOptLabel[k] = label; gOptValues[k] = vals;
        }
    }
}

#pragma mark - Video buffer (emu thread -> GL)

static pthread_mutex_t gVidLock = PTHREAD_MUTEX_INITIALIZER;
static uint16_t *gFrame; static unsigned gW, gH; static size_t gCap; static volatile bool gNewFrame;

static void video_cb(const void *data, unsigned w, unsigned h, size_t pitch) {
    if (!data || !w || !h) return;
    if (data == (const void *)-1) { CxHWPublish(w, h); return; }   // RETRO_HW_FRAME_BUFFER_VALID
    if (CxHWActive()) return;
    pthread_mutex_lock(&gVidLock);
    if ((size_t)w * h > gCap) { free(gFrame); gCap = (size_t)w * h; gFrame = malloc(gCap * 2); }
    if (gFrame) {
        for (unsigned y = 0; y < h; y++)
            memcpy(gFrame + (size_t)y * w, (const uint8_t *)data + y * pitch, w * 2);
        gW = w; gH = h; gNewFrame = true;
    }
    pthread_mutex_unlock(&gVidLock);
}

const uint16_t *CxEngineLockFrame(unsigned *w, unsigned *h, BOOL *fresh) {
    pthread_mutex_lock(&gVidLock);
    if (!gFrame || !gW || !gH) { pthread_mutex_unlock(&gVidLock); return NULL; }
    *w = gW; *h = gH; *fresh = gNewFrame;
    return gFrame;
}
void CxEngineUnlockFrame(BOOL consumed) {
    if (consumed) gNewFrame = false;
    pthread_mutex_unlock(&gVidLock);
}

#pragma mark - Audio (ring buffer + AudioQueue, gain applied on output)

#define RING 65536
static int16_t gRing[RING * 2];
static uint32_t gRd, gWr;
static pthread_mutex_t gAudLock = PTHREAD_MUTEX_INITIALIZER;
static AudioQueueRef gQueue; static volatile bool gAudioOK;

static size_t audio_batch_cb(const int16_t *d, size_t frames) {
    if (gFastForward || gPreviewing) return frames;    // muted while fast forwarding or previewing
    pthread_mutex_lock(&gAudLock);
    for (size_t i = 0; i < frames; i++) {
        if (((gWr + 1) & (RING - 1)) == gRd) break;
        gRing[gWr * 2] = d[i * 2]; gRing[gWr * 2 + 1] = d[i * 2 + 1];
        gWr = (gWr + 1) & (RING - 1);
    }
    pthread_mutex_unlock(&gAudLock);
    return frames;
}
static void audio_sample_cb(int16_t l, int16_t r) { int16_t s[2] = { l, r }; audio_batch_cb(s, 1); }
static uint32_t RingFill(void) {
    pthread_mutex_lock(&gAudLock); uint32_t n = (gWr - gRd) & (RING - 1); pthread_mutex_unlock(&gAudLock); return n;
}
static void aq_cb(void *u, AudioQueueRef q, AudioQueueBufferRef b) {
    int16_t *out = (int16_t *)b->mAudioData;
    uint32_t frames = b->mAudioDataByteSize / 4;
    int32_t g = gGain;                       // 0..256, never above unity so no clipping is possible
    pthread_mutex_lock(&gAudLock);
    for (uint32_t i = 0; i < frames; i++) {
        if (gRd != gWr) {
            out[i * 2]     = (int16_t)(((int32_t)gRing[gRd * 2] * g) >> 8);
            out[i * 2 + 1] = (int16_t)(((int32_t)gRing[gRd * 2 + 1] * g) >> 8);
            gRd = (gRd + 1) & (RING - 1);
        } else { out[i * 2] = 0; out[i * 2 + 1] = 0; }
    }
    pthread_mutex_unlock(&gAudLock);
    AudioQueueEnqueueBuffer(q, b, 0, NULL);
}
static void UpdateGain(void) {
    double v = CxObject(CxPrefAudioVolume) ? CxDouble(CxPrefAudioVolume) : 1.0;
    if (v < 0) v = 0; if (v > 1) v = 1;
    gGain = (int)(v * 256.0 + 0.5);
}
static void ApplyAudioSession(void) {
    AVAudioSession *s = [AVAudioSession sharedInstance];
    AVAudioSessionCategoryOptions o = CxBool(CxPrefMixAudio) ? AVAudioSessionCategoryOptionMixWithOthers : 0;
    [s setCategory:AVAudioSessionCategoryPlayback withOptions:o error:nil];
    [s setActive:YES error:nil];
}
static void StartAudio(double rate) {
    UpdateGain();
    ApplyAudioSession();
    AudioStreamBasicDescription f = {0};
    f.mSampleRate = rate; f.mFormatID = kAudioFormatLinearPCM;
    f.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked;
    f.mBytesPerPacket = 4; f.mFramesPerPacket = 1; f.mBytesPerFrame = 4; f.mChannelsPerFrame = 2; f.mBitsPerChannel = 16;
    gRd = gWr = 0;
    if (AudioQueueNewOutput(&f, aq_cb, NULL, NULL, NULL, 0, &gQueue) != noErr) { gQueue = NULL; gAudioOK = false; return; }
    for (int i = 0; i < 3; i++) {
        AudioQueueBufferRef b; AudioQueueAllocateBuffer(gQueue, 4096, &b);
        memset(b->mAudioData, 0, 4096); b->mAudioDataByteSize = 4096;
        AudioQueueEnqueueBuffer(gQueue, b, 0, NULL);
    }
    gAudioOK = (AudioQueueStart(gQueue, NULL) == noErr);
}
static void StopAudio(void) {
    gAudioOK = false;
    if (gQueue) { AudioQueueStop(gQueue, true); AudioQueueDispose(gQueue, true); gQueue = NULL; }
}

#pragma mark - Core log (Documents/core.log, rewritten for every game)

static FILE *gLog;

static void CxCoreLog(int level, const char *fmt, ...) {
    char buf[512];
    va_list ap; va_start(ap, fmt); vsnprintf(buf, sizeof buf, fmt, ap); va_end(ap);
    if (gLog) { fputs(buf, gLog); fflush(gLog); }
}

#pragma mark - libretro callbacks


static bool env_cb(unsigned cmd, void *data) {
    cmd &= 0xFFFF;   // strip the EXPERIMENTAL / PRIVATE flags
    switch (cmd) {
        case RETRO_ENVIRONMENT_GET_CAN_DUPE: *(bool *)data = true; return true;
        case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT: return gN64 || *(const unsigned *)data == RETRO_PIXEL_FORMAT_RGB565;
        case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY: *(const char **)data = gSystemDir; return true;
        case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY: *(const char **)data = gSaveDir; return true;
        case 14:                                       // SET_HW_RENDER
            if (!gN64 || !data) return false;
            CxHWSetCallback((CxHWCallback *)data); return true;
        case 32: {                                     // SET_SYSTEM_AV_INFO: live resolution switch
            const struct retro_system_av_info *a = (const struct retro_system_av_info *)data;
            if (!a || !CxHWActive()) return false;
            if (a->geometry.aspect_ratio > 0) gAspect = a->geometry.aspect_ratio;
            return CxHWSetSize(a->geometry.max_width, a->geometry.max_height);
        }
        case 13: gDisk = data ? *(const CxDiskControl *)data : (CxDiskControl){0}; return true;   // disc control
        case RETRO_ENVIRONMENT_SET_VARIABLES: ParseVariables((const struct retro_variable *)data); return true;
        case RETRO_ENVIRONMENT_GET_VARIABLE: {
            struct retro_variable *v = (struct retro_variable *)data;
            if (!v || !v->key) return false;
            NSString *val = OptionValue([NSString stringWithUTF8String:v->key]);
            if (!val) return false;
            v->value = Persist(val);
            return true;
        }
        case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE: { bool d = gOptDirty; gOptDirty = false; *(bool *)data = d; return true; }
        case RETRO_ENVIRONMENT_SET_GEOMETRY: {
            const struct retro_game_geometry *g = (const struct retro_game_geometry *)data;
            if (g && g->aspect_ratio > 0) gAspect = g->aspect_ratio;
            return true;
        }
        case CX_ENV_GET_LOG_INTERFACE: ((struct cx_log_callback *)data)->log = CxCoreLog; return true;
        case CX_ENV_GET_INPUT_BITMASKS: return true;   // we answer id 256 in input_cb
        case CX_ENV_SET_MESSAGE:                       // struct retro_message / retro_message_ext: msg is the first member
        case CX_ENV_SET_MESSAGE_EXT: {
            const char *m = data ? *(const char *const *)data : NULL;
            if (m && !strncmp(m, "ANALOG ", 7)) {            // the core says which mode the pad is in now
                int port = gAnalogLastPort & 3; bool on = !strcmp(m + 7, "ON");
                gAnalogOn[port] = on;
                if (gAnalogVerify[port]) { gAnalogVerify[port] = false; if (!on) { gAnalogToggle[port] = 3; gAnalogOn[port] = true; } }   // a game had already switched it on
            }
            const char *fps = m ? strstr(m, "FPS: ") : NULL;
            if (fps) {                                        // "CD: 12/64 FPS: 30/60": for the stats, not a notice
                gGameFPS = atoi(fps + 5);
                const char *cd = strstr(m, "CD: ");
                int a = 0, b = 0;
                if (cd && sscanf(cd + 4, "%d/%d", &a, &b) == 2) { gCDHave = a; gCDSize = b; } else gCDSize = 0;
                return true;
            }
            if (m && *m) CxShowMessage([NSString stringWithUTF8String:m]);   // e.g. the core's "ANALOG ON"
            return true;
        }
        default: return false;   // includes GET_CORE_OPTIONS_VERSION: the core then falls back to SET_VARIABLES
    }
}
// ---- Hold Buttons: filter on CxPadMask, so touch, MFi and keyboard all work the same ----
// armed: the next button(s) that go down are latched; latched bits stay pressed until releaseHold (menu opens).
static volatile bool gHoldArmed;
static volatile uint32_t gHoldLatch[4];
static uint32_t gHoldPrev[4];

// DualShock analog toggle: the core flips analog mode when the whole mask equals the combo (forced to L3+R3).
static inline uint32_t EffMask(unsigned port) {
    if (gAnalogToggle[port] > 0) return CX_COMBO_L3R3;
    return (CxPadMask[port] | gHoldLatch[port]) & 0xFFFF;
}

// Sensitivity, dead zone and response curve of On Screen Controls, applied to both sticks of every player.
static float gStickSens = 1, gStickDead = 0; static bool gStickPrecise;
static void CxReadStickPrefs(void) {
    double s = CxDouble(@"cx.stickSensitivity"), d = CxDouble(@"cx.stickDeadZone");
    gStickSens = s >= 50 ? (float)(s / 100) : 1;
    gStickDead = d > 0 ? (float)(d / 100) : 0;
    gStickPrecise = CxBool(@"cx.stickPrecise");
}
static int16_t CxShapedAxis(unsigned port, unsigned idx, unsigned id) {
    float x = CxAnalog[port][idx * 2] / 32767.0f, y = CxAnalog[port][idx * 2 + 1] / 32767.0f;
    float r = sqrtf(x * x + y * y);
    if (r <= gStickDead || r < 0.0001f) return 0;
    float out = (MIN(r, 1.0f) - gStickDead) / (1 - gStickDead);
    if (gStickPrecise) out = powf(out, 1.7f);                 // finer control near the centre
    out *= gStickSens;
    float v = (id == 0 ? x : y) / r * out;
    return (int16_t)(MAX(-1.0f, MIN(1.0f, v)) * 32767);
}

static void poll_cb(void) {   // once per frame, emulation thread
    static unsigned n;
    if ((n++ % 30) == 0) CxReadStickPrefs();
    for (unsigned p = 0; p < 4; p++) {
        if (gAnalogToggle[p] > 0) gAnalogToggle[p]--;
        if (gAnalogStart[p] > 0 && --gAnalogStart[p] == 0) {   // "Start in Analog Mode": once the game is running
            gAnalogToggle[p] = 3; gAnalogLastPort = (int)p; gAnalogVerify[p] = true; gAnalogOn[p] = !gAnalogOn[p];
        }
        uint32_t tog = CxPadMask[p] & CX_PAD_ANALOG_TOGGLE;
        if (tog && !gAnalogPrev[p]) { gAnalogToggle[p] = 3; gAnalogLastPort = (int)p; gAnalogOn[p] = !gAnalogOn[p]; }   // rising edge of the ANALOG button
        gAnalogPrev[p] = tog;
        uint32_t cur = CxPadMask[p] & 0xFFFF;
        uint32_t fresh = cur & ~gHoldPrev[p];
        gHoldPrev[p] = cur;
        if (gHoldArmed && fresh) {
            gHoldLatch[p] |= fresh;
            gHoldArmed = false;
            CxShowMessage(@"Button held. Open the menu to release it.");
        }
    }
}
static int16_t input_cb(unsigned port, unsigned dev, unsigned idx, unsigned id) {
    if (port > 3) return 0;
    switch (dev & CX_DEVICE_MASK) {
        case RETRO_DEVICE_JOYPAD:
            if (id == CX_ID_JOYPAD_MASK) return (int16_t)EffMask(port);
            if (id < 16) return (EffMask(port) >> id) & 1;
            return 0;
        case RETRO_DEVICE_ANALOG:
            if (idx == CX_INDEX_ANALOG_LEFT || idx == CX_INDEX_ANALOG_RIGHT) {
                if (id <= 1) return CxShapedAxis(port, idx, id);
                return 0;
            }
            if (idx == CX_INDEX_ANALOG_BUTTON && id < 16) return ((EffMask(port) >> id) & 1) ? 0x7fff : 0;
            return 0;
        default: return 0;
    }
}

#define SYM(field, name) do { *(void **)&C.field = dlsym(C.h, name); if (!C.field) return [NSString stringWithFormat:@"Core is missing %s", name]; } while (0)
static void ForgetOptions(void) {
    OptionsInit();
    @synchronized (gOptLock) { [gKeep addObject:[gOptValues copy]]; [gOptKeys removeAllObjects]; }
}
#define OPTSYM(field, name) do { *(void **)&C.field = dlsym(C.h, name); } while (0)

static NSString *LoadCore(BOOL n64) {
    if (!gSystemDir) gSystemDir = strdup(SystemDirPath().UTF8String);
    if (!gSaveDir) gSaveDir = strdup(SaveDirPath().UTF8String);
    CxDir(@"covers"); CxDir(@"states"); CxDir(@"cards");
    NSString *name = n64 ? @"parallel_n64_libretro" : @"pcsx_rearmed_libretro";
    NSString *path = [[NSBundle mainBundle] pathForResource:name ofType:@"dylib"];
    if (!path) return [NSString stringWithFormat:@"%@.dylib not found in the app bundle (put it in Resources/ and rebuild).", name];
    if (C.h && n64 != gN64) { if (gN64) dlclose(C.h); memset(&C, 0, sizeof C); ForgetOptions(); }
    gN64 = n64;
    if (!C.h) {
        C.h = dlopen(path.UTF8String, RTLD_NOW | RTLD_LOCAL);
        if (!C.h) return [NSString stringWithFormat:@"dlopen failed: %s", dlerror()];
    }
    SYM(set_env, "retro_set_environment");       SYM(set_video, "retro_set_video_refresh");
    SYM(set_audio, "retro_set_audio_sample");    SYM(set_audio_batch, "retro_set_audio_sample_batch");
    SYM(set_poll, "retro_set_input_poll");       SYM(set_state, "retro_set_input_state");
    SYM(init, "retro_init");  SYM(deinit, "retro_deinit"); SYM(run, "retro_run");
    SYM(unload, "retro_unload_game"); SYM(load, "retro_load_game");
    SYM(av_info, "retro_get_system_av_info");
    SYM(mem_data, "retro_get_memory_data"); SYM(mem_size, "retro_get_memory_size");
    SYM(ser_size, "retro_serialize_size"); SYM(ser, "retro_serialize"); SYM(unser, "retro_unserialize");
    OPTSYM(set_port_dev, "retro_set_controller_port_device");
    OPTSYM(cheat_reset, "retro_cheat_reset");
    OPTSYM(cheat_set, "retro_cheat_set");
    gHaveCheatPtrs = (C.cheat_reset && C.cheat_set);
    return nil;
}

#pragma mark - Cheats storage

static NSString *CheatsPath(NSString *key) {
    NSString *dir = CxDir(@"cheats");
    return [dir stringByAppendingPathComponent:[key stringByAppendingString:@".plist"]];
}
NSArray<NSDictionary *> *CxCheatsLoad(NSString *key) {
    if (!key.length) return @[];
    NSArray *a = [NSArray arrayWithContentsOfFile:CheatsPath(key)];
    return [a isKindOfClass:[NSArray class]] ? a : @[];
}
void CxCheatsSave(NSString *key, NSArray<NSDictionary *> *list) {
    if (!key.length) return;
    if (!list.count) { [[NSFileManager defaultManager] removeItemAtPath:CheatsPath(key) error:nil]; return; }
    [list writeToFile:CheatsPath(key) atomically:YES];
}
NSString *CxCheatNormalize(NSString *raw) {
    if (!raw.length) return nil;
    NSString *s = [raw stringByReplacingOccurrencesOfString:@"+" withString:@"\n"];
    NSCharacterSet *nonHex = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"] invertedSet];
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (NSString *line in [s componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
        NSString *t = [[line componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] componentsJoinedByString:@""];
        if (!t.length) continue;
        if (t.length != 12 || [t rangeOfCharacterFromSet:nonHex].location != NSNotFound) return nil;
        [lines addObject:[NSString stringWithFormat:@"%@ %@", [t substringToIndex:8].uppercaseString, [t substringFromIndex:8].uppercaseString]];
    }
    return lines.count ? [lines componentsJoinedByString:@"+"] : nil;
}

BOOL CxCheatsOn(NSString *key) {
    return [[[CxPrefStore shared] arrayForKey:@"cx.cheatsOn"] containsObject:key ?: @""];
}
void CxCheatsSetOn(NSString *key, BOOL on) {
    if (!key.length) return;
    NSMutableArray *a = [([[CxPrefStore shared] arrayForKey:@"cx.cheatsOn"] ?: @[]) mutableCopy];
    [a removeObject:key];
    if (on) [a addObject:key];
    [[CxPrefStore shared] setObject:a forKey:@"cx.cheatsOn"];
}
NSArray<NSDictionary *> *CxCheatsActive(NSString *key) { return CxCheatsOn(key) ? CxCheatsLoad(key) : @[]; }

#pragma mark - JIT probe and BIOS helpers

// The dynarec flips its code buffer between writable and executable with mprotect (new_dynarec.c mprotect_w_x).
// If the sandbox forbids that, the core would die with a bus error on the first compiled block, so we test the
// same sequence on a scratch page (never executed) and fall back to the interpreter when it is refused.
static int JitProbe(void) {
    if (gJit >= 0) return gJit;
    size_t sz = 16384; int ok = 0;
    void *p = mmap(NULL, sz, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
    if (p != MAP_FAILED) {
        if (mprotect(p, sz, PROT_READ | PROT_EXEC) == 0 && mprotect(p, sz, PROT_READ | PROT_WRITE) == 0) ok = 1;
        munmap(p, sz);
    }
    gJit = ok;
    return ok;
}

// The core only looks for BIOS files in <system dir>. Copy BIOS files that sit elsewhere (library root) into it.
static void SyncBiosFiles(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *sys = SystemDirPath();
    for (CxBiosFile *b in [CxBios scan]) {
        if ([b.path hasPrefix:sys]) continue;
        if (b.size != 524288ULL && b.size != 4194304ULL) continue;
        NSString *dst = [sys stringByAppendingPathComponent:b.name];
        if ([fm fileExistsAtPath:dst]) continue;
        [fm copyItemAtPath:b.path toPath:dst error:nil];
    }
}
#pragma mark - Engine

#pragma mark - Discs

static NSArray<NSString *> *gSiblings;      // separate disc files of one game (used when the core knows only one image)
static NSString *gDiscPath;                 // the sibling that is in the drive
static volatile int gLidFrames;             // the lid closes after this many more frames

// "Game (USA) (Disc 2).cue" -> 2, and *base gets the name without the disc tag. 0 = no tag.
static int CxDiscNumber(NSString *name, NSString **base) {
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"\\s*[\\(\\[](?:disc|disk|cd) *([0-9])(?: *of *[0-9])?[\\)\\]]" options:NSRegularExpressionCaseInsensitive error:nil];
    NSTextCheckingResult *m = [re firstMatchInString:name options:0 range:NSMakeRange(0, name.length)];
    if (base) *base = m ? [name stringByReplacingCharactersInRange:m.range withString:@""].lowercaseString : name.lowercaseString;
    return m ? [[name substringWithRange:[m rangeAtIndex:1]] intValue] : 0;
}
// The other discs next to this file: same name apart from the disc tag, same file type.
static NSArray<NSString *> *CxFindSiblings(NSString *path) {
    NSString *base = nil, *ext = path.pathExtension.lowercaseString, *dir = path.stringByDeletingLastPathComponent;
    if (!CxDiscNumber(path.lastPathComponent.stringByDeletingPathExtension, &base)) return nil;
    NSMutableArray *found = [NSMutableArray array];
    for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil]) {
        NSString *b = nil;
        if (![f.pathExtension.lowercaseString isEqualToString:ext]) continue;
        if (CxDiscNumber(f.stringByDeletingPathExtension, &b) && [b isEqualToString:base]) [found addObject:[dir stringByAppendingPathComponent:f]];
    }
    [found sortUsingSelector:@selector(localizedStandardCompare:)];
    return found.count > 1 ? found : nil;
}
static NSString *CxStateDiscKey(NSString *path) {       // relative, because the app's folder moves on reinstall
    return [path hasPrefix:CxRoot()] ? [path substringFromIndex:CxRoot().length] : path;
}

@implementation CxEngine

- (NSArray<NSString *> *)discTitles {
    if (!gGameLoaded || !gDisk.get_count) return @[];
    unsigned n = gDisk.get_count();
    NSMutableArray *a = [NSMutableArray array];
    if (n > 1) { for (unsigned i = 0; i < n; i++) [a addObject:[NSString stringWithFormat:@"Disc %u", i + 1]]; }
    else for (NSString *p in gSiblings) [a addObject:[NSString stringWithFormat:@"Disc %d", CxDiscNumber(p.lastPathComponent.stringByDeletingPathExtension, NULL)]];
    return a;
}
- (NSInteger)discIndex {
    if (!gGameLoaded || !gDisk.get_count) return 0;
    if (gDisk.get_count() > 1) return (NSInteger)gDisk.get_index();
    NSUInteger i = [gSiblings indexOfObject:gDiscPath ?: @""];
    return i == NSNotFound ? 0 : (NSInteger)i;
}
// Opens the lid, changes the image; runFrame closes the lid a moment later so the game notices.
- (BOOL)insertDisc:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)[self discTitles].count) return NO;
    BOOL ok = NO;
    gDisk.set_eject(true);
    if (gDisk.get_count() > 1) ok = gDisk.set_index((unsigned)index);
    else {
        struct retro_game_info gi = { [gSiblings[index] fileSystemRepresentation], NULL, 0, NULL };
        ok = gDisk.replace(0, &gi);
        if (ok) gDiscPath = gSiblings[index];
        else if (gDiscPath) {                       // put the old one back
            struct retro_game_info old = { [gDiscPath fileSystemRepresentation], NULL, 0, NULL };
            gDisk.replace(0, &old);
        }
    }
    gLidFrames = 90;
    return ok;
}

+ (instancetype)shared {
    static CxEngine *e; static dispatch_once_t once;
    dispatch_once(&once, ^{
        e = [CxEngine new];
        [[NSNotificationCenter defaultCenter] addObserver:e selector:@selector(prefsChanged:) name:CxPrefsDidChangeNotification object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:e selector:@selector(audioInterruption:) name:AVAudioSessionInterruptionNotification object:nil];
    });
    return e;
}

- (void)audioInterruption:(NSNotification *)n {
    NSUInteger type = [n.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue];
    if (type != AVAudioSessionInterruptionTypeEnded) return;
    dispatch_async(dispatch_get_main_queue(), ^{ [self reactivateAudio]; });
}

- (void)prefsChanged:(NSNotification *)n {
    NSString *k = [n.object isKindOfClass:[NSString class]] ? n.object : @"";
    BOOL all = (k.length == 0);
    if (all || [k isEqualToString:CxPrefMixAudio]) dispatch_async(dispatch_get_main_queue(), ^{ if (gQueue) ApplyAudioSession(); });
    if (all || [k isEqualToString:CxPrefAudioVolume]) UpdateGain();
    if (all || [k isEqualToString:CxPrefSkin] || [k hasPrefix:@"cx.player"]) { gDevicesDirty = true; gOptDirty = true; }
}

#pragma mark Contract: options

- (NSString *)prepareCore {
    [CxStates migrateLegacyStates];
    if (!gGameLoaded) { SyncBiosFiles(); JitProbe(); }
    NSString *err = LoadCore(gGameLoaded && gN64); if (err) return err;
    OptionsInit();
    BOOL have; @synchronized (gOptLock) { have = gOptKeys.count > 0; }
    if (!have && !gGameLoaded) C.set_env(env_cb);   // registers the option list without starting a game
    return nil;
}
- (NSArray<NSDictionary *> *)optionList {
    OptionsInit();
    NSMutableArray *out = [NSMutableArray array];
    @synchronized (gOptLock) {
        for (NSString *k in gOptKeys) {
            if (IsForcedKey(k)) continue;
            NSArray<NSString *> *vals = gOptValues[k];
            if ([k isEqualToString:@"pcsx_rearmed_neon_enhancement_enable"]) {
                NSMutableArray *ordered = [NSMutableArray array];   // 1x, 2x, 2x height, 2x width
                for (NSString *v in @[@"disabled", @"enabled", @"height", @"width"]) if ([vals containsObject:v]) [ordered addObject:v];
                if (ordered.count) vals = ordered;
            }
            NSString *saved = CxScopedValue(k) ?: gOptSaved[k];
            NSUInteger idx = saved ? [vals indexOfObject:saved] : NSNotFound;
            NSString *cur = vals.count ? vals[idx == NSNotFound ? 0 : idx] : @"";
            [out addObject:@{ @"key": k, @"label": gOptLabel[k] ?: k, @"values": vals ?: @[], @"value": cur }];
        }
    }
    return out;
}
- (void)setOption:(NSString *)value forKey:(NSString *)key {
    if (!key.length || !value) return;
    OptionsInit();
    if (!CxScopedStore(key, value))
        @synchronized (gOptLock) { gOptSaved[key] = value; [gOptSaved writeToFile:OptionsPath() atomically:YES]; }
    gOptDirty = true;
    [[NSNotificationCenter defaultCenter] postNotificationName:CxOptionChangedNotification object:nil];
}
- (void)resetOptions {
    OptionsInit();
    @synchronized (gOptLock) { [gOptSaved removeAllObjects]; [gOptSaved writeToFile:OptionsPath() atomically:YES]; }
    gOptDirty = true;
}

#pragma mark Host: start / stop

- (BOOL)isRunning { return gGameLoaded; }
- (int)gameFPS { return gGameFPS; }
- (NSString *)cdBuffer { return (gCDSize > 0 && CxBool(@"cx.showCDBuffer")) ? [NSString stringWithFormat:@"%d/%d", gCDHave, gCDSize] : nil; }
- (void)refreshOptions { gOptDirty = true; }
static NSString *gRunningKey;
- (NSString *)runningKey { return gRunningKey; }

// Card 2 is a "shared" card for the core: <save dir>/pcsx-card2.mcd. Copy our card there before load and back after.
- (void)stageCard2 {
    gCard2Snap = nil;
    if (!gCard2Path) return;
    NSData *d = [NSData dataWithContentsOfFile:gCard2Path];
    if (!d.length) return;
    gCard2Snap = d;
    [d writeToFile:[SaveDirPath() stringByAppendingPathComponent:CARD2_NAME] atomically:YES];
}
- (void)syncCard2Back {
    if (!gCard2Path || !gCard2Snap) return;
    NSData *d = [NSData dataWithContentsOfFile:[SaveDirPath() stringByAppendingPathComponent:CARD2_NAME]];
    if (d.length == gCard2Snap.length && ![d isEqualToData:gCard2Snap] && [d writeToFile:gCard2Path atomically:YES]) gCard2Snap = d;
}
- (void)removeCard2Staging {
    [[NSFileManager defaultManager] removeItemAtPath:[SaveDirPath() stringByAppendingPathComponent:CARD2_NAME] error:nil];
}

- (void)applyControllerDevices {
    if (!C.set_port_dev) return;
    for (unsigned p = 0; p < 4; p++) C.set_port_dev(p, gN64 ? RETRO_DEVICE_JOYPAD : (unsigned)CxPadType((int)p));
}

- (NSString *)startGame:(CxGame *)gameOrNil {
    if (gGameLoaded) return @"A game is already running.";
    if (!gameOrNil || !gameOrNil.path.length) return @"Starting the BIOS without a game is not supported.";
    NSString *err = [self prepareCore]; if (err) return err;
    CxGame *g = gameOrNil;
    BOOL n64 = CxIsN64Path(g.path);
    if (n64 != gN64) {
        err = LoadCore(n64); if (err) return err;
    }
    gRunningKey = [g.key copy];
    CxScopeSetRunning(g.key);      // before anything reads a setting
    if (![[NSFileManager defaultManager] fileExistsAtPath:g.path]) { CxScopeSetRunning(nil); return @"The game file no longer exists."; }
    gGame = g;

    // an N64 save is one file holding every save type; PlayStation memory cards do not apply
    gCard1Path = n64 ? [CxDir(@"saves") stringByAppendingPathComponent:[g.key stringByAppendingString:@".n64srm"]] : CxCardPath(0, g);
    gCard2Path = n64 ? nil : CxCardPath(1, g);
    [self stageCard2];

    gFastForward = false; gFrames = 0;
    gHoldArmed = false; for (int i = 0; i < 4; i++) { gHoldLatch[i] = 0; gHoldPrev[i] = 0; gAnalogToggle[i] = 0; gAnalogPrev[i] = 0;
        gAnalogOn[i] = false; gAnalogVerify[i] = false;
        gAnalogStart[i] = (CxBool(@"cx.analogStart") && i < CxActivePlayers() && CxPadType(i) != RETRO_DEVICE_JOYPAD) ? 45 : 0; }
    gAnalogLastPort = 0;
    pthread_mutex_lock(&gVidLock); gW = gH = 0; gNewFrame = false; pthread_mutex_unlock(&gVidLock);
    OptionsInit();
    gOptDirty = true;
    JitProbe();
    if (gLog) fclose(gLog);
    gLog = fopen([[CxRoot() stringByAppendingPathComponent:@"core.log"] fileSystemRepresentation], "w");

    memset(&gDisk, 0, sizeof gDisk); gLidFrames = 0; gSiblings = nil; gDiscPath = nil;
    gGameFPS = -1; gCDSize = 0;
    C.set_env(env_cb); C.init(); gInited = true;
    C.set_video(video_cb); C.set_audio(audio_sample_cb); C.set_audio_batch(audio_batch_cb);
    C.set_poll(poll_cb); C.set_state(input_cb);

    struct retro_game_info gi = { Persist(g.path), NULL, 0, NULL };
    NSData *rom = nil;
    if (n64) {                                 // this core takes the ROM's bytes, not its path
        rom = [NSData dataWithContentsOfFile:g.path options:NSDataReadingMappedIfSafe error:nil];
        gi.data = rom.bytes; gi.size = rom.length;
    }
    EAGLContext *old = [EAGLContext currentContext];
    bool ok = C.load(&gi);
    if (ok && CxHWActive()) {
        struct retro_system_av_info a; memset(&a, 0, sizeof a); C.av_info(&a);
        CxHWEnter();
        ok = CxHWSetSize(a.geometry.max_width, a.geometry.max_height);
        if (ok) CxHWStart(); else C.unload();
        CxHWLeave(old);
    }
    if (!ok) {
        CxHWStop();
        C.deinit(); gInited = false;
        [self removeCard2Staging];
        CxScopeSetRunning(nil);
        return @"The core refused to load this game (bad image, or BIOS missing?).";
    }
    gGameLoaded = true;
    gDiscPath = [g.path copy];
    gSiblings = CxFindSiblings(g.path);
    struct retro_system_av_info av; memset(&av, 0, sizeof av); C.av_info(&av);
    if (av.geometry.aspect_ratio > 0) gAspect = av.geometry.aspect_ratio;
    gCoreFPS = av.timing.fps > 1 ? av.timing.fps : 60.0;
    StartAudio(av.timing.sample_rate > 0 ? av.timing.sample_rate : 44100);

    // card 1: SAVE_RAM copy-in
    gCard1Snap = nil;
    void *mem = C.mem_data(RETRO_MEMORY_SAVE_RAM); size_t msz = C.mem_size(RETRO_MEMORY_SAVE_RAM);
    if (gCard1Path && mem && msz) {
        NSData *saved = [NSData dataWithContentsOfFile:gCard1Path];
        if (saved.length == msz) memcpy(mem, saved.bytes, msz);
        gCard1Snap = [NSData dataWithBytes:mem length:msz];
    }

    [self applyControllerDevices];
    gDevicesDirty = false;
    if (gN64) gHaveCheatPtrs = NO;            // the cheat database is for PlayStation games
    if (gHaveCheatPtrs) [self applyCheats:CxCheatsActive(g.key)];

    if (!gN64 && gJit == 0) CxShowMessage(@"Dynarec blocked by the system: using the slow interpreter");
    if (!gN64 && gCard1Path) CxShowMessage(@"Memory Card 1 connected");
    if (gCard2Path) CxShowMessage(@"Memory Card 2 connected");
    return nil;
}

- (void)stopGame {
    if (!gGameLoaded) return;
    StopAudio();
    [self saveCards];
    EAGLContext *old = CxHWEnter();
    if (C.unload) C.unload();
    if (C.deinit) C.deinit();
    CxHWLeave(old);
    CxHWStop();
    if (gLog) { fclose(gLog); gLog = NULL; }
    gGameLoaded = false; gInited = false; gFastForward = false;
    gHoldArmed = false; for (int i = 0; i < 4; i++) gHoldLatch[i] = 0;
    [self removeCard2Staging];
    gCard1Snap = gCard2Snap = nil;
    CxScopeSetRunning(nil);
    if (gN64 && C.h) { dlclose(C.h); memset(&C, 0, sizeof C); gN64 = NO; ForgetOptions(); }
    pthread_mutex_lock(&gVidLock); gNewFrame = false; pthread_mutex_unlock(&gVidLock);
}

#pragma mark Host: running

- (void)runFrame {
    if (gDevicesDirty) { gDevicesDirty = false; [self applyControllerDevices]; }
    EAGLContext *old = CxHWEnter();
    C.run();
    CxHWLeave(old);
    gFrames++;
    if (gLidFrames > 0 && --gLidFrames == 0 && gDisk.set_eject) gDisk.set_eject(false);
}
// Saves the game's state, lets the core draw a few muted frames with the current settings, takes the picture and puts
// the state back. Only for a paused game. Without save states the picture it already has is returned.
- (UIImage *)previewImage {
    if (!gGameLoaded) return nil;
    size_t n = C.ser_size ? C.ser_size() : 0;
    void *state = n ? malloc(n) : NULL;
    if (!CxHWActive() && state && C.ser(state, n)) {
        gPreviewing = true;
        for (int i = 0; i < 4; i++) [self runFrame];
        UIImage *img = [self frameImageMaxWidth:640];
        C.unser(state, n);
        gPreviewing = false;
        free(state);
        return img;
    }
    free(state);
    return [self frameImageMaxWidth:640];
}
- (void)paceFrame {
    if (gFastForward) return;
    if (gAudioOK) { for (int i = 0; i < 40 && RingFill() > 4096; i++) usleep(1000); }
    else usleep(16666);
}
- (void)reactivateAudio {
    if (!gQueue) return;
    ApplyAudioSession();
    AudioQueueStart(gQueue, NULL);
}
// Suspended game (Show Game List): the audio queue is paused and the audio session released so other apps can play.
- (void)suspendAudio {
    gAudioOK = false;
    if (gQueue) AudioQueuePause(gQueue);
    pthread_mutex_lock(&gAudLock); gRd = gWr; pthread_mutex_unlock(&gAudLock);
    [[AVAudioSession sharedInstance] setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil];
}
- (void)resumeAudio {
    if (!gQueue) return;
    pthread_mutex_lock(&gAudLock); gRd = gWr; pthread_mutex_unlock(&gAudLock);
    ApplyAudioSession();
    gAudioOK = (AudioQueueStart(gQueue, NULL) == noErr);
}
// Memory warning while suspended: the next frame refills the buffer.
- (void)releaseVideoBuffers {
    pthread_mutex_lock(&gVidLock);
    free(gFrame); gFrame = NULL; gCap = 0; gW = gH = 0; gNewFrame = false;
    pthread_mutex_unlock(&gVidLock);
}
- (void)setFastForward:(BOOL)on {
    gFastForward = on;
    if (!on) { pthread_mutex_lock(&gAudLock); gRd = gWr; pthread_mutex_unlock(&gAudLock); }
}
- (BOOL)fastForward { return gFastForward; }
- (void)armHold { gHoldArmed = true; }
- (void)toggleAnalogPort:(int)port { if (port >= 0 && port < 4) { gAnalogToggle[port] = 3; gAnalogLastPort = port; gAnalogOn[port] = !gAnalogOn[port]; } }
- (BOOL)analogOnForPort:(int)port { return port >= 0 && port < 4 && gAnalogOn[port]; }
- (void)releaseHold { gHoldArmed = false; for (int i = 0; i < 4; i++) gHoldLatch[i] = 0; }
- (BOOL)holdActive { return gHoldArmed || gHoldLatch[0] || gHoldLatch[1] || gHoldLatch[2] || gHoldLatch[3]; }
- (BOOL)dynarecAvailable { return JitProbe() == 1; }
- (float)aspect { return gAspect; }
- (unsigned)videoWidth { return gW; }
- (unsigned)videoHeight { return gH; }
- (double)coreFPS { return gCoreFPS; }
- (uint32_t)frameCount { return gFrames; }

#pragma mark Host: states and cards

- (BOOL)saveStateToPath:(NSString *)path {
    size_t n = (gGameLoaded && C.ser_size) ? C.ser_size() : 0;
    if (!n || !path.length) return NO;
    void *buf = malloc(n);
    if (!buf) return NO;
    EAGLContext *old = CxHWEnter();
    bool made = C.ser(buf, n);
    CxHWLeave(old);
    if (!made) { free(buf); return NO; }
    NSData *d = [NSData dataWithBytesNoCopy:buf length:n freeWhenDone:YES];
    if (![d writeToFile:path atomically:YES]) return NO;
    // remember which disc was in the drive
    CxPrefStore *ud = [CxPrefStore shared];
    NSMutableDictionary *m = [([ud dictionaryForKey:@"cx.stateDisc"] ?: @{}) mutableCopy];
    NSString *k = CxStateDiscKey(path);
    if ([self discTitles].count > 1) m[k] = @([self discIndex]); else [m removeObjectForKey:k];
    [ud setObject:m forKey:@"cx.stateDisc"];
    return YES;
}
- (BOOL)loadStateFromPath:(NSString *)path {
    if (!gGameLoaded) return NO;
    NSData *d = [NSData dataWithContentsOfFile:path];
    for (int i = 0; i < 4; i++) { gAnalogStart[i] = 0; gAnalogVerify[i] = false; }   // the state brings its own pad mode
    if (!d.length) return NO;
    NSNumber *disc = [[CxPrefStore shared] dictionaryForKey:@"cx.stateDisc"][CxStateDiscKey(path)];
    if (disc && [self discTitles].count > 1 && disc.integerValue != [self discIndex] && [self insertDisc:disc.integerValue]) {
        gLidFrames = 0; gDisk.set_eject(false);      // a state expects the lid to be shut
    }
    EAGLContext *old = CxHWEnter();
    bool loaded = C.unser(d.bytes, d.length);
    CxHWLeave(old);
    return loaded;
}
- (void)saveCards {
    if (!gGameLoaded) return;
    void *mem = C.mem_data ? C.mem_data(RETRO_MEMORY_SAVE_RAM) : NULL;
    size_t msz = C.mem_size ? C.mem_size(RETRO_MEMORY_SAVE_RAM) : 0;
    if (gCard1Path && mem && msz) {
        NSData *now = [NSData dataWithBytes:mem length:msz];
        if (!gCard1Snap || ![now isEqualToData:gCard1Snap]) {
            if ([now writeToFile:gCard1Path atomically:YES]) gCard1Snap = now;
        }
    }
    [self syncCard2Back];
}

#pragma mark Host: frame image

- (UIImage *)frameImageMaxWidth:(CGFloat)maxWidth {
    if (CxHWActive()) {
        UIImage *img = CxHWImage();
        if (!img) return nil;
        CGFloat th = img.size.height, tw = floor(th * gAspect + 0.5);
        if (maxWidth > 0 && tw > maxWidth) { th = floor(th * (maxWidth / tw) + 0.5); tw = maxWidth; }
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(tw, th), YES, 1.0);
        [img drawInRect:CGRectMake(0, 0, tw, th)];
        UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        return out ?: img;
    }
    unsigned w, h; BOOL fresh;
    const uint16_t *px = CxEngineLockFrame(&w, &h, &fresh);
    if (!px) return nil;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, (size_t)w * 4, cs, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs);
    uint32_t *dst = ctx ? (uint32_t *)CGBitmapContextGetData(ctx) : NULL;
    if (!dst) { if (ctx) CGContextRelease(ctx); CxEngineUnlockFrame(NO); return nil; }
    size_t rowPixels = CGBitmapContextGetBytesPerRow(ctx) / 4;
    for (unsigned y = 0; y < h; y++) {
        const uint16_t *s = px + (size_t)y * w; uint32_t *d = dst + y * rowPixels;
        for (unsigned x = 0; x < w; x++) {
            uint16_t c = s[x];
            uint32_t r = (c >> 11) & 31, gg = (c >> 5) & 63, b = c & 31;
            r = (r << 3) | (r >> 2); gg = (gg << 2) | (gg >> 4); b = (b << 3) | (b >> 2);
            d[x] = r | (gg << 8) | (b << 16) | 0xFF000000u;
        }
    }
    CxEngineUnlockFrame(NO);
    CGImageRef cg = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    if (!cg) return nil;
    UIImage *src = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);

    CGFloat tw = floor(h * gAspect + 0.5), th = h;     // aspect-correct size at native height
    if (maxWidth > 0 && tw > maxWidth) { th = floor(th * (maxWidth / tw) + 0.5); tw = maxWidth; }
    if ((unsigned)tw == w && (unsigned)th == h) return src;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(tw, th), YES, 1.0);
    CGContextSetInterpolationQuality(UIGraphicsGetCurrentContext(), kCGInterpolationLow);
    [src drawInRect:CGRectMake(0, 0, tw, th)];
    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out ?: src;
}

#pragma mark Host: cheats

- (BOOL)supportsCheats { return gHaveCheatPtrs; }
- (void)applyCheats:(NSArray<NSDictionary *> *)cheats {
    if (!gHaveCheatPtrs || !gGameLoaded) return;
    C.cheat_reset();
    unsigned i = 0;
    for (NSDictionary *c in cheats) {
        if (![c[@"enabled"] boolValue]) continue;
        NSString *code = CxCheatNormalize(c[@"code"]);
        if (!code) continue;
        C.cheat_set(i++, true, code.UTF8String);
    }
}

@end

#pragma mark - Aspect ratio and overscan crop

void CxCropInsets(float *t, float *b, float *l, float *r) {
    *t = *b = *l = *r = 0;
    if ((NSInteger)CxDouble(@"cx.cropMode") != 2) return;               // 0 off, 2 manual (pixels of a 320 x 240 picture)
    *t = (float)CxDouble(@"cx.cropT") / 240; *b = (float)CxDouble(@"cx.cropB") / 240;
    *l = (float)CxDouble(@"cx.cropL") / 320; *r = (float)CxDouble(@"cx.cropR") / 320;
}

float CxViewAspect(float coreAspect, CGSize box) {
    NSInteger mode = (NSInteger)CxDouble(@"cx.aspect");                 // 0 4:3, 1 16:9, 2 stretch to fit
    if (mode == 2 && box.height > 0) return (float)(box.width / box.height);
    return mode == 1 ? 16.0f / 9.0f : coreAspect;      // a cropped picture stretches to fill the same shape
}

// A line is border when at least 99% of it is (nearly) black.
static BOOL CxBlackLine(const uint16_t *p, unsigned count, size_t step) {
    unsigned lit = 0, allow = count / 100;
    for (unsigned i = 0; i < count; i++, p += step) {
        uint16_t v = *p;
        if ((v >> 11) > 2 || ((v >> 5) & 63) > 4 || (v & 31) > 2) if (++lit > allow) return NO;
    }
    return YES;
}
BOOL CxDetectCrop(void) {
    unsigned w = 0, h = 0; BOOL fresh = NO;
    const uint16_t *px = CxEngineLockFrame(&w, &h, &fresh);
    if (!px) return NO;
    unsigned t = 0, b = 0, l = 0, r = 0, maxY = h * 15 / 100, maxX = w * 15 / 100;   // never more than 15% a side
    while (t < maxY && CxBlackLine(px + (size_t)t * w, w, 1)) t++;
    while (b < maxY && CxBlackLine(px + (size_t)(h - 1 - b) * w, w, 1)) b++;
    while (l < maxX && CxBlackLine(px + l, h, w)) l++;
    while (r < maxX && CxBlackLine(px + w - 1 - r, h, w)) r++;
    BOOL blank = (t == maxY && b == maxY && l == maxX && r == maxX);    // a black screen says nothing
    CxEngineUnlockFrame(NO);
    if (blank) return NO;
    CxSet(@"cx.cropT", @((int)lroundf(t * 240.0f / h))); CxSet(@"cx.cropB", @((int)lroundf(b * 240.0f / h)));
    CxSet(@"cx.cropL", @((int)lroundf(l * 320.0f / w))); CxSet(@"cx.cropR", @((int)lroundf(r * 320.0f / w)));
    CxSet(@"cx.cropMode", @2);
    return YES;
}
