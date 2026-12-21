#!/usr/bin/env python3
"""Generate the narrowly authorized 0.1.32 shader variant; never edit Vendor bytes.

Authorized 0.1.32 optics & GPU optimizations (<=1-LSB Metal fast-math rounding parity):
- Remove the 25-tap rim background convolution (glassHalfResBackdrop).
- Restore the original Theseus Clear lateral dark side-band (Vendor OLD_BAND with
  GLASS_BAND_EXTENT_PT / GLASS_BAND_REMAP and zero custom platter black outline),
  keeping the 0.48x edge glow reduction (-20% vs 0.1.30 / -52% vs 0.1.29) and
  active inner ring shadow (params.glassShadow.x = 0.06 * 1.8 * 0.8 = 0.0864).
- Eliminate strictly dead GPU shader work with Metal function constant
  (kDockFastClear) plus deep-interior gradient/normal skips:
  1. Compile out lens26Fragment, combinedShape*, lensSuperellipse, !chainOn, !nativeGlass,
     glassFrostTap (wideBlur/wideFill/blurredTexture), itemTexture, tintComposite,
     flexGlow, and dead shadow/feather branches when kDockFastClear is specialized.
  2. Skip per-pixel lensShapeGradient on interior pixels where -(dist+chainWarp.z) >= glowHeight + 1.5
     (coverage == 1.0 and light == 0.0 guaranteed).
  3. Skip nativeGlassNormal when dq >= innerH and interior, and reuse ng in glassRimComposite.
  4. Skip redundant unwarped sourceTexture.sample for interior pixels where rimD <= -1.0.
  5. Short-circuit glassDropShadow SDF when glassShadow.y <= 0.
  6. Short-circuit 4x glassLight + glassVibrancy outside the 8pt highlight band.
  7. Early-exit transparent exterior pixels with half4(0.0h) without sampling blurredTexture.
All GPU optimizations preserve the exact optical formula within <=1-LSB Metal fast-math rounding (>=99.9% byte-exact) vs the unoptimized Metal oracle.
"""
import hashlib

VENDOR_SHA256 = '608b0a6dd118a035c72c84009b56233d69e42b3020e95e9b184e72bf250db3fd'

FUNCTION_CONSTANTS_HEADER = '''using namespace metal;

constant bool kDockFastClear [[function_constant(0)]];
#define NG_FAST_CLEAR (is_function_constant_defined(kDockFastClear) && kDockFastClear)'''

FRAME_DIST_OLD = '''static float glassFrameDistance(float2 q, float2 center, float2 halfSize, constant GlassParams& params,
                                constant MergeShape* mergeShapes, int mergeCount, float mergeK) {'''

FRAME_DIST_NEW = '''static float glassFrameDistance(float2 q, float2 center, float2 halfSize, constant GlassParams& params,
                                constant MergeShape* mergeShapes, int mergeCount, float mergeK) {
    if (NG_FAST_CLEAR) {
        float fastD = (params.tintParams.z > 0.5 && params.cornerRadius < 0.0)
            ? glassSupercircleDistance(q, center, halfSize, min(halfSize.x, halfSize.y))
            : shapeDistance(q, center, halfSize, params.cornerRadius);
        return fastD + params.chainWarp.z;
    }'''

RIM_COMP_SIG_OLD = '''static half4 glassRimComposite(float3 body, half4 tintColor, constant GlassParams& params, float frameD,
                               float2 nrm, float2 p, float2 center, float2 halfSize, float3 back, float3 halfBack,
                               constant MergeShape* mergeShapes, int mergeCount, float mergeK) {
    float px = max(params.glassScale.x, 0.5);
    float2 frameHalf = max(halfSize - float2(params.chainWarp.z), float2(1.0));
    float2 n = nativeGlassNormal(p, center, frameHalf, glassRadius(params, frameHalf), params.glassRim.z);
    float fw = max(abs(nrm.x) + abs(nrm.y), 1e-4);
    float coverage = clamp(0.5 - frameD / fw, 0.0, 1.0);'''

