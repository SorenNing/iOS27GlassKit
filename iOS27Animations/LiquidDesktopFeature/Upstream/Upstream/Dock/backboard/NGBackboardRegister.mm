#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <os/lock.h>
#include "NGBackboardResolver.h"
#include "NGBackboardRender.h"
#include "NGDockIPC.h"
#include <dlfcn.h>
#include <fcntl.h>
#include <notify.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <time.h>
#include <unistd.h>
#include "NGBackboardRouteTable.h"

namespace {

using NGIdentityFn = uintptr_t (*)(void *, void *);
using NGHookFn = void (*)(void *, void *, void **);

struct GuardRecord {
    uint32_t magic;
    uint32_t version;
    int64_t bootEpoch;
    uint64_t lastMillis;
    uint32_t starts;
    uint32_t disabled;
};
static_assert(sizeof(GuardRecord) == 32, "GuardRecord size");

struct IdentityProbeRecord {
    uint32_t magic;
    uint32_t version;
    uint64_t fingerprint;
    uint32_t stage;
    uint32_t reserved;
};
static_assert(sizeof(IdentityProbeRecord) == 24, "IdentityProbeRecord size");

static NGBackboardResolvedSymbols gSymbols{};
static NGBackboardRouteTable gRoutes;
static bool gInstalled = false;
static bool gHooksAttempted = false;
static bool gHooksInstalled = false;
static bool gIdentityHooked = false;
static unsigned gOSMajor = 0;
static NGIdentityFn gPreviousIdentity = nullptr;
static NGGaussianRender13Fn gPreviousRender13 = nullptr;
static NGGaussianRender14Fn gPreviousRender14 = nullptr;
static NGHookFn gHookFn = nullptr;
static int gReadyToken = -1;

static void RegisterFilters(void);

static void PublishReadyState(uint64_t readyState, bool postSafeMode) {
    if (gReadyToken < 0) {
        int token = -1;
        if (notify_register_check(NG_DOCK_BACKBOARD_READY_STATE, &token) == NOTIFY_STATUS_OK) {
            gReadyToken = token;
        }
    }
    if (gReadyToken >= 0) {
        notify_set_state(gReadyToken, readyState);
        notify_post(NG_DOCK_BACKBOARD_READY_STATE);
    }
    CFStringRef note = postSafeMode ? CFSTR(NG_DOCK_BACKBOARD_SAFEMODE_NOTIFY)
                                    : CFSTR(NG_DOCK_BACKBOARD_READY_NOTIFY);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         note, NULL, NULL, true);
}

static bool ReadGuard(GuardRecord &out) {
    int fd = open(NG_DOCK_GUARD_PATH, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return false;
    ssize_t n = read(fd, &out, sizeof(out));
    close(fd);
    return n == (ssize_t)sizeof(out) && out.magic == 0x47534447u && out.version == 1u;
}

static bool WriteAtomic(const char *path, const void *bytes, size_t count) {
    char tmp[1024];
    snprintf(tmp, sizeof(tmp), "%s.%d.tmp", path, (int)getpid());
    int fd = open(tmp, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
    if (fd < 0) return false;
    bool ok = write(fd, bytes, count) == (ssize_t)count;
    if (ok) fsync(fd);
    close(fd);
    if (ok && rename(tmp, path) == 0) return true;
    unlink(tmp);
    return false;
}

static bool CheckCrashLoopGuard(void) {
    struct timeval boot{};
    size_t bootSize = sizeof(boot);
    int mib[] = {CTL_KERN, KERN_BOOTTIME};
    int64_t bootEpoch = (sysctl(mib, 2, &boot, &bootSize, NULL, 0) == 0) ? (int64_t)boot.tv_sec : 0;
    struct timespec up{};
    uint64_t nowMs = 0;
    if (clock_gettime(CLOCK_MONOTONIC, &up) == 0) {
        nowMs = (uint64_t)up.tv_sec * 1000ULL + (uint64_t)up.tv_nsec / 1000000ULL;
    }

    GuardRecord g{};
    if (!ReadGuard(g) || !bootEpoch || g.bootEpoch != bootEpoch) {
        g = {0x47534447u, 1u, bootEpoch, 0ULL, 0u, 0u};
    } else if (g.disabled) {
        PublishReadyState(NG_DOCK_READY_OFF, true);
        return false;
    }

    g.starts = (!g.lastMillis || nowMs < g.lastMillis || (nowMs - g.lastMillis) > 60000ULL)
        ? 1u : (g.starts + 1u);
    g.lastMillis = nowMs;
    if (g.starts > 2u) {
        g.disabled = 1u;
        WriteAtomic(NG_DOCK_GUARD_PATH, &g, sizeof(g));
        PublishReadyState(NG_DOCK_READY_OFF, true);
        return false;
    }
    WriteAtomic(NG_DOCK_GUARD_PATH, &g, sizeof(g));
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 45000000000LL),
                   dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        GuardRecord cur{};
        if (ReadGuard(cur) && cur.bootEpoch == bootEpoch && !cur.disabled) {
            cur.starts = 0u;
            cur.lastMillis = 0ULL;
            WriteAtomic(NG_DOCK_GUARD_PATH, &cur, sizeof(cur));
        }
    });
    return true;
}

