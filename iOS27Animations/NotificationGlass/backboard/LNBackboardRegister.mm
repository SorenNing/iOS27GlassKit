#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#include "GFBackboardResolver.h"
#include "GFBackboardRender.h"
#include "GFBackboardRouteTable.h"
#include "../src/LNNotificationIPC.h"
#include <atomic>
#include <dlfcn.h>
#include <fcntl.h>
#include <notify.h>
#include <stdio.h>
#include <string.h>
#include <sys/sysctl.h>
#include <time.h>
#include <unistd.h>

namespace {
using Identity = uintptr_t (*)(void *, void *);
using Hook = void (*)(void *, void *, void **);

static GFBackboardResolvedSymbols symbols{};
static GFBackboardRouteTable notifRoutes;
static GFBackboardRouteTable uiGlassRoutes;
static unsigned osMajor;
static unsigned attempts;
static std::atomic<Identity> originalIdentity{nullptr};
static std::atomic<GFGaussianRender13Fn> original13{nullptr};
static std::atomic<GFGaussianRender14Fn> original14{nullptr};
static std::atomic<bool> notifActive{false};
static std::atomic<bool> uiGlassActive{false};
static bool identityHooked;
static int readyToken = -1;
static int uiReadyToken = -1;

static void publishUIReady(uint64_t state) {
    if (uiReadyToken < 0) {
        int token = -1;
        if (notify_register_check(LN_UI_READY_STATE, &token) == NOTIFY_STATUS_OK) uiReadyToken = token;
    }
    if (uiReadyToken >= 0) {
        notify_set_state(uiReadyToken, state);
        notify_post(LN_UI_READY_STATE);
    }
}

static void publish(uint64_t state, bool safe = false) {
    if (readyToken < 0) {
        int token = -1;
        if (notify_register_check(LN_BACKBOARD_READY_STATE, &token) == NOTIFY_STATUS_OK) readyToken = token;
    }
    if (readyToken >= 0) {
        notify_set_state(readyToken, state);
        notify_post(LN_BACKBOARD_READY_STATE);
    }
    CFNotificationCenterPostNotification(
        CFNotificationCenterGetDarwinNotifyCenter(),
        safe ? CFSTR(LN_BACKBOARD_SAFEMODE_NOTIFY) : CFSTR(LN_BACKBOARD_READY_NOTIFY),
        nullptr, nullptr, true);
}

struct Guard {
    uint32_t magic, version;
    int64_t boot;
    uint64_t last;
    uint32_t starts, disabled;
};
static_assert(sizeof(Guard) == 32);
constexpr uint32_t kMagic = 0x4c4e4247u;

static bool readGuard(Guard &guard) {
    int fd = open(LN_GUARD_PATH, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return false;
    auto count = read(fd, &guard, sizeof(guard));
    close(fd);
    return count == sizeof(guard) && guard.magic == kMagic && guard.version == 1;
}

static bool writeGuard(const Guard &guard) {
    char path[sizeof(LN_GUARD_PATH) + 32];
    snprintf(path, sizeof(path), "%s.%d.tmp", LN_GUARD_PATH, getpid());
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
    if (fd < 0) return false;
    bool ok = write(fd, &guard, sizeof(guard)) == sizeof(guard) && fsync(fd) == 0;
    close(fd);
    if (ok && rename(path, LN_GUARD_PATH) == 0) return true;
    unlink(path);
    return false;
}

static bool allowStartup() {
    timeval boot{};
    size_t size = sizeof(boot);
    int mib[] = {CTL_KERN, KERN_BOOTTIME};
    timespec now{};
    if (sysctl(mib, 2, &boot, &size, nullptr, 0) != 0 || !boot.tv_sec ||
        clock_gettime(CLOCK_MONOTONIC, &now) != 0) return false;
    auto millis = uint64_t(now.tv_sec) * 1000 + uint64_t(now.tv_nsec) / 1000000;
    Guard guard{};
    if (!readGuard(guard) || guard.boot != boot.tv_sec) guard = {kMagic, 1, boot.tv_sec, 0, 0, 0};
    if (guard.disabled) return false;
    guard.starts = !guard.last || millis < guard.last || millis - guard.last > 60000 ? 1 : guard.starts + 1;
    guard.last = millis;
    guard.disabled = guard.starts > 2;
    if (!writeGuard(guard) || guard.disabled) return false;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 45 * NSEC_PER_SEC),
                   dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        Guard latest{};
        if (readGuard(latest) && latest.boot == boot.tv_sec && !latest.disabled) {
            latest.starts = 0;
            latest.last = 0;
            writeGuard(latest);
        }
    });
    return true;
}

