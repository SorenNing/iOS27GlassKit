#pragma once
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct LGBackboardRenderRequest {
    float widthPx;
    float heightPx;
    float fullWidthPx;
    float fullHeightPx;
    float clipOffsetX;
    float clipOffsetY;
    float cornerRadiusPt; // < 0 means capsule (min(fullW, fullH) * 0.5)
    float insetPt;        // > 0 means outer padding around shape for unclipped lgRim/lgShadow/refraction
    float pixelsPerPoint;
    uint64_t srcCropX;
    uint64_t srcCropY;
    uint64_t srcCropW;
    uint64_t srcCropH;
    uint64_t dstX;
    uint64_t dstY;
    bool coversFullDestination;
    bool isDark;
    bool isRegular; // false = exact upstream `clear(side, pixelRatio)`, true = exact upstream `regular(side, dark, pixelRatio)`
    uint8_t materialKind;   // 0 = legacy isRegular/clear, 1 = regular, 2 = clear, 3 = lens, 4 = knob, 5 = thumb
    bool hasMergedSearch;   // true = dual-capsule metaball (left main pill + right circular search button)
    float mergeGapPt;       // gap between left main pill and right search orb in points
    float mergeMeltPt;      // metaball smoothing radius in points (upstream GlassGroup default ~12pt)
    // Optional notification overrides. Other request types remain zero-initialized.
    float milky, jellyGain, refractionGain, blurGain, rimGain;
    bool customNotifStyle;
} LGBackboardRenderRequest;

NS_ASSUME_NONNULL_BEGIN

/// Renders a QuartzCore backboardd surface using the exact unified @glass-hq/liquid-glass
/// `regular` or `clear` material (71-field LiquidGlass.metal + 13-tap blur pyramid) at native 120Hz.
BOOL LGBackboardRenderGlass(id<MTLDevice> device,
                            id<MTLLibrary> _Nullable explicitLibrary,
                            const uint8_t * _Nullable embeddedMetallibBytes,
                            size_t embeddedMetallibSize,
                            id<MTLCommandBuffer> commandBuffer,
                            id<MTLTexture> sourceTexture,
                            id<MTLTexture> destinationTexture,
                            const LGBackboardRenderRequest *request);

/// Convenience wrapper for `clear` material (Desktop Dock/Folders & Notifications).
BOOL LGBackboardRenderClear(id<MTLDevice> device,
                            id<MTLLibrary> _Nullable explicitLibrary,
                            const uint8_t * _Nullable embeddedMetallibBytes,
                            size_t embeddedMetallibSize,
                            id<MTLCommandBuffer> commandBuffer,
                            id<MTLTexture> sourceTexture,
                            id<MTLTexture> destinationTexture,
                            const LGBackboardRenderRequest *request);

void LGBackboardRendererShutdown(void);

NS_ASSUME_NONNULL_END

#ifdef __cplusplus
}
#endif
