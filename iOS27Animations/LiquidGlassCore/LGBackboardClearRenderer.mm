#import "LGBackboardClearRenderer.h"
#import "LGShaderTypes.h"
#import <os/lock.h>
#import <dispatch/dispatch.h>
#include <math.h>
#include <string.h>

namespace {

struct ScopedLock {
    os_unfair_lock *lock;
    explicit ScopedLock(os_unfair_lock *l) : lock(l) { os_unfair_lock_lock(lock); }
    ~ScopedLock() { os_unfair_lock_unlock(lock); }
};

static constexpr uint32_t kMipCacheSlots = 64;
static constexpr NSUInteger kMaxPyramidDim = 1024;
static constexpr NSUInteger kMaxPyramidLevels = 7;
static constexpr MTLPixelFormat kPyramidFormat = MTLPixelFormatBGRA8Unorm;

struct LGMipSlot {
    id<MTLTexture> tex = nil;
    NSUInteger w = 0;
    NSUInteger h = 0;
    uint64_t lastUse = 0;
    uintptr_t lastCmdKey = 0;
};

static os_unfair_lock gLock = OS_UNFAIR_LOCK_INIT;
static id<MTLDevice> gDevice = nil;
static id<MTLLibrary> gEmbeddedLib = nil;
static const uint8_t *gEmbeddedPtr = nullptr;
static size_t gEmbeddedLen = 0;
static id<MTLRenderPipelineState> gCopyPipe = nil;
static id<MTLRenderPipelineState> gBlurPipe = nil;
static NSMutableDictionary<NSNumber *, id<MTLRenderPipelineState>> *gGlassPipes = nil;
static id<MTLTexture> gClear1x1 = nil;
static LGMipSlot gMipCache[kMipCacheSlots] = {};
static uint64_t gMipUseTick = 0;

static inline float Clamp01(float v) {
    return v < 0.0f ? 0.0f : (v > 1.0f ? 1.0f : v);
}

static inline float Lerp(float a, float b, float t) {
    return a + (b - a) * t;
}

static void ResetLocked(id<MTLDevice> device) {
    if (gDevice == device) return;
    gDevice = device;
    gEmbeddedLib = nil;
    gEmbeddedPtr = nullptr;
    gEmbeddedLen = 0;
    gCopyPipe = nil;
    gBlurPipe = nil;
    gGlassPipes = [NSMutableDictionary dictionary];
    gClear1x1 = nil;
    for (uint32_t i = 0; i < kMipCacheSlots; ++i) {
        gMipCache[i].tex = nil;
        gMipCache[i].w = 0;
        gMipCache[i].h = 0;
        gMipCache[i].lastUse = 0;
        gMipCache[i].lastCmdKey = 0;
    }
}

static id<MTLLibrary> ResolveLibraryLocked(id<MTLDevice> device,
                                           id<MTLLibrary> explicitLib,
                                           const uint8_t *bytes,
                                           size_t size) {
    if (explicitLib) return explicitLib;
    if (gEmbeddedLib && gEmbeddedPtr == bytes && gEmbeddedLen == size) return gEmbeddedLib;
    if (!bytes || size <= 4) return nil;
    dispatch_data_t data = dispatch_data_create(bytes, size, nil, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
    if (!data) return nil;
    NSError *err = nil;
    id<MTLLibrary> lib = [device newLibraryWithData:data error:&err];
    if (!lib) return nil;
    gEmbeddedLib = lib;
    gEmbeddedPtr = bytes;
    gEmbeddedLen = size;
    gCopyPipe = nil;
    gBlurPipe = nil;
    [gGlassPipes removeAllObjects];
    return lib;
}

static id<MTLTexture> EnsureClear1x1Locked(id<MTLDevice> device) {
    if (gClear1x1) return gClear1x1;
    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                    width:1
                                                                                   height:1
                                                                                mipmapped:NO];
    desc.usage = MTLTextureUsageShaderRead;
    desc.storageMode = MTLStorageModeShared;
    id<MTLTexture> tex = [device newTextureWithDescriptor:desc];
    if (!tex) return nil;
    uint32_t zero = 0;
    [tex replaceRegion:MTLRegionMake2D(0, 0, 1, 1) mipmapLevel:0 withBytes:&zero bytesPerRow:4];
    gClear1x1 = tex;
    return tex;
}

static bool EnsureSharedPipelinesLocked(id<MTLDevice> device, id<MTLLibrary> lib) {
    if (gCopyPipe && gBlurPipe) return true;
    id<MTLFunction> vert = [lib newFunctionWithName:@"lgVertexPassthrough"];
    id<MTLFunction> copyFrag = [lib newFunctionWithName:@"lgBackboardCopyFragment"];
    id<MTLFunction> blurFrag = [lib newFunctionWithName:@"lgBlurPyramidFragment"];
    if (!vert || !copyFrag || !blurFrag) return false;

    MTLRenderPipelineDescriptor *copyDesc = [MTLRenderPipelineDescriptor new];
    copyDesc.vertexFunction = vert;
    copyDesc.fragmentFunction = copyFrag;
    copyDesc.colorAttachments[0].pixelFormat = kPyramidFormat;
    NSError *err = nil;
    gCopyPipe = [device newRenderPipelineStateWithDescriptor:copyDesc error:&err];
    if (!gCopyPipe) return false;

    MTLRenderPipelineDescriptor *blurDesc = [MTLRenderPipelineDescriptor new];
    blurDesc.vertexFunction = vert;
    blurDesc.fragmentFunction = blurFrag;
    blurDesc.colorAttachments[0].pixelFormat = kPyramidFormat;
    gBlurPipe = [device newRenderPipelineStateWithDescriptor:blurDesc error:&err];
    return gBlurPipe != nil;
}

static id<MTLRenderPipelineState> EnsureGlassPipelineLocked(id<MTLDevice> device,
                                                            id<MTLLibrary> lib,
                                                            MTLPixelFormat destFormat) {
    NSNumber *key = @(static_cast<NSUInteger>(destFormat));
    id<MTLRenderPipelineState> cached = gGlassPipes[key];
    if (cached) return cached;
    id<MTLFunction> vert = [lib newFunctionWithName:@"lgVertexPassthrough"];
    id<MTLFunction> frag = [lib newFunctionWithName:@"lgBackboardGlassFragment"];
    if (!vert || !frag) return nil;
    MTLRenderPipelineDescriptor *desc = [MTLRenderPipelineDescriptor new];
    desc.vertexFunction = vert;
    desc.fragmentFunction = frag;
    desc.colorAttachments[0].pixelFormat = destFormat;
    desc.colorAttachments[0].blendingEnabled = NO;
    NSError *err = nil;
    id<MTLRenderPipelineState> pso = [device newRenderPipelineStateWithDescriptor:desc error:&err];
    if (pso) gGlassPipes[key] = pso;
    return pso;
}

static id<MTLTexture> AcquireMipLocked(id<MTLDevice> device, NSUInteger reqW, NSUInteger reqH, uintptr_t cmdKey) {
    const NSUInteger w = reqW < 16u ? 16u : (reqW > kMaxPyramidDim ? kMaxPyramidDim : reqW);
    const NSUInteger h = reqH < 16u ? 16u : (reqH > kMaxPyramidDim ? kMaxPyramidDim : reqH);
    const uint64_t tick = ++gMipUseTick;
    int lruIdx = -1;
    uint64_t lruTick = UINT64_MAX;
    for (uint32_t i = 0; i < kMipCacheSlots; ++i) {
        if (gMipCache[i].lastCmdKey == cmdKey) continue; // NEVER alias a texture already in-flight on this commandBuffer!
        if (gMipCache[i].tex && gMipCache[i].w == w && gMipCache[i].h == h) {
            gMipCache[i].lastUse = tick;
            gMipCache[i].lastCmdKey = cmdKey;
            return gMipCache[i].tex;
        }
        if (gMipCache[i].lastUse < lruTick) {
            lruTick = gMipCache[i].lastUse;
            lruIdx = (int)i;
        }
    }
    const NSUInteger maxDim = w > h ? w : h;
    NSUInteger levels = 1;
    while ((1UL << levels) <= maxDim && levels < kMaxPyramidLevels) ++levels;
    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:kPyramidFormat
                                                                                    width:w
                                                                                   height:h
                                                                                mipmapped:YES];
    desc.mipmapLevelCount = levels;
    desc.usage = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
    desc.storageMode = MTLStorageModePrivate;
    id<MTLTexture> tex = [device newTextureWithDescriptor:desc];
    if (tex && lruIdx >= 0) {
        gMipCache[lruIdx].tex = tex;
        gMipCache[lruIdx].w = w;
        gMipCache[lruIdx].h = h;
        gMipCache[lruIdx].lastUse = tick;
        gMipCache[lruIdx].lastCmdKey = cmdKey;
    }
    return tex;
}