RIM_COMP_SIG_NEW = '''static half4 glassRimComposite(float3 body, half4 tintColor, constant GlassParams& params, float frameD,
                               float2 nrm, float2 p, float2 center, float2 halfSize, float3 back, float3 halfBack,
                               constant MergeShape* mergeShapes, int mergeCount, float mergeK,
                               bool hasPrecomputedN = false, float2 precomputedN = float2(0.0)) {
    float px = max(params.glassScale.x, 0.5);
    float2 frameHalf = max(halfSize - float2(params.chainWarp.z), float2(1.0));
    float rimS = -frameD;
    float rimGlowHeight = GLASS_GLOW_HEIGHT_PT * px;
    bool fastInterior = NG_FAST_CLEAR && (rimS >= rimGlowHeight + 1.5f);
    float fw = fastInterior ? 1.0f : max(abs(nrm.x) + abs(nrm.y), 1e-4);
    float coverage = fastInterior ? 1.0f : clamp(0.5 - frameD / fw, 0.0, 1.0);
    float2 n = fastInterior
        ? float2(0.0)
        : (hasPrecomputedN
            ? precomputedN
            : nativeGlassNormal(p, center, frameHalf, glassRadius(params, frameHalf), params.glassRim.z));'''

RIM_FETCH_OLD = (
    '                float3 back = float3(sourceTexture.sample(textureSampler, in.texCoord).rgb);\n'
    '                float3 halfBack = (rimD > -1.0 && rimD < 3.0 * params.glassScale.x) '
    '? glassHalfResBackdrop(sourceTexture, in.texCoord) : back;'
)
RIM_FETCH_NEW = (
    '                float3 back = (rimD > -1.0) '
    '? float3(sourceTexture.sample(textureSampler, in.texCoord).rgb) : float3(0.0);\n'
    '                float3 halfBack = back;'
)

OLD_BAND = '''    bool generation26 = params.glassRim.x > 1.5;
    float band = 0.0;
    float3 outside = back;
    float3 restore = float3(0.0);
    if (coverage < 1.0) {
        float dropD = glassFrameDistance(p - float2(0.0, params.glassShadow.w), center, halfSize, params, mergeShapes, mergeCount, mergeK);
        float drop = glassDropShadow(dropD, params.glassShadow.z, params.glassShadow.y);
        float c = cos(max(params.glassRim.y, 0.01));
        float reach = (1.0 - coverage) * clamp((GLASS_BAND_EXTENT_PT * px - frameD) / fw + 0.5, 0.0, 1.0);
        for (int side = 0; side < (generation26 ? 0 : 2); side++) {
            float facing = (side == 0) ? n.x : -n.x;
            float v = clamp((facing - c) / (1.0 - c), 0.0, 1.0) * reach;
            band += v / max(1.0 + GLASS_BAND_REMAP * (1.0 - v), 1e-6);
        }
        float3 lowered = min(glassFace(halfBack, params), halfBack);
        outside = (1.0 - drop) * mix(halfBack, lowered, band);
        restore = (1.0 - coverage) * (1.0 - drop) * (1.0 - band) * (back - halfBack);
    }

    float3 color = mix(outside, inside, coverage);
    color *= 1.0 + params.glassRim.w * band * (3.0 - 2.0 * color);
    color += restore;
    if (tintColor.a > 0.001h) {'''

