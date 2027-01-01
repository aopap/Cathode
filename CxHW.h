// CxHW.h - OpenGL ES hosting for hardware-rendered libretro cores (N64).
#import <UIKit/UIKit.h>
#import <GLKit/GLKit.h>

typedef struct {
    unsigned context_type;
    void (*context_reset)(void);
    uintptr_t (*get_current_framebuffer)(void);
    void *(*get_proc_address)(const char *);
    bool depth, stencil, bottom_left_origin;
    unsigned version_major, version_minor;
    bool cache_context;
    void (*context_destroy)(void);
    bool debug_context;
} CxHWCallback;

FOUNDATION_EXPORT EAGLSharegroup *CxHWShareGroup(void);    // the player's view context joins this
FOUNDATION_EXPORT void CxHWSetCallback(CxHWCallback *cb);  // RETRO_ENVIRONMENT_SET_HW_RENDER
FOUNDATION_EXPORT BOOL CxHWActive(void);
FOUNDATION_EXPORT EAGLContext *CxHWEnter(void);            // makes the core's context current, returns the old one
FOUNDATION_EXPORT void CxHWLeave(EAGLContext *previous);
FOUNDATION_EXPORT BOOL CxHWSetSize(unsigned w, unsigned h); // (re)creates the buffers; core context must be current
FOUNDATION_EXPORT void CxHWStart(void);                    // calls context_reset
FOUNDATION_EXPORT void CxHWStop(void);                     // calls context_destroy, frees the buffers
FOUNDATION_EXPORT void CxHWPublish(unsigned w, unsigned h); // a frame is finished
// Newest finished frame: its texture, size in pixels and the part of the texture it covers. 0 = none yet.
FOUNDATION_EXPORT GLuint CxHWFrame(unsigned *w, unsigned *h, float *u, float *v);
FOUNDATION_EXPORT UIImage *CxHWImage(void);                // the newest frame, upright
