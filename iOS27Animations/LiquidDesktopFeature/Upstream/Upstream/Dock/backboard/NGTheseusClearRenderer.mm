#import "NGTheseusClearRenderer.h"
#include "NGExactCache.h"
#import <dispatch/dispatch.h>
#import <os/lock.h>
#include <atomic>
#include <math.h>
#include <new>
#include <pthread.h>
#include <string.h>

#ifndef NG_TESTING
#include "NGTheseusMetallib.inc"
#endif

namespace {

struct ScopedUnfairLock {
    os_unfair_lock *lock;
    explicit ScopedUnfairLock(os_unfair_lock *l) : lock(l) { os_unfair_lock_lock(lock); }
    ~ScopedUnfairLock() { os_unfair_lock_unlock(lock); }
};

struct PipelineSet {
    id<MTLRenderPipelineState> composite;
};

struct RenderUniformSet {
    NGTheseusGlassParams glass;
};

static RenderUniformSet BuildRenderUniformSet(const NGRenderUniformKey &key) {
    RenderUniformSet value{};
    NGTheseusBuildClearParams(key.width, key.height, key.radius, key.scale,
                             key.isDark, key.continuousCapsule, false, &value.glass);
    return value;
}

static NGExactCache<NGRenderUniformKey, RenderUniformSet, 4> gUniformCache;
struct UniformBufferEntry {
    NGRenderUniformKey key{};
    id<MTLBuffer> buffer = nil;
    uint64_t used = 0;
    bool valid = false;
};
static UniformBufferEntry gUniformBuffers[4]{};
static uint64_t gUniformBufferSeq = 0;
static UniformBufferEntry *gLastUniformBuffer = &gUniformBuffers[0];
static PipelineSet gLastPipelines{};
static id<MTLLibrary> gPipelineLibrary = nil;
static MTLPixelFormat gLastDestFormat = MTLPixelFormatInvalid;

static os_unfair_lock gRenderLock = OS_UNFAIR_LOCK_INIT;
static id<MTLDevice> gDevice = nil;
static id<MTLLibrary> gEmbeddedLibrary = nil;
static bool gEmbeddedAttempted = false;
static id<MTLBuffer> gQuadBuffer = nil;
static id<MTLBuffer> gZeroMergeBuffer = nil;
static id<MTLTexture> gClear1x1 = nil;
static NSMutableDictionary<NSNumber *, NSArray *> *gPipelinesByFormat = nil;

// A thread retains at most one resource set. Never cache per-frame textures or
// command buffers. An epoch invalidates every set on device/library changes.
static std::atomic<uint64_t> gRenderResourceEpoch{1};

struct DockThreadState {
    MTLRenderPassDescriptor *pass = nil;
    uint64_t epoch = 0;
    id<MTLDevice> device = nil;
    id<MTLLibrary> explicitLibrary = nil;
    MTLPixelFormat format = MTLPixelFormatInvalid;
    NGRenderUniformKey key{};
    PipelineSet pipes{};
    id<MTLBuffer> quad = nil;
    id<MTLBuffer> zeroMerge = nil;
    id<MTLBuffer> uniforms = nil;
    id<MTLTexture> clear = nil;

    void invalidate() {
        epoch = 0;
        device = nil;
        explicitLibrary = nil;
        pipes = {};
        quad = nil;
        zeroMerge = nil;
        uniforms = nil;
        clear = nil;
    }
};

static pthread_key_t gDockThreadKey;
static bool gDockThreadKeyReady = false;

static void ReleaseDockThreadState(void *raw) {
    delete static_cast<DockThreadState *>(raw);
}

static DockThreadState *CurrentDockThreadState(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gDockThreadKeyReady = pthread_key_create(&gDockThreadKey, ReleaseDockThreadState) == 0;
    });
    if (!gDockThreadKeyReady) return nullptr;
    if (void *raw = pthread_getspecific(gDockThreadKey)) {
        return static_cast<DockThreadState *>(raw);
    }
    DockThreadState *state = new (std::nothrow) DockThreadState;
    if (!state) return nullptr;
    if (pthread_setspecific(gDockThreadKey, state) != 0) {
        delete state;
        return nullptr;
    }
    return state;
}

