/* Unified @glass-hq/liquid-glass dual-material renderer for Desktop Folders & App Library (backboardd). */
#import "GFTheseusClearRenderer.h"
#import "LGBackboardClearRenderer.h"
#include "LGDesktopClearMetallib.inc"
#include <atomic>
#include <time.h>
#include <dispatch/dispatch.h>
#include <math.h>
#include <notify.h>
#include <os/lock.h>
#include <string.h>

namespace {

static constexpr const char *kDesktopStyleNotify = "com.ning.ios2627anims.desktop.style.v1";
static constexpr uint8_t kDesktopStyleMagic = 0xD7U;
static os_unfair_lock gFolderStyleLock = OS_UNFAIR_LOCK_INIT;
static std::atomic<bool> gFolderStyleInit{false};
static std::atomic<uint64_t> gFolderStylePacked{0ULL};
static int gFolderStyleToken = -1;

static uint64_t ReadDesktopFolderStylePacked(void) {
    if (!gFolderStyleInit.load(std::memory_order_acquire)) {
        os_unfair_lock_lock(&gFolderStyleLock);
        if (!gFolderStyleInit.load(std::memory_order_relaxed)) {
            static time_t retryAfter = 0;
            const time_t now = time(nullptr);
            if (now < retryAfter) {
                os_unfair_lock_unlock(&gFolderStyleLock);
                return gFolderStylePacked.load(std::memory_order_acquire);
            }
            retryAfter = now + 2;
            int tok = -1;
            if (notify_register_dispatch(kDesktopStyleNotify, &tok,
                dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^(int t) {
                    uint64_t s = 0;
                    if (notify_get_state(t, &s) == NOTIFY_STATUS_OK) {
                        gFolderStylePacked.store(s, std::memory_order_release);
                    }
                }) == NOTIFY_STATUS_OK) {
                uint64_t s = 0;
                if (notify_get_state(tok, &s) == NOTIFY_STATUS_OK) {
                    gFolderStylePacked.store(s, std::memory_order_relaxed);
                }
                gFolderStyleToken = tok;
                gFolderStyleInit.store(true, std::memory_order_release);
            }
        }
        os_unfair_lock_unlock(&gFolderStyleLock);
    }
    return gFolderStylePacked.load(std::memory_order_acquire);
}

static void ResolveDesktopFolderStyle(bool defaultDark, bool *outIsRegular, bool *outIsDark) {
    uint64_t packed = ReadDesktopFolderStylePacked();
    int mat = 1; // default Clear
    int app = 0; // default Auto
    if (((packed >> 56) & 0xFFU) == kDesktopStyleMagic) {
        mat = (int)(packed & 0xFFU);
        app = (int)((packed >> 8) & 0xFFU);
    }
    if (outIsRegular) *outIsRegular = (mat == 0);
    if (outIsDark) *outIsDark = (app == 1) ? false : ((app == 2) ? true : defaultDark);
}

} // namespace

extern "C" void GFTheseusSetActiveSlot(uint32_t slot, bool subdued) {
    (void)slot;
    (void)subdued;
}

void GFTheseusBuildClearParams(float widthPx,
                               float heightPx,
                               float radiusPt,
                               float pixelsPerPoint,
                               bool isDark,
                               bool continuousCapsule,
                               bool hasCoarseBlur,
                               GFTheseusGlassParams *outParams) {
    (void)widthPx; (void)heightPx; (void)radiusPt; (void)pixelsPerPoint;
    (void)isDark; (void)continuousCapsule; (void)hasCoarseBlur;
    if (outParams) memset(outParams, 0, sizeof(*outParams));
}

void GFTheseusComputeBlurSpec(float pixelsPerPoint,
                              int32_t *outDetailRadius,
                              float *outDetailSigmaPx,
                              int32_t *outCoarseRadius,
                              float *outCoarseSigmaPx) {
    (void)pixelsPerPoint;
    if (outDetailRadius) *outDetailRadius = 0;
    if (outDetailSigmaPx) *outDetailSigmaPx = 0.0f;
    if (outCoarseRadius) *outCoarseRadius = 0;
    if (outCoarseSigmaPx) *outCoarseSigmaPx = 0.0f;
}

