#import "GFBackboardRender.h"
#import "GFTheseusClearRenderer.h"
extern "C" void GFTheseusSetActiveSlot(uint32_t slot, bool subdued);
extern "C" void GFTheseusSetActiveStyle(uint64_t packedStyle);
#import "../src/LNNotificationIPC.h"
#import <os/lock.h>
#import <dispatch/dispatch.h>
#include <atomic>
#include <math.h>
#include <notify.h>
#include <string.h>
#include <stdio.h>

namespace {

static GFBackboardRenderBindings gBindings{};
static bool gConfigured = false;
static os_unfair_lock gNotifyLocks[LN_MAX_SLOTS] = {};
static std::atomic<bool> gGeometrySubscribed[LN_MAX_SLOTS]{};
static std::atomic<uint64_t> gPackedGeometry[LN_MAX_SLOTS]{};
static int gStateTokens[LN_MAX_SLOTS] = {};
static uint64_t gGeometryGeneration[LN_MAX_SLOTS]{};
static os_unfair_lock gStyleNotifyLock = OS_UNFAIR_LOCK_INIT;
static std::atomic<bool> gStyleSubscribed{false};
static std::atomic<uint64_t> gPackedStyle{0};
static int gStyleToken = -1;
static std::atomic<ptrdiff_t> gSurfaceBoundsOffset{-1};
static os_unfair_lock gBoundsProbeLock = OS_UNFAIR_LOCK_INIT;
static uint32_t gSurfaceCandidateMask = 0u;
static bool gSurfaceCandidatesInitialized = false;

// Self-calibrating CA::OGL::Surface active bounds reader.
// Verified in QuartzCore ARM64 (bind_surface / create_variable_blur_mip_surface):
// CA::OGL::Surface stores contiguous int32_t { backingW, backingH, worldOriginX,
// worldOriginY, activeW, activeH } strictly before the MTLTexture field (e.g.
// +0x30..+0x47 before MTLTexture at +0x60/+0xb0). worldOriginX/Y are signed
// screen/render-space pixel coordinates (often > backingW/H or negative when
// scrolled off the left/top edge), while the active pixels inside MTLTexture
// always live at texture origin (0, 0) with size (activeW, activeH). Matching
// both sourceSurface and destSurface against their MTLTexture dimensions plus
// world-origin coherence locks onto the exact OS-specific offset without
// hardcoding and re-validates every frame.
static bool MatchesSurfaceBoundsAt(const void *surface, ptrdiff_t offset,
                                   NSUInteger texW, NSUInteger texH,
                                   GFSurfaceRect *outRect,
                                   int32_t *outWorldX = nullptr,
                                   int32_t *outWorldY = nullptr) {
    if (!surface || offset < 0x08 || texW == 0 || texH == 0 ||
        texW > 8192u || texH > 8192u) return false;
    int32_t f[6] = {};
    memcpy(f, (const char *)surface + offset, sizeof(f));
    if (f[0] != (int32_t)texW || f[1] != (int32_t)texH) return false;
    if (f[2] < -32768 || f[2] > 32768 || f[3] < -32768 || f[3] > 32768) return false;
    if (f[4] <= 0 || f[5] <= 0) return false;
    if (f[4] > (int32_t)texW || f[5] > (int32_t)texH) return false;
    if (outRect) *outRect = {0ULL, 0ULL, (uint64_t)f[4], (uint64_t)f[5]};
    if (outWorldX) *outWorldX = f[2];
    if (outWorldY) *outWorldY = f[3];
    return true;
}

static bool MatchesSurfaceBoundsPairAt(const void *srcSurface, NSUInteger srcTexW, NSUInteger srcTexH,
                                       const void *dstSurface, NSUInteger dstTexW, NSUInteger dstTexH,
                                       ptrdiff_t offset,
                                       GFSurfaceRect *outSrc, GFSurfaceRect *outDst,
                                       int32_t *outSrcWorldX = nullptr, int32_t *outSrcWorldY = nullptr,
                                       int32_t *outDstWorldX = nullptr, int32_t *outDstWorldY = nullptr) {
    GFSurfaceRect s{}, d{};
    int32_t sx = 0, sy = 0, dx = 0, dy = 0;
    if (!MatchesSurfaceBoundsAt(srcSurface, offset, srcTexW, srcTexH, &s, &sx, &sy) ||
        !MatchesSurfaceBoundsAt(dstSurface, offset, dstTexW, dstTexH, &d, &dx, &dy)) {
        return false;
    }
    int64_t diffX = (int64_t)sx - (int64_t)dx;
    int64_t diffY = (int64_t)sy - (int64_t)dy;
    if (diffX < -512 || diffX > 512 || diffY < -512 || diffY > 512) return false;
    if (outSrc) *outSrc = s;
    if (outDst) *outDst = d;
    if (outSrcWorldX) *outSrcWorldX = sx;
    if (outSrcWorldY) *outSrcWorldY = sy;
    if (outDstWorldX) *outDstWorldX = dx;
    if (outDstWorldY) *outDstWorldY = dy;
    return true;
}

static ptrdiff_t ResolveSurfaceBoundsPair(const void *srcSurface, NSUInteger srcTexW, NSUInteger srcTexH,
                                          const void *dstSurface, NSUInteger dstTexW, NSUInteger dstTexH,
                                          ptrdiff_t maxTextureOffset,
                                          GFSurfaceRect *outSrc, GFSurfaceRect *outDst,
                                          int32_t *outSrcWorldX = nullptr, int32_t *outSrcWorldY = nullptr,
                                          int32_t *outDstWorldX = nullptr, int32_t *outDstWorldY = nullptr) {
    *outSrc = {0, 0, (uint64_t)srcTexW, (uint64_t)srcTexH};
    *outDst = {0, 0, (uint64_t)dstTexW, (uint64_t)dstTexH};
    if (outSrcWorldX) *outSrcWorldX = 0;
    if (outSrcWorldY) *outSrcWorldY = 0;
    if (outDstWorldX) *outDstWorldX = 0;
    if (outDstWorldY) *outDstWorldY = 0;
    const ptrdiff_t maxOffset = maxTextureOffset - 24;
    if (!srcSurface || !dstSurface || maxOffset < 0x08) return -1;

    ptrdiff_t locked = gSurfaceBoundsOffset.load(std::memory_order_acquire);
    if (locked >= 0) {
        GFSurfaceRect s{}, d{};
        int32_t sx = 0, sy = 0, dx = 0, dy = 0;
        if (locked <= maxOffset &&
            MatchesSurfaceBoundsPairAt(srcSurface, srcTexW, srcTexH,
                                       dstSurface, dstTexW, dstTexH,
                                       locked, &s, &d, &sx, &sy, &dx, &dy)) {
            *outSrc = s;
            *outDst = d;
            if (outSrcWorldX) *outSrcWorldX = sx;
            if (outSrcWorldY) *outSrcWorldY = sy;
            if (outDstWorldX) *outDstWorldX = dx;
            if (outDstWorldY) *outDstWorldY = dy;
            return locked;
        }
        return -1;
    }

    uint32_t frameMask = 0u;
    uint32_t validSlots = 0u;
    for (ptrdiff_t off = 0x08; off <= maxOffset && validSlots < 31u; off += 4, ++validSlots) {
        if (MatchesSurfaceBoundsPairAt(srcSurface, srcTexW, srcTexH,
                                       dstSurface, dstTexW, dstTexH,
                                       off, nullptr, nullptr)) {
            frameMask |= (1u << validSlots);
        }
    }
    if (!frameMask) return -1;

    ptrdiff_t chosen = -1;
    os_unfair_lock_lock(&gBoundsProbeLock);
    ptrdiff_t again = gSurfaceBoundsOffset.load(std::memory_order_relaxed);
    if (again >= 0) {
        chosen = again;
    } else {
        if (!gSurfaceCandidatesInitialized) {
            gSurfaceCandidateMask = frameMask;
            gSurfaceCandidatesInitialized = true;
        } else {
            uint32_t narrowed = gSurfaceCandidateMask & frameMask;
            if (narrowed) gSurfaceCandidateMask = narrowed;
        }
        uint32_t mask = gSurfaceCandidateMask;
        if (mask && (mask & (mask - 1u)) == 0u) {
            unsigned bit = (unsigned)__builtin_ctz(mask);
            chosen = 0x08 + (ptrdiff_t)bit * 4;
            gSurfaceBoundsOffset.store(chosen, std::memory_order_release);
        } else if (mask & (1u << ((0x30 - 0x08) / 4))) {
            // Prefer QuartzCore's canonical +0x30 offset while multiple candidates remain.
            chosen = 0x30;
        }
    }
    os_unfair_lock_unlock(&gBoundsProbeLock);

    if (chosen >= 0 && chosen <= maxOffset) {
        GFSurfaceRect s{}, d{};
        int32_t sx = 0, sy = 0, dx = 0, dy = 0;
        if (MatchesSurfaceBoundsPairAt(srcSurface, srcTexW, srcTexH,
                                       dstSurface, dstTexW, dstTexH,
                                       chosen, &s, &d, &sx, &sy, &dx, &dy)) {
            *outSrc = s;
            *outDst = d;
            if (outSrcWorldX) *outSrcWorldX = sx;
            if (outSrcWorldY) *outSrcWorldY = sy;
            if (outDstWorldX) *outDstWorldX = dx;
            if (outDstWorldY) *outDstWorldY = dy;
            return chosen;
        }
    }
    return -1;
}

struct RenderCall {
    void *self;
    void *filter;
    uintptr_t opaque2;
    void *context;
    float opacity;
    void *surface;
    float scale;
    uintptr_t flags;
    uintptr_t tail0;
    uintptr_t tail1;
    uintptr_t tail2;
    bool legacy;
    double opaqueD2;
};

template <typename T>
static T ReadField(const void *base, ptrdiff_t offset) {
    T value{};
    if (base && offset >= 0) memcpy(&value, (const char *)base + offset, sizeof(T));
    return value;
}

static id ReadObjCField(const void *base, ptrdiff_t offset) {
    if (!base || offset < 0) return nil;
    uintptr_t raw = ReadField<uintptr_t>(base, offset);
    if (raw < 0x10000u) return nil;
    return (__bridge id)(void *)raw;
}

static GFFolderGeometryState ReadFolderGeometry(uint32_t slot) {
    GFFolderGeometryState empty{};
    if (slot >= LN_MAX_SLOTS) return empty;
    if (__builtin_expect(!gGeometrySubscribed[slot].load(std::memory_order_acquire), 0)) {
        static dispatch_queue_t queue = dispatch_queue_create("com.ning.liquidnotification.geometry", DISPATCH_QUEUE_SERIAL);
        os_unfair_lock_lock(&gNotifyLocks[slot]);
        if (!gGeometrySubscribed[slot].load(std::memory_order_relaxed)) {
            char name[128];
            snprintf(name, sizeof(name), LN_STATE_SLOT_PREFIX "%u", slot);
            const uint64_t generation = ++gGeometryGeneration[slot];
            int registered = -1;
            if (notify_register_dispatch(name, &registered, queue, ^(int token) {
                os_unfair_lock_lock(&gNotifyLocks[slot]);
                if (gGeometryGeneration[slot] == generation && gStateTokens[slot] == token) {
                    uint64_t packed = 0;
                    if (notify_get_state(token, &packed) == NOTIFY_STATUS_OK) {
                        gPackedGeometry[slot].store(packed, std::memory_order_release);
                    }
                }
                os_unfair_lock_unlock(&gNotifyLocks[slot]);
            }) == NOTIFY_STATUS_OK) {
                uint64_t packed = 0;
                if (notify_get_state(registered, &packed) == NOTIFY_STATUS_OK) {
                    gStateTokens[slot] = registered;
                    gPackedGeometry[slot].store(packed, std::memory_order_relaxed);
                    gGeometrySubscribed[slot].store(true, std::memory_order_release);
                } else {
                    notify_cancel(registered);
                }
            }
        }
        os_unfair_lock_unlock(&gNotifyLocks[slot]);
    }
    const uint64_t rawPacked = gPackedGeometry[slot].load(std::memory_order_acquire);
    return GFFolderUnpackGeometryState(rawPacked & ~(1ULL << 55));
}

static uint64_t ReadStyleStatePacked(void) {
    if (__builtin_expect(!gStyleSubscribed.load(std::memory_order_acquire), 0)) {
        static dispatch_queue_t styleQueue = dispatch_queue_create("com.ning.liquidnotification.style", DISPATCH_QUEUE_SERIAL);
        os_unfair_lock_lock(&gStyleNotifyLock);
        if (!gStyleSubscribed.load(std::memory_order_relaxed)) {
            int registered = -1;
            if (notify_register_dispatch(LN_STYLE_STATE_NOTIFY, &registered, styleQueue, ^(int token) {
                os_unfair_lock_lock(&gStyleNotifyLock);
                if (gStyleToken == token) {
                    uint64_t packed = 0;
                    if (notify_get_state(token, &packed) == NOTIFY_STATUS_OK) {
                        gPackedStyle.store(packed, std::memory_order_release);
                    }
                }
                os_unfair_lock_unlock(&gStyleNotifyLock);
            }) == NOTIFY_STATUS_OK) {
                uint64_t packed = 0;
                if (notify_get_state(registered, &packed) == NOTIFY_STATUS_OK) {
                    gStyleToken = registered;
                    gPackedStyle.store(packed, std::memory_order_relaxed);
                    gStyleSubscribed.store(true, std::memory_order_release);
                } else {
                    notify_cancel(registered);
                }
            }
        }
        os_unfair_lock_unlock(&gStyleNotifyLock);
    }
    return gPackedStyle.load(std::memory_order_acquire);
}
static void RunStockPass(const RenderCall &a) {
    if (a.legacy && gBindings.previousRender14) {
        gBindings.previousRender14(a.self, a.filter, a.opaque2, a.context, a.opacity,
                                   a.surface, 0.0f, a.opaqueD2, a.tail0, a.tail1, a.tail2);
    } else if (gBindings.previousRender13) {
        gBindings.previousRender13(a.self, a.filter, a.opaque2, a.context, a.opacity,
                                   a.surface, 0.0f, a.flags, a.tail0, a.tail1, a.tail2);
    }
}

static void ExecuteRender(const RenderCall &a, GFBackboardRoute route) {
    if (!gConfigured) {
        RunStockPass(a);
        return;
    }
    const GFBackboardRenderLayout &layout = gBindings.layout;
    if (layout.commandBufferOffset < 0 || layout.sourceTextureOffset < 0 ||
        layout.destinationTextureOffset < 0 || layout.contextDestinationOffset < 0) {
        RunStockPass(a);
        return;
    }

    // A removed layer may still have an in-flight render request. Check its
    // geometry before touching surfaces; retirement is never a backend fault.
    GFFolderGeometryState geometry = ReadFolderGeometry(route.slot);
    if (!geometry.valid) { RunStockPass(a); return; }

    // Pre-stock nil is not a failed frame: stock can materialize the texture
    // and command as well as the destination. Validate only the post-stock
    // resources; keeping these initial references is for identity comparison.

    // Run stock pass at scale=0 to let QuartzCore allocate and bind the destination surface.
    RunStockPass(a);

    // Stock may replace either the command or the surface's texture. Consume
    // post-stock fields, rather than sampling an obsolete pre-stock texture.
    id<MTLTexture> source = ReadObjCField(a.surface, layout.sourceTextureOffset);
    void *destSurface = ReadField<void *>(a.context, layout.contextDestinationOffset);
    id<MTLTexture> destination = (uintptr_t)destSurface >= 0x10000u
        ? ReadObjCField(destSurface, layout.destinationTextureOffset) : nil;
    id<MTLCommandBuffer> command = ReadObjCField(a.context, layout.commandBufferOffset);

    // Defer diagnostic ObjC property queries (pixelFormat/usage/device/status)
    // until a failure occurs or while the bounded 8-slot success budget is open.
    GFSurfaceRect srcRect{}, dstRect{};
    int32_t srcWorldX = 0, srcWorldY = 0, dstWorldX = 0, dstWorldY = 0;
    ptrdiff_t boundsOffset = -1;
    if ((uintptr_t)destSurface < 0x10000u) { return; }
    if (!destination) { return; }
    if (!command) { return; }
    if (!source) { return; }
    id<MTLDevice> device = source.device;
    if (!device) { return; }
    id<MTLDevice> destDevice = destination.device;
    if (!destDevice) { return; }
    if (destDevice != device) { return; }
    if (command.device != device) { return; }
    const NSUInteger srcW = source.width, srcH = source.height;
    const NSUInteger dstW = destination.width, dstH = destination.height;
    const ptrdiff_t minTexOff = layout.sourceTextureOffset < layout.destinationTextureOffset
        ? layout.sourceTextureOffset : layout.destinationTextureOffset;
    boundsOffset = ResolveSurfaceBoundsPair(a.surface, srcW, srcH,
                                            destSurface, dstW, dstH,
                                            minTexOff, &srcRect, &dstRect,
                                            &srcWorldX, &srcWorldY, &dstWorldX, &dstWorldY);
    GFTheseusSurfaceMapping resolved{};
    GFTheseusSurfaceStatus surfaceStatus = GFTheseusResolveSurfaceRects(
        srcW, srcH, &srcRect, dstW, dstH, &dstRect, &geometry, &resolved, boundsOffset >= 0, dstWorldX, dstWorldY);
    if (surfaceStatus != GFTheseusSurfaceLocal) {
        return;
    }
    // Unknown (0) is Metal's most flexible usage, not a prohibition on access.
    const MTLTextureUsage srcUsage = source.usage;
    if (srcUsage != MTLTextureUsageUnknown &&
        !(srcUsage & MTLTextureUsageShaderRead)) { return; }
    const MTLTextureUsage dstUsage = destination.usage;
    if (dstUsage != MTLTextureUsageUnknown &&
        !(dstUsage & MTLTextureUsageRenderTarget)) { return; }
    if (!gBindings.stopEncoders) { return; }

    gBindings.stopEncoders(a.context);
    command = ReadObjCField(a.context, layout.commandBufferOffset);
    if (!command) { return; }
    if (command.device != device) { return; }
    const MTLCommandBufferStatus cmdStatus = command.status;
    if (cmdStatus != MTLCommandBufferStatusNotEnqueued &&
        cmdStatus != MTLCommandBufferStatusEnqueued) { return; }

    const bool slotSubdued = (route.slot < LN_MAX_SLOTS) &&
        (((gPackedGeometry[route.slot].load(std::memory_order_acquire) >> 55) & 1ULL) != 0ULL);
    GFTheseusSetActiveSlot(route.slot, slotSubdued);
    GFTheseusSetActiveStyle(ReadStyleStatePacked());
    if (!GFTheseusRenderToDestinationWithRects(device, nil, command, source, destination,
                                               &srcRect, &dstRect, &geometry, geometry.isDark,
                                               boundsOffset >= 0, dstWorldX, dstWorldY, &resolved)) {
        return;
    }

}

static void ExecuteUIGlassRender(const RenderCall &a, GFBackboardRoute route) {
    if (!gConfigured) {
        RunStockPass(a);
        return;
    }
    const GFBackboardRenderLayout &layout = gBindings.layout;
    if (layout.commandBufferOffset < 0 || layout.sourceTextureOffset < 0 ||
        layout.destinationTextureOffset < 0 || layout.contextDestinationOffset < 0) {
        RunStockPass(a);
        return;
    }

    // Run stock pass at scale=0 to let QuartzCore allocate and bind the destination surface.
    RunStockPass(a);

    id<MTLTexture> source = ReadObjCField(a.surface, layout.sourceTextureOffset);
    void *destSurface = ReadField<void *>(a.context, layout.contextDestinationOffset);
    id<MTLTexture> destination = (uintptr_t)destSurface >= 0x10000u
        ? ReadObjCField(destSurface, layout.destinationTextureOffset) : nil;
    id<MTLCommandBuffer> command = ReadObjCField(a.context, layout.commandBufferOffset);

    if ((uintptr_t)destSurface < 0x10000u || !destination || !command || !source) return;
    id<MTLDevice> device = source.device;
    if (!device || destination.device != device || command.device != device) return;

    const NSUInteger srcW = source.width, srcH = source.height;
    const NSUInteger dstW = destination.width, dstH = destination.height;
    const NSUInteger dstMin = dstW < dstH ? dstW : dstH;
    const NSUInteger dstMax = dstW > dstH ? dstW : dstH;
    if (dstMin >= 1050u && dstMax >= 1900u) return;

    const ptrdiff_t minTexOff = layout.sourceTextureOffset < layout.destinationTextureOffset
        ? layout.sourceTextureOffset : layout.destinationTextureOffset;
    GFSurfaceRect srcRect{}, dstRect{};
    int32_t srcWorldX = 0, srcWorldY = 0, dstWorldX = 0, dstWorldY = 0;
    (void)ResolveSurfaceBoundsPair(a.surface, srcW, srcH,
                                   destSurface, dstW, dstH,
                                   minTexOff, &srcRect, &dstRect,
                                   &srcWorldX, &srcWorldY, &dstWorldX, &dstWorldY);
    const uint64_t actMin = dstRect.w < dstRect.h ? dstRect.w : dstRect.h;
    const uint64_t actMax = dstRect.w > dstRect.h ? dstRect.w : dstRect.h;
    if (dstRect.w < 8ULL || dstRect.h < 8ULL || (actMin >= 1050ULL && actMax >= 1900ULL)) return;

    const MTLTextureUsage srcUsage = source.usage;
    if (srcUsage != MTLTextureUsageUnknown && !(srcUsage & MTLTextureUsageShaderRead)) return;
    const MTLTextureUsage dstUsage = destination.usage;
    if (dstUsage != MTLTextureUsageUnknown && !(dstUsage & MTLTextureUsageRenderTarget)) return;
    if (!gBindings.stopEncoders) return;

    gBindings.stopEncoders(a.context);
    command = ReadObjCField(a.context, layout.commandBufferOffset);
    if (!command || command.device != device) return;
    const MTLCommandBufferStatus cmdStatus = command.status;
    if (cmdStatus != MTLCommandBufferStatusNotEnqueued &&
        cmdStatus != MTLCommandBufferStatusEnqueued) return;

    const bool isRegular = LNUIGlassSlotIsRegular(route.slot);
    const float pixelsPerPoint = LNUIGlassSlotScale(route.slot);
    const float cornerRadiusPt = LNUIGlassSlotRadius(route.slot);
    (void)GFTheseusRenderUIGlassToDestination(device, nil, command, source, destination,
                                              &srcRect, &dstRect,
                                              isRegular, route.isDark,
                                              pixelsPerPoint, cornerRadiusPt);
}

static const double *LookupFilterVector20(const void *filter, uint32_t keyAtom) {
    if (!filter || !keyAtom) return nullptr;
    uintptr_t tableAddr = 0;
    memcpy(&tableAddr, (const char *)filter + 0x28, sizeof(tableAddr));
    if (tableAddr < 0x10000u) return nullptr;
    uint32_t count = 0;
    memcpy(&count, (const char *)tableAddr + 0x10, sizeof(count));
    if (count == 0u || count > 32u) return nullptr;
    const uintptr_t *items = (const uintptr_t *)(tableAddr + 0x18);
    for (uint32_t i = 0; i < count; ++i) {
        const uintptr_t item = items[i];
        if (item < 0x10000u) continue;
        uint32_t atom = 0;
        memcpy(&atom, (const char *)item + 0x10, sizeof(atom));
        if (atom != keyAtom) continue;
        uintptr_t vec = 0;
        memcpy(&vec, (const char *)item + 0x18, sizeof(vec));
        if (vec < 0x10000u) return nullptr;
        uint32_t vecCount = 0;
        memcpy(&vecCount, (const char *)vec + 0x10, sizeof(vecCount));
        if (vecCount != 20u) return nullptr;
        return (const double *)(vec + 0x18);
    }
    return nullptr;
}

static void ExecuteLensRender(const RenderCall &a, uint32_t inputLensAtom, uint32_t inputColorMatrixAtom) {
    if (!gConfigured) {
        RunStockPass(a);
        return;
    }
    const GFBackboardRenderLayout &layout = gBindings.layout;
    if (layout.commandBufferOffset < 0 || layout.sourceTextureOffset < 0 ||
        layout.destinationTextureOffset < 0 || layout.contextDestinationOffset < 0) {
        RunStockPass(a);
        return;
    }

    const double *lens20 = LookupFilterVector20(a.filter, inputLensAtom);
    if (!lens20 || lens20[0] != LN_LENS_MAGIC_DOUBLE) {
        RunStockPass(a);
        return;
    }
    const double *colorMatrix20 = LookupFilterVector20(a.filter, inputColorMatrixAtom);

    // Run stock pass at scale=0 to let QuartzCore allocate and bind the destination surface.
    RunStockPass(a);

    id<MTLTexture> source = ReadObjCField(a.surface, layout.sourceTextureOffset);
    void *destSurface = ReadField<void *>(a.context, layout.contextDestinationOffset);
    id<MTLTexture> destination = (uintptr_t)destSurface >= 0x10000u
        ? ReadObjCField(destSurface, layout.destinationTextureOffset) : nil;
    id<MTLCommandBuffer> command = ReadObjCField(a.context, layout.commandBufferOffset);

    if ((uintptr_t)destSurface < 0x10000u || !destination || !command || !source) return;
    id<MTLDevice> device = source.device;
    if (!device || destination.device != device || command.device != device) return;

    const NSUInteger srcW = source.width, srcH = source.height;
    const NSUInteger dstW = destination.width, dstH = destination.height;
    const NSUInteger dstMin = dstW < dstH ? dstW : dstH;
    const NSUInteger dstMax = dstW > dstH ? dstW : dstH;
    if (dstMin >= 1050u && dstMax >= 1900u) return;

    const ptrdiff_t minTexOff = layout.sourceTextureOffset < layout.destinationTextureOffset
        ? layout.sourceTextureOffset : layout.destinationTextureOffset;
    GFSurfaceRect srcRect{}, dstRect{};
    int32_t srcWorldX = 0, srcWorldY = 0, dstWorldX = 0, dstWorldY = 0;
    const ptrdiff_t boundsOff = ResolveSurfaceBoundsPair(a.surface, srcW, srcH,
                                                         destSurface, dstW, dstH,
                                                         minTexOff, &srcRect, &dstRect,
                                                         &srcWorldX, &srcWorldY, &dstWorldX, &dstWorldY);
    const uint64_t actMin = dstRect.w < dstRect.h ? dstRect.w : dstRect.h;
    const uint64_t actMax = dstRect.w > dstRect.h ? dstRect.w : dstRect.h;
    if (dstRect.w < 8ULL || dstRect.h < 8ULL || (actMin >= 1050ULL && actMax >= 1900ULL)) return;
    const double wPt = lens20[1], hPt = lens20[2];
    if (!isfinite(wPt) || !isfinite(hPt) || wPt < 2.0 || hPt < 2.0 || wPt > 1600.0 || hPt > 1600.0) return;
    const double gScale = (isfinite(lens20[7]) && lens20[7] >= 1.0 && lens20[7] <= 4.0) ? lens20[7] : 3.0;
    const double maxAllowedW = fmax(wPt * gScale * 1.45 + 128.0, 192.0);
    const double maxAllowedH = fmax(hPt * gScale * 1.45 + 128.0, 192.0);
    if ((double)dstRect.w > maxAllowedW || (double)dstRect.h > maxAllowedH ||
        (double)dstW > maxAllowedW || (double)dstH > maxAllowedH) return;

    const MTLTextureUsage srcUsage = source.usage;
    if (srcUsage != MTLTextureUsageUnknown && !(srcUsage & MTLTextureUsageShaderRead)) return;
    const MTLTextureUsage dstUsage = destination.usage;
    if (dstUsage != MTLTextureUsageUnknown && !(dstUsage & MTLTextureUsageRenderTarget)) return;
    if (!gBindings.stopEncoders) return;

    gBindings.stopEncoders(a.context);
    command = ReadObjCField(a.context, layout.commandBufferOffset);
    if (!command || command.device != device) return;
    const MTLCommandBufferStatus cmdStatus = command.status;
    if (cmdStatus != MTLCommandBufferStatusNotEnqueued &&
        cmdStatus != MTLCommandBufferStatusEnqueued) return;

    (void)GFTheseusRenderLensToDestination(device, nil, command, source, destination,
                                           &srcRect, &dstRect, lens20, colorMatrix20,
                                           boundsOff >= 0, srcWorldX, srcWorldY, dstWorldX, dstWorldY);
}

} // namespace

