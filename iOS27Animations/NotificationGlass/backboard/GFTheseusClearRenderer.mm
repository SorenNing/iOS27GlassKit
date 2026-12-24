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

void GFTheseusRendererShutdown(void) {
    LGBackboardRendererShutdown();
}
