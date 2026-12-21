#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#include "NGBackboardResolver.h"
#include "NGBackboardRender.h"
#include "GFBackboardRender.h"
#include "NGBackboardRouteTable.h"
#include "GFBackboardRouteTable.h"
#include "NGDockIPC.h"
#include "GFFolderIPC.h"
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
constexpr char kGuard[] = "/var/mobile/Library/Accessibility/liquid-desktop-backboard-guard.bin";
constexpr char kProbe[] = "/var/mobile/Library/Accessibility/liquid-desktop-identity-probe.bin";
static NGBackboardResolvedSymbols symbols{};
static NGBackboardRouteTable dockRoutes;
static GFBackboardRouteTable folderRoutes;
static unsigned osMajor;
static unsigned attempts;
static std::atomic<Identity> originalIdentity{nullptr};
static std::atomic<NGGaussianRender13Fn> original13{nullptr};
static std::atomic<NGGaussianRender14Fn> original14{nullptr};
static std::atomic<bool> dockActive{false}, folderActive{false};
static bool identityHooked;

struct FeatureState {
    const char *state;
    CFStringRef ready;
    CFStringRef safe;
    int token = -1;
};
static void publish(FeatureState &feature, uint64_t state, bool safe = false) {
    if (feature.token < 0) {
        int token = -1;
        if (notify_register_check(feature.state, &token) == NOTIFY_STATUS_OK) feature.token = token;
    }
    if (feature.token >= 0) {
        notify_set_state(feature.token, state);
        notify_post(feature.state);
    }
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                          safe ? feature.safe : feature.ready, nullptr, nullptr, true);
}
static FeatureState &dockState() {
    static FeatureState s{NG_DOCK_BACKBOARD_READY_STATE, CFSTR(NG_DOCK_BACKBOARD_READY_NOTIFY),
                         CFSTR(NG_DOCK_BACKBOARD_SAFEMODE_NOTIFY)};
    return s;
}
static FeatureState &folderState() {
    static FeatureState s{GF_FOLDER_BACKBOARD_READY_STATE, CFSTR(GF_FOLDER_BACKBOARD_READY_NOTIFY),
                         CFSTR(GF_FOLDER_BACKBOARD_SAFEMODE_NOTIFY)};
    return s;
}
static void off(bool safe = false) {
    publish(dockState(), NG_DOCK_READY_OFF, safe);
    publish(folderState(), GF_FOLDER_READY_OFF, safe);
}