GFBackboardRenderLayout GFBackboardLayoutForOS(unsigned major, ptrdiff_t commandBufferOffset) {
    GFBackboardRenderLayout layout{};
    layout.filterAtomOffset = major < 15 ? 0x14 : 0x18;
    layout.sourceTextureOffset = major < 17 ? 0x58 : 0x60;
    layout.destinationTextureOffset = layout.sourceTextureOffset;
    layout.contextDestinationOffset = major == 16 ? 0x110 : ((major >= 18 || major == 15) ? 0x108 : 0xf8);
    layout.commandBufferOffset = commandBufferOffset;
    return layout;
}

bool GFBackboardRenderConfigure(const GFBackboardRenderBindings *bindings) {
    if (!bindings || !bindings->lookupRoute || !bindings->stopEncoders) return false;
    if (!bindings->previousRender13 && !bindings->previousRender14) return false;
    if (bindings->layout.filterAtomOffset < 0 ||
        bindings->layout.sourceTextureOffset < 0 ||
        bindings->layout.destinationTextureOffset < 0 ||
        bindings->layout.contextDestinationOffset < 0 ||
        bindings->layout.commandBufferOffset < 0) return false;
    gBindings = *bindings;
    gConfigured = true;
    return true;
}

void GFBackboardRender13(void *self, void *filter, uintptr_t opaque2, void *context,
                         float opacity, void *sourceSurface, float scale, uintptr_t flags,
                         uintptr_t opaque6, uintptr_t opaque7, uintptr_t opaque8, GFBackboardRoute route) {
    @autoreleasepool {
        ExecuteRender({self, filter, opaque2, context, opacity, sourceSurface, scale,
                       flags, opaque6, opaque7, opaque8, false, 0.0}, route);
    }
}

