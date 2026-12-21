// Test-only released 0.1.25 renderer, byte-for-byte body; never packaged.
#define NGTheseusBuildClearParams NGBaseline027ExpectedBuildClearParams
#define NGTheseusComputeBlurSpec NGBaseline027ExpectedComputeBlurSpec
#define NGTheseusComputeGaussianWeights NGBaseline027ExpectedComputeGaussianWeights
#define NGTheseusRenderToDestination NGBaseline027ExpectedRenderToDestination
#define NGTheseusRendererShutdown NGBaseline027ExpectedRendererShutdown
#import "NGTheseusClearRenderer.h"
#import <os/lock.h>
#include <math.h>
#include <string.h>
#include <vector>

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
    id<MTLRenderPipelineState> blurH;
    id<MTLRenderPipelineState> blurV;
    id<MTLRenderPipelineState> composite;
};

struct PooledTexture {
    id<MTLTexture> texture;
    NSUInteger width;
    NSUInteger height;
    MTLPixelFormat format;
    bool inUse;
    uint64_t lastUsedFrame;
};

struct CachedWeights {
    int32_t radius;
    float sigma;
    id<MTLBuffer> buffer;
};

static os_unfair_lock gRenderLock = OS_UNFAIR_LOCK_INIT;
static id<MTLDevice> gDevice = nil;
static id<MTLLibrary> gEmbeddedLibrary = nil;
static bool gEmbeddedAttempted = false;
static id<MTLBuffer> gQuadBuffer = nil;
static id<MTLTexture> gClear1x1 = nil;
static NSMutableDictionary<NSNumber *, NSArray *> *gPipelinesByFormat = nil;
static std::vector<PooledTexture> *gTexturePool = nullptr;
static std::vector<CachedWeights> *gWeightsCache = nullptr;
static uint64_t gPoolFrameSeq = 0;

static constexpr float kTintSpectrum = 0.5f;
static constexpr float kBlurSoftnessPt = 0.33f;
static constexpr float kClearFullBlurSigmaPt = 1.31f;
static constexpr float kClearDetailShare = 0.5f;
static constexpr float kClearCoarseShare = 1.0f;
static constexpr size_t kMaxPooledTextures = 16;

static void ResetDeviceCacheLocked(id<MTLDevice> device) {
    if (gDevice == device) return;
    gDevice = device;
    gEmbeddedLibrary = nil;
    gEmbeddedAttempted = false;
    gQuadBuffer = nil;
    gClear1x1 = nil;
    gPipelinesByFormat = [NSMutableDictionary dictionary];
    if (!gTexturePool) gTexturePool = new std::vector<PooledTexture>();
    gTexturePool->clear();
    gPoolFrameSeq = 0;
    if (!gWeightsCache) gWeightsCache = new std::vector<CachedWeights>();
    gWeightsCache->clear();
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
                                  MTLPixelFormat scratchFormat,
                                  MTLPixelFormat destFormat,
                                  PipelineSet *outSet) {
    if (!library || scratchFormat == MTLPixelFormatInvalid || destFormat == MTLPixelFormatInvalid) return false;
    if (!gPipelinesByFormat) gPipelinesByFormat = [NSMutableDictionary dictionary];

    auto getBlur = [&](MTLPixelFormat fmt) -> NSArray * {
        NSNumber *key = @((uint64_t)fmt | (1ULL << 32));
        NSArray *cached = gPipelinesByFormat[key];
        if (cached) return cached;
        id<MTLFunction> vtx = [library newFunctionWithName:@"vertexPassthrough"];
        id<MTLFunction> fh = [library newFunctionWithName:@"gaussianBlurHorizontal"];
        id<MTLFunction> fv = [library newFunctionWithName:@"gaussianBlurVertical"];
        if (!vtx || !fh || !fv) return nil;
        MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new];
        d.vertexFunction = vtx;
        d.colorAttachments[0].pixelFormat = fmt;
        d.colorAttachments[0].blendingEnabled = NO;
        NSError *err = nil;
        d.fragmentFunction = fh;
        id<MTLRenderPipelineState> ph = [device newRenderPipelineStateWithDescriptor:d error:&err];
        d.fragmentFunction = fv;
        id<MTLRenderPipelineState> pv = ph ? [device newRenderPipelineStateWithDescriptor:d error:&err] : nil;
        if (!ph || !pv) return nil;
        NSArray *pair = @[ph, pv];
        gPipelinesByFormat[key] = pair;
        return pair;
    };

    auto getComposite = [&](MTLPixelFormat fmt) -> id<MTLRenderPipelineState> {
        NSNumber *key = @((uint64_t)fmt | (2ULL << 32));
        NSArray *cached = gPipelinesByFormat[key];
        if (cached.count == 1) return cached[0];
        id<MTLFunction> vtx = [library newFunctionWithName:@"vertexPassthrough"];
        id<MTLFunction> frag = [library newFunctionWithName:@"glassRenderFragment"];
        if (!vtx || !frag) return nil;
        MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new];
        d.vertexFunction = vtx;
        d.fragmentFunction = frag;
        MTLRenderPipelineColorAttachmentDescriptor *att = d.colorAttachments[0];
        att.pixelFormat = fmt;
        att.blendingEnabled = YES;
        att.rgbBlendOperation = MTLBlendOperationAdd;
        att.alphaBlendOperation = MTLBlendOperationAdd;
        att.sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
        att.sourceAlphaBlendFactor = MTLBlendFactorOne;
        att.destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        att.destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        NSError *err = nil;
        id<MTLRenderPipelineState> ps = [device newRenderPipelineStateWithDescriptor:d error:&err];
        if (!ps) return nil;
        gPipelinesByFormat[key] = @[ps];
        return ps;
    };

    NSArray *blurPair = getBlur(scratchFormat);
    id<MTLRenderPipelineState> comp = getComposite(destFormat);
    if (blurPair.count != 2 || !comp) return false;
    outSet->blurH = blurPair[0];
    outSet->blurV = blurPair[1];
    outSet->composite = comp;
    return true;
}

