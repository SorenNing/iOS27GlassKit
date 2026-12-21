#import "GFTheseusClearRenderer.h"
#include "GFExactCache.h"
#import <TargetConditionals.h>
#import <os/lock.h>
#include <math.h>
#include <string.h>
#include <vector>

#ifndef GF_TESTING
#include "GFTheseusMetallib.inc"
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

struct RenderUniformSet {
    GFTheseusGlassParams glass;
    int32_t detailRadius, coarseRadius;
    float detailSigma, coarseSigma;
};

static RenderUniformSet BuildRenderUniformSet(const GFRenderUniformKey &key) {
    RenderUniformSet value{};
    GFTheseusComputeBlurSpec(key.blurScale, &value.detailRadius, &value.detailSigma,
                             &value.coarseRadius, &value.coarseSigma);
    GFTheseusBuildClearParams(key.width, key.height, key.radius, key.scale,
                              key.isDark, key.continuousCapsule, true, &value.glass);
    return value;
}

struct ActiveCmdScratch {
    uintptr_t cmdKey;
    uint64_t entryId;
    NSUInteger width;
    NSUInteger height;
    MTLPixelFormat format;
    id<MTLTexture> scratchA;
    id<MTLTexture> detailTex;
    id<MTLTexture> coarseTex;
};

struct ActiveCmdCrop {
    uintptr_t cmdKey;
    uint64_t entryId;
    NSUInteger width;
    NSUInteger height;
    MTLPixelFormat format;
    id<MTLTexture> texture;
};

static thread_local GFExactCache<GFRenderUniformKey, RenderUniformSet, 16> gUniformCache;
static PipelineSet gLastPipelines{};
static id<MTLLibrary> gPipelineLibrary = nil;
static MTLPixelFormat gLastScratchFormat = MTLPixelFormatInvalid;
static MTLPixelFormat gLastDestFormat = MTLPixelFormatInvalid;

static os_unfair_lock gRenderLock = OS_UNFAIR_LOCK_INIT;
static id<MTLDevice> gDevice = nil;
static id<MTLLibrary> gEmbeddedLibrary = nil;
static bool gEmbeddedAttempted = false;
static id<MTLBuffer> gQuadBuffer = nil;
static id<MTLTexture> gClear1x1 = nil;
static NSMutableDictionary<NSNumber *, NSArray *> *gPipelinesByFormat = nil;
static std::vector<PooledTexture> *gTexturePool = nullptr;
static std::vector<CachedWeights> *gWeightsCache = nullptr;
static std::vector<ActiveCmdScratch> *gActiveCmdScratch = nullptr;
static std::vector<ActiveCmdCrop> *gActiveCmdCrop = nullptr;
static uint64_t gPoolFrameSeq = 0;
static uint64_t gCmdScratchSeq = 0;

static constexpr float kTintSpectrum = 0.5f;
static constexpr float kBlurSoftnessPt = 0.33f;
static constexpr float kClearFullBlurSigmaPt = 1.31f;
static constexpr float kClearDetailShare = 0.5f;
static constexpr float kClearCoarseShare = 1.0f;
static constexpr size_t kMaxPooledTextures = 48;
static constexpr size_t kMaxActiveCmdEntries = 32;

