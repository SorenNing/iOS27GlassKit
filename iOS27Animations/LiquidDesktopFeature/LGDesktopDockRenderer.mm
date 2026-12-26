/* Unified @glass-hq/liquid-glass dual-material renderer for Desktop Dock (backboardd). */
#import "NGTheseusClearRenderer.h"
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
static os_unfair_lock gDockStyleLock = OS_UNFAIR_LOCK_INIT;
static std::atomic<bool> gDockStyleInit{false};
static std::atomic<uint64_t> gDockStylePacked{0ULL};
static int gDockStyleToken = -1;

static uint64_t ReadDesktopDockStylePacked(void) {
    if (!gDockStyleInit.load(std::memory_order_acquire)) {
        os_unfair_lock_lock(&gDockStyleLock);
        if (!gDockStyleInit.load(std::memory_order_relaxed)) {
            static time_t retryAfter = 0;
            const time_t now = time(nullptr);
            if (now < retryAfter) {
                os_unfair_lock_unlock(&gDockStyleLock);
                return gDockStylePacked.load(std::memory_order_acquire);
            }
            retryAfter = now + 2;
            int tok = -1;
            if (notify_register_dispatch(kDesktopStyleNotify, &tok,
                dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^(int t) {
                    uint64_t s = 0;
                    if (notify_get_state(t, &s) == NOTIFY_STATUS_OK) {
                        gDockStylePacked.store(s, std::memory_order_release);
                    }
                }) == NOTIFY_STATUS_OK) {
                uint64_t s = 0;
                if (notify_get_state(tok, &s) == NOTIFY_STATUS_OK) {
                    gDockStylePacked.store(s, std::memory_order_relaxed);
                }
                gDockStyleToken = tok;
                gDockStyleInit.store(true, std::memory_order_release);
            }
        }
        os_unfair_lock_unlock(&gDockStyleLock);
    }
    return gDockStylePacked.load(std::memory_order_acquire);
}

static void ResolveDesktopDockStyle(bool defaultDark, bool *outIsRegular, bool *outIsDark) {
    uint64_t packed = ReadDesktopDockStylePacked();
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

void NGTheseusBuildClearParams(float widthPx,
                               float heightPx,
                               float radiusPt,
                               float pixelsPerPoint,
                               bool isDark,
                               bool continuousCapsule,
                               bool hasCoarseBlur,
                               NGTheseusGlassParams *outParams) {
    (void)widthPx; (void)heightPx; (void)radiusPt; (void)pixelsPerPoint;
    (void)isDark; (void)continuousCapsule; (void)hasCoarseBlur;
    if (outParams) memset(outParams, 0, sizeof(*outParams));
}

void NGTheseusComputeBlurSpec(float pixelsPerPoint,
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

void NGTheseusComputeGaussianWeights(int32_t radius, float sigma, float *outWeights) {
    (void)sigma;
    if (outWeights && radius >= 0) {
        outWeights[0] = 1.0f;
        for (int32_t i = 1; i <= radius; ++i) outWeights[i] = 0.0f;
    }
}

BOOL NGTheseusRenderToDestination(id<MTLDevice> device,
                                  id<MTLLibrary> explicitLibrary,
                                  id<MTLCommandBuffer> commandBuffer,
                                  id<MTLTexture> sourceTexture,
                                  id<MTLTexture> destinationTexture,
                                  const NGDockGeometryState *geometry,
                                  bool isDark) {
    if (!device || !commandBuffer || !sourceTexture || !destinationTexture) return NO;
    const NSUInteger sW = sourceTexture.width;
    const NSUInteger sH = sourceTexture.height;
    const NSUInteger dW = destinationTexture.width;
    const NSUInteger dH = destinationTexture.height;
    if (!sW || !sH || !dW || !dH) return NO;

    const NSUInteger cropW = sW < dW ? sW : dW;
    const NSUInteger cropH = sH < dH ? sH : dH;
    const NSUInteger cropX = (sW - cropW) / 2u;
    const NSUInteger cropY = (sH - cropH) / 2u;

    bool effRegular = false;
    bool effDark = isDark;
    ResolveDesktopDockStyle(isDark, &effRegular, &effDark);

    LGBackboardRenderRequest req{};
    req.widthPx = (float)dW;
    req.heightPx = (float)dH;
    req.fullWidthPx = (float)dW;
    req.fullHeightPx = (float)dH;
    req.clipOffsetX = 0.0f;
    req.clipOffsetY = 0.0f;
    if (geometry && geometry->valid) {
        req.pixelsPerPoint = (geometry->screenScale >= 1.0f && geometry->screenScale <= 4.0f)
            ? geometry->screenScale : 3.0f;
        req.cornerRadiusPt = geometry->continuousCapsule ? -1.0f : geometry->cornerRadiusPt;
    } else {
        req.pixelsPerPoint = 3.0f;
        req.cornerRadiusPt = 31.0f;
    }
    req.srcCropX = cropX;
    req.srcCropY = cropY;
    req.srcCropW = cropW;
    req.srcCropH = cropH;
    req.dstX = 0;
    req.dstY = 0;
    req.coversFullDestination = true;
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

void NGTheseusRendererShutdown(void) {
    LGBackboardRendererShutdown();
}