static id<MTLBuffer> WeightsBufferLocked(id<MTLDevice> device, int32_t radius, float sigma) {
    if (!gWeightsCache) gWeightsCache = new std::vector<CachedWeights>();
    for (const auto &entry : *gWeightsCache) {
        if (entry.radius == radius && fabsf(entry.sigma - sigma) < 1e-5f) {
            return entry.buffer;
        }
    }
    int32_t count = radius > 0 ? radius + 1 : 1;
    std::vector<float> weights((size_t)count, 0.0f);
    NGTheseusComputeGaussianWeights(radius, sigma, weights.data());
    id<MTLBuffer> buf = [device newBufferWithBytes:weights.data()
                                            length:weights.size() * sizeof(float)
                                           options:MTLResourceStorageModeShared];
    if (!buf) return nil;
    if (gWeightsCache->size() >= 16) gWeightsCache->erase(gWeightsCache->begin());
    gWeightsCache->push_back({radius, sigma, buf});
    return buf;
}

static id<MTLTexture> CheckoutScratchLocked(id<MTLDevice> device,
                                            NSUInteger width,
                                            NSUInteger height,
                                            MTLPixelFormat format) {
    if (!gTexturePool) gTexturePool = new std::vector<PooledTexture>();
    uint64_t seq = ++gPoolFrameSeq;
    for (auto &slot : *gTexturePool) {
        if (!slot.inUse && slot.width == width && slot.height == height && slot.format == format) {
            slot.inUse = true;
            slot.lastUsedFrame = seq;
            return slot.texture;
        }
    }
    // Only evict the least-recently-used idle texture once pool hits capacity so multi-size docks stay warm.
    if (gTexturePool->size() >= kMaxPooledTextures) {
        auto oldest = gTexturePool->end();
        for (auto it = gTexturePool->begin(); it != gTexturePool->end(); ++it) {
            if (!it->inUse && (oldest == gTexturePool->end() || it->lastUsedFrame < oldest->lastUsedFrame)) {
                oldest = it;
            }
        }
        if (oldest != gTexturePool->end()) {
            gTexturePool->erase(oldest);
        }
    }
    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format
                                                                                    width:width
                                                                                   height:height
                                                                                mipmapped:NO];
    desc.usage = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
    desc.storageMode = MTLStorageModePrivate;
    id<MTLTexture> tex = [device newTextureWithDescriptor:desc];
    if (!tex) return nil;
    if (gTexturePool->size() < kMaxPooledTextures) {
        gTexturePool->push_back({tex, width, height, format, true, seq});
    }
    return tex;
}