/// 1:1 exact upstream `@glass-hq/liquid-glass` `optics/recipe.ts` (`regular` & `clear`) + `optics/color.ts` `toneMatrix`.
static void BuildExactRecipeUniforms(const LGBackboardRenderRequest *req,
                                     NSUInteger activePyrW,
                                     NSUInteger activePyrH,
                                     NSUInteger texPyrW,
                                     NSUInteger texPyrH,
                                     LGGlassUniforms *u) {
    memset(u, 0, sizeof(*u));

    const float scale = fmaxf(req->pixelsPerPoint, 1.0f);
    const float viewW = fmaxf(req->widthPx / scale, 1.0f);
    const float viewH = fmaxf(req->heightPx / scale, 1.0f);
    const float fullW = fmaxf((req->fullWidthPx > 0.5f ? req->fullWidthPx : req->widthPx) / scale, viewW);
    const float fullH = fmaxf((req->fullHeightPx > 0.5f ? req->fullHeightPx : req->heightPx) / scale, viewH);
    const float clipOffX = req->clipOffsetX / scale;
    const float clipOffY = req->clipOffsetY / scale;
    const float maxInset = fmaxf(0.0f, fminf(fullW, fullH) * 0.5f - 2.0f);
    const float inset = (req->insetPt > 0.0f) ? fminf(req->insetPt, maxInset) : 0.0f;
    const float shapeW = fmaxf(fullW - 2.0f * inset, 2.0f);
    const float shapeH = fmaxf(fullH - 2.0f * inset, 2.0f);
    float side = fminf(shapeW, shapeH);
    const int multiCount = (req->shapeCount >= 2 && req->shapeCount <= 3) ? req->shapeCount : 0;
    if (multiCount >= 2) {
        float minShapeSide = side;
        for (int i = 0; i < multiCount; ++i) {
            float s = 2.0f * fminf(fmaxf(req->shapes[i][2], 1.0f), fmaxf(req->shapes[i][3], 1.0f));
            if (s < minShapeSide) minShapeSide = s;
        }
        side = fmaxf(minShapeSide, 2.0f);
    }
    const bool dark = req->isDark;

    // Base `none` defaults from recipe.ts
    float *r = u->recipe;
    r[LG_INNER_HEIGHT] = 1.0f;
    r[LG_OUTER_HEIGHT] = 1.0f;
    r[LG_BLUR_DEPTH] = -10.0f;
    r[LG_BLUR_AT_0] = 1.0f;
    r[LG_BLUR_AT_1] = 1.0f;
    r[LG_BLUR_AT_2] = 1.0f;
    r[LG_BLUR_AT_3] = 1.0f;
    r[LG_FACE_WHITE] = 1.0f;
    r[LG_FACE_SATURATION] = 1.0f;
    r[LG_MAX_LUMA] = 1.0f;
    r[LG_BLEED_WHITE] = 1.0f;
    r[LG_BLEED_SATURATION] = 1.0f;
    r[LG_RING_BLUR] = 1.0f;
    r[LG_RING_MASK] = 1.0f;
    r[LG_SHADOW_RADIUS] = 1.0f;
    r[LG_SHADOW_OFFSET] = 8.0f;
    r[LG_SHADOW_ALPHA] = 1.0f;
    r[LG_RIM_AMOUNT] = 0.4f;
    r[LG_RIM_SPREAD] = (5.0f * (float)M_PI) / 12.0f;
    r[LG_HIGHLIGHT_SPREAD] = (80.0f * (float)M_PI) / 180.0f;
    r[LG_HIGHLIGHT_SATURATION] = 1.1765f;
    r[LG_HIGHLIGHT_GAIN] = 0.9118f;
    r[LG_HIGHLIGHT_LIFT] = 0.1471f;
    r[LG_FRINGE_ANGLE] = (float)M_PI * 0.5f;
    r[LG_FRINGE_BAND] = 1.0f;
    r[LG_WARP_HEIGHT] = 1.0f;
    r[LG_CONTENT_HEIGHT] = 1.0f;
    r[LG_GLOW_GAIN] = 1.67f;
    r[LG_OPACITY] = 1.0f;
    r[LG_SHARP] = 1.0f;

    // Exact `rim(pixelRatio)`
    const float pixel = 1.0f / scale;
    if (pixel < 0.5f) {
        r[LG_RIM_HEIGHT] = 1.6f * pixel;
        r[LG_RIM_OFFSET] = -1.6f * pixel;
        r[LG_RIM_BIAS] = -0.3f;
    } else {
        r[LG_RIM_HEIGHT] = pixel;
        r[LG_RIM_OFFSET] = -pixel;
        r[LG_RIM_BIAS] = -0.25f;
    }

    const float hlSpread = Lerp((80.0f * (float)M_PI) / 180.0f, (float)M_PI * 0.5f, Clamp01((side - 96.0f) / 96.0f));

    if (req->isRegular) {
        // 1:1 exact `regular(side, dark, pixelRatio)` from recipe.ts
        const float large = Clamp01((side - 64.0f) / 96.0f);
        r[LG_INNER_AMOUNT] = -fminf(side * 0.5f, 60.0f);
        r[LG_INNER_HEIGHT] = fminf(side * 0.25f, 20.0f);
        r[LG_OUTER_AMOUNT] = fmaxf(16.0f, side * 0.25f);
        r[LG_OUTER_HEIGHT] = fmaxf(16.0f, side * 0.2f);
        r[LG_OUTER_OPACITY] = 0.6f;

        r[LG_BLUR] = 5.0f;
        r[LG_BLUR_DEPTH] = -side * 0.5f;
        r[LG_BLUR_AT_0] = 0.8f * large;
        r[LG_BLUR_AT_1] = 0.4f * large;
        r[LG_BLUR_AT_2] = 0.5f;
        r[LG_BLUR_AT_3] = 1.0f;

        r[LG_FILL_BLUR] = 8.0f;
        r[LG_FILL_DARKEN] = dark ? 0.9f : 0.0f;
        r[LG_FILL_LIGHTEN] = dark ? 0.0f : 0.9f;
        r[LG_FILL_NORMAL] = 0.5f;

        r[LG_FACE_WHITE] = dark ? 1.125f : 1.03f;
        r[LG_FACE_BLACK] = dark ? 0.125f : 0.4f;
        r[LG_FACE_SATURATION] = dark ? 1.3f : 1.2f;
        r[LG_FACE_VEIL] = dark ? 0.0f : 0.2f;
        r[LG_MAX_LUMA] = dark ? fmaxf(0.35f, 0.6f * (1.0f - large)) : 0.94f;

        r[LG_BLEED] = 0.35f * side;
        r[LG_BLEED_BLUR] = large > 0.0f ? fminf(0.35f * side, 160.0f) : 0.0f;
        r[LG_BLEED_OPACITY] = (dark ? 0.8f : 0.5f) * large;
        r[LG_BLEED_WHITE] = dark ? 0.5f : 1.0f;
        r[LG_BLEED_BLACK] = dark ? 0.125f : 0.9f;
        r[LG_BLEED_SATURATION] = dark ? 1.0f : 1.2f;
        r[LG_BLEED_DARKENS] = dark ? 0.0f : 1.0f;

        r[LG_OVALIZATION] = large > 0.0f ? 0.5f : 0.0f;

        r[LG_RING_WIDTH] = 4.0f;
        r[LG_RING_BLUR] = 5.0f;
        r[LG_RING_OFFSET] = 8.0f;
        r[LG_RING_OPACITY] = 0.06f;
        r[LG_RING_MASK] = 1.0f;

        // Exact upstream recipe.ts shadow when sufficient outer padding is available (no hard clip)
        r[LG_SHADOW_OPACITY] = (inset >= 5.0f) ? Lerp(0.04f, dark ? 0.6f : 0.4f, large) : 0.0f;
        r[LG_SHADOW_RADIUS] = Lerp(4.0f, 24.0f, large);
        r[LG_SHADOW_ALPHA] = 0.3f;

        r[LG_RIM_SPREAD] = dark ? (5.0f * (float)M_PI) / 12.0f : (106.0f * (float)M_PI) / 180.0f;
        r[LG_HIGHLIGHT] = 1.0f;
        r[LG_HIGHLIGHT_SPREAD] = hlSpread;
        r[LG_GLOW_GAIN] = dark ? 4.0f : 1.67f;
        r[LG_SHARP] = 0.0f;
    } else {
        // 1:1 exact `clear(side, pixelRatio)` from recipe.ts
        r[LG_INNER_AMOUNT] = -fminf(0.65f * side, 60.0f);
        r[LG_INNER_HEIGHT] = fminf(0.36f * side, 20.0f);
        r[LG_OUTER_AMOUNT] = 0.2f * side;
        r[LG_OUTER_HEIGHT] = 0.125f * side;

        r[LG_BLUR] = 0.75f;
        r[LG_BLUR_DEPTH] = -side * 0.5f;
        r[LG_BLUR_AT_0] = 1.0f;
        r[LG_BLUR_AT_1] = 0.5f;
        r[LG_BLUR_AT_2] = 0.5f;
        r[LG_BLUR_AT_3] = 1.0f;

        r[LG_FACE_WHITE] = 1.08f;
        r[LG_FACE_BLACK] = 0.125f;
        r[LG_FACE_SATURATION] = 1.06f;

        r[LG_RING_MASK] = 0.0f;
        r[LG_SHADOW_OPACITY] = 0.0f;
        r[LG_SHADOW_ALPHA] = 0.1f;

        r[LG_HIGHLIGHT] = 1.0f;
        r[LG_HIGHLIGHT_SPREAD] = hlSpread;
        r[LG_HIGHLIGHT_SATURATION] = 1.3333f;
        r[LG_HIGHLIGHT_GAIN] = 1.2667f;
        r[LG_HIGHLIGHT_LIFT] = 0.2f;
    }

    // Subtle press highlight feedback (passcode / quick actions only; 0.0 = 100% unmodified upstream)
    if (req->highlightBoost > 0.001f) {
        const float boost = Clamp01(req->highlightBoost);
        r[LG_FACE_VEIL] = Clamp01(r[LG_FACE_VEIL] + 0.14f * boost);
        r[LG_HIGHLIGHT] = 1.0f + 0.35f * boost;
    }

    // Exact `toneMatrix(white, black, saturation, veil)`
    const float luma[3] = { 0.2126f, 0.7152f, 0.0722f };
    auto fillTone = [&](simd_float4 out[3], float white, float black, float sat, float veil) {
        const float keep = 1.0f - veil;
        const float w = keep * black + veil;
        for (int row = 0; row < 3; ++row) {
            float c0 = keep * (luma[0] * (white - black - sat) + (row == 0 ? sat : 0.0f));
            float c1 = keep * (luma[1] * (white - black - sat) + (row == 1 ? sat : 0.0f));
            float c2 = keep * (luma[2] * (white - black - sat) + (row == 2 ? sat : 0.0f));
            out[row] = simd_make_float4(c0, c1, c2, w);
        }
    };
    fillTone(u->faceMatrix, r[LG_FACE_WHITE], r[LG_FACE_BLACK], r[LG_FACE_SATURATION], r[LG_FACE_VEIL]);
    fillTone(u->bleedMatrix, r[LG_BLEED_WHITE], r[LG_BLEED_BLACK], r[LG_BLEED_SATURATION], 0.0f);
    u->tintMatrix[0] = simd_make_float4(1.0f, 0.0f, 0.0f, 0.0f);
    u->tintMatrix[1] = simd_make_float4(0.0f, 1.0f, 0.0f, 0.0f);
    u->tintMatrix[2] = simd_make_float4(0.0f, 0.0f, 1.0f, 0.0f);

    // Coordinate mapping:
    // unitUV (0..1) covers visible viewport [0..viewW, 0..viewH] in surface-point space.
    // The full (unclipped) shape is centered at (fullW*0.5 - clipOffX, fullH*0.5 - clipOffY).
    u->fragmentTransform = simd_make_float4(viewW, viewH, 0.0f, 0.0f);
    const float usedU = (float)activePyrW / (float)texPyrW;
    const float usedV = (float)activePyrH / (float)texPyrH;
    u->mapTransform = simd_make_float4(usedU / viewW, usedV / viewH, 0.0f, 0.0f);

    u->density = fmaxf(0.05f, (float)activePyrW / viewW);
    u->pixel = pixel;
    u->melt = (multiCount >= 2) ? (req->meltPt > 0.1f ? req->meltPt : 6.0f) : 0.0f;
    u->soft = 0.0f;
    u->hasContent = 0;
    u->tintOut = dark ? 0 : 1;

    if (multiCount >= 2) {
        u->count = multiCount;
        for (int i = 0; i < multiCount; ++i) {
            const float hw = fmaxf(req->shapes[i][2], 1.0f);
            const float hh = fmaxf(req->shapes[i][3], 1.0f);
            const float cx = req->shapes[i][0] - clipOffX;
            const float cy = req->shapes[i][1] - clipOffY;
            const float maxRad = fminf(hw, hh);
            const float rad = (req->shapeRadii[i] < 0.0f)
                ? maxRad : fminf(fmaxf(req->shapeRadii[i], 0.0f), maxRad);
            u->shapes[i] = simd_make_float4(cx, cy, hw, hh);
            u->radii[i] = simd_make_float4(rad, rad, rad, rad);
        }
    } else {
        u->count = 1;
        const float hw = shapeW * 0.5f;
        const float hh = shapeH * 0.5f;
        const float cx = fullW * 0.5f - clipOffX;
        const float cy = fullH * 0.5f - clipOffY;
        const float maxRad = fminf(hw, hh);
        const float rad = (req->cornerRadiusPt < 0.0f) ? maxRad : fminf(fmaxf(req->cornerRadiusPt, 0.0f), maxRad);

        u->shapes[0] = simd_make_float4(cx, cy, hw, hh);
        u->radii[0] = simd_make_float4(rad, rad, rad, rad);
    }
}

