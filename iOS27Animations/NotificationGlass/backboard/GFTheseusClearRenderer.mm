#import "GFTheseusClearRenderer.h"
#import "../src/LNNotificationIPC.h"
#include "GFExactCache.h"
#import <TargetConditionals.h>
#import <os/lock.h>
#include <math.h>
#include <string.h>
#include <vector>

#ifndef GF_TESTING
#include "LNTheseusMetallib.inc"
#endif

#import <dispatch/dispatch.h>
#include <atomic>
#include <new>
#include <pthread.h>

namespace {

struct ScopedUnfairLock {
    os_unfair_lock *lock;
    explicit ScopedUnfairLock(os_unfair_lock *l) : lock(l) { os_unfair_lock_lock(lock); }
    ~ScopedUnfairLock() { os_unfair_lock_unlock(lock); }
};

struct PipelineSet {
    id<MTLRenderPipelineState> down;
    id<MTLRenderPipelineState> blurH;
    id<MTLRenderPipelineState> blurV;
    id<MTLRenderPipelineState> composite;
};

struct QuarterBlurParams {
    simd_float4 srcRect;
    simd_float4 uvLimits;
    simd_float4 stepInfo;
};

struct RenderUniformSet {
    GFTheseusGlassParams glass;
};

static RenderUniformSet BuildRenderUniformSet(const GFRenderUniformKey &key) {
    RenderUniformSet value{};
    GFTheseusBuildClearParams(key.width, key.height, key.radius, key.scale,
                              key.isDark, key.continuousCapsule, false, &value.glass);
    return value;
}

static constexpr uint32_t kBlurRingSize = 4;
static constexpr NSUInteger kQTexW = 640;
static constexpr NSUInteger kQTexH = 320;
static constexpr MTLPixelFormat kQBlurFormat = MTLPixelFormatRGBA16Float;

static thread_local GFExactCache<GFRenderUniformKey, RenderUniformSet, 16> gUniformCache;
static thread_local uint32_t gActiveRenderSlot = 0;
static thread_local bool gActiveRenderSubdued = false;
static thread_local uint64_t gActiveRenderStyle = 0;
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
static id<MTLTexture> gBlurRingA[kBlurRingSize] = {};
static id<MTLTexture> gBlurRingB[kBlurRingSize] = {};
static std::atomic<uint32_t> gBlurRingCursor{0};
static NSMutableDictionary<NSNumber *, NSArray *> *gPipelinesByFormat = nil;
static std::atomic<uint64_t> gRenderResourceEpoch{1};

static constexpr float kTintSpectrum = 0.5f;
static constexpr float kBlurSoftnessPt = 0.33f;
static constexpr float kClearFullBlurSigmaPt = 1.31f;
static constexpr float kClearDetailShare = 0.5f;
static constexpr float kClearCoarseShare = 1.0f;

struct FolderThreadState {
    MTLRenderPassDescriptor *pass = nil;
    MTLRenderPassDescriptor *blurPass = nil;
    uint64_t epoch = 0;
    id<MTLDevice> device = nil;
    id<MTLLibrary> explicitLibrary = nil;
    MTLPixelFormat format = MTLPixelFormatInvalid;
    PipelineSet pipes{};
    id<MTLBuffer> quad = nil;
    id<MTLBuffer> zeroMerge = nil;
    id<MTLTexture> clear = nil;
    id<MTLTexture> blurA[kBlurRingSize] = {};
    id<MTLTexture> blurB[kBlurRingSize] = {};
    uintptr_t lastCmdKey = 0;
    uint32_t ringIndex = 0;
};

static pthread_key_t gFolderThreadKey;
static bool gFolderThreadKeyReady = false;
static void ReleaseFolderThreadState(void *raw) { delete static_cast<FolderThreadState *>(raw); }
static FolderThreadState *CurrentFolderThreadState(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gFolderThreadKeyReady = pthread_key_create(&gFolderThreadKey, ReleaseFolderThreadState) == 0;
    });
    if (!gFolderThreadKeyReady) return nullptr;
    if (void *raw = pthread_getspecific(gFolderThreadKey)) return static_cast<FolderThreadState *>(raw);
    FolderThreadState *s = new (std::nothrow) FolderThreadState;
    if (!s) return nullptr;
    if (pthread_setspecific(gFolderThreadKey, s) != 0) { delete s; return nullptr; }
    return s;
}
static MTLRenderPassDescriptor *CreateFolderPassDesc(void) {
    MTLRenderPassDescriptor *p = [MTLRenderPassDescriptor renderPassDescriptor];
    p.colorAttachments[0].loadAction = MTLLoadActionDontCare;
    p.colorAttachments[0].storeAction = MTLStoreActionStore;
    return p;
}
static MTLRenderPassDescriptor *ThreadLocalFolderPassDesc(FolderThreadState *s) {
    if (!s) return CreateFolderPassDesc();
    if (!s->pass) s->pass = CreateFolderPassDesc();
    return s->pass.colorAttachments[0].texture ? CreateFolderPassDesc() : s->pass;
}
static MTLRenderPassDescriptor *ThreadLocalFolderBlurPassDesc(FolderThreadState *s) {
    if (!s) return CreateFolderPassDesc();
    if (!s->blurPass) s->blurPass = CreateFolderPassDesc();
    return s->blurPass.colorAttachments[0].texture ? CreateFolderPassDesc() : s->blurPass;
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
    for (uint32_t i = 0; i < kBlurRingSize; ++i) {
        gBlurRingA[i] = nil;
        gBlurRingB[i] = nil;
    }
    gPipelinesByFormat = [NSMutableDictionary dictionary];
    gLastPipelines = {};
    gPipelineLibrary = nil;
    gLastDestFormat = MTLPixelFormatInvalid;
}