static Hook findHook() {
    if (auto hook = reinterpret_cast<Hook>(dlsym(RTLD_DEFAULT, "MSHookFunction"))) return hook;
    const char *paths[] = {"/usr/lib/libellekit.dylib", "/usr/lib/libsubstrate.dylib",
        "/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate", "/var/jb/usr/lib/libellekit.dylib",
        "/var/jb/usr/lib/libsubstrate.dylib", "libellekit.dylib", "libsubstrate.dylib"};
    auto root = reinterpret_cast<const char *(*)(const char *)>(dlsym(RTLD_DEFAULT, "jbroot"));
    for (auto path : paths) {
        if (root && path[0] == '/') path = root(path);
        if (!path) continue;
        if (auto lib = dlopen(path, RTLD_NOW | RTLD_GLOBAL)) {
            if (auto hook = reinterpret_cast<Hook>(dlsym(lib, "MSHookFunction"))) return hook;
        }
    }
    return nullptr;
}

static bool lookupNotif(uint32_t atom, GFBackboardRoute *route) {
    return route && notifRoutes.lookup(atom, &route->slot, &route->isDark);
}

static bool isNotifFilter(void *filter, GFBackboardRoute *route = nullptr) {
    if (!filter || !notifActive.load(std::memory_order_acquire)) return false;
    uint32_t atom;
    memcpy(&atom, static_cast<const char *>(filter) + (osMajor < 15 ? 0x14 : 0x18), sizeof(atom));
    return notifRoutes.lookup(atom, route ? &route->slot : nullptr, route ? &route->isDark : nullptr);
}

static bool isUIGlassFilter(void *filter, GFBackboardRoute *route = nullptr) {
    if (!filter || !uiGlassActive.load(std::memory_order_acquire)) return false;
    uint32_t atom;
    memcpy(&atom, static_cast<const char *>(filter) + (osMajor < 15 ? 0x14 : 0x18), sizeof(atom));
    return uiGlassRoutes.lookup(atom, route ? &route->slot : nullptr, route ? &route->isDark : nullptr);
}

static uintptr_t identity(void *self, void *filter) {
    if (isNotifFilter(filter) || isUIGlassFilter(filter)) return 0;
    auto next = originalIdentity.load(std::memory_order_acquire);
    return next ? next(self, filter) : 0;
}

static void render13(void *s, void *f, uintptr_t o, void *c, float a, void *surf,
                     float scale, uintptr_t flags, uintptr_t x, uintptr_t y, uintptr_t z) {
    GFBackboardRoute route{};
    if (isNotifFilter(f, &route)) {
        GFBackboardRender13(s, f, o, c, a, surf, scale, flags, x, y, z, route);
        return;
    }
    if (isUIGlassFilter(f, &route)) {
        GFBackboardRenderUIGlass13(s, f, o, c, a, surf, scale, flags, x, y, z, route);
        return;
    }
    if (auto next = original13.load(std::memory_order_acquire)) next(s, f, o, c, a, surf, scale, flags, x, y, z);
}

static void render14(void *s, void *f, uintptr_t o, void *c, float a, void *surf,
                     float scale, double d, uintptr_t x, uintptr_t y, uintptr_t z) {
    GFBackboardRoute route{};
    if (isNotifFilter(f, &route)) {
        GFBackboardRender14(s, f, o, c, a, surf, scale, d, x, y, z, route);
        return;
    }
    if (isUIGlassFilter(f, &route)) {
        GFBackboardRenderUIGlass14(s, f, o, c, a, surf, scale, d, x, y, z, route);
        return;
    }
    if (auto next = original14.load(std::memory_order_acquire)) next(s, f, o, c, a, surf, scale, d, x, y, z);
}

static void *attach(Hook hook, uintptr_t address, uintptr_t replacement) {
    auto target = GFBackboardStripCode(address);
    auto replacementPC = GFBackboardStripCode(replacement);
    if (!target || !replacementPC || target == replacementPC) return nullptr;
    void *previous = nullptr;
    hook(reinterpret_cast<void *>(target), reinterpret_cast<void *>(replacementPC), &previous);
    auto predecessor = GFBackboardStripCode(reinterpret_cast<uintptr_t>(previous));
    if (!predecessor || predecessor == replacementPC || predecessor == target) return nullptr;
    return GFBackboardMakeCallable(reinterpret_cast<uintptr_t>(previous));
}

