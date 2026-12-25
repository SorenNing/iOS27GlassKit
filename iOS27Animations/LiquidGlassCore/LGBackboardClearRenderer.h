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
    float pixelsPerPoint;
    float insetPt;        // > 0 means CABackdropLayer was expanded by insetPt on all 4 sides for unclipped lgRim + outer refraction + exact shadow
    uint64_t srcCropX;
    uint64_t srcCropY;
    uint64_t srcCropW;
    uint64_t srcCropH;
    uint64_t dstX;
    uint64_t dstY;
    bool coversFullDestination;
    bool isDark;
    bool isRegular; // false = exact upstream `clear(side, pixelRatio)`, true = exact upstream `regular(side, dark, pixelRatio)`
    // Optional optical scale multipliers (0 or 1.0 = exact unmodified upstream recipe.ts values)
    float refractScale;
    float blurScale;
    float rimScale;
    float highlightBoost;
    float meltPt;
    int shapeCount;         // 0 or 1 = single shape from fullW/fullH/insetPt; 2..3 = merged multi-capsule SDF
    float shapes[3][4];     // (cx, cy, hw, hh) in surface points when shapeCount >= 2
    float shapeRadii[3];    // cornerRadius in pt for each shape when shapeCount >= 2
} LGBackboardRenderRequest;

/// Direct zero-IPC lens render request unpacked from CAFilter's 20-double `inputLens` & `inputColorMatrix`.
typedef struct LGBackboardLensRequest {
    uint64_t srcActiveW;
    uint64_t srcActiveH;
    uint64_t srcCropX;
    uint64_t srcCropY;
    uint64_t srcCropW;
    uint64_t srcCropH;
    uint64_t dstX;
    uint64_t dstY;
    uint64_t dstW;
    uint64_t dstH;
    bool hasWorldOrigin;
    int32_t dstWorldX;
    int32_t dstWorldY;
    bool coversFullDestination;
    double lens[20];
    double colorMatrix[20];
    bool hasColorMatrix;
} LGBackboardLensRequest;

NS_ASSUME_NONNULL_BEGIN

/// Renders a QuartzCore backboardd surface using the high-speed 3-pass zero-IPC lens pipeline
/// (reduce -> separable bilinear Gaussian blur -> optical rim refraction + metaball bubble merge).
BOOL LGBackboardRenderLens(id<MTLDevice> device,
                           id<MTLLibrary> _Nullable explicitLibrary,
                           const uint8_t * _Nullable embeddedMetallibBytes,
                           size_t embeddedMetallibSize,
                           id<MTLCommandBuffer> commandBuffer,
                           id<MTLTexture> sourceTexture,
                           id<MTLTexture> destinationTexture,
                           const LGBackboardLensRequest *request);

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