NEW_BAND = '''    // 0.1.32: preserve original Theseus Clear lateral dark side-band (GLASS_BAND_EXTENT_PT / GLASS_BAND_REMAP)
    // untouched from Vendor while short-circuiting dead drop shadow when glassShadow.y <= 0.
    bool generation26 = !NG_FAST_CLEAR && (params.glassRim.x > 1.5);
    float3 color = inside;
    if (coverage < 1.0) {
        float band = 0.0;
        float drop = 0.0;
        if (!NG_FAST_CLEAR && params.glassShadow.y > 0.0) {
            float dropD = glassFrameDistance(p - float2(0.0, params.glassShadow.w), center, halfSize, params, mergeShapes, mergeCount, mergeK);
            drop = glassDropShadow(dropD, params.glassShadow.z, params.glassShadow.y);
        }
        float c = cos(max(params.glassRim.y, 0.01));
        float reach = (1.0 - coverage) * clamp((GLASS_BAND_EXTENT_PT * px - frameD) / fw + 0.5, 0.0, 1.0);
        for (int side = 0; side < (generation26 ? 0 : 2); side++) {
            float facing = (side == 0) ? n.x : -n.x;
            float v = clamp((facing - c) / (1.0 - c), 0.0, 1.0) * reach;
            band += v / max(1.0 + GLASS_BAND_REMAP * (1.0 - v), 1e-6);
        }
        float3 lowered = min(glassFace(halfBack, params), halfBack);
        float3 outside = (1.0 - drop) * mix(halfBack, lowered, band);
        float3 restore = (1.0 - coverage) * (1.0 - drop) * (1.0 - band) * (back - halfBack);
        color = mix(outside, inside, coverage);
        color *= 1.0 + params.glassRim.w * band * (3.0 - 2.0 * color);
        color += restore;
    }
    if (!NG_FAST_CLEAR && tintColor.a > 0.001h) {'''

OLD_LIGHT_BLOCK = '''    float s = -frameD;
    float up = -n.y;
    float lineHeight = GLASS_LINE_HEIGHT_PT * px;
    float glowHeight = GLASS_GLOW_HEIGHT_PT * px;
    float diagonal = dot(n, float2(-M_SQRT1_2_F, -M_SQRT1_2_F));
    float light = generation26
        ? glassLight(s, fw, lineHeight, 0.0, 0.0, GLASS_LINE_CURVATURE_26, diagonal)
            + glassLight(s, fw, lineHeight, 0.0, 0.0, GLASS_LINE_CURVATURE_26, -diagonal)
        : glassLight(s, fw, lineHeight, GLASS_LINE_COS, 0.0, GLASS_LINE_CURVATURE, up)
            + glassLight(s, fw, lineHeight, GLASS_LINE_COS, 0.0, GLASS_LINE_CURVATURE, -up)
            + glassLight(s, fw, glowHeight, GLASS_GLOW_COS, GLASS_GLOW_REMAP, -1.0, up)
            + glassLight(s, fw, glowHeight, GLASS_GLOW_COS, GLASS_GLOW_REMAP, -1.0, -up);
    color += light * (glassVibrancy(color, params.glassHighlight) - color);'''

NEW_LIGHT_BLOCK = '''    // 0.1.32: original lateral dark side-band + 0.48x edge glow (-20% vs 0.1.30 / -52% vs 0.1.29).
    float s = -frameD;
    float glowHeight = GLASS_GLOW_HEIGHT_PT * px;
    if (!fastInterior && s > -fw && s < glowHeight + fw) {
        float up = -n.y;
        float lineHeight = GLASS_LINE_HEIGHT_PT * px;
        float diagonal = dot(n, float2(-M_SQRT1_2_F, -M_SQRT1_2_F));
        float light = generation26
            ? glassLight(s, fw, lineHeight, 0.0, 0.0, GLASS_LINE_CURVATURE_26, diagonal)
                + glassLight(s, fw, lineHeight, 0.0, 0.0, GLASS_LINE_CURVATURE_26, -diagonal)
            : glassLight(s, fw, lineHeight, GLASS_LINE_COS, 0.0, GLASS_LINE_CURVATURE, up)
                + glassLight(s, fw, lineHeight, GLASS_LINE_COS, 0.0, GLASS_LINE_CURVATURE, -up)
                + glassLight(s, fw, glowHeight, GLASS_GLOW_COS, GLASS_GLOW_REMAP, -1.0, up)
                + glassLight(s, fw, glowHeight, GLASS_GLOW_COS, GLASS_GLOW_REMAP, -1.0, -up);
        if (light > 0.0f) {
            float3 glowed = clamp(color + light * (glassVibrancy(color, params.glassHighlight) - color), 0.0f, 1.0f);
            float3 baseClamped = clamp(color, 0.0f, 1.0f);
            color = mix(baseClamped, glowed, 0.48f);
        }
    }'''