static void CheckinScratchTriple(id<MTLTexture> t0, id<MTLTexture> t1, id<MTLTexture> t2) {
    ScopedUnfairLock guard(&gRenderLock);
    if (!gTexturePool) return;
    for (auto &slot : *gTexturePool) {
        if (slot.texture == t0 || slot.texture == t1 || slot.texture == t2) {
            slot.inUse = false;
        }
    }
}

static void EncodeBlurPass(id<MTLCommandBuffer> commandBuffer,
                           id<MTLRenderPipelineState> pipeline,
                           id<MTLBuffer> quadBuffer,
                           id<MTLTexture> srcTex,
                           id<MTLTexture> dstTex,
                           id<MTLBuffer> weightsBuffer,
                           int32_t radius) {
    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture = dstTex;
    pass.colorAttachments[0].loadAction = MTLLoadActionDontCare;
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLRenderCommandEncoder> enc = [commandBuffer renderCommandEncoderWithDescriptor:pass];
    if (!enc) return;
    NGTheseusBlurParams blurParams;
    // Step in destination texel coordinates so half-res pass 1 bilinearly averages 2x2 source blocks in one pass.
    blurParams.texelSize = simd_make_float2(1.0f / (float)dstTex.width, 1.0f / (float)dstTex.height);
    blurParams.blurRadius = radius;
    blurParams.encodedAverage = 1;
    [enc setRenderPipelineState:pipeline];
    [enc setVertexBuffer:quadBuffer offset:0 atIndex:0];
    [enc setFragmentTexture:srcTex atIndex:0];
    [enc setFragmentBytes:&blurParams length:sizeof(blurParams) atIndex:0];
    [enc setFragmentBuffer:weightsBuffer offset:0 atIndex:1];
    [enc drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
    [enc endEncoding];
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
    if (commandBuffer.status != MTLCommandBufferStatusNotEnqueued &&
        commandBuffer.status != MTLCommandBufferStatusEnqueued) return NO;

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

    // Run Passes 1-4 (low-frequency Gaussian blurs) at half resolution while keeping
    // sourceTexture and Pass 5 (glassRenderFragment rim/refraction) at full native @3x resolution.
    NSUInteger blurW = (srcW >= 64) ? ((srcW + 1) / 2) : srcW;
    NSUInteger blurH = (srcH >= 32) ? ((srcH + 1) / 2) : srcH;
    float blurScaleX = (float)blurW / (float)srcW;
    float blurScaleY = (float)blurH / (float)srcH;
    float blurPixelsPerPoint = pixelsPerPoint * 0.5f * (blurScaleX + blurScaleY);

    int32_t detailRadius = 1, coarseRadius = 1;
    float detailSigmaPx = 1.0f, coarseSigmaPx = 1.0f;
    NGTheseusComputeBlurSpec(blurPixelsPerPoint, &detailRadius, &detailSigmaPx, &coarseRadius, &coarseSigmaPx);

    MTLPixelFormat destFormat = destinationTexture.pixelFormat;
    MTLPixelFormat scratchFormat = destFormat;

    PipelineSet pipes{};
    id<MTLBuffer> quadBuffer = nil;
    id<MTLTexture> clearTex = nil;
    id<MTLBuffer> detailWeights = nil;
    id<MTLBuffer> coarseWeights = nil;
    id<MTLTexture> scratchA = nil;
    id<MTLTexture> detailTex = nil;
    id<MTLTexture> coarseTex = nil;

    {
        ScopedUnfairLock guard(&gRenderLock);
        ResetDeviceCacheLocked(device);
        id<MTLLibrary> library = EnsureLibraryLocked(device, explicitLibrary);
        if (!library) return NO;
        quadBuffer = EnsureQuadBufferLocked(device);
        clearTex = EnsureClearTextureLocked(device);
        if (!quadBuffer || !clearTex) return NO;

        scratchA = CheckoutScratchLocked(device, blurW, blurH, scratchFormat);
        if (!scratchA && scratchFormat != MTLPixelFormatBGRA8Unorm) {
            scratchFormat = MTLPixelFormatBGRA8Unorm;
            scratchA = CheckoutScratchLocked(device, blurW, blurH, scratchFormat);
        }
        if (!scratchA) return NO;

        if (!EnsurePipelinesLocked(device, library, scratchFormat, destFormat, &pipes)) {
            for (auto &slot : *gTexturePool) if (slot.texture == scratchA) { slot.inUse = false; break; }
            return NO;
        }
        detailWeights = WeightsBufferLocked(device, detailRadius, detailSigmaPx);
        coarseWeights = WeightsBufferLocked(device, coarseRadius, coarseSigmaPx);
        detailTex = CheckoutScratchLocked(device, blurW, blurH, scratchFormat);
        coarseTex = CheckoutScratchLocked(device, blurW, blurH, scratchFormat);
        if (!detailWeights || !coarseWeights || !detailTex || !coarseTex) {
            for (auto &slot : *gTexturePool) {
                if (slot.texture == scratchA || slot.texture == detailTex || slot.texture == coarseTex) {
                    slot.inUse = false;
                }
            }
            return NO;
        }
    }

    [commandBuffer addCompletedHandler:^(__unused id<MTLCommandBuffer> completed) {
        CheckinScratchTriple(scratchA, detailTex, coarseTex);
    }];

    // Pass 1 & 2: detail separable Gaussian blur (source -> scratchA -> detailTex)
    EncodeBlurPass(commandBuffer, pipes.blurV, quadBuffer, sourceTexture, scratchA, detailWeights, detailRadius);
    EncodeBlurPass(commandBuffer, pipes.blurH, quadBuffer, scratchA, detailTex, detailWeights, detailRadius);

    // Pass 3 & 4: coarse separable Gaussian blur (detailTex -> scratchA -> coarseTex)
    EncodeBlurPass(commandBuffer, pipes.blurV, quadBuffer, detailTex, scratchA, coarseWeights, coarseRadius);
    EncodeBlurPass(commandBuffer, pipes.blurH, quadBuffer, scratchA, coarseTex, coarseWeights, coarseRadius);

    // Pass 5: original TheseusShaders.metal glassRenderFragment into QuartzCore destination
    NGTheseusGlassParams params;
    NGTheseusBuildClearParams(vpW, vpH, radiusPt, pixelsPerPoint, isDark, continuousCapsule, true, &params);
    NGTheseusMergeShape mergeShapes[8];
    memset(mergeShapes, 0, sizeof(mergeShapes));

    MTLRenderPassDescriptor *finalPass = [MTLRenderPassDescriptor renderPassDescriptor];
    finalPass.colorAttachments[0].texture = destinationTexture;
    finalPass.colorAttachments[0].loadAction = MTLLoadActionClear;
    finalPass.colorAttachments[0].clearColor = MTLClearColorMake(0.0, 0.0, 0.0, 0.0);
    finalPass.colorAttachments[0].storeAction = MTLStoreActionStore;

    id<MTLRenderCommandEncoder> enc = [commandBuffer renderCommandEncoderWithDescriptor:finalPass];
    if (!enc) return NO;

    double originX = dstW > srcW ? (double)(dstW - srcW) * 0.5 : 0.0;
    double originY = dstH > srcH ? (double)(dstH - srcH) * 0.5 : 0.0;
    MTLViewport viewport = { originX, originY, (double)vpW, (double)vpH, 0.0, 1.0 };
    [enc setViewport:viewport];

    [enc setRenderPipelineState:pipes.composite];
    [enc setVertexBuffer:quadBuffer offset:0 atIndex:0];
    [enc setFragmentTexture:detailTex atIndex:0];
    [enc setFragmentTexture:sourceTexture atIndex:1];
    [enc setFragmentTexture:clearTex atIndex:2];
    [enc setFragmentTexture:coarseTex atIndex:3];
    [enc setFragmentTexture:clearTex atIndex:4];
    [enc setFragmentBytes:&params length:sizeof(params) atIndex:0];
    [enc setFragmentBytes:mergeShapes length:sizeof(mergeShapes) atIndex:1];
    [enc drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
    [enc endEncoding];
    return YES;
}

void NGTheseusRendererShutdown(void) {
    ScopedUnfairLock guard(&gRenderLock);
    gDevice = nil;
    gEmbeddedLibrary = nil;
    gEmbeddedAttempted = false;
    gQuadBuffer = nil;
    gClear1x1 = nil;
    gPipelinesByFormat = nil;
    if (gTexturePool) gTexturePool->clear();
    if (gWeightsCache) gWeightsCache->clear();
    gPoolFrameSeq = 0;
}