static void UnpackLensPairQ8(double packedVal, float biasPt, float *outA, float *outB) {
    int32_t packed = (int32_t)llround(packedVal);
    if (packed <= 0) {
        *outA = 0.0f;
        *outB = 0.0f;
        return;
    }
    int32_t qa = ((packed >> 12) & 0xFFF) - 2048;
    int32_t qb = (packed & 0xFFF) - 2048;
    *outA = ((float)qa) * 0.125f + biasPt;
    *outB = ((float)qb) * 0.125f + biasPt;
}

} // namespace

BOOL LGBackboardRenderLens(id<MTLDevice> device,
                           id<MTLLibrary> explicitLibrary,
                           const uint8_t *embeddedMetallibBytes,
                           size_t embeddedMetallibSize,
                           id<MTLCommandBuffer> commandBuffer,
                           id<MTLTexture> sourceTexture,
                           id<MTLTexture> destinationTexture,
                           const LGBackboardLensRequest *request) {
    if (!device || !commandBuffer || !sourceTexture || !destinationTexture || !request) return NO;
    const NSUInteger origSrcW = sourceTexture.width;
    const NSUInteger origSrcH = sourceTexture.height;
    const NSUInteger dstTexW = destinationTexture.width;
    const NSUInteger dstTexH = destinationTexture.height;
    if (!origSrcW || !origSrcH || !dstTexW || !dstTexH) return NO;
    if (request->dstW < 4ULL || request->dstH < 4ULL) return NO;
    if (request->dstX + request->dstW > dstTexW || request->dstY + request->dstH > dstTexH) return NO;

    const double *lv = request->lens;
    const float wPt = (float)lv[1];
    const float hPt = (float)lv[2];
    if (!isfinite(wPt) || !isfinite(hPt) || wPt < 2.0f || hPt < 2.0f) return NO;

    const float radiusPt = isfinite(lv[3]) ? (float)lv[3] : -1.0f;
    const bool isRegular = (lv[4] >= 0.5);
    const bool isDark = (lv[5] >= 0.5);
    const float insetPt = (isfinite(lv[6]) && lv[6] > 0.0) ? fminf((float)lv[6], 24.0f) : 0.0f;
    float scale = (isfinite(lv[7]) && lv[7] >= 1.0 && lv[7] <= 4.0) ? (float)lv[7] : 3.0f;
    const float meltPt = (isfinite(lv[8]) && lv[8] > 0.1) ? (float)lv[8] : 6.0f;
    const float highlightBoost = (isfinite(lv[12]) && lv[12] > 0.0) ? Clamp01((float)lv[12]) : 0.0f;

    const float dW = (float)request->dstW;
    const float dH = (float)request->dstH;
    // Ironclad full-screen framebuffer rejection + widget-size upper bound
    const NSUInteger dstMin = dstTexW < dstTexH ? dstTexW : dstTexH;
    const NSUInteger dstMax = dstTexW > dstTexH ? dstTexW : dstTexH;
    if (dstMin >= 1050u && dstMax >= 1900u) return NO;
    const float expectedW = wPt * scale;
    const float expectedH = hPt * scale;
    const float maxAllowedW = fmaxf(expectedW * 1.45f + 128.0f, 192.0f);
    const float maxAllowedH = fmaxf(expectedH * 1.45f + 128.0f, 192.0f);
    if (dW > maxAllowedW || dH > maxAllowedH ||
        (float)dstTexW > maxAllowedW || (float)dstTexH > maxAllowedH) {
        return NO;
    }

    // Match proven GFTheseusResolveSurfaceRects mapping:
    // default to active local destination rect (handles slight QuartzCore blur expansion),
    // track uniform downscale animations, and preserve full geometry on screen-edge scroll clips.
    const float sx = dW / wPt;
    const float sy = dH / hPt;
    const float minAxisScale = fminf(sx, sy);
    const float maxAxisScale = fmaxf(sx, sy);
    if (!isfinite(minAxisScale) || !isfinite(maxAxisScale) || maxAxisScale < 0.15f) {
        return NO;
    }
    const float geomScale = scale;
    scale = fminf(maxAxisScale, geomScale);
    float fullW = dW;
    float fullH = dH;
    float clipOffX = 0.0f;
    float clipOffY = 0.0f;
    if (request->hasWorldOrigin) {
        const bool fullAxis = maxAxisScale >= 0.96f * geomScale && maxAxisScale <= 1.04f * geomScale;
        if (fullAxis && minAxisScale < maxAxisScale * 0.96f) {
            if (dW + 2.0f < expectedW) fullW = expectedW;
            if (dH + 2.0f < expectedH) fullH = expectedH;
            if (request->dstWorldX <= 4 && fullW > dW + 1.0f) clipOffX = fullW - dW;
            if (request->dstWorldY <= 4 && fullH > dH + 1.0f) clipOffY = fullH - dH;
            if (fullW != dW || fullH != dH) scale = geomScale;
        }
    }
    if (!isfinite(scale) || scale < 0.15f || scale > 4.0f) {
        return NO;
    }

    const uint64_t cropW = (request->srcCropW > 0 && request->srcCropX + request->srcCropW <= origSrcW)
        ? request->srcCropW : (origSrcW < request->dstW ? origSrcW : request->dstW);
    const uint64_t cropH = (request->srcCropH > 0 && request->srcCropY + request->srcCropH <= origSrcH)
        ? request->srcCropH : (origSrcH < request->dstH ? origSrcH : request->dstH);
    const uint64_t cropX = (request->srcCropX + cropW <= origSrcW) ? request->srcCropX : 0ULL;
    const uint64_t cropY = (request->srcCropY + cropH <= origSrcH) ? request->srcCropY : 0ULL;

    LGBackboardRenderRequest req{};
    memset(&req, 0, sizeof(req));
    req.widthPx = dW;
    req.heightPx = dH;
    req.fullWidthPx = fullW;
    req.fullHeightPx = fullH;
    req.clipOffsetX = clipOffX;
    req.clipOffsetY = clipOffY;
    req.cornerRadiusPt = radiusPt;
    req.pixelsPerPoint = scale;
    req.insetPt = insetPt;
    req.srcCropX = cropX;
    req.srcCropY = cropY;
    req.srcCropW = cropW;
    req.srcCropH = cropH;
    req.dstX = request->dstX;
    req.dstY = request->dstY;
    req.coversFullDestination = request->coversFullDestination;
    req.isDark = isDark;
    req.isRegular = isRegular;
    req.highlightBoost = highlightBoost;
    req.meltPt = meltPt;

    // Optional multi-capsule SDF merging (2..3 shapes, e.g. TabBar + standalone Search)
    const int reqShapes = (int)llround(lv[13]);
    if (reqShapes >= 2 && reqShapes <= 3) {
        int unpacked = 0;
        const float centerX = (fullW / scale) * 0.5f;
        const float centerY = (fullH / scale) * 0.5f;
        for (int i = 0; i < reqShapes; ++i) {
            double pXY = lv[14 + i * 2];
            double pZW = lv[15 + i * 2];
            if (pXY >= 1.0 && pZW >= 1.0) {
                float bx = 0.0f, by = 0.0f, bhw = 0.0f, bhh = 0.0f;
                UnpackLensPairQ8(pXY, 0.0f, &bx, &by);
                UnpackLensPairQ8(pZW, 256.0f, &bhw, &bhh);
                if (bhw >= 1.0f && bhh >= 1.0f) {
                    req.shapes[unpacked][0] = centerX + bx;
                    req.shapes[unpacked][1] = centerY + by;
                    req.shapes[unpacked][2] = bhw;
                    req.shapes[unpacked][3] = bhh;
                    req.shapeRadii[unpacked] = fminf(bhw, bhh);
                    ++unpacked;
                }
            }
        }
        if (unpacked >= 2) {
            req.shapeCount = unpacked;
        }
    }

    return LGBackboardRenderGlass(device, explicitLibrary, embeddedMetallibBytes, embeddedMetallibSize,
                                  commandBuffer, sourceTexture, destinationTexture, &req);
}

