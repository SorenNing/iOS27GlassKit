/* Unified @glass-hq/liquid-glass `clear` material renderer for NotificationGlass (backboardd).
 * Replaces legacy Theseus shaders with the exact same 71-field LiquidGlass.metal clear recipe
 * shared across all iOS27GlassKit surfaces, running at native 120Hz inside QuartzCore.
 */
#import "GFTheseusClearRenderer.h"
#import "LGBackboardClearRenderer.h"
#include <math.h>
#include <string.h>

#ifndef GF_TESTING
#include "LNTheseusMetallib.inc"
#endif

extern "C" void GFTheseusSetActiveSlot(uint32_t slot, bool subdued) {
    (void)slot;
    (void)subdued;
}

extern "C" void GFTheseusSetActiveStyle(uint64_t packedStyle) {
    (void)packedStyle;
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
        req.cornerRadiusPt = 20.0f;
    }
    req.pixelsPerPoint = mapping.pixelsPerPoint > 0.5f ? mapping.pixelsPerPoint : 3.0f;
    req.srcCropX = mapping.cropSource ? mapping.cropX : 0;
    req.srcCropY = mapping.cropSource ? mapping.cropY : 0;
    req.srcCropW = mapping.cropSource ? mapping.cropW : sourceTexture.width;
    req.srcCropH = mapping.cropSource ? mapping.cropH : sourceTexture.height;
    req.dstX = mapping.dstX;
    req.dstY = mapping.dstY;
    req.coversFullDestination = mapping.coversFullDestination;
    req.isDark = isDark;

#ifndef GF_TESTING
    const uint8_t *bytes = kGFTheseusMetallibBytes;
    const size_t size = kGFTheseusMetallibSize;
#else
    const uint8_t *bytes = nullptr;
    const size_t size = 0;