static bool WriteIdentityProbe(uintptr_t target, uint32_t stage) {
    uintptr_t raw = NGBackboardStripCode(target);
    uint64_t hash = raw ? 0x14650fb0739d0383ULL : 0ULL;
    if (raw) {
        const auto *bytes = (const unsigned char *)raw;
        for (unsigned i = 0; i < 32; ++i) hash = (hash ^ bytes[i]) * 0x100000001b3ULL;
    }
    IdentityProbeRecord rec{0x47534449u, 1u, hash, stage, 0u};
    return WriteAtomic(NG_DOCK_IDENTITY_PROBE_PATH, &rec, sizeof(rec));
}

static bool LoadHookBackend(void) {
    gHookFn = (NGHookFn)dlsym(RTLD_DEFAULT, "MSHookFunction");
    if (gHookFn) return true;
    const char *paths[] = {
        "/usr/lib/libellekit.dylib",
        "/usr/lib/libsubstrate.dylib",
        "/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate",
        "/var/jb/usr/lib/libellekit.dylib",
        "/var/jb/usr/lib/libsubstrate.dylib",
        "libellekit.dylib",
        "libsubstrate.dylib",
    };
    using JBRootFn = const char *(*)(const char *);
    JBRootFn jbrootFn = (JBRootFn)dlsym(RTLD_DEFAULT, "jbroot");
    for (const char *path : paths) {
        const char *resolved = (path[0] == '/' && jbrootFn) ? jbrootFn(path) : path;
        if (!resolved) continue;
        void *handle = dlopen(resolved, RTLD_NOW | RTLD_GLOBAL);
        if (handle) gHookFn = (NGHookFn)dlsym(handle, "MSHookFunction");
        if (gHookFn) return true;
    }
    return false;
}

static uint32_t ReadFilterAtom(void *filter) {
    uint32_t atom = 0;
    if (filter) memcpy(&atom, (const char *)filter + (gOSMajor < 15 ? 0x14 : 0x18), sizeof(atom));
    return atom;
}

static bool IsOurFilter(void *filter) {
    return gRoutes.lookup(ReadFilterAtom(filter));
}

static bool LookupRoute(uint32_t atom, NGBackboardRoute *outRoute) {
    if (!outRoute) return false;
    return gRoutes.lookup(atom, &outRoute->isFloating, &outRoute->isDark);
}

static uintptr_t HookedIdentity(void *self, void *filter) {
    if (__builtin_expect(IsOurFilter(filter), 0)) return 0;
    return gPreviousIdentity ? gPreviousIdentity(self, filter) : 0;
}

static void HookedRender13(void *s, void *f, uintptr_t o, void *c, float a,
                           void *surf, float scale, uintptr_t flags,
                           uintptr_t x, uintptr_t y, uintptr_t z) {
    if (__builtin_expect(IsOurFilter(f), 0)) NGBackboardRender13(s, f, o, c, a, surf, scale, flags, x, y, z);
    else if (gPreviousRender13) gPreviousRender13(s, f, o, c, a, surf, scale, flags, x, y, z);
}

static void HookedRender14(void *s, void *f, uintptr_t o, void *c, float a,
                           void *surf, float scale, double d,
                           uintptr_t x, uintptr_t y, uintptr_t z) {
    if (__builtin_expect(IsOurFilter(f), 0)) NGBackboardRender14(s, f, o, c, a, surf, scale, d, x, y, z);
    else if (gPreviousRender14) gPreviousRender14(s, f, o, c, a, surf, scale, d, x, y, z);
}