static MTLRenderPassDescriptor *CreateDockPassDesc(void) {
    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].loadAction = MTLLoadActionClear;
    pass.colorAttachments[0].clearColor = MTLClearColorMake(0.0, 0.0, 0.0, 0.0);
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    return pass;
}

static MTLRenderPassDescriptor *ThreadLocalDockPassDesc(DockThreadState *state) {
    if (!state) return CreateDockPassDesc();
    if (!state->pass) state->pass = CreateDockPassDesc();
    // A nested encode must not overwrite the outer encoder's attachment.
    return state->pass.colorAttachments[0].texture ? CreateDockPassDesc() : state->pass;
}

static constexpr float kTintSpectrum = 0.5f;
static constexpr float kBlurSoftnessPt = 0.33f;
static constexpr float kClearFullBlurSigmaPt = 1.31f;
static constexpr float kClearDetailShare = 0.5f;
static constexpr float kClearCoarseShare = 1.0f;

static void ClearUniformBuffersLocked(void) {
    for (auto &e : gUniformBuffers) {
        e.buffer = nil;
        e.used = 0;
        e.valid = false;
    }
    gUniformBufferSeq = 0;
    gLastUniformBuffer = &gUniformBuffers[0];
}

static void ResetDeviceCacheLocked(id<MTLDevice> device) {
    if (gDevice == device) return;
    gRenderResourceEpoch.fetch_add(1, std::memory_order_acq_rel);
    gDevice = device;
    gEmbeddedLibrary = nil;
    gEmbeddedAttempted = false;
    gQuadBuffer = nil;
    gZeroMergeBuffer = nil;
    gClear1x1 = nil;
    gPipelinesByFormat = [NSMutableDictionary dictionary];
    gUniformCache.clear();
    ClearUniformBuffersLocked();
    gLastPipelines = {};
    gPipelineLibrary = nil;
    gLastDestFormat = MTLPixelFormatInvalid;
}

static id<MTLBuffer> EnsureUniformBufferLocked(id<MTLDevice> device,
                                               const NGRenderUniformKey &key,
                                               NGTheseusGlassParams *outFallback) {
    UniformBufferEntry &mru = *gLastUniformBuffer;
    if (mru.valid && mru.key == key && mru.buffer) {
        mru.used = ++gUniformBufferSeq;
        return mru.buffer;
    }
    UniformBufferEntry *victim = &gUniformBuffers[0];
    for (auto &e : gUniformBuffers) {
        if (&e != &mru && e.valid && e.key == key && e.buffer) {
            e.used = ++gUniformBufferSeq;
            gLastUniformBuffer = &e;
            return e.buffer;
        }
        if (!e.valid || (victim->valid && e.used < victim->used)) victim = &e;
    }
    const RenderUniformSet &uniforms = gUniformCache.get(key, BuildRenderUniformSet);
    id<MTLBuffer> buf = [device newBufferWithBytes:&uniforms.glass
                                           length:sizeof(uniforms.glass)
                                          options:MTLResourceStorageModeShared];
    if (buf) {
        victim->key = key;
        victim->buffer = buf;
        victim->used = ++gUniformBufferSeq;
        victim->valid = true;
        gLastUniformBuffer = victim;
        return buf;
    }
    if (outFallback) *outFallback = uniforms.glass;
    return nil;
}