OLD_FRAG_ENTRY = '''    constexpr sampler textureSampler(
        mag_filter::linear,
        min_filter::linear,
        address::clamp_to_edge
    );

    float2 pixelPos = in.texCoord * params.viewSize;'''

NEW_FRAG_ENTRY = '''    constexpr sampler textureSampler(
        mag_filter::linear,
        min_filter::linear,
        address::clamp_to_edge
    );

    if (NG_FAST_CLEAR) {
        float2 pixelPos = in.texCoord * params.viewSize;
        float2 center = params.viewSize * 0.5;
        float2 halfSize = center;
        bool isCapsule = (params.tintParams.z > 0.5) && (params.cornerRadius < 0.0);
        float dist = isCapsule
            ? glassSupercircleDistance(pixelPos, center, halfSize, min(halfSize.x, halfSize.y))
            : shapeDistance(pixelPos, center, halfSize, params.cornerRadius);
        if (dist >= 0.0) {
            return half4(0.0h);
        }
        float px = max(params.glassScale.x, 0.5);
        float rimD = dist + params.chainWarp.z;
        float glowHeight = GLASS_GLOW_HEIGHT_PT * px;
        bool needRimData = (-rimD) < (glowHeight + 1.5f);
        float2 nrm = float2(0.0, 1.0);
        if (needRimData) {
            float2 grad = shapeGradient(pixelPos, center, halfSize, params.cornerRadius);
            nrm = (dot(grad, grad) > 1e-6) ? normalize(grad) : float2(0.0, 1.0);
        }
        float2 warpHalf = max(halfSize - float2(max(params.chainWarp.z, 0.0)), float2(1.0));
        float frameDist = isCapsule
            ? glassSupercircleDistance(pixelPos, center, warpHalf, min(warpHalf.x, warpHalf.y))
            : shapeDistance(pixelPos, center, warpHalf, params.cornerRadius);
        float dq = max(-frameDist, 0.0);
        float innerH = max(params.chainInner.y, 1.0);
        float innerOff = (frameDist < 0.0) ? params.chainInner.x * chainFalloff(dq / innerH) : 0.0;
        bool needNormal = (innerOff != 0.0) || needRimData;
        float2 ng = needNormal
            ? nativeGlassNormal(pixelPos, center, warpHalf, glassRadius(params, warpHalf), params.glassRim.z)
            : float2(0.0);
        float2 zuv = in.texCoord;
        if (innerOff != 0.0) {
            float2 z = pixelPos - ng * innerOff;
            float2 toUV = 1.0 / max(params.viewSize, float2(1.0));
            zuv = in.texCoord + (z - pixelPos) * toUV;
        }
        half3 tap = sourceTexture.sample(textureSampler, zuv).rgb;
        float3 body = glassFace(float3(tap), params);
        float3 back = (rimD > -1.0)
            ? float3(sourceTexture.sample(textureSampler, in.texCoord).rgb)
            : float3(0.0);
        return glassRimComposite(body, half4(0.0h), params, rimD, nrm, pixelPos, center, halfSize,
                                 back, back, mergeShapes, 0, 1.0, needNormal, ng);
    }

    float2 pixelPos = in.texCoord * params.viewSize;'''