static bool InstallGaussianHooks(void) {
    if (gHooksAttempted) return gHooksInstalled;
    gHooksAttempted = true;
    if (!LoadHookBackend()) return false;

    uintptr_t identity = gSymbols.gaussianVtable[0];
    uintptr_t render = gSymbols.gaussianVtable[gSymbols.renderSlot];
    bool skipIdentity = access(NG_DOCK_IDENTITY_PROBE_PATH, F_OK) == 0;
    if (skipIdentity) {
        IdentityProbeRecord prev{};
        int fd = open(NG_DOCK_IDENTITY_PROBE_PATH, O_RDONLY | O_CLOEXEC);
        if (fd >= 0) {
            ssize_t len = read(fd, &prev, sizeof(prev));
            close(fd);
            if (len == (ssize_t)sizeof(prev) && prev.magic == 0x47534449u &&
                prev.version == 1u && prev.stage == 0u) {
                WriteIdentityProbe(identity, 1u);
            }
        }
    }

    void *previous = nullptr;
    if (!skipIdentity && WriteIdentityProbe(identity, 0u)) {
        gHookFn((void *)NGBackboardStripCode(identity),
                (void *)NGBackboardStripCode((uintptr_t)&HookedIdentity),
                &previous);
        unlink(NG_DOCK_IDENTITY_PROBE_PATH);
        gPreviousIdentity = (NGIdentityFn)NGBackboardMakeCallable((uintptr_t)previous);
        gIdentityHooked = (gPreviousIdentity != nullptr);
    } else {
        gPreviousIdentity = (NGIdentityFn)NGBackboardMakeCallable(identity);
        gIdentityHooked = false;
    }

    previous = nullptr;
    uintptr_t replacement = (gOSMajor < 15) ? (uintptr_t)&HookedRender14 : (uintptr_t)&HookedRender13;
    gHookFn((void *)NGBackboardStripCode(render),
            (void *)NGBackboardStripCode(replacement),
            &previous);
    previous = NGBackboardMakeCallable((uintptr_t)previous);
    if (gOSMajor < 15) gPreviousRender14 = (NGGaussianRender14Fn)previous;
    else gPreviousRender13 = (NGGaussianRender13Fn)previous;

    gHooksInstalled = (previous != nullptr);
    return gHooksInstalled;
}

static void AddFilterName(const char *name, const void *descriptor, NGBackboardRoute route) {
    if (!name || !descriptor || !gSymbols.internAtom || !gSymbols.addFilter) return;
    uint32_t atom = gSymbols.internAtom(name);
    if (!atom) return;
    bool isNew = false;
    if (!gRoutes.insert(atom, route.isFloating, route.isDark, &isNew)) return;
    if (isNew) gSymbols.addFilter(atom, descriptor);
}

static void RegisterFilters(void) {
    if (gInstalled) return;
    if (!gSymbols.filterTableSlot || !gSymbols.gaussianVtable) {
        PublishReadyState(NG_DOCK_READY_OFF, false);
        return;
    }
    if (!InstallGaussianHooks()) {
        PublishReadyState(NG_DOCK_READY_OFF, false);
        return;
    }
    if (!*gSymbols.filterTableSlot) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 250000000LL),
                       dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            RegisterFilters();
        });
        return;
    }

    NGBackboardRenderBindings bindings{};
    bindings.layout = NGBackboardLayoutForOS(gOSMajor, gSymbols.commandBufferOffset);
    bindings.previousRender13 = gPreviousRender13;
    bindings.previousRender14 = gPreviousRender14;
    bindings.stopEncoders = gSymbols.stopEncoders;
    bindings.lookupRoute = LookupRoute;
    if (!NGBackboardRenderConfigure(&bindings)) {
        PublishReadyState(NG_DOCK_READY_OFF, false);
        return;
    }

    const void *descriptor = gSymbols.gaussianDescriptor;
    struct FilterEntry {
        const char *name;
        NGBackboardRoute route;
    };
    static const FilterEntry kEntries[] = {
        { NG_DOCK_FILTER_DOCK_LIGHT,            { false, false } },
        { NG_DOCK_FILTER_DOCK_LIGHT ".v1",      { false, false } },
        { NG_DOCK_FILTER_DOCK_DARK,             { false, true  } },
        { NG_DOCK_FILTER_DOCK_DARK ".v1",       { false, true  } },
        { NG_DOCK_FILTER_FLOATING_LIGHT,        { true,  false } },
        { NG_DOCK_FILTER_FLOATING_LIGHT ".v1",  { true,  false } },
        { NG_DOCK_FILTER_FLOATING_DARK,         { true,  true  } },
        { NG_DOCK_FILTER_FLOATING_DARK ".v1",   { true,  true  } },
    };
    for (const auto &entry : kEntries) {
        AddFilterName(entry.name, descriptor, entry.route);
    }

    gInstalled = true;
    PublishReadyState(gIdentityHooked ? NG_DOCK_READY_IDENTITY_HOOKED : NG_DOCK_READY_PROBE_FALLBACK,
                      false);
}

static bool IsBackboardProcess(void) {
    NSString *proc = NSProcessInfo.processInfo.processName;
    NSString *bid = NSBundle.mainBundle.bundleIdentifier;
    return [proc isEqualToString:@"backboardd"] || [bid isEqualToString:@"com.apple.backboardd"];
}

} // namespace

#ifndef NG_TESTING
__attribute__((constructor)) static void NGBackboardInit(void) {
    @autoreleasepool {
        if (!IsBackboardProcess()) return;
        NSOperatingSystemVersion ver = NSProcessInfo.processInfo.operatingSystemVersion;
        gOSMajor = (unsigned)ver.majorVersion;
        if (gOSMajor < 14) return;
        if (!CheckCrashLoopGuard()) return;
        if (!NGBackboardResolveSymbols(&gSymbols, gOSMajor)) {
            PublishReadyState(NG_DOCK_READY_OFF, false);
            return;
        }
        RegisterFilters();
    }
}
#endif