static id<MTLLibrary> EnsureLibraryLocked(id<MTLDevice> device, id<MTLLibrary> explicitLibrary) {
    if (explicitLibrary) return explicitLibrary;
#ifndef NG_TESTING
    if (!gEmbeddedAttempted) {
        gEmbeddedAttempted = true;
        if (kNGTheseusMetallibSize > 4) {
            dispatch_data_t data = dispatch_data_create(kNGTheseusMetallibBytes, kNGTheseusMetallibSize,
                                                        nil, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
            NSError *error = nil;
            gEmbeddedLibrary = [device newLibraryWithData:data error:&error];
        }
    }
    return gEmbeddedLibrary;
#else
    (void)device;
    return nil;
#endif
}

static id<MTLBuffer> EnsureQuadBufferLocked(id<MTLDevice> device) {
    if (gQuadBuffer) return gQuadBuffer;
    static const NGTheseusQuadVertex kVertices[4] = {
        { { -1.0f, -1.0f }, { 0.0f, 1.0f } },
        { {  1.0f, -1.0f }, { 1.0f, 1.0f } },
        { { -1.0f,  1.0f }, { 0.0f, 0.0f } },
        { {  1.0f,  1.0f }, { 1.0f, 0.0f } },
    };
    gQuadBuffer = [device newBufferWithBytes:kVertices
                                      length:sizeof(kVertices)
                                     options:MTLResourceStorageModeShared];
    return gQuadBuffer;
}

static id<MTLBuffer> EnsureZeroMergeBufferLocked(id<MTLDevice> device) {
    if (gZeroMergeBuffer) return gZeroMergeBuffer;
    static const NGTheseusMergeShape kZeroMergeShapes[8] = {};
    gZeroMergeBuffer = [device newBufferWithBytes:kZeroMergeShapes
                                           length:sizeof(kZeroMergeShapes)
                                          options:MTLResourceStorageModeShared];
    return gZeroMergeBuffer;
}

static id<MTLTexture> EnsureClearTextureLocked(id<MTLDevice> device) {
    if (gClear1x1) return gClear1x1;
    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                    width:1
                                                                                   height:1
                                                                                mipmapped:NO];
    desc.usage = MTLTextureUsageShaderRead;
    desc.storageMode = MTLStorageModeShared;
    id<MTLTexture> tex = [device newTextureWithDescriptor:desc];
    if (tex) {
        uint32_t zero = 0;
        [tex replaceRegion:MTLRegionMake2D(0, 0, 1, 1) mipmapLevel:0 withBytes:&zero bytesPerRow:4];
        gClear1x1 = tex;
    }
    return gClear1x1;
}

static bool EnsurePipelinesLocked(id<MTLDevice> device,
                                  id<MTLLibrary> library,
                                  MTLPixelFormat destFormat,
                                  PipelineSet *outSet) {
    if (!library || destFormat == MTLPixelFormatInvalid) return false;
    if (gPipelineLibrary != library) {
        gRenderResourceEpoch.fetch_add(1, std::memory_order_acq_rel);
        gPipelineLibrary = library;
        gPipelinesByFormat = [NSMutableDictionary dictionary];
        gLastPipelines = {};
    }
    if (gLastPipelines.composite && gLastDestFormat == destFormat) {
        *outSet = gLastPipelines;
        return true;
    }
    if (!gPipelinesByFormat) gPipelinesByFormat = [NSMutableDictionary dictionary];

    auto getPipelines = [&](MTLPixelFormat fmt, PipelineSet *outPipes) -> bool {
        NSNumber *key = @((uint64_t)fmt | (2ULL << 32));
        NSArray *cached = gPipelinesByFormat[key];
        if (cached.count >= 1) {
            outPipes->composite = cached[0];
            return true;
        }
        id<MTLFunction> vtx = [library newFunctionWithName:@"vertexPassthrough"];
        if (!vtx) return false;

        const bool kYes = true;
        MTLFunctionConstantValues *cvBlend = [MTLFunctionConstantValues new];
        [cvBlend setConstantValue:&kYes type:MTLDataTypeBool atIndex:0];
        NSError *err = nil;
        id<MTLFunction> fragBlend = [library newFunctionWithName:@"glassRenderFragment"
                                                  constantValues:cvBlend
                                                           error:&err];
        if (!fragBlend) fragBlend = [library newFunctionWithName:@"glassRenderFragment"];
        if (!fragBlend) return false;

        MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new];
        d.vertexFunction = vtx;
        d.fragmentFunction = fragBlend;
        MTLRenderPipelineColorAttachmentDescriptor *att = d.colorAttachments[0];
        att.pixelFormat = fmt;
        att.blendingEnabled = YES;
        att.rgbBlendOperation = MTLBlendOperationAdd;
        att.alphaBlendOperation = MTLBlendOperationAdd;
        att.sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
        att.sourceAlphaBlendFactor = MTLBlendFactorOne;
        att.destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        att.destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        err = nil;
        id<MTLRenderPipelineState> psBlend = [device newRenderPipelineStateWithDescriptor:d error:&err];
        if (!psBlend) return false;

        gPipelinesByFormat[key] = @[psBlend];
        outPipes->composite = psBlend;
        return true;
    };

    if (!getPipelines(destFormat, outSet)) return false;
    gLastPipelines = *outSet;
    gLastDestFormat = destFormat;
    return true;
}

} // namespace