void GFBackboardRender14(void *self, void *filter, uintptr_t opaque2, void *context,
                         float opacity, void *sourceSurface, float scale, double opaqueD2,
                         uintptr_t opaque5, uintptr_t opaque6, uintptr_t opaque7, GFBackboardRoute route) {
    @autoreleasepool {
        ExecuteRender({self, filter, opaque2, context, opacity, sourceSurface, scale,
                       0, opaque5, opaque6, opaque7, true, opaqueD2}, route);
    }
}

void GFBackboardRenderUIGlass13(void *self, void *filter, uintptr_t opaque2, void *context,
                                float opacity, void *sourceSurface, float scale, uintptr_t flags,
                                uintptr_t opaque6, uintptr_t opaque7, uintptr_t opaque8, GFBackboardRoute route) {
    @autoreleasepool {
        ExecuteUIGlassRender({self, filter, opaque2, context, opacity, sourceSurface, scale,
                              flags, opaque6, opaque7, opaque8, false, 0.0}, route);
    }
}

void GFBackboardRenderUIGlass14(void *self, void *filter, uintptr_t opaque2, void *context,
                                float opacity, void *sourceSurface, float scale, double opaqueD2,
                                uintptr_t opaque5, uintptr_t opaque6, uintptr_t opaque7, GFBackboardRoute route) {
    @autoreleasepool {
        ExecuteUIGlassRender({self, filter, opaque2, context, opacity, sourceSurface, scale,
                              0, opaque5, opaque6, opaque7, true, opaqueD2}, route);
    }
}

