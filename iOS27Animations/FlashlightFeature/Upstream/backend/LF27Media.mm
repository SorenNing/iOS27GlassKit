/* Copyright (c) Ning. Independent iOS 17 ISP beam-width controller backend.
 * Notifications never dereference a historical C++ this. Zero UIKit/Foundation frameworks. */
#include "LF27Media.h"
#include "LF27BackendCore.h"
#include <dispatch/dispatch.h>
#include <notify.h>
#include <pthread.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <atomic>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

namespace {
pthread_mutex_t gMutex;
pthread_once_t gOnce = PTHREAD_ONCE_INIT;
dispatch_queue_t gQueue;
LF27BackendCore gCore;
int gBeamToken = -1, gStatusToken = -1, gDebugToken = -1;
bool gBound = false, gH13 = false, gStatusPublished = false, gStatusWasBound = false;
thread_local unsigned gDriverDepth = 0;
uint64_t gLastStatus;
LF27BackendError gBindError = LF27ErrorNoModule;
void *gISPHandle; /* Kept open for the lifetime of the installed trampoline. */
std::atomic<bool> gInstalling(false), gQueued(false), gInstalled(false);

using HookFn = void (*)(void *, void *, void **);

static void setupMutex(void);
static HookFn findHookFunction(void);
static LF27BackendStatus statusLocked(void);
static void publishStatusLocked(void);
static bool beamStateLocked(uint64_t *state);
static int32_t replacement(void *device, uint32_t arg, uint32_t packed);
static void onBeamNotification(void);
static void bindLocked(void);
static void scheduleBinding(void);
static void imageAdded(const struct mach_header *, intptr_t);
__attribute__((constructor)) static void start(void);

static void setupMutex(void) {
    pthread_mutexattr_t a;
    pthread_mutexattr_init(&a);
    pthread_mutexattr_settype(&a, PTHREAD_MUTEX_RECURSIVE);
    pthread_mutex_init(&gMutex, &a);
    pthread_mutexattr_destroy(&a);
}

struct Guard {
    Guard() { pthread_once(&gOnce, setupMutex); pthread_mutex_lock(&gMutex); }
    ~Guard() { pthread_mutex_unlock(&gMutex); }
};

static HookFn tryHookLibrary(const char *path) {
    if (!path || !path[0]) return nullptr;
    void *h = dlopen(path, RTLD_LAZY | RTLD_LOCAL);
    if (!h) return nullptr;
    void *sym = dlsym(h, "MSHookFunction");
    if (!sym) { dlclose(h); return nullptr; }
    return reinterpret_cast<HookFn>(sym);
}

static HookFn findHookFunction(void) {
    void *sym = dlsym(RTLD_DEFAULT, "MSHookFunction");
    if (sym) return reinterpret_cast<HookFn>(sym);
    const char *rel[] = {
        "/usr/lib/libellekit.dylib",
        "/usr/lib/libsubstrate.dylib",
        "/usr/lib/libhooker.dylib",
        "/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate",
    };
    Dl_info info = {};
    if (dladdr(reinterpret_cast<const void *>(&start), &info) && info.dli_fname) {
        char base[1024];
        snprintf(base, sizeof(base), "%s", info.dli_fname);
        char *firstSlash = strrchr(base, '/');
        if (firstSlash && firstSlash != base) {
            *firstSlash = '\0';
            for (unsigned r = 0; r < sizeof(rel) / sizeof(rel[0]); ++r) {
                char jbCand[1280];
                snprintf(jbCand, sizeof(jbCand), "%s/.jbroot%s", base, rel[r]);
                if (HookFn fn = tryHookLibrary(jbCand)) return fn;
            }
        }
        snprintf(base, sizeof(base), "%s", info.dli_fname);
        for (int depth = 0; depth < 8; ++depth) {
            char *slash = strrchr(base, '/');
            if (!slash || slash == base) break;
            *slash = '\0';
            for (unsigned r = 0; r < sizeof(rel) / sizeof(rel[0]); ++r) {
                char candidate[1280];
                snprintf(candidate, sizeof(candidate), "%s%s", base, rel[r]);
                if (HookFn fn = tryHookLibrary(candidate)) return fn;
            }
        }
    }
    using JBRootFn = const char *(*)(const char *);
    JBRootFn jbrootFn = reinterpret_cast<JBRootFn>(dlsym(RTLD_DEFAULT, "jbroot"));
    if (jbrootFn) {
        for (unsigned r = 0; r < sizeof(rel) / sizeof(rel[0]); ++r) {
            const char *resolved = jbrootFn(rel[r]);
            if (resolved && resolved[0]) {
                if (HookFn fn = tryHookLibrary(resolved)) return fn;
            }
        }
    }
    const char *fallbacks[] = {
        "/var/jb/usr/lib/libellekit.dylib",
        "/var/jb/usr/lib/libsubstrate.dylib",
        "/var/jb/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate",
        "/usr/lib/libellekit.dylib",
        "/usr/lib/libsubstrate.dylib",
        "/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate",
    };
    for (unsigned i = 0; i < sizeof(fallbacks) / sizeof(fallbacks[0]); ++i) {
        if (HookFn fn = tryHookLibrary(fallbacks[i])) return fn;
    }
    return nullptr;
}

static LF27BackendStatus statusLocked(void) {
    LF27BackendStatus s = { LF27StatusLifetimeUnverified, gBindError, 0 };
    if (gBound) {
        s.flags |= LF27StatusBound;
        if (gH13) s.flags |= LF27StatusH13;
        if (gCore.sourceKnown && gCore.packed) s.flags |= LF27StatusDevice;
        if (gCore.dirty && gCore.planValid) s.flags |= LF27StatusApplied;
        s.error = gCore.error; s.driverResult = gCore.driverResult;
    }
    return s;
}

static void publishStatusLocked(void) {
    char debugChannel[128];
    snprintf(debugChannel, sizeof(debugChannel),
             "com.ning.liquidflashlight27.backend.debug.%ld", (long)getpid());
    const char *channel = gBound ? LF27_STATUS_CHANNEL : debugChannel;
    int *token = gBound ? &gStatusToken : &gDebugToken;
    if (*token == -1 && notify_register_check(channel, token) != 0) {
        *token = -1; return;
    }
    uint64_t state = LF27EncodeBackendStatus(statusLocked());
    if (gStatusPublished && gStatusWasBound == gBound && state == gLastStatus) return;
    if (notify_set_state(*token, state) == 0 && notify_post(channel) == 0) {
        gLastStatus = state; gStatusPublished = true; gStatusWasBound = gBound;
    }
}

static bool beamStateLocked(uint64_t *state) {
    return gBeamToken != -1 && notify_get_state(gBeamToken, state) == 0;
}

static int32_t replacement(void *device, uint32_t arg, uint32_t packed) {
    Guard guard;
    if (!device) return -1;
    if (gDriverDepth) return gCore.individual ? gCore.individual(device, arg, packed) : -1;
    ++gDriverDepth;
    uint64_t state = 0;
    bool valid = beamStateLocked(&state);
    int32_t result = LF27CoreTorch(&gCore, device, arg, packed, valid, state);
    --gDriverDepth;
    publishStatusLocked();
    return result;
}

static void onBeamNotification(void) {
    Guard guard;
    if (!gBound) { publishStatusLocked(); return; }
    uint64_t state = 0;
    bool valid = beamStateLocked(&state);
    LF27CoreNotify(&gCore, valid, state);
    publishStatusLocked();
}

static void bindLocked(void) {
    if (gBound) return;
    if (gBeamToken == -1) {
        int token = -1;
        uint32_t result = notify_register_dispatch(LF27_BEAM_CHANNEL, &token, gQueue,
                                                   ^(int) { onBeamNotification(); });
        if (result != 0) { gBindError = LF27ErrorNotify; publishStatusLocked(); return; }
        gBeamToken = token;
    }
    HookFn hook = findHookFunction();
    if (!hook) { gBindError = LF27ErrorHook; publishStatusLocked(); return; }
    const char *paths[] = {
        "/System/Library/MediaCapture/H16ISP.mediacapture",
        "/System/Library/MediaCapture/H13ISP.mediacapture",
    };
    const char *namesI[] = {
        "_ZN6H16ISP12H16ISPDevice27SetIndividualTorchLEDLevelsEjj",
        "_ZN6H13ISP12H13ISPDevice27SetIndividualTorchLEDLevelsEjj",
    };
    const char *namesS[] = {
        "_ZN6H16ISP12H16ISPDevice24SetSegmentTorchLEDLevelsEjhhhPKtPKy",
        "_ZN6H13ISP12H13ISPDevice24SetSegmentTorchLEDLevelsEjhhhPKtPKy",
    };
    bool sawModule = false;
    for (unsigned i = 0; i < 2; ++i) {
        void *handle = dlopen(paths[i], RTLD_NOW | RTLD_NOLOAD);
        if (!handle) continue;
        sawModule = true;
        void *individual = dlsym(handle, namesI[i]);
        void *segment = dlsym(handle, namesS[i]);
        if (!individual || !segment) { dlclose(handle); continue; }
        LF27CoreInit(&gCore, nullptr, reinterpret_cast<LF27SegmentFn>(segment));
        gISPHandle = handle;
        hook(individual, reinterpret_cast<void *>(&replacement),
             reinterpret_cast<void **>(&gCore.individual));
        if (!gCore.individual) {
            gBindError = LF27ErrorHook; gInstalled.store(true);
            publishStatusLocked(); return;
        }
        gBound = true; gH13 = i == 1; gBindError = LF27ErrorNone;
        gInstalled.store(true);
        publishStatusLocked(); return;
    }
    gBindError = sawModule ? LF27ErrorSymbols : LF27ErrorNoModule;
    publishStatusLocked();
}

static void scheduleBinding(void) {
    if (!gQueue || gInstalled.load() || gInstalling.load() || gQueued.exchange(true)) return;
    dispatch_async(gQueue, ^{
        gInstalling.store(true);
        { Guard guard; bindLocked(); }
        gInstalling.store(false); gQueued.store(false);
    });
}

static void imageAdded(const struct mach_header *, intptr_t) {
    scheduleBinding();
}

__attribute__((constructor)) static void start(void) {
    gQueue = dispatch_queue_create("com.ning.liquidflashlight27.backend", DISPATCH_QUEUE_SERIAL);
    _dyld_register_func_for_add_image(imageAdded);
    scheduleBinding();
}
}

extern "C" void LF27MediaRetryBinding(void) { scheduleBinding(); }
extern "C" LF27BackendStatus LF27MediaCopyLocalStatus(void) {
    Guard guard; return statusLocked();
}
extern "C" void LF27MediaInvalidateDevice(void *device) {
    Guard guard;
    if (!device || device == gCore.device) {
        LF27CoreForgetDevice(&gCore); gCore.error = LF27ErrorExpiredDevice;
        publishStatusLocked();
    }
}