static bool installHooks() {
    static bool attempted = false;
    if (attempted) return false;
    attempted = true;
    auto hook = findHook();
    if (!hook) return false;
    auto render = symbols.gaussianVtable[symbols.renderSlot];
    if (osMajor < 15) {
        original14.store(reinterpret_cast<GFGaussianRender14Fn>(attach(hook, render, uintptr_t(&render14))),
                         std::memory_order_release);
        if (!original14.load()) return false;
    } else {
        original13.store(reinterpret_cast<GFGaussianRender13Fn>(attach(hook, render, uintptr_t(&render13))),
                         std::memory_order_release);
        if (!original13.load()) return false;
    }
    if (access(LN_IDENTITY_PROBE_PATH, F_OK) == 0) return true;
    int fd = open(LN_IDENTITY_PROBE_PATH, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0644);
    if (fd < 0) return true;
    bool recorded = fsync(fd) == 0;
    close(fd);
    if (!recorded) return true;
    auto next = reinterpret_cast<Identity>(attach(hook, symbols.gaussianVtable[0], uintptr_t(&identity)));
    originalIdentity.store(next, std::memory_order_release);
    identityHooked = next != nullptr;
    if (identityHooked) unlink(LN_IDENTITY_PROBE_PATH);
    return true;
}

static bool registerNotifications() {
    GFBackboardRenderBindings bindings{GFBackboardLayoutForOS(osMajor, symbols.commandBufferOffset),
        original13.load(), original14.load(), symbols.stopEncoders, lookupNotif};
    if (!GFBackboardRenderConfigure(&bindings)) return false;
    uint32_t atoms[LN_MAX_SLOTS * 4];
    unsigned index = 0;
    for (uint32_t slot = 0; slot < LN_MAX_SLOTS; ++slot) {
        for (unsigned dark = 0; dark < 2; ++dark) {
            for (unsigned v = 0; v < 2; ++v) {
                char name[192];
                snprintf(name, sizeof(name), LN_FILTER_PREFIX "%u.%s.v%u", slot, dark ? "dark" : "light", v);
                auto atom = symbols.internAtom(name);
                bool fresh;
                if (!notifRoutes.insert(atom, slot, dark != 0, &fresh) || !fresh) return false;
                atoms[index++] = atom;
            }
        }
    }
    for (auto atom : atoms) symbols.addFilter(atom, symbols.gaussianDescriptor);
    notifActive.store(true, std::memory_order_release);
    return true;
}