static void ResetDeviceCacheLocked(id<MTLDevice> device) {
    if (gDevice == device) return;
    gDevice = device;
    gEmbeddedLibrary = nil;
    gEmbeddedAttempted = false;
    gQuadBuffer = nil;
    gClear1x1 = nil;
    gPipelinesByFormat = [NSMutableDictionary dictionary];
    gLastPipelines = {};
    gPipelineLibrary = nil;
    gLastScratchFormat = gLastDestFormat = MTLPixelFormatInvalid;
    if (!gTexturePool) gTexturePool = new std::vector<PooledTexture>();
    gTexturePool->clear();
    gPoolFrameSeq = 0;
    if (!gWeightsCache) gWeightsCache = new std::vector<CachedWeights>();
    gWeightsCache->clear();
    if (!gActiveCmdScratch) gActiveCmdScratch = new std::vector<ActiveCmdScratch>();
    gActiveCmdScratch->clear();
    if (!gActiveCmdCrop) gActiveCmdCrop = new std::vector<ActiveCmdCrop>();
    gActiveCmdCrop->clear();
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

static id<MTLTexture> EnsureClearTextureLocked(id<MTLDevice> device) {
    if (gClear1x1) return gClear1x1;
    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                    width:1
                                                                                   height:1
                                                                                mipmapped:NO];
    desc.usage = MTLTextureUsageShaderRead;
#if TARGET_OS_OSX
    desc.storageMode = device.hasUnifiedMemory ? MTLStorageModeShared : MTLStorageModeManaged;
#else
    desc.storageMode = MTLStorageModeShared;
#endif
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
    if (gPipelineLibrary != library) {
        gPipelineLibrary = library;
        gPipelinesByFormat = [NSMutableDictionary dictionary];
        gLastPipelines = {};
    }
    if (gLastPipelines.composite && gLastScratchFormat == scratchFormat && gLastDestFormat == destFormat) {
        *outSet = gLastPipelines;
        return true;
    }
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
        // CABackdropLayer writes directly into an opaque destination surface
        // (e.g. BGRA10_XR). Disabling blending guarantees every pixel inside
        // MTLViewport is overwritten cleanly without ever blending against
        // uninitialized MTLLoadActionDontCare black tile memory or stale pool pixels.
        att.blendingEnabled = NO;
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
    gLastPipelines = *outSet;
    gLastScratchFormat = scratchFormat;
    gLastDestFormat = destFormat;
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
    GFTheseusComputeGaussianWeights(radius, sigma, weights.data());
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

static bool EncodeBlurPass(id<MTLCommandBuffer> commandBuffer,
                           MTLRenderPassColorAttachmentDescriptor *target,
                           MTLRenderPassDescriptor *pass,
                           id<MTLRenderPipelineState> pipeline,
                           id<MTLBuffer> quadBuffer,
                           id<MTLTexture> srcTex,
                           id<MTLTexture> dstTex,
                           id<MTLBuffer> weightsBuffer,
                           int32_t radius) {
    target.texture = dstTex;
    id<MTLRenderCommandEncoder> enc = [commandBuffer renderCommandEncoderWithDescriptor:pass];
    if (!enc) return false;
    GFTheseusBlurParams blurParams;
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
    return true;
}

static void ReleaseActiveCmdResources(uint64_t tripleId, id<MTLTexture> t0, id<MTLTexture> t1, id<MTLTexture> t2,
                                      uint64_t cropId, id<MTLTexture> cropTex) {
    {
        ScopedUnfairLock guard(&gRenderLock);
        if (tripleId && gActiveCmdScratch) {
            for (auto it = gActiveCmdScratch->begin(); it != gActiveCmdScratch->end(); ++it) {
                if (it->entryId == tripleId) {
                    gActiveCmdScratch->erase(it);
                    break;
                }
            }
        }
        if (cropId && gActiveCmdCrop) {
            for (auto it = gActiveCmdCrop->begin(); it != gActiveCmdCrop->end(); ++it) {
                if (it->entryId == cropId) {
                    gActiveCmdCrop->erase(it);
                    break;
                }
            }
        }
        if (cropTex && gTexturePool) {
            for (auto &slot : *gTexturePool) {
                if (slot.texture == cropTex) {
                    slot.inUse = false;
                    break;
                }
            }
        }
    }
    if (t0 || t1 || t2) {
        CheckinScratchTriple(t0, t1, t2);
    }
}

// 1-tap sub-rectangle crop from sourceTexture strictly inside QuartzCore's
// active source surface bounds (cropX, cropY, cropW, cropH) so unused pooled
// backing padding is never sampled. Uses blurH with blurRadius=0 so it works
// across pixel formats and NEVER reads destinationTexture.
static bool EncodeCropPass(id<MTLCommandBuffer> commandBuffer,
                           MTLRenderPassColorAttachmentDescriptor *target,
                           MTLRenderPassDescriptor *pass,
                           id<MTLRenderPipelineState> pipeline,
                           id<MTLTexture> srcTex,
                           id<MTLTexture> dstTex,
                           NSUInteger srcW,
                           NSUInteger srcH,
                           NSUInteger cropX,
                           NSUInteger cropY,
                           NSUInteger cropW,
                           NSUInteger cropH) {
    if (!srcTex || !dstTex || !srcW || !srcH || !cropW || !cropH ||
        cropX > srcW || cropW > srcW - cropX ||
        cropY > srcH || cropH > srcH - cropY) return false;
    target.texture = dstTex;
    id<MTLRenderCommandEncoder> enc = [commandBuffer renderCommandEncoderWithDescriptor:pass];
    if (!enc) return false;
    float u0 = (float)cropX / (float)srcW;
    float u1 = (float)(cropX + cropW) / (float)srcW;
    float v0 = (float)cropY / (float)srcH;
    float v1 = (float)(cropY + cropH) / (float)srcH;
    const GFTheseusQuadVertex verts[4] = {
        { { -1.0f, -1.0f }, { u0, v1 } },
        { {  1.0f, -1.0f }, { u1, v1 } },
        { { -1.0f,  1.0f }, { u0, v0 } },
        { {  1.0f,  1.0f }, { u1, v0 } },
    };
    GFTheseusBlurParams blurParams;
    blurParams.texelSize = simd_make_float2(0.0f, 0.0f);
    blurParams.blurRadius = 0;
    blurParams.encodedAverage = 1;
    float unitWeight = 1.0f;
    [enc setRenderPipelineState:pipeline];
    [enc setVertexBytes:verts length:sizeof(verts) atIndex:0];
    [enc setFragmentTexture:srcTex atIndex:0];
    [enc setFragmentBytes:&blurParams length:sizeof(blurParams) atIndex:0];
    [enc setFragmentBytes:&unitWeight length:sizeof(unitWeight) atIndex:1];
    [enc drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
    [enc endEncoding];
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

    float innerAmountPt = fminf(0.65f * shortSidePt, 60.0f);
    float innerHeightPt = fminf(0.36f * shortSidePt, 20.0f);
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

BOOL GFTheseusRenderToDestinationWithRects(id<MTLDevice> device,
                                           id<MTLLibrary> explicitLibrary,
                                           id<MTLCommandBuffer> commandBuffer,
                                           id<MTLTexture> sourceTexture,
                                           id<MTLTexture> destinationTexture,
                                           const GFSurfaceRect *sourceRect,
                                           const GFSurfaceRect *destinationRect,
                                           const GFFolderGeometryState *geometry,
                                           bool isDark, bool hasWorldOrigin,
                                           int32_t dstWorldX, int32_t dstWorldY) {
    if (!device || !commandBuffer || !sourceTexture || !destinationTexture) return NO;
    // Unknown (0) is Metal's unrestricted/default usage, not an empty allowlist.
    if (sourceTexture.usage != MTLTextureUsageUnknown &&
        !(sourceTexture.usage & MTLTextureUsageShaderRead)) return NO;
    if (destinationTexture.usage != MTLTextureUsageUnknown &&
        !(destinationTexture.usage & MTLTextureUsageRenderTarget)) return NO;
    if (sourceTexture.device != device || destinationTexture.device != device ||
        commandBuffer.device != device) return NO;
    if (commandBuffer.status != MTLCommandBufferStatusNotEnqueued &&
        commandBuffer.status != MTLCommandBufferStatusEnqueued) return NO;

    NSUInteger srcW = sourceTexture.width;
    NSUInteger srcH = sourceTexture.height;
    NSUInteger dstW = destinationTexture.width;
    NSUInteger dstH = destinationTexture.height;
    GFTheseusSurfaceMapping mapping{};
    if (GFTheseusResolveSurfaceRects(srcW, srcH, sourceRect, dstW, dstH, destinationRect,
                                     geometry, &mapping, hasWorldOrigin, dstWorldX, dstWorldY) != GFTheseusSurfaceLocal) return NO;

    float vpW = mapping.widthPx, vpH = mapping.heightPx;
    float pixelsPerPoint = mapping.pixelsPerPoint;
    float shortSidePt = fminf(mapping.fullWidthPx, mapping.fullHeightPx) / pixelsPerPoint;
    float radiusPt = shortSidePt * 0.35f;
    bool continuousCapsule = false;
    if (geometry && geometry->valid) {
        radiusPt = geometry->cornerRadiusPt;
        continuousCapsule = geometry->continuousCapsule;
        // When a small folder zooms via layer transform during open/close (e.g. 64pt <-> 959x1051px),
        // scale its corner radius continuously toward the 38pt expanded folder radius with no jump.
        float geomShortPt = fminf(geometry->widthPt, geometry->heightPt);
        if (geomShortPt >= 1.0f && shortSidePt > geomShortPt) {
            float zoomFactor = shortSidePt / geomShortPt;
            radiusPt = fminf(geometry->cornerRadiusPt * zoomFactor, fminf(38.0f, shortSidePt * 0.5f));
        }
    }

    NSUInteger origSrcW = srcW, origSrcH = srcH;
    NSUInteger cropW = (NSUInteger)mapping.cropW;
    NSUInteger cropH = (NSUInteger)mapping.cropH;
    if (mapping.cropSource) {
        srcW = cropW;
        srcH = cropH;
    }

    // Run Passes 1-4 (low-frequency Gaussian blurs) at half resolution while keeping
    // sourceTexture and Pass 5 (glassRenderFragment rim/refraction) at full native @3x resolution.
    NSUInteger blurW = (srcW >= 64) ? ((srcW + 1) / 2) : srcW;
    NSUInteger blurH = (srcH >= 32) ? ((srcH + 1) / 2) : srcH;
    float blurScaleX = (float)blurW / (float)srcW;
    float blurScaleY = (float)blurH / (float)srcH;
    float blurPixelsPerPoint = pixelsPerPoint * 0.5f * (blurScaleX + blurScaleY);

    MTLPixelFormat destFormat = destinationTexture.pixelFormat;
    MTLPixelFormat scratchFormat = destFormat;

    const GFRenderUniformKey uKey{mapping.fullWidthPx, mapping.fullHeightPx, radiusPt,
                                  pixelsPerPoint, blurPixelsPerPoint, isDark, continuousCapsule};
    RenderUniformSet uniforms = gUniformCache.get(uKey, BuildRenderUniformSet);
    // Per-frame clip coordinates are not part of the immutable optical cache.
    if (mapping.fullWidthPx != vpW || mapping.fullHeightPx != vpH) {
        uniforms.glass.lens26Blue1 = simd_make_float4(mapping.clipOffsetX, mapping.clipOffsetY, vpW, vpH);
    }
    PipelineSet pipes{};
    id<MTLBuffer> quadBuffer = nil;
    id<MTLTexture> clearTex = nil;
    id<MTLBuffer> detailWeights = nil;
    id<MTLBuffer> coarseWeights = nil;
    id<MTLTexture> croppedSource = nil;
    id<MTLTexture> scratchA = nil;
    id<MTLTexture> detailTex = nil;
    id<MTLTexture> coarseTex = nil;
    uint64_t ownedTripleId = 0;
    uint64_t ownedCropId = 0;
    const uintptr_t cmdKey = (uintptr_t)(__bridge void *)commandBuffer;

    {
        ScopedUnfairLock guard(&gRenderLock);
        ResetDeviceCacheLocked(device);
        id<MTLLibrary> library = EnsureLibraryLocked(device, explicitLibrary);
        if (!library) return NO;
        quadBuffer = EnsureQuadBufferLocked(device);
        clearTex = EnsureClearTextureLocked(device);
        if (!quadBuffer || !clearTex) return NO;

        // Metal executes render passes sequentially within one MTLCommandBuffer, and
        // Passes 1-4 overwrite scratch textures with MTLLoadActionDontCare before Pass 5
        // reads them. Reuse the same scratch triple across same-sized folders in the
        // same frame/commandBuffer to cut VRAM churn and completion handlers by ~80-90%.
        if (gActiveCmdScratch) {
            for (const auto &entry : *gActiveCmdScratch) {
                if (entry.cmdKey == cmdKey && entry.width == blurW && entry.height == blurH &&
                    (entry.format == scratchFormat || entry.format == MTLPixelFormatBGRA8Unorm)) {
                    scratchFormat = entry.format;
                    scratchA = entry.scratchA;
                    detailTex = entry.detailTex;
                    coarseTex = entry.coarseTex;
                    break;
                }
            }
        }
        bool checkedOutTriple = false;
        if (!scratchA) {
            scratchA = CheckoutScratchLocked(device, blurW, blurH, scratchFormat);
            if (!scratchA && scratchFormat != MTLPixelFormatBGRA8Unorm) {
                scratchFormat = MTLPixelFormatBGRA8Unorm;
                scratchA = CheckoutScratchLocked(device, blurW, blurH, scratchFormat);
            }
            if (!scratchA) return NO;
            checkedOutTriple = true;
        }

        if (!EnsurePipelinesLocked(device, library, scratchFormat, destFormat, &pipes)) {
            if (checkedOutTriple) {
                for (auto &slot : *gTexturePool) if (slot.texture == scratchA) { slot.inUse = false; break; }
            }
            return NO;
        }
        bool checkedOutCrop = false;
        if (mapping.cropSource) {
            if (gActiveCmdCrop) {
                for (const auto &entry : *gActiveCmdCrop) {
                    if (entry.cmdKey == cmdKey && entry.width == cropW && entry.height == cropH &&
                        entry.format == scratchFormat) {
                        croppedSource = entry.texture;
                        break;
                    }
                }
            }
            if (!croppedSource) {
                croppedSource = CheckoutScratchLocked(device, cropW, cropH, scratchFormat);
                if (!croppedSource) {
                    if (checkedOutTriple) {
                        for (auto &slot : *gTexturePool) if (slot.texture == scratchA) { slot.inUse = false; break; }
                    }
                    return NO;
                }
                checkedOutCrop = true;
            }
        }
        detailWeights = WeightsBufferLocked(device, uniforms.detailRadius, uniforms.detailSigma);
        coarseWeights = WeightsBufferLocked(device, uniforms.coarseRadius, uniforms.coarseSigma);
        if (checkedOutTriple) {
            detailTex = CheckoutScratchLocked(device, blurW, blurH, scratchFormat);
            coarseTex = CheckoutScratchLocked(device, blurW, blurH, scratchFormat);
        }
        if (!detailWeights || !coarseWeights || !detailTex || !coarseTex) {
            if (checkedOutTriple || checkedOutCrop) {
                for (auto &slot : *gTexturePool) {
                    if ((checkedOutTriple && (slot.texture == scratchA || slot.texture == detailTex || slot.texture == coarseTex)) ||
                        (checkedOutCrop && croppedSource && slot.texture == croppedSource)) {
                        slot.inUse = false;
                    }
                }
            }
            return NO;
        }
        if (checkedOutTriple) {
            ownedTripleId = ++gCmdScratchSeq;
            if (!gActiveCmdScratch) gActiveCmdScratch = new std::vector<ActiveCmdScratch>();
            if (gActiveCmdScratch->size() < kMaxActiveCmdEntries) {
                gActiveCmdScratch->push_back({cmdKey, ownedTripleId, blurW, blurH, scratchFormat,
                                              scratchA, detailTex, coarseTex});
            }
        }
        if (checkedOutCrop && croppedSource) {
            ownedCropId = ++gCmdScratchSeq;
            if (!gActiveCmdCrop) gActiveCmdCrop = new std::vector<ActiveCmdCrop>();
            if (gActiveCmdCrop->size() < kMaxActiveCmdEntries) {
                gActiveCmdCrop->push_back({cmdKey, ownedCropId, cropW, cropH, scratchFormat, croppedSource});
            }
        }
    }

    if (ownedTripleId || ownedCropId) {
        id<MTLTexture> cbT0 = ownedTripleId ? scratchA : nil;
        id<MTLTexture> cbT1 = ownedTripleId ? detailTex : nil;
        id<MTLTexture> cbT2 = ownedTripleId ? coarseTex : nil;
        id<MTLTexture> cbCrop = ownedCropId ? croppedSource : nil;
        [commandBuffer addCompletedHandler:^(__unused id<MTLCommandBuffer> completed) {
            ReleaseActiveCmdResources(ownedTripleId, cbT0, cbT1, cbT2, ownedCropId, cbCrop);
        }];
    }

    // One descriptor per render invocation, with no cross-thread or cross-frame
    // mutable state. The crop/blur encoders use DontCare; final sub-rects use Load.
    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    MTLRenderPassColorAttachmentDescriptor *target = pass.colorAttachments[0];
    target.loadAction = MTLLoadActionDontCare;
    target.storeAction = MTLStoreActionStore;
    if (croppedSource) {
        if (!EncodeCropPass(commandBuffer, target, pass, pipes.blurH, sourceTexture, croppedSource,
                            origSrcW, origSrcH,
                            (NSUInteger)mapping.cropX, (NSUInteger)mapping.cropY,
                            cropW, cropH))
            return NO;
        sourceTexture = croppedSource;
    }

    // Preserve all four passes and their ordering; stop on encoder failure.
    if (!EncodeBlurPass(commandBuffer, target, pass, pipes.blurV, quadBuffer, sourceTexture, scratchA, detailWeights, uniforms.detailRadius) ||
        !EncodeBlurPass(commandBuffer, target, pass, pipes.blurH, quadBuffer, scratchA, detailTex, detailWeights, uniforms.detailRadius) ||
        !EncodeBlurPass(commandBuffer, target, pass, pipes.blurV, quadBuffer, detailTex, scratchA, coarseWeights, uniforms.coarseRadius) ||
        !EncodeBlurPass(commandBuffer, target, pass, pipes.blurH, quadBuffer, scratchA, coarseTex, coarseWeights, uniforms.coarseRadius)) return NO;

    // Pass 5: original TheseusShaders.metal glassRenderFragment into QuartzCore destination
    const GFTheseusGlassParams &params = uniforms.glass;
    static const GFTheseusMergeShape kZeroMergeShapes[8] = {};

    target.texture = destinationTexture;
    // NEVER clear destinationTexture to (0, 0, 0, 0): QuartzCore backdrop surfaces
    // (BGRA10_XR / opaque backdrop composite) turn cleared pixels outside the active
    // viewport into solid pure black (RGB=0..5) lines on right/bottom edges. Use
    // DontCare when writing the full destination texture, and Load when writing a
    // strict sub-rect inside a pooled backing texture so surrounding pixels stay intact.
    target.loadAction = mapping.coversFullDestination ? MTLLoadActionDontCare : MTLLoadActionLoad;

    id<MTLRenderCommandEncoder> enc = [commandBuffer renderCommandEncoderWithDescriptor:pass];
    if (!enc) return NO;

    // Anchor finalPass strictly to QuartzCore's active destination surface bounds
    // (dstX, dstY, vpW, vpH) so all four rims land inside the composited rect.
    MTLViewport viewport = { (double)mapping.dstX, (double)mapping.dstY, (double)vpW, (double)vpH, 0.0, 1.0 };
    [enc setViewport:viewport];

    [enc setRenderPipelineState:pipes.composite];
    [enc setVertexBuffer:quadBuffer offset:0 atIndex:0];
    [enc setFragmentTexture:detailTex atIndex:0];
    [enc setFragmentTexture:sourceTexture atIndex:1];
    [enc setFragmentTexture:clearTex atIndex:2];
    [enc setFragmentTexture:coarseTex atIndex:3];
    [enc setFragmentTexture:clearTex atIndex:4];
    [enc setFragmentBytes:&params length:sizeof(params) atIndex:0];
    [enc setFragmentBytes:kZeroMergeShapes length:sizeof(kZeroMergeShapes) atIndex:1];
    [enc drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
    [enc endEncoding];
    return YES;
}

void GFTheseusRendererShutdown(void) {
    ScopedUnfairLock guard(&gRenderLock);
    gDevice = nil;
    gEmbeddedLibrary = nil;
    gEmbeddedAttempted = false;
    gQuadBuffer = nil;
    gClear1x1 = nil;
    gPipelinesByFormat = nil;
    gLastPipelines = {};
    gPipelineLibrary = nil;
    gLastScratchFormat = gLastDestFormat = MTLPixelFormatInvalid;
    if (gTexturePool) gTexturePool->clear();
    if (gWeightsCache) gWeightsCache->clear();
    if (gActiveCmdScratch) gActiveCmdScratch->clear();
    if (gActiveCmdCrop) gActiveCmdCrop->clear();
    gPoolFrameSeq = 0;
}
