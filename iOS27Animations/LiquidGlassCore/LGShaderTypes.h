#pragma once

#ifdef __METAL_VERSION__
#include <metal_stdlib>
using lg_float2 = metal::float2;
using lg_float4 = metal::float4;
#else
#include <simd/simd.h>
typedef simd_float2 lg_float2;
typedef simd_float4 lg_float4;
#endif

#define LG_MAX_SHAPES 8
#define LG_RECIPE_LENGTH 71

// Recipe field indices (must match lg27::RecipeField in LGRecipe.h)
enum {
  LG_INNER_AMOUNT = 0,
  LG_INNER_HEIGHT = 1,
  LG_OUTER_AMOUNT = 2,
  LG_OUTER_HEIGHT = 3,
  LG_OUTER_OPACITY = 4,
  LG_BLUR = 5,
  LG_BLUR_DEPTH = 6,
  LG_BLUR_AT_0 = 7,
  LG_BLUR_AT_1 = 8,
  LG_BLUR_AT_2 = 9,
  LG_BLUR_AT_3 = 10,
  LG_FILL_BLUR = 11,
  LG_FILL_DARKEN = 12,
  LG_FILL_LIGHTEN = 13,
  LG_FILL_NORMAL = 14,
  LG_FACE_WHITE = 15,
  LG_FACE_BLACK = 16,
  LG_FACE_SATURATION = 17,
  LG_FACE_VEIL = 18,
  LG_MAX_LUMA = 19,
  LG_BLEED = 20,
  LG_BLEED_BLUR = 21,
  LG_BLEED_OPACITY = 22,
  LG_BLEED_WHITE = 23,
  LG_BLEED_BLACK = 24,
  LG_BLEED_SATURATION = 25,
  LG_BLEED_DARKENS = 26,
  LG_OVALIZATION = 27,
  LG_RING_WIDTH = 28,
  LG_RING_BLUR = 29,
  LG_RING_OFFSET = 30,
  LG_RING_OPACITY = 31,
  LG_RING_MASK = 32,
  LG_SHADOW_OPACITY = 33,
  LG_SHADOW_RADIUS = 34,
  LG_SHADOW_OFFSET = 35,
  LG_SHADOW_RED = 36,
  LG_SHADOW_GREEN = 37,
  LG_SHADOW_BLUE = 38,
  LG_SHADOW_ALPHA = 39,
  LG_RIM_AMOUNT = 40,
  LG_RIM_HEIGHT = 41,
  LG_RIM_SPREAD = 42,
  LG_RIM_OFFSET = 43,
  LG_RIM_BIAS = 44,
  LG_HIGHLIGHT = 45,
  LG_HIGHLIGHT_SPREAD = 46,
  LG_HIGHLIGHT_SATURATION = 47,
  LG_HIGHLIGHT_GAIN = 48,
  LG_HIGHLIGHT_LIFT = 49,
  LG_FRINGE = 50,
  LG_FRINGE_ANGLE = 51,
  LG_FRINGE_BAND = 52,
  LG_WARP_AMOUNT = 53,
  LG_WARP_HEIGHT = 54,
  LG_LABEL_AMOUNT = 55,
  LG_LABEL_HEIGHT = 56,
  LG_CONTENT_AMOUNT = 57,
  LG_CONTENT_HEIGHT = 58,
  LG_TINT_RED = 59,
  LG_TINT_GREEN = 60,
  LG_TINT_BLUE = 61,
  LG_TINT_AMOUNT = 62,
  LG_GLOW_GAIN = 63,
  LG_GLOW = 64,
  LG_GLOW_FILL = 65,
  LG_GLOW_X = 66,
  LG_GLOW_Y = 67,
  LG_GLOW_RADIUS = 68,
  LG_OPACITY = 69,
  LG_SHARP = 70
};

struct LGGlassUniforms {
  lg_float4 fragmentTransform; // scale.xy, offset.zw: pixels -> points in surface space
  lg_float4 mapTransform;      // scale.xy, offset.zw: surface points -> backdrop uv
  lg_float4 shapes[LG_MAX_SHAPES]; // center.xy, halfSize.zw (pt)
  lg_float4 radii[LG_MAX_SHAPES];  // tl, tr, br, bl (pt)
  lg_float4 faceMatrix[3];
  lg_float4 bleedMatrix[3];
  lg_float4 tintMatrix[3];
  float recipe[LG_RECIPE_LENGTH];
  float density;
  float pixel;
  float melt;
  float soft;
  int count;
  int hasContent;
  int tintOut;
  int _pad;
};

struct LGBlurUniforms {
  lg_float2 texelSize;
  float level;
  float _pad;
};

struct LGFrostUniforms {
  lg_float4 box;       // x, y, width, height in target pixels
  lg_float4 clip;      // center.xy, halfSize.zw in target pixels
  lg_float4 colorMatrix[3];
  float clipRadius;
  float opacity;
  float blur;
  int side;            // 0 = all over, 1 = top, 2 = right, 3 = bottom, 4 = left
};

struct LGBackboardCopyUniforms {
  lg_float4 srcRect;   // u0, v0, du, dv in sourceTexture normalized coordinates
  lg_float4 uvLimits;  // minU, minV, maxU, maxV clamp bounds to prevent pooled texture bleed
};

// High-speed 3-pass backboardd lens uniforms (reduce -> separable blur -> glass refraction)
struct LGLensBlurUniforms {
  lg_float2 origin;
  lg_float2 size;
  lg_float2 step;
  float sigma;
  float factor;
};

struct LGLensUniforms {
  lg_float4 toPoint;
  lg_float4 toPixel;
  lg_float2 pointOffset;
  lg_float2 pixelOffset;
  lg_float2 origin;
  lg_float2 source;
  lg_float2 sourceSize;
  lg_float2 halfSize;
  lg_float4 red;
  lg_float4 green;
  lg_float4 blue;
  float radius;
  float bend;
  float band;
  float blur;
  float dispersion;
  float magnify;
  float fringe;
  float fringeBand;
  float pixelsPerTexel;
  float seed;
  float clear;
  float dim;
  lg_float4 bubbles[3];
  int count;
  float cut;
  int _pad0;
  int _pad1;
};
