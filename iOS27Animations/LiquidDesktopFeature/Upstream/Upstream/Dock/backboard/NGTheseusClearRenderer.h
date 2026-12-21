#pragma once
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <simd/simd.h>
#include <stddef.h>
#include <stdint.h>
#include "NGDockIPC.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct NGTheseusBlurParams {
    simd_float2 texelSize;
    int32_t blurRadius;
    int32_t encodedAverage;
} NGTheseusBlurParams;

typedef struct NGTheseusQuadVertex {
    simd_float2 position;
    simd_float2 texCoord;
} NGTheseusQuadVertex;

typedef struct NGTheseusMergeShape {
    simd_float2 center;
    simd_float2 halfSize;
    float cornerRadius;
    float pad0;
    float pad1;
    float pad2;
} NGTheseusMergeShape;

typedef struct NGTheseusGlassParams {
    simd_float2 viewSize;
    float cornerRadius;
    float opacity;
    float edgeWidth;
    float iorFactor;
    float luminanceLift;
    float rimGlow;
    float lensRiseStart;
    float lensRiseEnd;
    float specularIntensity;
    float specularFocus;
    float lensFrost;
    float lensContour;
    float oppositeFalloff;
    float chromaticSpread;
    float mirrorMode;
    float bodyPole;
    simd_float2 stretchScale;
    simd_float2 shapePadding;
    float interiorSharpness;
    float magCenterY;
    simd_float4 tint;
    simd_float4 farSpecularColor;
    simd_float4 nearSpecularColor;
    simd_float4 tintWeights;
    simd_float4 mergeParams;
    simd_float4 lensLight;
    simd_float4 lensFall;
    simd_float4 bodyParams;
    simd_float4 tintParams;
    simd_float4 lensRim;
    simd_float4 lensRim2;
    simd_float4 lensRim3;
    simd_float4 lensRim4;
    simd_float4 lensRim5;
    simd_float4 lensRim6;
    simd_float4 lensRim7;
    simd_float4 lensRim8;
    simd_float4 lensRim9;
    simd_float4 shapeEdge;
    simd_float4 chainWarp;
    simd_float4 chainItems;
    simd_float4 chainSplit;
    simd_float4 chainInner;
    simd_float4 tintModel;
    simd_float4 glassRim;
    simd_float4 glassShadow;
    simd_float4 glassHighlight;
    simd_float4 glassScale;
    simd_float4 glassBlur;
    simd_float4 glassBlurOpacity;
    simd_float4 glassBlurSigma;
    simd_float4 glassFace;
    simd_float4 glassFaceFill;
    simd_float4 glassOuter;
    simd_float4 glassTintRed;
    simd_float4 glassTintGreen;
    simd_float4 glassTintBlue;
    simd_float4 bodyCurve[4];
    simd_float4 bodyCurveInfo;
    simd_float4 lens26;
    simd_float4 lens26Face;
    simd_float4 lens26BlurDistance;
    simd_float4 lens26BlurOpacity;
    simd_float4 lens26Blur;
    simd_float4 lens26Aberration;
    simd_float4 lens26AberrationAngle;
    simd_float4 lens26Shadow;
    simd_float4 lens26ShadowOffset;
    simd_float4 lens26Key0;
    simd_float4 lens26Key1;
    simd_float4 lens26Line;
    simd_float4 lens26Red0;
    simd_float4 lens26Green0;
    simd_float4 lens26Blue0;
    simd_float4 lens26Red1;
    simd_float4 lens26Green1;
    simd_float4 lens26Blue1;
    simd_float4 lens26Items;
    simd_float4 flexGlow;
    simd_float4 flexGlowCenter;
    simd_float4 flexBigRed;
    simd_float4 flexBigGreen;
    simd_float4 flexBigBlue;
} NGTheseusGlassParams;

#ifdef __cplusplus
static_assert(sizeof(NGTheseusBlurParams) == 16, "GaussianBlurParams must be 16 bytes");
static_assert(sizeof(NGTheseusQuadVertex) == 16, "QuadVertex must be 16 bytes");
static_assert(sizeof(NGTheseusMergeShape) == 32, "MergeShape must be 32 bytes");
static_assert(offsetof(NGTheseusGlassParams, tint) == 96, "GlassParams.tint must be at offset 96");
static_assert(sizeof(NGTheseusGlassParams) == 1152, "GlassParams must be 1152 bytes");
#endif

NS_ASSUME_NONNULL_BEGIN

void NGTheseusBuildClearParams(float widthPx,
                               float heightPx,
                               float radiusPt,
                               float pixelsPerPoint,
                               bool isDark,
                               bool continuousCapsule,
                               bool hasCoarseBlur,
                               NGTheseusGlassParams *outParams);

void NGTheseusComputeBlurSpec(float pixelsPerPoint,
                              int32_t * _Nullable outDetailRadius,
                              float * _Nullable outDetailSigmaPx,
                              int32_t * _Nullable outCoarseRadius,
                              float * _Nullable outCoarseSigmaPx);

void NGTheseusComputeGaussianWeights(int32_t radius, float sigma, float *outWeights);

BOOL NGTheseusRenderToDestination(id<MTLDevice> device,
                                  id<MTLLibrary> _Nullable explicitLibrary,
                                  id<MTLCommandBuffer> commandBuffer,
                                  id<MTLTexture> sourceTexture,
                                  id<MTLTexture> destinationTexture,
                                  const NGDockGeometryState * _Nullable geometry,
                                  bool isDark);

void NGTheseusRendererShutdown(void);

NS_ASSUME_NONNULL_END

#ifdef __cplusplus
}
#endif