void NGTheseusComputeBlurSpec(float pixelsPerPoint,
                              int32_t *outDetailRadius,
                              float *outDetailSigmaPx,
                              int32_t *outCoarseRadius,
                              float *outCoarseSigmaPx) {
    float scale = fminf(fmaxf(pixelsPerPoint, 0.5f), 4.0f);
    float fullSigmaPt = kClearFullBlurSigmaPt * fminf(fmaxf(kTintSpectrum * 2.0f, 0.0f), 1.0f);
    float detailSigmaPt = hypotf(fullSigmaPt * kClearDetailShare, kBlurSoftnessPt);
    float coarseSigmaPt = hypotf(fullSigmaPt * kClearCoarseShare, kBlurSoftnessPt);

    float detailSigmaPx = detailSigmaPt * scale;
    int32_t detailRadius = (int32_t)ceilf(detailSigmaPx * 3.0f);
    if (detailRadius < 1) detailRadius = 1;
    if (detailRadius > 32) detailRadius = 32;
    float detailEffectiveSigma = fminf(detailSigmaPx, (float)detailRadius * 0.5f);
    if (detailEffectiveSigma < 0.01f) detailEffectiveSigma = 0.01f;

    float extraSigmaPt = sqrtf(fmaxf(coarseSigmaPt * coarseSigmaPt - detailSigmaPt * detailSigmaPt, 0.0f));
    float extraSigmaPx = extraSigmaPt * scale;
    int32_t coarseRadius = (int32_t)ceilf(extraSigmaPx * 3.0f);
    if (coarseRadius < 1) coarseRadius = 1;
    if (coarseRadius > 32) coarseRadius = 32;
    float coarseEffectiveSigma = fmaxf(extraSigmaPx, 0.01f);

    if (outDetailRadius) *outDetailRadius = detailRadius;
    if (outDetailSigmaPx) *outDetailSigmaPx = detailEffectiveSigma;
    if (outCoarseRadius) *outCoarseRadius = coarseRadius;
    if (outCoarseSigmaPx) *outCoarseSigmaPx = coarseEffectiveSigma;
}

void NGTheseusComputeGaussianWeights(int32_t radius, float sigma, float *outWeights) {
    if (!outWeights) return;
    if (radius <= 0 || sigma <= 0.0f || !isfinite(sigma)) {
        outWeights[0] = 1.0f;
        return;
    }
    float invTwoSigmaSq = 1.0f / (2.0f * sigma * sigma);
    for (int32_t i = 0; i <= radius; ++i) {
        float x = (float)i;
        outWeights[i] = expf(-(x * x) * invTwoSigmaSq);
    }
    float sum = outWeights[0];
    for (int32_t i = 1; i <= radius; ++i) sum += outWeights[i] * 2.0f;
    float invSum = sum > 0.0f ? (1.0f / sum) : 1.0f;
    for (int32_t i = 0; i <= radius; ++i) outWeights[i] *= invSum;
}

