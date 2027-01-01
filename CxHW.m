// CxHW.m - the core always draws into one buffer, so what it drew before stays there. Each finished
// frame is copied into one of three textures, so the screen never reads one that is being written.
#import "CxHW.h"
#import <OpenGLES/ES2/glext.h>
#include <dlfcn.h>
#include <pthread.h>

#define CX_BUFFERS 3
static EAGLContext *gMaster, *gCore, *gReader;   // gMaster only owns the share group
static CxHWCallback gCB;
static BOOL gActive;
static GLuint gFBO, gColor, gTex[CX_BUFFERS], gDepth;
static unsigned gMaxW, gMaxH, gFrameW, gFrameH;
static int gBack, gFront = -1;
static pthread_mutex_t gLock = PTHREAD_MUTEX_INITIALIZER;
static EAGLContext *gBlit;
static GLuint gProg, gOut[CX_BUFFERS], gOutTex[CX_BUFFERS];
static GLint gScale;
static void ForgetOutputs(void) { memset(gOutTex, 0, sizeof gOutTex); }

EAGLSharegroup *CxHWShareGroup(void) {
    if (!gMaster) gMaster = [[EAGLContext alloc] initWithAPI:kEAGLRenderingAPIOpenGLES2];
    return gMaster.sharegroup;
}
static EAGLContext *CoreContext(void) {
    if (!gCore) gCore = [[EAGLContext alloc] initWithAPI:kEAGLRenderingAPIOpenGLES2 sharegroup:CxHWShareGroup()];
    return gCore;
}

static uintptr_t CurrentFramebuffer(void) { return gFBO; }
static void *ProcAddress(const char *name) { return dlsym(RTLD_DEFAULT, name); }

void CxHWSetCallback(CxHWCallback *cb) {
    cb->get_current_framebuffer = CurrentFramebuffer;
    cb->get_proc_address = ProcAddress;
    gCB = *cb;
    gActive = YES;
}
BOOL CxHWActive(void) { return gActive; }

EAGLContext *CxHWEnter(void) {
    EAGLContext *old = [EAGLContext currentContext];
    if (gActive) [EAGLContext setCurrentContext:CoreContext()];
    return old;
}
void CxHWLeave(EAGLContext *previous) {
    if (!gActive) return;
    glFlush();
    [EAGLContext setCurrentContext:previous];
}

static void FreeBuffers(void) {
    pthread_mutex_lock(&gLock);
    gFront = -1; gBack = 0;
    pthread_mutex_unlock(&gLock);
    if (gDepth) { glDeleteRenderbuffers(1, &gDepth); gDepth = 0; }
    if (gFBO) { glDeleteFramebuffers(1, &gFBO); gFBO = 0; }
    if (gColor) { glDeleteTextures(1, &gColor); gColor = 0; }
    if (gTex[0]) { glDeleteTextures(CX_BUFFERS, gTex); memset(gTex, 0, sizeof gTex); }
    gMaxW = gMaxH = 0;
    ForgetOutputs();
}

BOOL CxHWSetSize(unsigned w, unsigned h) {
    if (!gActive || !w || !h) return NO;
    if (w == gMaxW && h == gMaxH) return YES;
    // the core keeps track of its own bindings: put back what we change
    GLint oldFBO = 0, oldTex = 0, oldRB = 0;
    glGetIntegerv(GL_FRAMEBUFFER_BINDING, &oldFBO);
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &oldTex);
    glGetIntegerv(GL_RENDERBUFFER_BINDING, &oldRB);
    FreeBuffers();
    glGenRenderbuffers(1, &gDepth);
    glBindRenderbuffer(GL_RENDERBUFFER, gDepth);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH24_STENCIL8_OES, w, h);
    glGenTextures(CX_BUFFERS, gTex);
    glGenTextures(1, &gColor);
    for (int i = 0; i <= CX_BUFFERS; i++) {
        glBindTexture(GL_TEXTURE_2D, i < CX_BUFFERS ? gTex[i] : gColor);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
    }
    glGenFramebuffers(1, &gFBO);
    glBindFramebuffer(GL_FRAMEBUFFER, gFBO);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, gColor, 0);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, gDepth);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_STENCIL_ATTACHMENT, GL_RENDERBUFFER, gDepth);
    BOOL ok = glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE;
    gMaxW = w; gMaxH = h;
    glBindTexture(GL_TEXTURE_2D, oldTex);
    glBindRenderbuffer(GL_RENDERBUFFER, oldRB);
    glBindFramebuffer(GL_FRAMEBUFFER, oldFBO ? gFBO : 0);
    return ok;
}

void CxHWStart(void) { if (gActive && gCB.context_reset) gCB.context_reset(); }

void CxHWStop(void) {
    if (!gActive) return;
    EAGLContext *old = CxHWEnter();
    if (gCB.context_destroy) gCB.context_destroy();
    FreeBuffers();
    CxHWLeave(old);
    gActive = NO;
    memset(&gCB, 0, sizeof gCB);
    gCore = nil;                          // a fresh context for the next game
    gBlit = nil;
}