BOOL LGBackboardRenderGlass(id<MTLDevice> device,
                            id<MTLLibrary> explicitLibrary,
                            const uint8_t *embeddedMetallibBytes,
                            size_t embeddedMetallibSize,
                            id<MTLCommandBuffer> commandBuffer,
                            id<MTLTexture> sourceTexture,
                            id<MTLTexture> destinationTexture,
                            const LGBackboardRenderRequest *request) {
    if (!device || !commandBuffer || !sourceTexture || !destinationTexture || !request) return NO;
    if (request->widthPx <= 1.0f || request->heightPx <= 1.0f) return NO;
    const NSUInteger origSrcW = sourceTexture.width;
    const NSUInteger origSrcH = sourceTexture.height;
    const NSUInteger dstW = destinationTexture.width;
    const NSUInteger dstH = destinationTexture.height;
    if (!origSrcW || !origSrcH || !dstW || !dstH) return NO;

    const NSUInteger cropX = (NSUInteger)request->srcCropX;
    const NSUInteger cropY = (NSUInteger)request->srcCropY;
    const NSUInteger cropW = request->srcCropW > 0 ? (NSUInteger)request->srcCropW : origSrcW;
    const NSUInteger cropH = request->srcCropH > 0 ? (NSUInteger)request->srcCropH : origSrcH;
    if (cropX + cropW > origSrcW || cropY + cropH > origSrcH) return NO;

    // Cap pyramid mip0 resolution at <= 1024px (and <= 0.5x on large surfaces > 512px) for <0.15ms 120Hz speed
    NSUInteger pyrW = cropW;
    NSUInteger pyrH = cropH;
    if (pyrW > kMaxPyramidDim || pyrH > kMaxPyramidDim) {
        const float shrink = fminf((float)kMaxPyramidDim / (float)pyrW, (float)kMaxPyramidDim / (float)pyrH);
        pyrW = (NSUInteger)fmaxf(16.0f, floorf((float)pyrW * shrink));
        pyrH = (NSUInteger)fmaxf(16.0f, floorf((float)pyrH * shrink));
    }

    id<MTLRenderPipelineState> copyPipe = nil;
    id<MTLRenderPipelineState> blurPipe = nil;
    id<MTLRenderPipelineState> glassPipe = nil;
    id<MTLTexture> clearTex = nil;
    id<MTLTexture> mipTex = nil;
    {
        ScopedLock guard(&gLock);
        ResetLocked(device);
        id<MTLLibrary> lib = ResolveLibraryLocked(device, explicitLibrary, embeddedMetallibBytes, embeddedMetallibSize);
        if (!lib) return NO;
        if (!EnsureSharedPipelinesLocked(device, lib)) return NO;
        glassPipe = EnsureGlassPipelineLocked(device, lib, destinationTexture.pixelFormat);
        clearTex = EnsureClear1x1Locked(device);
        const uintptr_t cmdKey = (uintptr_t)(__bridge void *)commandBuffer;
        mipTex = AcquireMipLocked(device, pyrW, pyrH, cmdKey);
        copyPipe = gCopyPipe;
        blurPipe = gBlurPipe;
    }
    if (!copyPipe || !blurPipe || !glassPipe || !clearTex || !mipTex) return NO;

    const NSUInteger texW = mipTex.width;
    const NSUInteger texH = mipTex.height;
    if (pyrW > texW) pyrW = texW;
    if (pyrH > texH) pyrH = texH;

    // Pass 1: Copy cropped QuartzCore sourceTexture subrect into mip0 of mipTex
    const float invSrcW = 1.0f / (float)origSrcW;
    const float invSrcH = 1.0f / (float)origSrcH;
    const float u0 = (float)cropX * invSrcW;
    const float v0 = (float)cropY * invSrcH;
    const float du = (float)cropW * invSrcW;
    const float dv = (float)cropH * invSrcH;
    LGBackboardCopyUniforms copyU{};
    copyU.srcRect = simd_make_float4(u0, v0, du, dv);
    copyU.uvLimits = simd_make_float4(u0 + 0.5f * invSrcW,
                                      v0 + 0.5f * invSrcH,
                                      fmaxf(u0 + du - 0.5f * invSrcW, u0 + 0.5f * invSrcW),
                                      fmaxf(v0 + dv - 0.5f * invSrcH, v0 + 0.5f * invSrcH));

    MTLRenderPassDescriptor *copyPass = [MTLRenderPassDescriptor renderPassDescriptor];
    copyPass.colorAttachments[0].texture = mipTex;
    copyPass.colorAttachments[0].level = 0;
    copyPass.colorAttachments[0].loadAction = MTLLoadActionDontCare;
    copyPass.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLRenderCommandEncoder> copyEnc = [commandBuffer renderCommandEncoderWithDescriptor:copyPass];
    if (!copyEnc) return NO;
    MTLViewport copyVP = { 0.0, 0.0, (double)pyrW, (double)pyrH, 0.0, 1.0 };
    [copyEnc setViewport:copyVP];
    [copyEnc setRenderPipelineState:copyPipe];
    [copyEnc setFragmentTexture:sourceTexture atIndex:0];
    [copyEnc setFragmentBytes:&copyU length:sizeof(copyU) atIndex:0];
    [copyEnc drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
    [copyEnc endEncoding];

    // Pass 2: Build 13-tap diamond blur pyramid
    // - `clear` material uses blur=0.75 (max mip ~2.5) -> 4 levels
    // - `regular` material uses blur=5, fillBlur=8, bleedBlur=up to 160 -> up to 7 levels (exact upstream optics)
    const NSUInteger targetLevels = request->isRegular ? kMaxPyramidLevels : 4u;
    const NSUInteger maxLevels = mipTex.mipmapLevelCount < targetLevels ? mipTex.mipmapLevelCount : targetLevels;
    for (NSUInteger dstLvl = 1; dstLvl < maxLevels; ++dstLvl) {
        const NSUInteger srcLvl = dstLvl - 1;
        const NSUInteger srcW = (texW >> srcLvl) > 1 ? (texW >> srcLvl) : 1;
        const NSUInteger srcH = (texH >> srcLvl) > 1 ? (texH >> srcLvl) : 1;
        const NSUInteger dstActiveW = (pyrW >> dstLvl) > 1 ? (pyrW >> dstLvl) : 1;
        const NSUInteger dstActiveH = (pyrH >> dstLvl) > 1 ? (pyrH >> dstLvl) : 1;

        id<MTLTexture> dstView = [mipTex newTextureViewWithPixelFormat:kPyramidFormat
                                                           textureType:MTLTextureType2D
                                                                levels:NSMakeRange(dstLvl, 1)
                                                                slices:NSMakeRange(0, 1)];
        if (!dstView) break;
        MTLRenderPassDescriptor *bPass = [MTLRenderPassDescriptor renderPassDescriptor];
        bPass.colorAttachments[0].texture = dstView;
        bPass.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        bPass.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> bEnc = [commandBuffer renderCommandEncoderWithDescriptor:bPass];
        if (!bEnc) break;
        MTLViewport bVP = { 0.0, 0.0, (double)dstActiveW, (double)dstActiveH, 0.0, 1.0 };
        [bEnc setViewport:bVP];
        [bEnc setRenderPipelineState:blurPipe];
        [bEnc setFragmentTexture:mipTex atIndex:0];
        LGBlurUniforms blurU{};
        blurU.texelSize = simd_make_float2(1.0f / (float)srcW, 1.0f / (float)srcH);
        blurU.level = (float)srcLvl;
        [bEnc setFragmentBytes:&blurU length:sizeof(blurU) atIndex:0];
        [bEnc drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
        [bEnc endEncoding];
    }

    // Pass 3: Render unified @glass-hq/liquid-glass shader into QuartzCore destinationTexture
    LGGlassUniforms glassU{};
    BuildExactRecipeUniforms(request, pyrW, pyrH, texW, texH, &glassU);

    MTLRenderPassDescriptor *gPass = [MTLRenderPassDescriptor renderPassDescriptor];
    gPass.colorAttachments[0].texture = destinationTexture;
    gPass.colorAttachments[0].loadAction = request->coversFullDestination ? MTLLoadActionDontCare : MTLLoadActionLoad;
    gPass.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLRenderCommandEncoder> gEnc = [commandBuffer renderCommandEncoderWithDescriptor:gPass];
    if (!gEnc) return NO;
    MTLViewport gVP = {
        (double)request->dstX,
        (double)request->dstY,
        (double)request->widthPx,
        (double)request->heightPx,
        0.0,
        1.0
    };
    [gEnc setViewport:gVP];
    [gEnc setRenderPipelineState:glassPipe];
    [gEnc setFragmentTexture:mipTex atIndex:0];
    [gEnc setFragmentTexture:clearTex atIndex:1];
    [gEnc setFragmentBytes:&glassU length:sizeof(glassU) atIndex:0];
    [gEnc drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
    [gEnc endEncoding];
    return YES;
}

BOOL LGBackboardRenderClear(id<MTLDevice> device,
                            id<MTLLibrary> explicitLibrary,
                            const uint8_t *embeddedMetallibBytes,
                            size_t embeddedMetallibSize,
                            id<MTLCommandBuffer> commandBuffer,
                            id<MTLTexture> sourceTexture,
                            id<MTLTexture> destinationTexture,
                            const LGBackboardRenderRequest *request) {
    if (!request) return NO;
    LGBackboardRenderRequest copy = *request;
    copy.isRegular = false;
    return LGBackboardRenderGlass(device, explicitLibrary, embeddedMetallibBytes, embeddedMetallibSize,
                                  commandBuffer, sourceTexture, destinationTexture, &copy);
}

void LGBackboardRendererShutdown(void) {
    ScopedLock guard(&gLock);
    gDevice = nil;
    gEmbeddedLib = nil;
    gEmbeddedPtr = nullptr;
    gEmbeddedLen = 0;
    gCopyPipe = nil;
    gBlurPipe = nil;
    gGlassPipes = nil;
    gClear1x1 = nil;
    for (uint32_t i = 0; i < kMipCacheSlots; ++i) {
        gMipCache[i].tex = nil;
        gMipCache[i].w = 0;
        gMipCache[i].h = 0;
        gMipCache[i].lastUse = 0;
        gMipCache[i].lastCmdKey = 0;
    }
}