void NGTheseusBuildClearParams(float widthPx,
                               float heightPx,
                               float radiusPt,
                               float pixelsPerPoint,
                               bool isDark,
                               bool continuousCapsule,
                               bool hasCoarseBlur,
                               NGTheseusGlassParams *outParams) {
    if (!outParams) return;
    // Kept for ABI compatibility; 029 never enables background Gaussian sampling.
    (void)hasCoarseBlur;
    memset(outParams, 0, sizeof(*outParams));

    float scale = fminf(fmaxf(pixelsPerPoint, 0.5f), 4.0f);
    float wPx = fmaxf(widthPx, 1.0f);
    float hPx = fmaxf(heightPx, 1.0f);
    float shortSidePt = fminf(wPx, hPx) / scale;
    float clampedRadiusPt = fminf(fmaxf(radiusPt, 0.01f), shortSidePt * 0.5f);
    float fullSigmaPt = kClearFullBlurSigmaPt * fminf(fmaxf(kTintSpectrum * 2.0f, 0.0f), 1.0f);
    float detailSigmaPt = hypotf(fullSigmaPt * kClearDetailShare, kBlurSoftnessPt);
    float coarseSigmaPt = hypotf(fullSigmaPt * kClearCoarseShare, kBlurSoftnessPt);
    float dropShadowSigmaPt = 0.699f * fminf(fmaxf(4.0f + (shortSidePt - 64.0f) * 5.0f / 24.0f, 4.0f), 24.0f);

    float innerAmountPt = fminf(0.65f * shortSidePt, 60.0f);
    float innerHeightPt = fminf(0.36f * shortSidePt, 20.0f);
    float outerAmountPt = fmaxf(16.0f, shortSidePt * 0.25f);
    float outerHeightPt = fmaxf(16.0f, shortSidePt * 0.2f);

    // Matches TheseusConfiguration.clear + NGClearDockView.configure (bandBias = 0, padding = 0, iOS27).
    outParams->viewSize = simd_make_float2(wPx, hPx);
    outParams->cornerRadius = -clampedRadiusPt * scale;
    outParams->opacity = 1.0f;
    outParams->edgeWidth = 10.0f * scale;
    outParams->iorFactor = 1.2f;
    outParams->luminanceLift = 31.0f / 255.0f;
    outParams->rimGlow = 0.3f;
    outParams->lensRiseStart = 0.05f;
    outParams->lensRiseEnd = 0.19f;
    outParams->specularIntensity = 0.5f;
    outParams->specularFocus = 0.55f;
    outParams->lensFrost = 0.5f;
    outParams->lensContour = isDark ? 0.23f : 0.235f;
    outParams->oppositeFalloff = 0.6f;
    outParams->chromaticSpread = 2.0f;
    outParams->mirrorMode = 0.0f;
    outParams->bodyPole = isDark ? 0.1125f : 0.99f;
    outParams->stretchScale = simd_make_float2(1.0f, 1.0f);
    outParams->shapePadding = simd_make_float2(0.0f, 0.0f);
    outParams->interiorSharpness = 0.0f;
    outParams->magCenterY = 0.0f;

    outParams->tint = simd_make_float4(0.0f, 0.0f, 0.0f, 0.0f);
    outParams->farSpecularColor = simd_make_float4(0.0f, 0.0f, 0.0f, 0.7f);
    outParams->nearSpecularColor = simd_make_float4(1.0f, 1.0f, 1.0f, 0.7f);
    outParams->tintWeights = simd_make_float4(1.0f, 0.0f, 0.5f, 0.0f);
    outParams->mergeParams = simd_make_float4(0.0f, 12.0f * scale, 1.0f, 45.0f * scale);
    outParams->lensLight = simd_make_float4(isDark ? 0.12f : 0.22f, 0.12f, 2.0f, 1.0f);
    outParams->lensFall = simd_make_float4(0.37f, 0.08f, isDark ? 0.12f : 0.10f, 18.7f * scale);
    outParams->bodyParams = simd_make_float4(0.0f, 0.0f, 0.95f, 1.11f);
    outParams->tintParams = simd_make_float4(isDark ? 0.146f : 0.0f,
                                             isDark ? 0.872f : 0.0f,
                                             continuousCapsule ? 1.0f : 0.0f,
                                             0.75f);
    outParams->lensRim = simd_make_float4(1.0f, 0.7071f, 18.0f, 30.0f);
    outParams->lensRim2 = simd_make_float4(0.0f, 0.0f, 2.833f * scale, isDark ? 0.0f : 0.012f);
    outParams->lensRim3 = simd_make_float4(0.0f, 0.0f, 0.0f, 0.0f);
    outParams->lensRim4 = simd_make_float4(-1.0f, 0.0f, 0.0f, 0.0f);
    outParams->lensRim5 = simd_make_float4(0.0f, 0.0f, 0.5f, 0.0f);
    outParams->lensRim6 = simd_make_float4(0.0f, -1.0f, 0.0f, 0.0f);
    outParams->lensRim7 = simd_make_float4(1.0f, 1.0f, 1.0f, 0.0f);
    outParams->lensRim8 = simd_make_float4(0.0f, 0.0f, 0.0f, 0.0f);
    outParams->lensRim9 = simd_make_float4(0.27f, 0.7f, 6.0f, 1.0f);
    outParams->shapeEdge = simd_make_float4(0.0f, 0.0f, 1.0f, 0.0f);

    outParams->chainWarp = simd_make_float4(0.0f, 36.0f * scale, 0.8f * scale, 1.0f);
    outParams->chainItems = simd_make_float4(0.0f, 0.0f, 11.2f * scale, 0.5f);
    outParams->chainSplit = simd_make_float4(0.0f, 9.0f * scale, 3.0f * scale, 2.0f);
    outParams->chainInner = simd_make_float4(innerAmountPt * scale, innerHeightPt * scale, 0.0f, 0.0f);
    outParams->tintModel = isDark
        ? simd_make_float4(0.0f, 0.0f, 0.103f, 0.146f)
        : simd_make_float4(0.221f, 0.141f, 0.0f, 0.0f);

    outParams->glassRim = simd_make_float4(1.0f, 1.30900f, 0.0f, 0.0f);
    outParams->glassShadow = simd_make_float4(0.0f, 0.0f, dropShadowSigmaPt * scale, 8.03f * scale);
    outParams->glassHighlight = simd_make_float4(1.2666f, 1.0528f, 0.2f, isDark ? 0.0f : 1.0f);
    outParams->glassScale = simd_make_float4(scale, 0.0f, 0.0f, 0.0f);
    outParams->glassBlur = simd_make_float4(0.0f, 0.0f, isDark ? 1.0f : 0.0f, 0.0f);
    outParams->glassBlurOpacity = simd_make_float4(1.0f, 0.5f, 0.5f, (shortSidePt * 0.5f) * scale);
    outParams->glassBlurSigma = simd_make_float4(fullSigmaPt * scale,
                                                 kBlurSoftnessPt * scale,
                                                 detailSigmaPt * scale,
                                                 coarseSigmaPt * scale);
    outParams->glassFace = simd_make_float4(0.125f, 1.08f, 1.06f, 1.0f);
    outParams->glassFaceFill = simd_make_float4(0.0f, 0.0f, 0.0f, 0.0f);
    outParams->glassOuter = simd_make_float4(outerAmountPt * scale, outerHeightPt * scale, 0.0f, scale);
    outParams->glassTintRed = simd_make_float4(0.3125f, 0.0f, 0.0f, -0.25f);
    outParams->glassTintGreen = simd_make_float4(0.0f, 0.3125f, 0.0f, -0.25f);
    outParams->glassTintBlue = simd_make_float4(0.0f, 0.0f, 0.3125f, -0.25f);
    outParams->bodyCurveInfo = simd_make_float4(0.0f, 0.0f, 1.0f, 0.0f);
    outParams->lens26Items = simd_make_float4(11.2f * scale, 0.0f, 0.0f, 0.0f);
    // 0.1.27: user-requested +60% to the previously listed lighting/shadow parameters only.
    outParams->rimGlow *= 1.6f;
    outParams->specularIntensity *= 1.6f;
    outParams->specularFocus *= 1.6f;
    outParams->lensContour *= 1.6f;
    outParams->lensLight.x *= 1.6f;
    outParams->lensFall.z *= 1.6f;
    outParams->glassHighlight.x *= 1.6f;
    outParams->glassHighlight.y *= 1.6f;
    outParams->glassHighlight.z *= 1.6f;
    outParams->glassShadow.z *= 1.6f;
    outParams->glassShadow.w *= 1.6f;
    // 0.1.29 (-25% refraction) + 0.1.30 (-20% shadow) + 0.1.32 (original side band + 0.48x glow):
    // inner ring shadow at 0.06 * 1.8 * 0.8 = 0.0864; outer drop shadow is cast by the unclipped native host CALayer in NGDock.mm (glassShadow.y stays 0).
    outParams->mergeParams.w *= 0.75f;
    outParams->chainInner.x *= 0.75f;
    outParams->glassOuter.x *= 0.75f;
    outParams->glassShadow.x = 0.06f * 1.8f * 0.8f;
    // 0.1.33: restore the upstream Clear side-band colour bias.
    outParams->glassRim.w = -0.3f;
}