// The copy is an ordinary draw, which the GPU does by itself (glCopyTexSubImage2D makes the CPU wait for it).
// It has its own context, so none of the core's graphics settings are touched.

static void MakeBlitter(void) {
    gBlit = [[EAGLContext alloc] initWithAPI:kEAGLRenderingAPIOpenGLES2 sharegroup:CxHWShareGroup()];
    [EAGLContext setCurrentContext:gBlit];
    const char *src[2] = {
        "attribute vec2 p; uniform vec2 k; varying vec2 t; void main(){ t = (p * 0.5 + 0.5) * k; gl_Position = vec4(p, 0.0, 1.0); }",
        "precision mediump float; varying vec2 t; uniform sampler2D s; void main(){ gl_FragColor = texture2D(s, t); }"
    };
    gProg = glCreateProgram();
    for (int i = 0; i < 2; i++) {
        GLuint sh = glCreateShader(i ? GL_FRAGMENT_SHADER : GL_VERTEX_SHADER);
        glShaderSource(sh, 1, &src[i], NULL);
        glCompileShader(sh);
        glAttachShader(gProg, sh);
        glDeleteShader(sh);
    }
    glBindAttribLocation(gProg, 0, "p");
    glLinkProgram(gProg);
    gScale = glGetUniformLocation(gProg, "k");
    glGenFramebuffers(CX_BUFFERS, gOut);
    memset(gOutTex, 0, sizeof gOutTex);
}

void CxHWPublish(unsigned w, unsigned h) {
    if (!gFBO) return;
    if (w > gMaxW) w = gMaxW;
    if (h > gMaxH) h = gMaxH;
    glFlush();
    EAGLContext *core = [EAGLContext currentContext];
    if (!gBlit) MakeBlitter(); else [EAGLContext setCurrentContext:gBlit];
    glBindFramebuffer(GL_FRAMEBUFFER, gOut[gBack]);
    if (gOutTex[gBack] != gTex[gBack]) {           // first use, or the buffers were remade
        gOutTex[gBack] = gTex[gBack];
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, gTex[gBack], 0);
    }
    static const GLfloat quad[] = { -1, -1,  1, -1,  -1, 1,  1, 1 };
    glViewport(0, 0, w, h);
    glClear(GL_COLOR_BUFFER_BIT);                  // tells the GPU not to load the old contents
    glUseProgram(gProg);
    glUniform2f(gScale, (float)w / gMaxW, (float)h / gMaxH);
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, gColor);
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, quad);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
    glFlush();
    [EAGLContext setCurrentContext:core];
    pthread_mutex_lock(&gLock);
    gFrameW = w; gFrameH = h; gFront = gBack; gBack = (gBack + 1) % CX_BUFFERS;
    pthread_mutex_unlock(&gLock);
}

GLuint CxHWFrame(unsigned *w, unsigned *h, float *u, float *v) {
    GLuint t = 0;
    pthread_mutex_lock(&gLock);
    if (gActive && gFront >= 0 && gMaxW && gMaxH) {
        t = gTex[gFront]; *w = gFrameW; *h = gFrameH;
        *u = (float)gFrameW / gMaxW; *v = (float)gFrameH / gMaxH;
    }
    pthread_mutex_unlock(&gLock);
    return t;
}

UIImage *CxHWImage(void) {
    unsigned w = 0, h = 0; float u, v;
    GLuint tex = CxHWFrame(&w, &h, &u, &v);
    if (!tex) return nil;
    EAGLContext *old = [EAGLContext currentContext];
    if (!gReader) gReader = [[EAGLContext alloc] initWithAPI:kEAGLRenderingAPIOpenGLES2 sharegroup:CxHWShareGroup()];
    [EAGLContext setCurrentContext:gReader];
    GLuint fbo = 0;
    glGenFramebuffers(1, &fbo);
    glBindFramebuffer(GL_FRAMEBUFFER, fbo);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex, 0);
    uint32_t *raw = malloc((size_t)w * h * 4), *up = malloc((size_t)w * h * 4);
    UIImage *img = nil;
    if (raw && up) {
        glReadPixels(0, 0, w, h, GL_RGBA, GL_UNSIGNED_BYTE, raw);
        for (unsigned y = 0; y < h; y++) memcpy(up + (size_t)y * w, raw + (size_t)(h - 1 - y) * w, w * 4);
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef c = CGBitmapContextCreate(up, w, h, 8, (size_t)w * 4, cs, (CGBitmapInfo)kCGImageAlphaNoneSkipLast);
        CGImageRef cg = c ? CGBitmapContextCreateImage(c) : NULL;
        if (cg) { img = [UIImage imageWithCGImage:cg]; CGImageRelease(cg); }
        if (c) CGContextRelease(c);
        CGColorSpaceRelease(cs);
    }
    free(raw); free(up);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    glDeleteFramebuffers(1, &fbo);
    [EAGLContext setCurrentContext:old];
    return img;
}