struct Guard {
    uint32_t magic, version;
    int64_t boot;
    uint64_t last;
    uint32_t starts, disabled;
};
static_assert(sizeof(Guard) == 32);
constexpr uint32_t kMagic = 0x4c444247u;
static bool readGuard(Guard &guard) {
    int fd = open(kGuard, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return false;
    auto count = read(fd, &guard, sizeof(guard));
    close(fd);
    return count == sizeof(guard) && guard.magic == kMagic && guard.version == 1;
}
static bool writeGuard(const Guard &guard) {
    char path[sizeof(kGuard) + 32];
    snprintf(path, sizeof(path), "%s.%d.tmp", kGuard, getpid());
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
    if (fd < 0) return false;
    bool ok = write(fd, &guard, sizeof(guard)) == sizeof(guard) && fsync(fd) == 0;
    close(fd);
    if (ok && rename(path, kGuard) == 0) return true;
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

static bool lookupDock(uint32_t atom, NGBackboardRoute *route) {
    return route && dockRoutes.lookup(atom, &route->isFloating, &route->isDark);
}
static bool lookupFolder(uint32_t atom, GFBackboardRoute *route) {
    return route && folderRoutes.lookup(atom, &route->slot, &route->isDark);
}
enum class Owner { Stock, Dock, Folder };
static Owner owner(void *filter) {
    if (!filter) return Owner::Stock;
    uint32_t atom;
    memcpy(&atom, static_cast<const char *>(filter) + (osMajor < 15 ? 0x14 : 0x18), sizeof(atom));
    if (dockActive.load(std::memory_order_acquire) && dockRoutes.lookup(atom)) return Owner::Dock;
    if (folderActive.load(std::memory_order_acquire) && folderRoutes.lookup(atom)) return Owner::Folder;
    return Owner::Stock;
}
static uintptr_t identity(void *self, void *filter) {
    if (owner(filter) != Owner::Stock) return 0;
    auto next = originalIdentity.load(std::memory_order_acquire);
    return next ? next(self, filter) : 0;
}
static void render13(void *s, void *f, uintptr_t o, void *c, float a, void *surf,
                     float scale, uintptr_t flags, uintptr_t x, uintptr_t y, uintptr_t z) {
    switch (owner(f)) {
        case Owner::Dock: NGBackboardRender13(s, f, o, c, a, surf, scale, flags, x, y, z); break;
        case Owner::Folder: GFBackboardRender13(s, f, o, c, a, surf, scale, flags, x, y, z); break;
        case Owner::Stock:
            if (auto next = original13.load(std::memory_order_acquire)) next(s, f, o, c, a, surf, scale, flags, x, y, z);
            break;
    }
}
static void render14(void *s, void *f, uintptr_t o, void *c, float a, void *surf,
                     float scale, double d, uintptr_t x, uintptr_t y, uintptr_t z) {
    switch (owner(f)) {
        case Owner::Dock: NGBackboardRender14(s, f, o, c, a, surf, scale, d, x, y, z); break;
        case Owner::Folder: GFBackboardRender14(s, f, o, c, a, surf, scale, d, x, y, z); break;
        case Owner::Stock:
            if (auto next = original14.load(std::memory_order_acquire)) next(s, f, o, c, a, surf, scale, d, x, y, z);
            break;
    }
}

static void *attach(Hook hook, uintptr_t address, uintptr_t replacement) {
    auto target = NGBackboardStripCode(address);
    auto replacementPC = NGBackboardStripCode(replacement);
    if (!target || !replacementPC || target == replacementPC) return nullptr;
    void *previous = nullptr;
    hook(reinterpret_cast<void *>(target), reinterpret_cast<void *>(replacementPC), &previous);
    auto predecessor = NGBackboardStripCode(reinterpret_cast<uintptr_t>(previous));
    if (!predecessor || predecessor == replacementPC || predecessor == target) return nullptr;
    return NGBackboardMakeCallable(reinterpret_cast<uintptr_t>(previous));
}
static bool installHooks() {
    static bool attempted = false;
    if (attempted) return false;
    attempted = true;
    auto hook = findHook();
    if (!hook) return false;
    auto render = symbols.gaussianVtable[symbols.renderSlot];
    if (osMajor < 15) {
        original14.store(reinterpret_cast<NGGaussianRender14Fn>(attach(hook, render, uintptr_t(&render14))),
                         std::memory_order_release);
        if (!original14.load()) return false;
    } else {
        original13.store(reinterpret_cast<NGGaussianRender13Fn>(attach(hook, render, uintptr_t(&render13))),
                         std::memory_order_release);
        if (!original13.load()) return false;
    }
    // A leftover marker is deliberately sticky, including migration from the standalone packages.
    if (access(NG_DOCK_IDENTITY_PROBE_PATH, F_OK) == 0 || access(GF_FOLDER_IDENTITY_PROBE_PATH, F_OK) == 0) return true;
    int fd = open(kProbe, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0644);
    if (fd < 0) return true;
    bool recorded = fsync(fd) == 0;
    close(fd);
    if (!recorded) return true;
    auto next = reinterpret_cast<Identity>(attach(hook, symbols.gaussianVtable[0], uintptr_t(&identity)));
    originalIdentity.store(next, std::memory_order_release);
    identityHooked = next != nullptr;
    if (identityHooked) unlink(kProbe);
    return true;
}

static bool registerDock() {
    NGBackboardRenderBindings bindings{NGBackboardLayoutForOS(osMajor, symbols.commandBufferOffset),
        original13.load(), original14.load(), symbols.stopEncoders, lookupDock};
    if (!NGBackboardRenderConfigure(&bindings)) return false;
    const char *names[] = {NG_DOCK_FILTER_DOCK_LIGHT, NG_DOCK_FILTER_DOCK_LIGHT ".v1",
        NG_DOCK_FILTER_DOCK_DARK, NG_DOCK_FILTER_DOCK_DARK ".v1",
        NG_DOCK_FILTER_FLOATING_LIGHT, NG_DOCK_FILTER_FLOATING_LIGHT ".v1",
        NG_DOCK_FILTER_FLOATING_DARK, NG_DOCK_FILTER_FLOATING_DARK ".v1"};
    uint32_t atoms[8];
    for (unsigned i = 0; i < 8; ++i) {
        atoms[i] = symbols.internAtom(names[i]);
        bool fresh;
        if (!dockRoutes.insert(atoms[i], i >= 4, (i & 2) != 0, &fresh) || !fresh) return false;
    }
    for (auto atom : atoms) symbols.addFilter(atom, symbols.gaussianDescriptor);
    dockActive.store(true, std::memory_order_release);
    return true;
}
static bool registerFolder() {
    GFBackboardRenderBindings bindings{GFBackboardLayoutForOS(osMajor, symbols.commandBufferOffset),
        original13.load(), original14.load(), symbols.stopEncoders, lookupFolder};
    if (!GFBackboardRenderConfigure(&bindings)) return false;
    uint32_t atoms[GF_FOLDER_MAX_SLOTS * 4];
    unsigned index = 0;
    for (uint32_t slot = 0; slot < GF_FOLDER_MAX_SLOTS; ++slot) {
        for (unsigned dark = 0; dark < 2; ++dark) {
            for (unsigned v = 0; v < 2; ++v) {
                char name[192];
                snprintf(name, sizeof(name), GF_FOLDER_FILTER_PREFIX "%u.%s.v%u", slot, dark ? "dark" : "light", v);
                auto atom = symbols.internAtom(name);
                if (dockActive.load() && dockRoutes.lookup(atom)) return false;
                bool fresh;
                if (!folderRoutes.insert(atom, slot, dark != 0, &fresh) || !fresh) return false;
                atoms[index++] = atom;
            }
        }
    }
    for (auto atom : atoms) symbols.addFilter(atom, symbols.gaussianDescriptor);
    folderActive.store(true, std::memory_order_release);
    return true;
}
static void registerWhenReady() {
    if (!*symbols.filterTableSlot) {
        if (++attempts >= 40) { off(); return; }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC),
                       dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ registerWhenReady(); });
        return;
    }
    static std::atomic<bool> started{false};
    if (started.exchange(true, std::memory_order_acq_rel)) return;
    if (symbols.renderSlot <= 0 || symbols.renderSlot >= 22 ||
        !symbols.gaussianVtable[0] || !symbols.gaussianVtable[symbols.renderSlot] ||
        !installHooks()) { off(); return; }
    publish(dockState(), registerDock() ? (identityHooked ? NG_DOCK_READY_IDENTITY_HOOKED : NG_DOCK_READY_PROBE_FALLBACK) : NG_DOCK_READY_OFF);
    publish(folderState(), registerFolder() ? (identityHooked ? GF_FOLDER_READY_IDENTITY_HOOKED : GF_FOLDER_READY_PROBE_FALLBACK) : GF_FOLDER_READY_OFF);
}
} // namespace

__attribute__((constructor)) static void LiquidDesktopBackboardInit() {
    @autoreleasepool {
        if (![NSProcessInfo.processInfo.processName isEqualToString:@"backboardd"] &&
            ![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.backboardd"]) return;
        osMajor = static_cast<unsigned>(NSProcessInfo.processInfo.operatingSystemVersion.majorVersion);
        if (osMajor < 15) return;
        if (!allowStartup()) { off(true); return; }
        if (!NGBackboardResolveSymbols(&symbols, osMajor) || !symbols.filterTableSlot ||
            !symbols.gaussianVtable || !symbols.gaussianDescriptor || !symbols.internAtom || !symbols.addFilter) {
            off();
            return;
        }
        registerWhenReady();
    }
}