static bool EnsureBlurRingLocked(id<MTLDevice> device) {
    if (gBlurRingA[0] && gBlurRingB[0]) return true;
    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:kQBlurFormat
                                                                                    width:kQTexW
                                                                                   height:kQTexH
                                                                                mipmapped:NO];
    desc.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    desc.storageMode = MTLStorageModePrivate;
    for (uint32_t i = 0; i < kBlurRingSize; ++i) {
        gBlurRingA[i] = [device newTextureWithDescriptor:desc];
        gBlurRingB[i] = [device newTextureWithDescriptor:desc];
        if (!gBlurRingA[i] || !gBlurRingB[i]) {
            for (uint32_t j = 0; j < kBlurRingSize; ++j) {
                gBlurRingA[j] = nil;
                gBlurRingB[j] = nil;
            }
            return false;
        }
    }
    return true;
}

static id<MTLLibrary> EnsureLibraryLocked(id<MTLDevice> device, id<MTLLibrary> explicitLibrary) {
    if (explicitLibrary) return explicitLibrary;
#ifndef GF_TESTING
    if (!gEmbeddedAttempted) {
        gEmbeddedAttempted = true;
        if (kGFTheseusMetallibSize > 4) {
            dispatch_data_t data = dispatch_data_create(kGFTheseusMetallibBytes, kGFTheseusMetallibSize,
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
    static const GFTheseusQuadVertex kVertices[4] = {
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
    static const GFTheseusMergeShape kZeroMergeShapes[8] = {};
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
    NSNumber *key = @((uint64_t)destFormat | (4ULL << 32));
    NSArray *cached = gPipelinesByFormat[key];
    if (cached.count == 4) {
        outSet->down = cached[0];
        outSet->blurH = cached[1];
        outSet->blurV = cached[2];
        outSet->composite = cached[3];
        gLastPipelines = *outSet;
        gLastDestFormat = destFormat;
        return true;
    }
    id<MTLFunction> vtx = [library newFunctionWithName:@"vertexPassthrough"];
    if (!vtx) return false;
    NSError *err = nil;

    id<MTLRenderPipelineState> psDown = nil;
    id<MTLRenderPipelineState> psBlurH = nil;
    id<MTLRenderPipelineState> psBlurV = nil;
    id<MTLFunction> fDown = [library newFunctionWithName:@"glassQuarterDown4x4"];
    id<MTLFunction> fBlurH = [library newFunctionWithName:@"glassQuarterBlurH"];
    id<MTLFunction> fBlurV = [library newFunctionWithName:@"glassQuarterBlurV"];
    if (fDown && fBlurH && fBlurV) {
        MTLRenderPipelineDescriptor *bd = [MTLRenderPipelineDescriptor new];
        bd.vertexFunction = vtx;
        bd.colorAttachments[0].pixelFormat = kQBlurFormat;
        bd.colorAttachments[0].blendingEnabled = NO;
        bd.fragmentFunction = fDown;
        psDown = [device newRenderPipelineStateWithDescriptor:bd error:&err];
        bd.fragmentFunction = fBlurH;
        err = nil;
        psBlurH = [device newRenderPipelineStateWithDescriptor:bd error:&err];
        bd.fragmentFunction = fBlurV;
        err = nil;
        psBlurV = [device newRenderPipelineStateWithDescriptor:bd error:&err];
    }

    const bool kFast = true;
    MTLFunctionConstantValues *cv = [MTLFunctionConstantValues new];
    [cv setConstantValue:&kFast type:MTLDataTypeBool atIndex:0];
    err = nil;
    id<MTLFunction> frag = [library newFunctionWithName:@"glassRenderFragment"
                                         constantValues:cv
                                                  error:&err];
    if (!frag) frag = [library newFunctionWithName:@"glassRenderFragment"];
    if (!frag) return false;
    MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new];
    d.vertexFunction = vtx;
    d.fragmentFunction = frag;
    d.colorAttachments[0].pixelFormat = destFormat;
    d.colorAttachments[0].blendingEnabled = NO;
    err = nil;
    id<MTLRenderPipelineState> ps = [device newRenderPipelineStateWithDescriptor:d error:&err];
    if (!ps) return false;
    if (psDown && psBlurH && psBlurV) {
        gPipelinesByFormat[key] = @[psDown, psBlurH, psBlurV, ps];
    }
    outSet->down = psDown;
    outSet->blurH = psBlurH;
    outSet->blurV = psBlurV;
    outSet->composite = ps;
    gLastPipelines = *outSet;
    gLastDestFormat = destFormat;
    return true;
}

} // namespace

void GFTheseusComputeBlurSpec(float pixelsPerPoint,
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

void GFTheseusComputeGaussianWeights(int32_t radius, float sigma, float *outWeights) {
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

void GFTheseusBuildClearParams(float widthPx,
                               float heightPx,
                               float radiusPt,
                               float pixelsPerPoint,
                               bool isDark,
                               bool continuousCapsule,
                               bool hasCoarseBlur,
                               GFTheseusGlassParams *outParams) {
    if (!outParams) return;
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

    float innerAmountPt = fminf(0.32f * shortSidePt, 24.0f);
    float innerHeightPt = fminf(0.28f * shortSidePt, 16.0f);
    float outerAmountPt = fmaxf(16.0f, shortSidePt * 0.25f);
    float outerHeightPt = fmaxf(16.0f, shortSidePt * 0.2f);

    // Matches TheseusConfiguration.clear + GFClearDockView.configure (bandBias = 0, padding = 0, iOS27).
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
    outParams->glassBlur = simd_make_float4(0.0f, 0.0f, isDark ? 1.0f : 0.0f, hasCoarseBlur ? 1.0f : 0.0f);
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
    outParams->mergeParams.w *= 0.55f;
    outParams->chainInner.x *= 0.55f;
    outParams->glassOuter.x *= 0.55f;
    outParams->glassHighlight.x *= 1.6f;
    outParams->glassHighlight.y *= 1.6f;
    outParams->glassHighlight.z *= 1.6f;
    outParams->glassShadow.x = 0.065f;
    outParams->glassRim.w = -0.22f;
    outParams->glassFaceFill = isDark
        ? simd_make_float4(0.22f, 0.24f, 0.28f, 0.11f)
        : simd_make_float4(0.95f, 0.96f, 0.99f, 0.09f);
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
                                                 nullptr, nullptr, geometry, isDark);
}

extern "C" void GFTheseusSetActiveSlot(uint32_t slot, bool subdued) {
    gActiveRenderSlot = slot;
    gActiveRenderSubdued = subdued;
}

extern "C" void GFTheseusSetActiveStyle(uint64_t packedStyle) {
    gActiveRenderStyle = packedStyle;
}

BOOL GFTheseusRenderToDestinationWithRects(id<MTLDevice> device,
                                           id<MTLLibrary> explicitLibrary,
                                           id<MTLCommandBuffer> commandBuffer,
                                           id<MTLTexture> sourceTexture,
                                           id<MTLTexture> destinationTexture,
                                           const GFSurfaceRect *sourceRect,
                                           const GFSurfaceRect *destinationRect,
                                           const GFFolderGeometryState *geometry,
                                           bool isDark, bool hasWorldOrigin,
                                           int32_t dstWorldX, int32_t dstWorldY,
                                           const GFTheseusSurfaceMapping *resolved) {
    if (!device || !commandBuffer || !sourceTexture || !destinationTexture) return NO;
    const MTLTextureUsage sourceUsage = sourceTexture.usage;
    if (sourceUsage != MTLTextureUsageUnknown &&
        !(sourceUsage & MTLTextureUsageShaderRead)) return NO;
    const MTLTextureUsage destinationUsage = destinationTexture.usage;
    if (destinationUsage != MTLTextureUsageUnknown &&
        !(destinationUsage & MTLTextureUsageRenderTarget)) return NO;
    if (sourceTexture.device != device || destinationTexture.device != device ||
        commandBuffer.device != device) return NO;
    if (commandBuffer.status != MTLCommandBufferStatusNotEnqueued &&
        commandBuffer.status != MTLCommandBufferStatusEnqueued) return NO;

    const NSUInteger origSrcW = sourceTexture.width;
    const NSUInteger origSrcH = sourceTexture.height;
    GFTheseusSurfaceMapping mapping{};
    if (resolved) {
        mapping = *resolved;
    } else if (GFTheseusResolveSurfaceRects(origSrcW, origSrcH, sourceRect,
                                            destinationTexture.width, destinationTexture.height, destinationRect,
                                            geometry, &mapping, hasWorldOrigin, dstWorldX, dstWorldY) != GFTheseusSurfaceLocal) {
        return NO;
    }

    const float vpW = mapping.widthPx, vpH = mapping.heightPx;
    // Keep optical screen scale locked to native screenScale (e.g. 3.0) during
    // scaled stack/platter transitions so optics stay consistent pixel-for-pixel.
    const float pixelsPerPoint = (geometry && geometry->valid &&
                                  isfinite(geometry->screenScale) &&
                                  geometry->screenScale >= 1.0f &&
                                  geometry->screenScale <= 4.0f)
        ? geometry->screenScale
        : mapping.pixelsPerPoint;
    const uint32_t styleMode = (gActiveRenderSlot >= 160U) ? 2U
                             : (gActiveRenderSlot >= 128U ? 3U : 1U);
    const float shortSidePt = fminf(mapping.fullWidthPx, mapping.fullHeightPx) / pixelsPerPoint;
    const float fallbackRadiusPt = fminf(shortSidePt * 0.225f, 38.0f);
    float radiusPt = fallbackRadiusPt;
    bool continuousCapsule = false;
    if (geometry && geometry->valid && geometry->cornerRadiusPt > 0.5f) {
        continuousCapsule = geometry->continuousCapsule;
        // Clamp folder cornerRadiusPt to physical <= 38pt so SpringBoard's close-start
        // model-layer jump (~74pt intended for 0.19x transform) never rounds a 330pt folder into an orb.
        float geomRad = (styleMode == 0U && !continuousCapsule)
            ? fminf(geometry->cornerRadiusPt, 38.0f)
            : geometry->cornerRadiusPt;
        radiusPt = geomRad;
        float geomShortPt = fminf(geometry->widthPt, geometry->heightPt);
        if (geomShortPt >= 1.0f && fabsf(shortSidePt - geomShortPt) > 1.0f) {
            if (shortSidePt > geomShortPt) {
                float zoomFactor = shortSidePt / geomShortPt;
                radiusPt = fminf(geomRad * zoomFactor, fminf(38.0f, shortSidePt * 0.5f));
            } else if (styleMode == 0U && !continuousCapsule && geomShortPt > 100.0f) {
                // Smoothly converge closing folder corner radius (e.g. 30..38pt -> 14.4pt at 64pt).
                float t = fminf(fmaxf((shortSidePt - 64.0f) / fmaxf(geomShortPt - 64.0f, 1.0f), 0.0f), 1.0f);
                float smallRadiusPt = shortSidePt * 0.225f;
                radiusPt = smallRadiusPt + (geomRad - smallRadiusPt) * t;
            } else {
                radiusPt = fminf(geomRad, shortSidePt * 0.5f);
            }
        } else if (styleMode == 0U && !continuousCapsule) {
            radiusPt = fminf(geomRad, fminf(38.0f, shortSidePt * 0.225f));
        }
    }

    const MTLPixelFormat destFormat = destinationTexture.pixelFormat;
    const GFRenderUniformKey uKey{mapping.fullWidthPx, mapping.fullHeightPx, radiusPt,
                                  pixelsPerPoint, pixelsPerPoint, isDark, continuousCapsule};
    RenderUniformSet uniforms = gUniformCache.get(uKey, BuildRenderUniformSet);
    if (mapping.fullWidthPx != vpW || mapping.fullHeightPx != vpH) {
        uniforms.glass.lens26Blue1 = simd_make_float4(mapping.clipOffsetX, mapping.clipOffsetY, vpW, vpH);
    }
    const LNStyleState st = LNUnpackStyleState(gActiveRenderStyle);
    const float jelly = (float)st.jellyPct * 0.01f;
    const float refractNorm = (float)st.refractPct * 0.01f;
    const float milky = (float)st.milkyPct * 0.01f;
    const float blurNorm = (float)st.blurPct * 0.01f;
    const float rimNorm = (float)st.rimDarkPct * 0.01f;
    const float jellyLinePt = 0.85f + 0.70f * jelly;
    const float refractBoost = (st.refractPct == 0U) ? 0.0f : (0.15f + 1.55f * refractNorm);
    const float dispBase = (st.refractPct == 0U) ? 0.0f : (0.12f + 0.98f * refractNorm);
    const float satBoost = 1.04f + 0.16f * jelly;
    const float hiBoost = 1.0f + 0.18f * jelly;
    const float sideRimDark = -(0.05f + 0.40f * rimNorm);
    const float notifBlurBase = (st.blurPct == 0U) ? 0.0f : (0.08f + 0.72f * blurNorm);

    float blurStepScale = 0.72f;
    if (styleMode == 1U) {
        // 0.1.28: optical jelly glass (fuller convex refraction, plump glossy rim, vivid saturation)
        // + optional milky frost for Lock Screen / Notification Center (off by default, live-adjustable).
        uniforms.glass.chainWarp.z = 0.0f;
        if (gActiveRenderSubdued) {
            const float subLightA = st.milkyEnabled ? (0.06f + 0.28f * milky) : 0.06f;
            const float subDarkA = st.milkyEnabled ? (0.07f + 0.20f * milky) : 0.07f;
            uniforms.glass.glassFace = simd_make_float4(0.02f + (st.milkyEnabled ? 0.018f * milky : 0.0f), 1.01f, 1.03f + 0.06f * jelly, 1.0f);
            uniforms.glass.mergeParams.w = 0.0f;
            uniforms.glass.chainInner.x = 0.0f;
            uniforms.glass.glassOuter.x = 0.0f;
            uniforms.glass.chromaticSpread = 0.0f;
            uniforms.glass.glassHighlight.x *= 0.55f * hiBoost;
            uniforms.glass.glassHighlight.y *= 0.60f * hiBoost;
            uniforms.glass.glassHighlight.z *= 0.50f * hiBoost;
            uniforms.glass.glassShadow.x = 0.0f;
            uniforms.glass.glassShadow.y = 0.0f;
            uniforms.glass.glassRim.w = sideRimDark * 0.45f;
            uniforms.glass.glassFaceFill = isDark
                ? simd_make_float4(0.11f, 0.14f, 0.18f, subDarkA)
                : simd_make_float4(0.96f, 0.98f, 1.00f, subLightA);
            uniforms.glass.glassScale.z = jellyLinePt;
            blurStepScale = st.milkyEnabled ? fmaxf(notifBlurBase, 0.25f + 0.30f * milky) : notifBlurBase;
        } else {
            const float lightAlpha = st.milkyEnabled ? (0.10f + 0.56f * milky) : 0.10f;
            const float darkAlpha = st.milkyEnabled ? (0.11f + 0.40f * milky) : 0.11f;
            const float faceLift = 0.045f + (st.milkyEnabled ? (isDark ? 0.015f : 0.030f) * milky : 0.0f);
            uniforms.glass.glassFace = simd_make_float4(faceLift, 1.03f + 0.015f * jelly, satBoost, 1.0f);
            uniforms.glass.mergeParams.w *= 0.90f * refractBoost;
            uniforms.glass.chainInner.x *= 0.92f * refractBoost;
            uniforms.glass.chainInner.y = fmaxf(uniforms.glass.chainInner.y, shortSidePt * (0.52f + 0.10f * jelly) * pixelsPerPoint);
            uniforms.glass.glassOuter.x *= 0.80f * refractBoost;
            uniforms.glass.chromaticSpread = dispBase;
            uniforms.glass.glassHighlight.x *= 0.98f * hiBoost;
            uniforms.glass.glassHighlight.y *= 1.00f * hiBoost;
            uniforms.glass.glassHighlight.z *= 0.85f * hiBoost;
            uniforms.glass.glassShadow.x = 0.045f + 0.012f * jelly;
            uniforms.glass.glassShadow.y = 0.0f;
            uniforms.glass.glassRim.w = sideRimDark;
            uniforms.glass.glassFaceFill = isDark
                ? simd_make_float4(0.12f, 0.15f, 0.19f, darkAlpha)
                : simd_make_float4(0.96f, 0.98f, 1.00f, lightAlpha);
            uniforms.glass.glassScale.z = jellyLinePt;
            blurStepScale = st.milkyEnabled ? fmaxf(notifBlurBase, 0.28f + 0.37f * milky) : notifBlurBase;
        }
    } else if (styleMode == 3U) {
        // Top Notification Banner (SBBannerWindow / NCDimmableView):
        // preserves full creamy half-res 2-pass Gaussian frost + bright white veil (0.52/0.38) untouched,
        // enriched with optical jelly edge refraction & plump rim highlight.
        uniforms.glass.chainWarp.z = 0.0f;
        uniforms.glass.glassFace = isDark
            ? simd_make_float4(0.035f, 1.02f, 1.05f + 0.10f * jelly, 1.0f)
            : simd_make_float4(0.065f, 1.035f, 1.05f + 0.10f * jelly, 1.0f);
        uniforms.glass.mergeParams.w *= 0.78f * refractBoost;
        uniforms.glass.chainInner.x *= 0.78f * refractBoost;
        uniforms.glass.chainInner.y = fmaxf(uniforms.glass.chainInner.y, shortSidePt * (0.48f + 0.08f * jelly) * pixelsPerPoint);
        uniforms.glass.glassOuter.x *= 0.72f * refractBoost;
        uniforms.glass.chromaticSpread = dispBase * 0.85f;
        uniforms.glass.glassHighlight.x *= 0.98f * hiBoost;
        uniforms.glass.glassHighlight.y *= 1.00f * hiBoost;
        uniforms.glass.glassHighlight.z *= 0.85f * hiBoost;
        uniforms.glass.glassShadow.x = 0.042f;
        uniforms.glass.glassShadow.y = 0.0f;
        uniforms.glass.glassRim.w = sideRimDark * 0.94f;
        uniforms.glass.glassFaceFill = isDark
            ? simd_make_float4(0.15f, 0.17f, 0.21f, 0.38f)
            : simd_make_float4(0.97f, 0.98f, 1.00f, 0.52f);
        uniforms.glass.glassScale.z = jellyLinePt;
        blurStepScale = 0.65f;
    } else if (styleMode == 2U) {
        // Lock Screen Quick Action orbs (Flashlight / Camera): optical jelly orb + crisp highlight & side rim.
        uniforms.glass.chainWarp.z = 0.0f;
        uniforms.glass.glassFace = simd_make_float4(0.045f, 1.03f + 0.015f * jelly, satBoost, 1.0f);
        uniforms.glass.mergeParams.w *= 0.85f * refractBoost;
        uniforms.glass.chainInner.x *= 0.88f * refractBoost;
        uniforms.glass.chainInner.y = fmaxf(uniforms.glass.chainInner.y, shortSidePt * (0.52f + 0.10f * jelly) * pixelsPerPoint);
        uniforms.glass.glassOuter.x *= 0.78f * refractBoost;
        uniforms.glass.chromaticSpread = dispBase * 0.92f;
        uniforms.glass.glassHighlight.x *= 1.00f * hiBoost;
        uniforms.glass.glassHighlight.y *= 1.02f * hiBoost;
        uniforms.glass.glassHighlight.z *= 0.88f * hiBoost;
        uniforms.glass.glassShadow.x = 0.045f + 0.010f * jelly;
        uniforms.glass.glassShadow.y = 0.0f;
        uniforms.glass.glassRim.w = sideRimDark * 0.82f;
        uniforms.glass.glassFaceFill = isDark
            ? simd_make_float4(0.14f, 0.17f, 0.21f, 0.12f)
            : simd_make_float4(0.95f, 0.97f, 1.00f, 0.10f);
        uniforms.glass.glassScale.z = jellyLinePt;
        blurStepScale = notifBlurBase;
    } else {
        uniforms.glass.glassScale.z = jellyLinePt;
    }

    PipelineSet pipes{};
    id<MTLBuffer> quadBuffer = nil;
    id<MTLBuffer> zeroMergeBuffer = nil;
    id<MTLTexture> clearTex = nil;
    id<MTLTexture> blurA = nil;
    id<MTLTexture> blurB = nil;

    FolderThreadState *threadState = CurrentFolderThreadState();
    const uint64_t currentEpoch = gRenderResourceEpoch.load(std::memory_order_acquire);
    if (threadState && threadState->epoch == currentEpoch &&
        threadState->device == device &&
        threadState->explicitLibrary == explicitLibrary &&
        threadState->format == destFormat &&
        threadState->pipes.composite && threadState->quad &&
        threadState->zeroMerge && threadState->clear) {
        pipes = threadState->pipes;
        quadBuffer = threadState->quad;
        zeroMergeBuffer = threadState->zeroMerge;
        clearTex = threadState->clear;
        const uintptr_t cmdKey = (uintptr_t)(__bridge void *)commandBuffer;
        if (cmdKey != threadState->lastCmdKey) {
            threadState->lastCmdKey = cmdKey;
            threadState->ringIndex = gBlurRingCursor.fetch_add(1, std::memory_order_relaxed) % kBlurRingSize;
        }
        blurA = threadState->blurA[threadState->ringIndex];
        blurB = threadState->blurB[threadState->ringIndex];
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
        EnsureBlurRingLocked(device);
        uint32_t ringIdx = gBlurRingCursor.fetch_add(1, std::memory_order_relaxed) % kBlurRingSize;
        blurA = gBlurRingA[ringIdx];
        blurB = gBlurRingB[ringIdx];
        if (threadState) {
            threadState->epoch = gRenderResourceEpoch.load(std::memory_order_acquire);
            threadState->device = device;
            threadState->explicitLibrary = explicitLibrary;
            threadState->format = destFormat;
            threadState->pipes = pipes;
            threadState->quad = quadBuffer;
            threadState->zeroMerge = zeroMergeBuffer;
            threadState->clear = clearTex;
            for (uint32_t i = 0; i < kBlurRingSize; ++i) {
                threadState->blurA[i] = gBlurRingA[i];
                threadState->blurB[i] = gBlurRingB[i];
            }
            threadState->lastCmdKey = (uintptr_t)(__bridge void *)commandBuffer;
            threadState->ringIndex = ringIdx;
        }
    }

    const NSUInteger srcCropX = mapping.cropSource ? (NSUInteger)mapping.cropX : 0;
    const NSUInteger srcCropY = mapping.cropSource ? (NSUInteger)mapping.cropY : 0;
    const NSUInteger srcCropW = mapping.cropSource ? (NSUInteger)mapping.cropW : origSrcW;
    const NSUInteger srcCropH = mapping.cropSource ? (NSUInteger)mapping.cropH : origSrcH;
    const float invOrigSrcW = 1.0f / (float)origSrcW;
    const float invOrigSrcH = 1.0f / (float)origSrcH;
    const float srcU0 = (float)srcCropX * invOrigSrcW;
    const float srcV0 = (float)srcCropY * invOrigSrcH;
    const float srcU1 = (float)(srcCropX + srcCropW) * invOrigSrcW;
    const float srcV1 = (float)(srcCropY + srcCropH) * invOrigSrcH;
    const float srcHalfX = 0.5f * invOrigSrcW;
    const float srcHalfY = 0.5f * invOrigSrcH;

    BOOL blurReady = NO;
    if (blurStepScale > 0.01f && pipes.down && pipes.blurH && pipes.blurV && blurA && blurB) {
        const BOOL isBannerBlur = (styleMode == 3U);
        const float downScale = isBannerBlur ? 0.50f : 0.25f;
        NSUInteger qw = (NSUInteger)lroundf(vpW * downScale);
        NSUInteger qh = (NSUInteger)lroundf(vpH * downScale);
        if (qw < 16) qw = 16; else if (qw > kQTexW) qw = kQTexW;
        if (qh < 16) qh = 16; else if (qh > kQTexH) qh = kQTexH;

        const float invQTexW = 1.0f / (float)kQTexW;
        const float invQTexH = 1.0f / (float)kQTexH;
        const float blurScaleU = (float)qw * invQTexW;
        const float blurScaleV = (float)qh * invQTexH;
        const float blurMinU = 0.5f * invQTexW;
        const float blurMinV = 0.5f * invQTexH;
        const float blurMaxU = ((float)qw - 0.5f) * invQTexW;
        const float blurMaxV = ((float)qh - 0.5f) * invQTexH;
        const float targetPxPerStep = (isBannerBlur ? 2.6f : 4.0f) * blurStepScale * (pixelsPerPoint / 3.0f);
        const float maxStep = isBannerBlur ? 0.65f : 0.95f;
        const float stepTexX = fminf(targetPxPerStep * (float)qw / fmaxf(vpW, 1.0f), maxStep);
        const float stepTexY = fminf(targetPxPerStep * (float)qh / fmaxf(vpH, 1.0f), maxStep);
        const int blurRounds = isBannerBlur ? 2 : 1;

        MTLRenderPassDescriptor *bPass = ThreadLocalFolderBlurPassDesc(threadState);
        MTLRenderPassColorAttachmentDescriptor *bAtt = bPass.colorAttachments[0];
        @try {
            MTLViewport qvp = { 0.0, 0.0, (double)qw, (double)qh, 0.0, 1.0 };
            QuarterBlurParams pDown{};
            pDown.srcRect = simd_make_float4(srcU0, srcV0, srcU1 - srcU0, srcV1 - srcV0);
            pDown.uvLimits = simd_make_float4(srcU0 + srcHalfX, srcV0 + srcHalfY,
                                              fmaxf(srcU1 - srcHalfX, srcU0 + srcHalfX),
                                              fmaxf(srcV1 - srcHalfY, srcV0 + srcHalfY));
            pDown.stepInfo = simd_make_float4(0.0f, 0.0f,
                                              0.25f * (srcU1 - srcU0) / (float)qw,
                                              0.25f * (srcV1 - srcV0) / (float)qh);
            bAtt.texture = blurA;
            bAtt.loadAction = MTLLoadActionDontCare;
            bAtt.storeAction = MTLStoreActionStore;
            id<MTLRenderCommandEncoder> encD = [commandBuffer renderCommandEncoderWithDescriptor:bPass];
            if (encD) {
                [encD setViewport:qvp];
                [encD setRenderPipelineState:pipes.down];
                [encD setVertexBuffer:quadBuffer offset:0 atIndex:0];
                [encD setFragmentTexture:sourceTexture atIndex:0];
                [encD setFragmentBytes:&pDown length:sizeof(pDown) atIndex:0];
                [encD drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
                [encD endEncoding];

                BOOL roundOk = YES;
                for (int r = 0; r < blurRounds && roundOk; ++r) {
                    QuarterBlurParams pH{};
                    pH.srcRect = simd_make_float4(0.0f, 0.0f, blurScaleU, blurScaleV);
                    pH.uvLimits = simd_make_float4(blurMinU, blurMinV, blurMaxU, blurMaxV);
                    pH.stepInfo = simd_make_float4(stepTexX * invQTexW, 0.0f, 0.0f, 0.0f);
                    bAtt.texture = blurB;
                    id<MTLRenderCommandEncoder> encH = [commandBuffer renderCommandEncoderWithDescriptor:bPass];
                    if (!encH) { roundOk = NO; break; }
                    [encH setViewport:qvp];
                    [encH setRenderPipelineState:pipes.blurH];
                    [encH setVertexBuffer:quadBuffer offset:0 atIndex:0];
                    [encH setFragmentTexture:blurA atIndex:0];
                    [encH setFragmentBytes:&pH length:sizeof(pH) atIndex:0];
                    [encH drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
                    [encH endEncoding];

                    QuarterBlurParams pV{};
                    pV.srcRect = simd_make_float4(0.0f, 0.0f, blurScaleU, blurScaleV);
                    pV.uvLimits = simd_make_float4(blurMinU, blurMinV, blurMaxU, blurMaxV);
                    pV.stepInfo = simd_make_float4(0.0f, stepTexY * invQTexH, 0.0f, 0.0f);
                    bAtt.texture = blurA;
                    id<MTLRenderCommandEncoder> encV = [commandBuffer renderCommandEncoderWithDescriptor:bPass];
                    if (!encV) { roundOk = NO; break; }
                    [encV setViewport:qvp];
                    [encV setRenderPipelineState:pipes.blurV];
                    [encV setVertexBuffer:quadBuffer offset:0 atIndex:0];
                    [encV setFragmentTexture:blurB atIndex:0];
                    [encV setFragmentBytes:&pV length:sizeof(pV) atIndex:0];
                    [encV drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
                    [encV endEncoding];
                }
                if (roundOk) {
                    uniforms.glass.lens26Green0 = simd_make_float4(blurScaleU, blurScaleV, blurMinU, blurMinV);
                    uniforms.glass.lens26Blue0 = simd_make_float4(srcHalfX, srcHalfY, blurMaxU, blurMaxV);
                    blurReady = YES;
                }
            }
        } @finally {
            bAtt.texture = nil;
        }
    }

    uniforms.glass.lens26Red0 = simd_make_float4(srcU0, srcV0, srcU1 - srcU0, srcV1 - srcV0);
    if (!blurReady) {
        uniforms.glass.lens26Green0 = simd_make_float4(0.0f, 0.0f, 0.0f, 0.0f);
        uniforms.glass.lens26Blue0 = simd_make_float4(srcHalfX, srcHalfY, 0.0f, 0.0f);
    }

    MTLRenderPassDescriptor *pass = ThreadLocalFolderPassDesc(threadState);
    MTLRenderPassColorAttachmentDescriptor *target = pass.colorAttachments[0];
    BOOL ok = NO;
    @try {
        target.texture = destinationTexture;
        target.loadAction = mapping.coversFullDestination ? MTLLoadActionDontCare : MTLLoadActionLoad;
        target.storeAction = MTLStoreActionStore;

        id<MTLRenderCommandEncoder> enc = [commandBuffer renderCommandEncoderWithDescriptor:pass];
        if (!enc) return NO;

        MTLViewport viewport = { (double)mapping.dstX, (double)mapping.dstY, (double)vpW, (double)vpH, 0.0, 1.0 };
        [enc setViewport:viewport];

        [enc setRenderPipelineState:pipes.composite];
        [enc setVertexBuffer:quadBuffer offset:0 atIndex:0];
        id<MTLTexture> sampledBlur = blurReady ? blurA : sourceTexture;
        id<MTLTexture> textures[5] = { sampledBlur, sourceTexture, clearTex, sampledBlur, clearTex };
        [enc setFragmentTextures:textures withRange:NSMakeRange(0, 5)];
        [enc setFragmentBytes:&uniforms.glass length:sizeof(uniforms.glass) atIndex:0];
        [enc setFragmentBuffer:zeroMergeBuffer offset:0 atIndex:1];
        [enc drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
        [enc endEncoding];
        ok = YES;
    } @finally {
        target.texture = nil;
    }
    return ok;
}

void GFTheseusRendererShutdown(void) {
    ScopedUnfairLock guard(&gRenderLock);
    gRenderResourceEpoch.fetch_add(1, std::memory_order_acq_rel);
    gDevice = nil;
    gEmbeddedLibrary = nil;
    gEmbeddedAttempted = false;
    gQuadBuffer = nil;
    gZeroMergeBuffer = nil;
    gClear1x1 = nil;
    for (uint32_t i = 0; i < kBlurRingSize; ++i) {
        gBlurRingA[i] = nil;
        gBlurRingB[i] = nil;
    }
    gPipelinesByFormat = nil;
    gLastPipelines = {};
    gPipelineLibrary = nil;
    gLastDestFormat = MTLPixelFormatInvalid;
}