void GFTheseusComputeGaussianWeights(int32_t radius, float sigma, float *outWeights) {
    (void)sigma;
    if (outWeights && radius >= 0) {
        outWeights[0] = 1.0f;
        for (int32_t i = 1; i <= radius; ++i) outWeights[i] = 0.0f;
    }
}

BOOL GFTheseusRenderToDestinationWithRects(id<MTLDevice> device,
                                           id<MTLLibrary> explicitLibrary,
                                           id<MTLCommandBuffer> commandBuffer,
                                           id<MTLTexture> sourceTexture,
                                           id<MTLTexture> destinationTexture,
                                           const GFSurfaceRect *sourceRect,
                                           const GFSurfaceRect *destinationRect,
                                           const GFFolderGeometryState *geometry,
                                           bool isDark,
                                           bool hasWorldOrigin,
                                           int32_t dstWorldX,
                                           int32_t dstWorldY,
                                           const GFTheseusSurfaceMapping *resolved) {
    if (!device || !commandBuffer || !sourceTexture || !destinationTexture) return NO;
    GFTheseusSurfaceMapping mapping{};
    if (resolved) {
        mapping = *resolved;
    } else {
        GFTheseusSurfaceStatus st = GFTheseusResolveSurfaceRects(
            sourceTexture.width, sourceTexture.height, sourceRect,
            destinationTexture.width, destinationTexture.height, destinationRect,
            geometry, &mapping, hasWorldOrigin, dstWorldX, dstWorldY);
        if (st != GFTheseusSurfaceLocal) return NO;
    }

    bool effRegular = false;
    bool effDark = isDark;
    ResolveDesktopFolderStyle(isDark, &effRegular, &effDark);

    LGBackboardRenderRequest req{};
    req.widthPx = mapping.widthPx;
    req.heightPx = mapping.heightPx;
    req.fullWidthPx = mapping.fullWidthPx;
    req.fullHeightPx = mapping.fullHeightPx;
    req.clipOffsetX = mapping.clipOffsetX;
    req.clipOffsetY = mapping.clipOffsetY;
    if (geometry && geometry->valid) {
        req.cornerRadiusPt = geometry->continuousCapsule ? -1.0f : geometry->cornerRadiusPt;
    } else {
        req.cornerRadiusPt = 28.0f;
    }
    req.pixelsPerPoint = mapping.pixelsPerPoint > 0.5f ? mapping.pixelsPerPoint : 3.0f;
    req.srcCropX = mapping.cropSource ? mapping.cropX : 0;
    req.srcCropY = mapping.cropSource ? mapping.cropY : 0;
    req.srcCropW = mapping.cropSource ? mapping.cropW : sourceTexture.width;
    req.srcCropH = mapping.cropSource ? mapping.cropH : sourceTexture.height;
    req.dstX = mapping.dstX;
    req.dstY = mapping.dstY;
    req.coversFullDestination = mapping.coversFullDestination;
    req.isDark = effDark;
    req.isRegular = effRegular;

    if (req.isRegular) {
        return LGBackboardRenderGlass(device, explicitLibrary,
                                      kLGDesktopClearMetallibBytes, kLGDesktopClearMetallibSize,
                                      commandBuffer, sourceTexture, destinationTexture, &req);
    }
    return LGBackboardRenderClear(device, explicitLibrary,
                                  kLGDesktopClearMetallibBytes, kLGDesktopClearMetallibSize,
                                  commandBuffer, sourceTexture, destinationTexture, &req);
}

BOOL GFTheseusRenderToDestination(id<MTLDevice> device,
                                  id<MTLLibrary> explicitLibrary,
                                  id<MTLCommandBuffer> commandBuffer,
                                  id<MTLTexture> sourceTexture,
                                  id<MTLTexture> destinationTexture,
                                  const GFFolderGeometryState *geometry,
                                  bool isDark) {
    return GFTheseusRenderToDestinationWithRects(device, explicitLibrary, commandBuffer,
                                                 sourceTexture, destinationTexture,
                                                 nil, nil, geometry, isDark, false, 0, 0, nullptr);
}

void GFTheseusRendererShutdown(void) {
    LGBackboardRendererShutdown();
}
