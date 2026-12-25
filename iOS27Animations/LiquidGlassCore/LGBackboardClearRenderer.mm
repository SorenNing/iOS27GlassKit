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

static constexpr uint32_t kMipCacheSlots = 24;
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
static id<MTLRenderPipelineState> gLensReducePipe = nil;
static id<MTLRenderPipelineState> gLensBlurPipe = nil;
static NSMutableDictionary<NSNumber *, id<MTLRenderPipelineState>> *gLensGlassPipes = nil;
static id<MTLTexture> gClear1x1 = nil;
static LGMipSlot gMipCache[kMipCacheSlots] = {};
static uint64_t gMipUseTick = 0;
static constexpr uint32_t kLensScratchSlots = 18;
struct LGLensScratchSlot {
    id<MTLTexture> tex = nil;
    NSUInteger w = 0;
    NSUInteger h = 0;
    MTLPixelFormat fmt = MTLPixelFormatInvalid;
    uint64_t lastUse = 0;
    uintptr_t lastCmdKey = 0;
};
static LGLensScratchSlot gLensScratch[kLensScratchSlots] = {};
static uint64_t gLensScratchTick = 0;
static uint32_t gLensFrameSeed = 0;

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
    gLensReducePipe = nil;
    gLensBlurPipe = nil;
    gLensGlassPipes = [NSMutableDictionary dictionary];
    gClear1x1 = nil;
    for (uint32_t i = 0; i < kMipCacheSlots; ++i) {
        gMipCache[i].tex = nil;
        gMipCache[i].w = 0;
        gMipCache[i].h = 0;
        gMipCache[i].lastUse = 0;
        gMipCache[i].lastCmdKey = 0;
    }
    for (uint32_t i = 0; i < kLensScratchSlots; ++i) {
        gLensScratch[i].tex = nil;
        gLensScratch[i].w = 0;
        gLensScratch[i].h = 0;
        gLensScratch[i].fmt = MTLPixelFormatInvalid;
        gLensScratch[i].lastUse = 0;
        gLensScratch[i].lastCmdKey = 0;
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
    gLensReducePipe = nil;
    gLensBlurPipe = nil;
    [gLensGlassPipes removeAllObjects];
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
    int fallbackMatch = -1;
    uint32_t lruIdx = 0;
    uint64_t lruTick = UINT64_MAX;
    for (uint32_t i = 0; i < kMipCacheSlots; ++i) {
        if (gMipCache[i].tex && gMipCache[i].w == w && gMipCache[i].h == h) {
            if (gMipCache[i].lastCmdKey != cmdKey) {
                gMipCache[i].lastUse = tick;
                gMipCache[i].lastCmdKey = cmdKey;
                return gMipCache[i].tex;
            }
            if (fallbackMatch < 0) fallbackMatch = (int)i;
        }
        if (gMipCache[i].lastCmdKey != cmdKey && gMipCache[i].lastUse < lruTick) {
            lruTick = gMipCache[i].lastUse;
            lruIdx = i;
        }
    }
    if (lruTick == UINT64_MAX && fallbackMatch >= 0) {
        gMipCache[fallbackMatch].lastUse = tick;
        return gMipCache[fallbackMatch].tex;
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
    if (tex) {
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
    const float side = fminf(shapeW, shapeH);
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

        // Exact upstream recipe.ts shadow when outer padding is available (0.04*0.3=0.012 on small pills!)
        r[LG_SHADOW_OPACITY] = (inset > 0.5f) ? Lerp(0.04f, dark ? 0.6f : 0.4f, large) : 0.0f;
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
    u->melt = 0.0f;
    u->soft = 0.0f;
    u->count = 1;
    u->hasContent = 0;
    u->tintOut = dark ? 0 : 1;

    const float hw = shapeW * 0.5f;
    const float hh = shapeH * 0.5f;
    const float cx = fullW * 0.5f - clipOffX;
    const float cy = fullH * 0.5f - clipOffY;
    const float maxRad = fminf(hw, hh);
    const float rad = (req->cornerRadiusPt < 0.0f) ? maxRad : fminf(fmaxf(req->cornerRadiusPt, 0.0f), maxRad);

    u->shapes[0] = simd_make_float4(cx, cy, hw, hh);
    u->radii[0] = simd_make_float4(rad, rad, rad, rad);
}

static id<MTLRenderPipelineState> EnsureLensGlassPipelineLocked(id<MTLDevice> device,
                                                                id<MTLLibrary> lib,
                                                                MTLPixelFormat destFormat) {
    NSNumber *key = @(static_cast<NSUInteger>(destFormat));
    id<MTLRenderPipelineState> cached = gLensGlassPipes[key];
    if (cached) return cached;
    id<MTLFunction> vert = [lib newFunctionWithName:@"lgLensCoverVertex"];
    id<MTLFunction> frag = [lib newFunctionWithName:@"lgLensGlassFragment"];
    if (!vert || !frag) return nil;
    MTLRenderPipelineDescriptor *desc = [MTLRenderPipelineDescriptor new];
    desc.vertexFunction = vert;
    desc.fragmentFunction = frag;
    desc.colorAttachments[0].pixelFormat = destFormat;
    desc.colorAttachments[0].blendingEnabled = NO;
    NSError *err = nil;
    id<MTLRenderPipelineState> pso = [device newRenderPipelineStateWithDescriptor:desc error:&err];
    if (pso) gLensGlassPipes[key] = pso;
    return pso;
}

static bool EnsureLensBlurPipelinesLocked(id<MTLDevice> device, id<MTLLibrary> lib) {
    if (gLensReducePipe && gLensBlurPipe) return true;
    id<MTLFunction> vert = [lib newFunctionWithName:@"lgLensCoverVertex"];
    id<MTLFunction> reduceFrag = [lib newFunctionWithName:@"lgLensReduceFragment"];
    id<MTLFunction> blurFrag = [lib newFunctionWithName:@"lgLensBlurFragment"];
    if (!vert || !reduceFrag || !blurFrag) return false;
    NSError *err = nil;
    MTLRenderPipelineDescriptor *rDesc = [MTLRenderPipelineDescriptor new];
    rDesc.vertexFunction = vert;
    rDesc.fragmentFunction = reduceFrag;
    rDesc.colorAttachments[0].pixelFormat = kPyramidFormat;
    gLensReducePipe = [device newRenderPipelineStateWithDescriptor:rDesc error:&err];
    if (!gLensReducePipe) return false;

    MTLRenderPipelineDescriptor *bDesc = [MTLRenderPipelineDescriptor new];
    bDesc.vertexFunction = vert;
    bDesc.fragmentFunction = blurFrag;
    bDesc.colorAttachments[0].pixelFormat = kPyramidFormat;
    gLensBlurPipe = [device newRenderPipelineStateWithDescriptor:bDesc error:&err];
    return gLensBlurPipe != nil;
}

static id<MTLTexture> AcquireLensScratchLocked(id<MTLDevice> device,
                                               NSUInteger w,
                                               NSUInteger h,
                                               uintptr_t cmdKey,
                                               id<MTLTexture> excludeA,
                                               id<MTLTexture> excludeB) {
    if (w < 1) w = 1;
    if (h < 1) h = 1;
    const uint64_t tick = ++gLensScratchTick;
    uint32_t lruIdx = 0;
    uint64_t lruTick = UINT64_MAX;
    for (uint32_t i = 0; i < kLensScratchSlots; ++i) {
        id<MTLTexture> t = gLensScratch[i].tex;
        if (t && t != excludeA && t != excludeB &&
            gLensScratch[i].w == w && gLensScratch[i].h == h && gLensScratch[i].fmt == kPyramidFormat) {
            if (gLensScratch[i].lastCmdKey != cmdKey) {
                gLensScratch[i].lastUse = tick;
                gLensScratch[i].lastCmdKey = cmdKey;
                return t;
            }
        }
        if (t != excludeA && t != excludeB && gLensScratch[i].lastUse < lruTick) {
            lruTick = gLensScratch[i].lastUse;
            lruIdx = i;
        }
    }
    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:kPyramidFormat
                                                                                    width:w
                                                                                   height:h
                                                                                mipmapped:NO];
    desc.usage = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
    desc.storageMode = MTLStorageModePrivate;
    id<MTLTexture> tex = [device newTextureWithDescriptor:desc];
    if (tex) {
        gLensScratch[lruIdx].tex = tex;
        gLensScratch[lruIdx].w = w;
        gLensScratch[lruIdx].h = h;
        gLensScratch[lruIdx].fmt = kPyramidFormat;
        gLensScratch[lruIdx].lastUse = tick;
        gLensScratch[lruIdx].lastCmdKey = cmdKey;
    }
    return tex;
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
    if (request->dstW < 2ULL || request->dstH < 2ULL) return NO;
    if (request->dstX + request->dstW > dstTexW || request->dstY + request->dstH > dstTexH) return NO;

    const double *lv = request->lens;
    const float wPt = (float)lv[1];
    const float hPt = (float)lv[2];
    if (!isfinite(wPt) || !isfinite(hPt) || wPt < 1.0f || hPt < 1.0f) return NO;

    const NSUInteger srcActW = (request->srcActiveW > 0 && request->srcActiveW <= origSrcW) ? (NSUInteger)request->srcActiveW : origSrcW;
    const NSUInteger srcActH = (request->srcActiveH > 0 && request->srcActiveH <= origSrcH) ? (NSUInteger)request->srcActiveH : origSrcH;
    const float dW = (float)request->dstW;
    const float dH = (float)request->dstH;
    const float scaleX = dW / wPt;
    const float scaleY = dH / hPt;
    if (!isfinite(scaleX) || !isfinite(scaleY) || scaleX < 0.25f || scaleY < 0.25f || scaleX > 12.0f || scaleY > 12.0f) {
        return NO;
    }
    const float avgScale = sqrtf(scaleX * scaleY);
    const float minSidePt = fminf(wPt, hPt);

    LGLensUniforms u{};
    memset(&u, 0, sizeof(u));
    u.toPoint = simd_make_float4(1.0f / scaleX, 0.0f, 0.0f, 1.0f / scaleY);
    u.toPixel = simd_make_float4(scaleX, 0.0f, 0.0f, scaleY);
    u.pointOffset = simd_make_float2(-wPt * 0.5f, -hPt * 0.5f);
    u.pixelOffset = simd_make_float2(dW * 0.5f, dH * 0.5f);
    u.origin = simd_make_float2(-(float)request->dstX, -(float)request->dstY);
    u.source = simd_make_float2(-(float)request->srcCropX, -(float)request->srcCropY);
    u.sourceSize = simd_make_float2((float)srcActW, (float)srcActH);
    u.halfSize = simd_make_float2(wPt * 0.5f, hPt * 0.5f);

    if (request->hasColorMatrix) {
        const double *cm = request->colorMatrix;
        u.red = simd_make_float4((float)cm[0], (float)cm[1], (float)cm[2], (float)cm[4]);
        u.green = simd_make_float4((float)cm[5], (float)cm[6], (float)cm[7], (float)cm[9]);
        u.blue = simd_make_float4((float)cm[10], (float)cm[11], (float)cm[12], (float)cm[14]);
    } else {
        u.red = simd_make_float4(1.0f, 0.0f, 0.0f, 0.0f);
        u.green = simd_make_float4(0.0f, 1.0f, 0.0f, 0.0f);
        u.blue = simd_make_float4(0.0f, 0.0f, 1.0f, 0.0f);
    }

    float radiusPt = (float)lv[3];
    if (!isfinite(radiusPt) || radiusPt < 0.0f) radiusPt = minSidePt * 0.5f;
    if (radiusPt > minSidePt * 0.5f) radiusPt = minSidePt * 0.5f;
    u.radius = radiusPt;

    const float bend = isfinite(lv[4]) ? fmaxf(0.0f, (float)lv[4]) : 0.0f;
    const float band = isfinite(lv[5]) ? fmaxf(0.01f, (float)lv[5]) : 12.0f;
    const float blurPt = isfinite(lv[6]) ? fmaxf(0.0f, (float)lv[6]) : 0.0f;
    const float dispersion = isfinite(lv[7]) ? fmaxf(0.0f, (float)lv[7]) : 0.0f;
    const float magnify = (isfinite(lv[8]) && lv[8] > 0.1) ? (float)lv[8] : 1.0f;
    const float fringe = isfinite(lv[9]) ? fmaxf(0.0f, (float)lv[9]) : 0.0f;
    const float fringeBand = (isfinite(lv[10]) && lv[10] > 0.01) ? (float)lv[10] : 0.01f;
    const float clearMix = isfinite(lv[11]) ? Clamp01((float)lv[11]) : 0.0f;
    const float dim = isfinite(lv[12]) ? fmaxf(0.0f, (float)lv[12]) : 0.0f;
    const float cut = isfinite(lv[13]) ? fmaxf(0.0f, (float)lv[13]) : 0.0f;

    u.bend = fminf(bend, minSidePt * 0.45f);
    u.band = fminf(band, minSidePt * 0.5f);
    u.blur = blurPt;
    u.dispersion = dispersion;
    u.magnify = magnify;
    u.fringe = fringe;
    u.fringeBand = fringeBand;
    u.clear = clearMix;
    u.dim = dim;
    u.cut = cut;

    int bubbleCount = 0;
    for (int i = 0; i < 3; ++i) {
        double pXY = lv[14 + i * 2];
        double pZW = lv[15 + i * 2];
        if (pXY >= 1.0 && pZW >= 1.0) {
            float bx = 0.0f, by = 0.0f, bhw = 0.0f, bhh = 0.0f;
            UnpackLensPairQ8(pXY, 0.0f, &bx, &by);
            UnpackLensPairQ8(pZW, 256.0f, &bhw, &bhh);
            if (bhw > 1.0f && bhh > 1.0f) {
                u.bubbles[bubbleCount++] = simd_make_float4(bx, by, bhw, bhh);
            }
        } else {
            break;
        }
    }
    u.count = bubbleCount;
    if (bubbleCount > 1) {
        float bSide = 2.0f * fminf(u.bubbles[0].z, u.bubbles[0].w);
        u.radius = bSide * 0.5f;
        u.bend = fminf(u.bend, bSide * 0.45f);
        u.band = fminf(u.band, bSide * 0.5f);
    }

    id<MTLRenderPipelineState> reducePipe = nil;
    id<MTLRenderPipelineState> blurPipe = nil;
    id<MTLRenderPipelineState> glassPipe = nil;
    id<MTLTexture> blurredTex = sourceTexture;
    id<MTLTexture> softTex = sourceTexture;
    id<MTLTexture> scratchA = nil;
    id<MTLTexture> scratchB = nil;
    id<MTLTexture> scratchSoft = nil;

    const bool needBlur = (blurPt > 0.1f);
    const bool largeBlur = (blurPt > 2.2f && clearMix <= 0.0f);
    const float maxSigmaPx = (largeBlur ? (blurPt * 2.0f) : (blurPt * 0.9f)) * avgScale;
    NSUInteger factor = 1;
    if (needBlur) {
        if (maxSigmaPx < 3.0f) factor = 1;
        else if (maxSigmaPx < 9.0f) factor = 2;
        else if (maxSigmaPx < 22.0f) factor = 4;
        else factor = 8;
    }
    const NSUInteger rw = needBlur ? ((srcActW + factor - 1u) / factor) : srcActW;
    const NSUInteger rh = needBlur ? ((srcActH + factor - 1u) / factor) : srcActH;

    {
        ScopedLock guard(&gLock);
        ResetLocked(device);
        id<MTLLibrary> lib = ResolveLibraryLocked(device, explicitLibrary, embeddedMetallibBytes, embeddedMetallibSize);
        if (!lib) return NO;
        glassPipe = EnsureLensGlassPipelineLocked(device, lib, destinationTexture.pixelFormat);
        if (!glassPipe) return NO;
        u.seed = (float)((++gLensFrameSeed) & 0xFFu);
        if (needBlur) {
            if (!EnsureLensBlurPipelinesLocked(device, lib)) return NO;
            reducePipe = gLensReducePipe;
            blurPipe = gLensBlurPipe;
            const uintptr_t cmdKey = (uintptr_t)(__bridge void *)commandBuffer;
            scratchA = AcquireLensScratchLocked(device, rw, rh, cmdKey, nil, nil);
            scratchB = AcquireLensScratchLocked(device, rw, rh, cmdKey, scratchA, nil);
            if (!scratchA || !scratchB) return NO;
            if (clearMix <= 0.0f) {
                scratchSoft = AcquireLensScratchLocked(device, rw, rh, cmdKey, scratchA, scratchB);
            }
        }
    }

    u.pixelsPerTexel = (float)factor;
    if (needBlur && reducePipe && blurPipe && scratchA && scratchB) {
        auto runPass = ^(id<MTLTexture> dst, id<MTLTexture> src, id<MTLRenderPipelineState> pipe, const LGLensBlurUniforms &bu) {
            MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
            rp.colorAttachments[0].texture = dst;
            rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
            rp.colorAttachments[0].storeAction = MTLStoreActionStore;
            id<MTLRenderCommandEncoder> enc = [commandBuffer renderCommandEncoderWithDescriptor:rp];
            if (!enc) return;
            MTLViewport vp = { 0.0, 0.0, (double)dst.width, (double)dst.height, 0.0, 1.0 };
            [enc setViewport:vp];
            [enc setRenderPipelineState:pipe];
            [enc setFragmentTexture:src atIndex:0];
            [enc setFragmentBytes:&bu length:sizeof(bu) atIndex:0];
            [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
            [enc endEncoding];
        };

        // Pass 1: Reduce active source into scratchA
        LGLensBlurUniforms ru{};
        ru.origin = simd_make_float2(0.0f, 0.0f);
        ru.size = simd_make_float2((float)srcActW, (float)srcActH);
        ru.step = simd_make_float2(0.0f, 0.0f);
        ru.sigma = 0.0f;
        ru.factor = (float)factor;
        runPass(scratchA, sourceTexture, reducePipe, ru);

        const float baseSigma = fmaxf(0.45f, (blurPt * avgScale) / (float)factor);
        LGLensBlurUniforms bh{};
        bh.origin = simd_make_float2(0.0f, 0.0f);
        bh.size = simd_make_float2((float)rw, (float)rh);
        bh.step = simd_make_float2(1.0f, 0.0f);
        bh.sigma = baseSigma;
        bh.factor = (float)factor;

        if (!largeBlur && clearMix <= 0.0f && scratchSoft) {
            // Small blur (<= 2.2pt): keep reduced scratchA as sharp-reduced `softTex`, blur into `scratchSoft`
            runPass(scratchB, scratchA, blurPipe, bh);
            LGLensBlurUniforms bv = bh;
            bv.step = simd_make_float2(0.0f, 1.0f);
            runPass(scratchSoft, scratchB, blurPipe, bv);
            blurredTex = scratchSoft;
            softTex = scratchA;
        } else {
            // Pass 2a/2b: Separable Gaussian H -> scratchB, V -> scratchA
            runPass(scratchB, scratchA, blurPipe, bh);
            LGLensBlurUniforms bv = bh;
            bv.step = simd_make_float2(0.0f, 1.0f);
            runPass(scratchA, scratchB, blurPipe, bv);
            blurredTex = scratchA;

            if (largeBlur && scratchSoft) {
                // Wide frosted blur (1.8x sigma) for smooth edge-to-center depth falloff
                LGLensBlurUniforms sh = bh;
                sh.sigma = fmaxf(0.8f, baseSigma * 1.8f);
                runPass(scratchB, scratchA, blurPipe, sh);
                LGLensBlurUniforms sv = sh;
                sv.step = simd_make_float2(0.0f, 1.0f);
                runPass(scratchSoft, scratchB, blurPipe, sv);
                softTex = scratchSoft;
            } else {
                softTex = blurredTex;
            }
        }
    }

    // Final Pass: Optical refraction + chromatic dispersion + dark dim + color matrix + dither
    MTLRenderPassDescriptor *gPass = [MTLRenderPassDescriptor renderPassDescriptor];
    gPass.colorAttachments[0].texture = destinationTexture;
    gPass.colorAttachments[0].loadAction = request->coversFullDestination ? MTLLoadActionDontCare : MTLLoadActionLoad;
    gPass.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLRenderCommandEncoder> gEnc = [commandBuffer renderCommandEncoderWithDescriptor:gPass];
    if (!gEnc) return NO;
    MTLViewport gVP = {
        (double)request->dstX,
        (double)request->dstY,
        (double)request->dstW,
        (double)request->dstH,
        0.0,
        1.0
    };
    [gEnc setViewport:gVP];
    [gEnc setRenderPipelineState:glassPipe];
    [gEnc setFragmentTexture:sourceTexture atIndex:0];
    [gEnc setFragmentTexture:blurredTex atIndex:1];
    [gEnc setFragmentTexture:softTex atIndex:2];
    [gEnc setFragmentBytes:&u length:sizeof(u) atIndex:0];
    [gEnc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [gEnc endEncoding];
    return YES;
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
    const bool hasSubClip =
        fabsf(request->clipOffsetX) > 1.0f ||
        fabsf(request->clipOffsetY) > 1.0f ||
        (request->fullWidthPx > request->widthPx + 2.0f) ||
        (request->fullHeightPx > request->heightPx + 2.0f);
    if (!hasSubClip && request->widthPx >= 8.0f && request->heightPx >= 8.0f) {
        const float scale = (request->pixelsPerPoint >= 1.0f && request->pixelsPerPoint <= 4.0f)
            ? request->pixelsPerPoint : 3.0f;
        const float wPt = request->widthPx / scale;
        const float hPt = request->heightPx / scale;
        const float sidePt = fminf(wPt, hPt);
        const float halfShort = sidePt * 0.5f;
        const float radPt = (request->cornerRadiusPt < 0.0f)
            ? halfShort : fminf(fmaxf(request->cornerRadiusPt, 0.0f), halfShort);
        const bool dark = request->isDark;

        LGBackboardLensRequest lr{};
        memset(&lr, 0, sizeof(lr));
        lr.srcActiveW = request->srcCropW > 0 ? (request->srcCropX + request->srcCropW) : sourceTexture.width;
        lr.srcActiveH = request->srcCropH > 0 ? (request->srcCropY + request->srcCropH) : sourceTexture.height;
        lr.srcCropX = request->srcCropX;
        lr.srcCropY = request->srcCropY;
        lr.dstX = request->dstX;
        lr.dstY = request->dstY;
        lr.dstW = (uint64_t)llroundf(request->widthPx);
        lr.dstH = (uint64_t)llroundf(request->heightPx);
        lr.coversFullDestination = request->coversFullDestination;

        lr.lens[0] = 26.0625;
        lr.lens[1] = (double)wPt;
        lr.lens[2] = (double)hPt;
        lr.lens[3] = (double)radPt;
        lr.lens[4] = (double)fminf(sidePt * 0.38f, 13.0f); // bend
        lr.lens[5] = (double)fminf(sidePt * 0.48f, 20.0f); // band
        lr.lens[6] = 1.65;                                  // crisp clear blur
        lr.lens[7] = 0.22;                                  // dispersion
        lr.lens[8] = 1.022;                                 // magnify
        lr.lens[9] = sidePt >= 60.0f ? 1.15 : 0.0;          // edge fringe
        lr.lens[10] = (double)fminf(sidePt * 0.35f, 12.0f); // fringeBand
        lr.lens[11] = 0.36;                                 // clearMix
        lr.lens[12] = dark ? 0.14 : 0.0;                    // dark glass dim
        lr.lens[13] = 0.0;                                  // clipped by CABackdropLayer continuous cornerRadius

        // Exact clear glass tone colorMatrix
        const double white = dark ? 0.92 : 1.06;
        const double black = dark ? 0.04 : 0.09;
        const double sat = dark ? 1.12 : 1.10;
        const double veil = dark ? 0.02 : 0.04;
        const double keep = 1.0 - veil;
        const double off = keep * black + veil;
        const double span = white - black - sat;
        const double lrW = 0.2126, lgW = 0.7152, lbW = 0.0722;
        lr.colorMatrix[0]  = keep * (lrW * span + sat); lr.colorMatrix[1]  = keep * (lgW * span);       lr.colorMatrix[2]  = keep * (lbW * span);       lr.colorMatrix[4]  = off;
        lr.colorMatrix[5]  = keep * (lrW * span);       lr.colorMatrix[6]  = keep * (lgW * span + sat); lr.colorMatrix[7]  = keep * (lbW * span);       lr.colorMatrix[9]  = off;
        lr.colorMatrix[10] = keep * (lrW * span);       lr.colorMatrix[11] = keep * (lgW * span);       lr.colorMatrix[12] = keep * (lbW * span + sat); lr.colorMatrix[14] = off;
        lr.colorMatrix[18] = 1.0;
        lr.hasColorMatrix = true;

        if (LGBackboardRenderLens(device, explicitLibrary, embeddedMetallibBytes, embeddedMetallibSize,
                                  commandBuffer, sourceTexture, destinationTexture, &lr)) {
            return YES;
        }
    }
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
    gLensReducePipe = nil;
    gLensBlurPipe = nil;
    gLensGlassPipes = nil;
    gClear1x1 = nil;
    for (uint32_t i = 0; i < kMipCacheSlots; ++i) {
        gMipCache[i].tex = nil;
        gMipCache[i].w = 0;
        gMipCache[i].h = 0;
        gMipCache[i].lastUse = 0;
        gMipCache[i].lastCmdKey = 0;
    }
    for (uint32_t i = 0; i < kLensScratchSlots; ++i) {
        gLensScratch[i].tex = nil;
        gLensScratch[i].w = 0;
        gLensScratch[i].h = 0;
        gLensScratch[i].fmt = MTLPixelFormatInvalid;
        gLensScratch[i].lastUse = 0;
        gLensScratch[i].lastCmdKey = 0;
    }
}
