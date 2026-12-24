/* Unified @glass-hq/liquid-glass `clear` material renderer for Desktop Dock (backboardd). */
#import "NGTheseusClearRenderer.h"
#import "LGBackboardClearRenderer.h"
#include "LGDesktopClearMetallib.inc"
#include <math.h>
#include <string.h>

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
    req.isDark = isDark;

    return LGBackboardRenderClear(device, explicitLibrary,
                                  kLGDesktopClearMetallibBytes, kLGDesktopClearMetallibSize,
                                  commandBuffer, sourceTexture, destinationTexture, &req);
}

void NGTheseusRendererShutdown(void) {
    LGBackboardRendererShutdown();
}