void GFBackboardRenderLens13(void *self, void *filter, uintptr_t opaque2, void *context,
                             float opacity, void *sourceSurface, float scale, uintptr_t flags,
                             uintptr_t opaque6, uintptr_t opaque7, uintptr_t opaque8,
                             uint32_t inputLensAtom, uint32_t inputColorMatrixAtom) {
    @autoreleasepool {
        ExecuteLensRender({self, filter, opaque2, context, opacity, sourceSurface, scale,
                           flags, opaque6, opaque7, opaque8, false, 0.0},
                          inputLensAtom, inputColorMatrixAtom);
    }
}

void GFBackboardRenderLens14(void *self, void *filter, uintptr_t opaque2, void *context,
                             float opacity, void *sourceSurface, float scale, double opaqueD2,
                             uintptr_t opaque5, uintptr_t opaque6, uintptr_t opaque7,
                             uint32_t inputLensAtom, uint32_t inputColorMatrixAtom) {
    @autoreleasepool {
        ExecuteLensRender({self, filter, opaque2, context, opacity, sourceSurface, scale,
                           0, opaque5, opaque6, opaque7, true, opaqueD2},
                          inputLensAtom, inputColorMatrixAtom);
    }
}

void GFBackboardRenderShutdown(void) {
    gConfigured = false;
    for (uint32_t i = 0; i < LN_MAX_SLOTS; ++i) {
        os_unfair_lock_lock(&gNotifyLocks[i]);
        ++gGeometryGeneration[i];
        const int token = gStateTokens[i];
        gStateTokens[i] = -1;
        gPackedGeometry[i].store(0, std::memory_order_release);
        gGeometrySubscribed[i].store(false, std::memory_order_release);
        if (token >= 0) notify_cancel(token);
        os_unfair_lock_unlock(&gNotifyLocks[i]);
    }
    os_unfair_lock_lock(&gBoundsProbeLock);
    gSurfaceBoundsOffset.store(-1, std::memory_order_release);
    gSurfaceCandidateMask = 0u;
    gSurfaceCandidatesInitialized = false;
    os_unfair_lock_unlock(&gBoundsProbeLock);
    GFTheseusRendererShutdown();
    memset(&gBindings, 0, sizeof(gBindings));
}