OLD_CHAIN_NORMALS = '''                    float2 nq = chainNormal(q, scaledCenter, warpHalf, r, nTop, nTip, oval);
                    float2 ng = nativeGlass ? nativeGlassNormal(q, scaledCenter, warpHalf, glassRadius(params, warpHalf), params.glassRim.z) : nq;
                    float innerOff = (nativeGlass && frameDist < 0.0) ? params.chainInner.x * chainFalloff(dq / innerH) * share : 0.0;
                    float2 z = nativeGlass
                        ? q - ng * innerOff
                        : chainWarpPoint(q, scaledCenter, warpHalf, r, nTop, nTip, oval,
                                         params.chainInner.x, innerH, warpPx, warpH, share);
                    float4 it = float4(0.0);
                    if (frameDist < 0.0) {'''

NEW_CHAIN_NORMALS = '''                    float innerOff = (nativeGlass && frameDist < 0.0) ? params.chainInner.x * chainFalloff(dq / innerH) * share : 0.0;
                    float2 nq = nativeGlass ? float2(0.0) : chainNormal(q, scaledCenter, warpHalf, r, nTop, nTip, oval);
                    float2 ng = (nativeGlass && (innerOff != 0.0 || (params.glassOuter.z > 0.0 && frameDist < 0.0)))
                        ? nativeGlassNormal(q, scaledCenter, warpHalf, glassRadius(params, warpHalf), params.glassRim.z)
                        : nq;
                    float2 z = nativeGlass
                        ? q - ng * innerOff
                        : chainWarpPoint(q, scaledCenter, warpHalf, r, nTop, nTip, oval,
                                         params.chainInner.x, innerH, warpPx, warpH, share);
                    float4 it = float4(0.0);
                    if (!nativeGlass && frameDist < 0.0) {'''

OLD_EXTERIOR = '''    } else {
        color = blurredTexture.sample(textureSampler, in.texCoord);
    }'''

NEW_EXTERIOR = '''    } else {
        if (params.cornerRadius != 0.0 && params.glassRim.x > 0.0 && params.glassShadow.y <= 0.0 &&
            !(params.flexGlow.x > 0.0 || params.flexGlow.y > 0.0)) {
            return half4(0.0h);
        }
        color = blurredTexture.sample(textureSampler, in.texCoord);
    }'''

def without_background_blur(original):
    if hashlib.sha256(original.encode()).hexdigest() != VENDOR_SHA256:
        raise ValueError('029 variant requires the immutable pinned Theseus shader')
    start = original.index('static float3 glassHalfResBackdrop(')
    end = original.index('\n}\n', start) + 3
    helper = original[start:end]
    if helper.count('t.sample(') != 1 or original.count(RIM_FETCH_OLD) != 1:
        raise ValueError('unexpected original rim-background convolution')
    source = original[:start] + original[end:]
    source = source.replace(RIM_FETCH_OLD, RIM_FETCH_NEW, 1)
    if 'glassHalfResBackdrop' in source:
        raise ValueError('background convolution still reachable')

    patches = (
        ('using namespace metal;', FUNCTION_CONSTANTS_HEADER, 1),
        (FRAME_DIST_OLD, FRAME_DIST_NEW, 1),
        (RIM_COMP_SIG_OLD, RIM_COMP_SIG_NEW, 1),
        (OLD_BAND, NEW_BAND, 1),
        (OLD_LIGHT_BLOCK, NEW_LIGHT_BLOCK, 1),
        (OLD_FRAG_ENTRY, NEW_FRAG_ENTRY, 1),
        (OLD_CHAIN_NORMALS, NEW_CHAIN_NORMALS, 1),
        (OLD_EXTERIOR, NEW_EXTERIOR, 1),
    )
    for old, new, expected in patches:
        if source.count(old) != expected:
            raise ValueError('unexpected 029 shader anchor: ' + old[:64])
        source = source.replace(old, new)
    return source