BOOL NGTheseusRenderToDestination(id<MTLDevice> device,
                                  id<MTLLibrary> explicitLibrary,
                                  id<MTLCommandBuffer> commandBuffer,
                                  id<MTLTexture> sourceTexture,
                                  id<MTLTexture> destinationTexture,
                                  const NGDockGeometryState *geometry,
                                  bool isDark) {
    if (!device || !commandBuffer || !sourceTexture || !destinationTexture) return NO;
    if (!(sourceTexture.usage & MTLTextureUsageShaderRead)) return NO;
    if (!(destinationTexture.usage & MTLTextureUsageRenderTarget)) return NO;
    const MTLCommandBufferStatus status = commandBuffer.status;
    if (status != MTLCommandBufferStatusNotEnqueued && status != MTLCommandBufferStatusEnqueued) return NO;

    NSUInteger srcW = sourceTexture.width;
    NSUInteger srcH = sourceTexture.height;
    NSUInteger dstW = destinationTexture.width;
    NSUInteger dstH = destinationTexture.height;
    if (srcW < 2 || srcH < 2 || dstW < 2 || dstH < 2) return NO;

    float vpW = (float)(srcW < dstW ? srcW : dstW);
    float vpH = (float)(srcH < dstH ? srcH : dstH);

    float pixelsPerPoint = 3.0f;
    float radiusPt = fminf(vpW, vpH) / 3.0f * 0.35f;
    bool continuousCapsule = false;
    if (geometry && geometry->valid && geometry->widthPt >= 1.0f && geometry->heightPt >= 1.0f) {
        float sx = vpW / geometry->widthPt;
        float sy = vpH / geometry->heightPt;
        pixelsPerPoint = fminf(fmaxf(0.5f * (sx + sy), 0.5f), 4.0f);
        radiusPt = geometry->cornerRadiusPt;
        continuousCapsule = geometry->continuousCapsule;
    }

    // One full-resolution composite. No blur specs, weights, downsampling or scratch textures.
    double originX = dstW > srcW ? (double)(dstW - srcW) * 0.5 : 0.0;
    double originY = dstH > srcH ? (double)(dstH - srcH) * 0.5 : 0.0;
    const NGRenderUniformKey uniformKey{vpW, vpH, radiusPt, pixelsPerPoint,
                                        0.0f, isDark, continuousCapsule};
    NGTheseusGlassParams fallbackParams{}; // Preserve the 0.1.34 inline-buffer fallback bytes.
    MTLPixelFormat destFormat = destinationTexture.pixelFormat;

    PipelineSet pipes{};
    id<MTLBuffer> quadBuffer = nil;
    id<MTLBuffer> zeroMergeBuffer = nil;
    id<MTLBuffer> uniformBuffer = nil;
    id<MTLTexture> clearTex = nil;

    DockThreadState *thread = CurrentDockThreadState();
    // Preserve the existing lifetime path for unretained command buffers.
    const bool canReuseResources = thread && commandBuffer.retainedReferences;
    const uint64_t epoch = gRenderResourceEpoch.load(std::memory_order_acquire);
    if (thread && thread->epoch != epoch) thread->invalidate();
    if (canReuseResources && thread->epoch == epoch && thread->device == device &&
        thread->explicitLibrary == explicitLibrary && thread->format == destFormat &&
        thread->key == uniformKey) {
        pipes = thread->pipes;
        quadBuffer = thread->quad;
        zeroMergeBuffer = thread->zeroMerge;
        uniformBuffer = thread->uniforms;
        clearTex = thread->clear;
    } else {
        ScopedUnfairLock guard(&gRenderLock);
        ResetDeviceCacheLocked(device);
        id<MTLLibrary> library = EnsureLibraryLocked(device, explicitLibrary);
        if (!library) return NO;
        quadBuffer = EnsureQuadBufferLocked(device);
        zeroMergeBuffer = EnsureZeroMergeBufferLocked(device);
        clearTex = EnsureClearTextureLocked(device);
        if (!quadBuffer || !zeroMergeBuffer || !clearTex) return NO;

        if (!EnsurePipelinesLocked(device, library, destFormat, &pipes)) return NO;
        uniformBuffer = EnsureUniformBufferLocked(device, uniformKey, &fallbackParams);
        if (canReuseResources && uniformBuffer) {
            thread->device = device;
            thread->explicitLibrary = explicitLibrary;
            thread->format = destFormat;
            thread->key = uniformKey;
            thread->pipes = pipes;
            thread->quad = quadBuffer;
            thread->zeroMerge = zeroMergeBuffer;
            thread->uniforms = uniformBuffer;
            thread->clear = clearTex;
            thread->epoch = gRenderResourceEpoch.load(std::memory_order_relaxed);
        }
    }

    MTLRenderPassDescriptor *finalPass = ThreadLocalDockPassDesc(thread);
    id<MTLRenderCommandEncoder> enc = nil;
    @try {
        finalPass.colorAttachments[0].texture = destinationTexture;
        enc = [commandBuffer renderCommandEncoderWithDescriptor:finalPass];
    } @finally {
        // A thread can outlive the destination texture and even renderer shutdown.
        finalPass.colorAttachments[0].texture = nil;
    }
    if (!enc) return NO;

    MTLViewport viewport = { originX, originY, (double)vpW, (double)vpH, 0.0, 1.0 };
    [enc setViewport:viewport];

    [enc setRenderPipelineState:pipes.composite];
    [enc setVertexBuffer:quadBuffer offset:0 atIndex:0];
    id<MTLTexture> textures[5] = { sourceTexture, sourceTexture, clearTex, sourceTexture, clearTex };
    [enc setFragmentTextures:textures withRange:NSMakeRange(0, 5)];
    if (uniformBuffer) {
        [enc setFragmentBuffer:uniformBuffer offset:0 atIndex:0];
    } else {
        [enc setFragmentBytes:&fallbackParams length:sizeof(fallbackParams) atIndex:0];
    }
    [enc setFragmentBuffer:zeroMergeBuffer offset:0 atIndex:1];
    [enc drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
    [enc endEncoding];
    return YES;
}

void NGTheseusRendererShutdown(void) {
    ScopedUnfairLock guard(&gRenderLock);
    gRenderResourceEpoch.fetch_add(1, std::memory_order_acq_rel);
    gDevice = nil;
    gEmbeddedLibrary = nil;
    gEmbeddedAttempted = false;
    gQuadBuffer = nil;
    gZeroMergeBuffer = nil;
    gClear1x1 = nil;
    gPipelinesByFormat = nil;
    gUniformCache.clear();
    ClearUniformBuffersLocked();
    gLastPipelines = {};
    gPipelineLibrary = nil;
    gLastDestFormat = MTLPixelFormatInvalid;
}