#endif
    return LGBackboardRenderClear(device, explicitLibrary, bytes, size,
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

BOOL GFTheseusRenderUIGlassToDestination(id<MTLDevice> device,
                                         id<MTLLibrary> explicitLibrary,
                                         id<MTLCommandBuffer> commandBuffer,
                                         id<MTLTexture> sourceTexture,
                                         id<MTLTexture> destinationTexture,
                                         const GFSurfaceRect *sourceRect,
                                         const GFSurfaceRect *destinationRect,
                                         bool isRegular,
                                         bool isDark,
                                         float pixelsPerPoint,
                                         float cornerRadiusPt) {
    if (!device || !commandBuffer || !sourceTexture || !destinationTexture) return NO;
    const uint64_t srcTexW = sourceTexture.width;
    const uint64_t srcTexH = sourceTexture.height;
    const uint64_t dstTexW = destinationTexture.width;
    const uint64_t dstTexH = destinationTexture.height;
    if (!srcTexW || !srcTexH || !dstTexW || !dstTexH ||
        srcTexW > 8192ULL || srcTexH > 8192ULL ||
        dstTexW > 8192ULL || dstTexH > 8192ULL) return NO;

    GFSurfaceRect sRect = sourceRect ? *sourceRect : (GFSurfaceRect){0ULL, 0ULL, srcTexW, srcTexH};
    GFSurfaceRect dRect = destinationRect ? *destinationRect : (GFSurfaceRect){0ULL, 0ULL, dstTexW, dstTexH};
    if (!sRect.w || !sRect.h || !dRect.w || !dRect.h ||
        sRect.x > srcTexW || sRect.w > srcTexW - sRect.x ||
        sRect.y > srcTexH || sRect.h > srcTexH - sRect.y ||
        dRect.x > dstTexW || dRect.w > dstTexW - dRect.x ||
        dRect.y > dstTexH || dRect.h > dstTexH - dRect.y) return NO;

    const uint64_t sW = sRect.w, sH = sRect.h;
    const uint64_t dW = dRect.w, dH = dRect.h;
    // Reject degenerate slivers only (never reject full-screen source textures)
    if (dW < 8ULL || dH < 8ULL) return NO;
    if (dW >= 1150ULL && dH >= 2100ULL) return NO;

    const uint64_t cropW = sW < dW ? sW : dW;
    const uint64_t cropH = sH < dH ? sH : dH;
    const uint64_t cropX = sRect.x + (sW - cropW) / 2ULL;
    const uint64_t cropY = sRect.y + (sH - cropH) / 2ULL;

    LGBackboardRenderRequest req{};
    req.widthPx = (float)dW;
    req.heightPx = (float)dH;
    req.fullWidthPx = (float)dW;
    req.fullHeightPx = (float)dH;
    req.clipOffsetX = 0.0f;
    req.clipOffsetY = 0.0f;
    req.cornerRadiusPt = cornerRadiusPt;
    req.pixelsPerPoint = (pixelsPerPoint >= 1.0f && pixelsPerPoint <= 4.0f) ? pixelsPerPoint : 3.0f;
    req.insetPt = LN_UI_BACKBOARD_PAD_PT;
    req.srcCropX = cropX;
    req.srcCropY = cropY;
    req.srcCropW = cropW;
    req.srcCropH = cropH;
    req.dstX = dRect.x;
    req.dstY = dRect.y;
    req.coversFullDestination = (dRect.x == 0ULL && dRect.y == 0ULL && dW == dstTexW && dH == dstTexH);
    req.isDark = isDark;
    req.isRegular = isRegular;

#ifndef GF_TESTING
    const uint8_t *bytes = kGFTheseusMetallibBytes;
    const size_t size = kGFTheseusMetallibSize;
#else
    const uint8_t *bytes = nullptr;
    const size_t size = 0;
#endif
    return LGBackboardRenderGlass(device, explicitLibrary, bytes, size,
                                  commandBuffer, sourceTexture, destinationTexture, &req);
}

BOOL GFTheseusRenderLensToDestination(id<MTLDevice> device,
                                      id<MTLLibrary> explicitLibrary,
                                      id<MTLCommandBuffer> commandBuffer,
                                      id<MTLTexture> sourceTexture,
                                      id<MTLTexture> destinationTexture,
                                      const GFSurfaceRect *sourceRect,
                                      const GFSurfaceRect *destinationRect,
                                      const double *lens20,
                                      const double *colorMatrix20,
                                      bool hasWorldOrigin,
                                      int32_t srcWorldX,
                                      int32_t srcWorldY,
                                      int32_t dstWorldX,
                                      int32_t dstWorldY) {
    if (!device || !commandBuffer || !sourceTexture || !destinationTexture || !lens20) return NO;
    const uint64_t srcTexW = sourceTexture.width;
    const uint64_t srcTexH = sourceTexture.height;
    const uint64_t dstTexW = destinationTexture.width;
    const uint64_t dstTexH = destinationTexture.height;
    if (!srcTexW || !srcTexH || !dstTexW || !dstTexH ||
        srcTexW > 8192ULL || srcTexH > 8192ULL ||
        dstTexW > 8192ULL || dstTexH > 8192ULL) return NO;

    GFSurfaceRect sRect = sourceRect ? *sourceRect : (GFSurfaceRect){0ULL, 0ULL, srcTexW, srcTexH};
    GFSurfaceRect dRect = destinationRect ? *destinationRect : (GFSurfaceRect){0ULL, 0ULL, dstTexW, dstTexH};
    if (!sRect.w || !sRect.h || !dRect.w || !dRect.h ||
        sRect.x > srcTexW || sRect.w > srcTexW - sRect.x ||
        sRect.y > srcTexH || sRect.h > srcTexH - sRect.y ||
        dRect.x > dstTexW || dRect.w > dstTexW - dRect.x ||
        dRect.y > dstTexH || dRect.h > dstTexH - dRect.y) return NO;

    const uint64_t sW = sRect.w, sH = sRect.h;
    const uint64_t dW = dRect.w, dH = dRect.h;
    if (dW < 4ULL || dH < 4ULL) return NO;

    // Never reject full-screen source textures: QuartzCore legitimately supplies a full-screen
    // backing surface for local backdrop subrects. Use exact world-origin delta when available!
    const uint64_t cropW = sW < dW ? sW : dW;
    const uint64_t cropH = sH < dH ? sH : dH;
    uint64_t cropX = sRect.x + (sW - cropW) / 2ULL;
    uint64_t cropY = sRect.y + (sH - cropH) / 2ULL;
    if (hasWorldOrigin) {
        const int64_t relX = (int64_t)dstWorldX - (int64_t)srcWorldX;
        const int64_t relY = (int64_t)dstWorldY - (int64_t)srcWorldY;
        const int64_t maxRelX = (int64_t)(sW - cropW);
        const int64_t maxRelY = (int64_t)(sH - cropH);
        const int64_t clampedX = relX < 0 ? 0 : (relX > maxRelX ? maxRelX : relX);
        const int64_t clampedY = relY < 0 ? 0 : (relY > maxRelY ? maxRelY : relY);
        cropX = sRect.x + (uint64_t)clampedX;
        cropY = sRect.y + (uint64_t)clampedY;
    }

    LGBackboardLensRequest req{};
    req.srcActiveW = sW;
    req.srcActiveH = sH;
    req.srcCropX = cropX;
    req.srcCropY = cropY;
    req.srcCropW = cropW;
    req.srcCropH = cropH;
    req.dstX = dRect.x;
    req.dstY = dRect.y;
    req.dstW = dW;
    req.dstH = dH;
    req.hasWorldOrigin = hasWorldOrigin;
    req.dstWorldX = dstWorldX;
    req.dstWorldY = dstWorldY;
    req.coversFullDestination = (dRect.x == 0ULL && dRect.y == 0ULL && dW == dstTexW && dH == dstTexH);
    memcpy(req.lens, lens20, sizeof(req.lens));
    if (colorMatrix20) {
        memcpy(req.colorMatrix, colorMatrix20, sizeof(req.colorMatrix));
        req.hasColorMatrix = true;
    } else {
        req.hasColorMatrix = false;
    }

#ifndef GF_TESTING
    const uint8_t *bytes = kGFTheseusMetallibBytes;
    const size_t size = kGFTheseusMetallibSize;
#else
    const uint8_t *bytes = nullptr;
    const size_t size = 0;
#endif
    return LGBackboardRenderLens(device, explicitLibrary, bytes, size,
                                 commandBuffer, sourceTexture, destinationTexture, &req);
}

void GFTheseusRendererShutdown(void) {
    LGBackboardRendererShutdown();
}