static bool registerUIGlass() {
    constexpr unsigned kMaxAtoms = (2 * 2 * 2 * LN_UI_RADIUS_COUNT)
                                 + (3 * 2 * 2)
                                 + (2 * 2 * 2 * LN_UI_MERGE_GAP_COUNT);
    uint32_t atoms[kMaxAtoms];
    unsigned index = 0;

    // 1. Regular & Clear single-shape surfaces across 17 radius buckets
    for (unsigned reg = 0; reg < 2; ++reg) {
        const uint32_t matKind = reg ? LN_UI_MAT_REGULAR : LN_UI_MAT_CLEAR;
        for (unsigned dark = 0; dark < 2; ++dark) {
            for (unsigned sc = 0; sc < 2; ++sc) {
                const bool is3x = (sc == 1);
                for (uint32_t rIdx = 0; rIdx < LN_UI_RADIUS_COUNT; ++rIdx) {
                    char name[128];
                    snprintf(name, sizeof(name), LN_UI_FILTER_PREFIX "%c.%c.%u.%u",
                             reg ? 'r' : 'c',
                             dark ? 'd' : 'l',
                             is3x ? 3u : 2u,
                             rIdx);
                    auto atom = symbols.internAtom(name);
                    bool fresh = false;
                    const uint32_t packed = LNUIGlassPackSlotEx(matKind, is3x, rIdx, false);
                    if (!uiGlassRoutes.insert(atom, packed, dark != 0, &fresh) || !fresh) return false;
                    atoms[index++] = atom;
                }
            }
        }
    }

    // 2. Native backboardd chained lenses: lens ('n'), knob ('k'), thumb ('t')
    const uint32_t lensKinds[3] = { LN_UI_MAT_LENS, LN_UI_MAT_KNOB, LN_UI_MAT_THUMB };
    const char lensChars[3] = { 'n', 'k', 't' };
    for (unsigned lk = 0; lk < 3; ++lk) {
        for (unsigned dark = 0; dark < 2; ++dark) {
            for (unsigned sc = 0; sc < 2; ++sc) {
                const bool is3x = (sc == 1);
                char name[128];
                snprintf(name, sizeof(name), LN_UI_FILTER_PREFIX "%c.%c.%u.0",
                         lensChars[lk],
                         dark ? 'd' : 'l',
                         is3x ? 3u : 2u);
                auto atom = symbols.internAtom(name);
                bool fresh = false;
                const uint32_t packed = LNUIGlassPackSlotEx(lensKinds[lk], is3x, 0U, false);
                if (!uiGlassRoutes.insert(atom, packed, dark != 0, &fresh) || !fresh) return false;
                atoms[index++] = atom;
            }
        }
    }

    // 3. Single-layer dual-capsule metaball merge (main tab bar + standalone search orb)
    for (unsigned reg = 0; reg < 2; ++reg) {
        const uint32_t matKind = reg ? LN_UI_MAT_REGULAR : LN_UI_MAT_CLEAR;
        for (unsigned dark = 0; dark < 2; ++dark) {
            for (unsigned sc = 0; sc < 2; ++sc) {
                const bool is3x = (sc == 1);
                for (uint32_t gIdx = 0; gIdx < LN_UI_MERGE_GAP_COUNT; ++gIdx) {
                    char name[128];
                    snprintf(name, sizeof(name), LN_UI_FILTER_PREFIX "m.%c.%c.%u.%u",
                             reg ? 'r' : 'c',
                             dark ? 'd' : 'l',
                             is3x ? 3u : 2u,
                             gIdx);
                    auto atom = symbols.internAtom(name);
                    bool fresh = false;
                    const uint32_t packed = LNUIGlassPackSlotEx(matKind, is3x, gIdx, true);
                    if (!uiGlassRoutes.insert(atom, packed, dark != 0, &fresh) || !fresh) return false;
                    atoms[index++] = atom;
                }
            }
        }
    }

    for (unsigned i = 0; i < index; ++i) symbols.addFilter(atoms[i], symbols.gaussianDescriptor);
    uiGlassActive.store(true, std::memory_order_release);
    return true;
}

static void registerWhenReady() {
    if (!*symbols.filterTableSlot) {
        if (++attempts >= 40) { publish(LN_READY_OFF); publishUIReady(LN_READY_OFF); return; }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC),
                       dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ registerWhenReady(); });
        return;
    }
    static std::atomic<bool> started{false};
    if (started.exchange(true, std::memory_order_acq_rel)) return;
    if (symbols.renderSlot <= 0 || symbols.renderSlot >= 22 ||
        !symbols.gaussianVtable[0] || !symbols.gaussianVtable[symbols.renderSlot] ||
        !installHooks()) { publish(LN_READY_OFF); publishUIReady(LN_READY_OFF); return; }
    const uint64_t readyMode = identityHooked ? LN_READY_IDENTITY_HOOKED : LN_READY_PROBE_FALLBACK;
    const bool notifOK = registerNotifications();
    publish(notifOK ? readyMode : LN_READY_OFF);
    const bool uiOK = notifOK && registerUIGlass();
    publishUIReady(uiOK ? readyMode : LN_READY_OFF);
}
} // namespace

__attribute__((constructor)) static void LiquidNotificationBackboardInit() {
    @autoreleasepool {
        if (![NSProcessInfo.processInfo.processName isEqualToString:@"backboardd"] &&
            ![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.backboardd"]) return;
        osMajor = static_cast<unsigned>(NSProcessInfo.processInfo.operatingSystemVersion.majorVersion);
        if (osMajor < 15) return;
        if (!allowStartup()) { publish(LN_READY_OFF, true); publishUIReady(LN_READY_OFF); return; }
        if (!GFBackboardResolveSymbols(&symbols, osMajor) || !symbols.filterTableSlot ||
            !symbols.gaussianVtable || !symbols.gaussianDescriptor || !symbols.internAtom || !symbols.addFilter) {
            publish(LN_READY_OFF);
            publishUIReady(LN_READY_OFF);
            return;
        }
        registerWhenReady();
    }
}
