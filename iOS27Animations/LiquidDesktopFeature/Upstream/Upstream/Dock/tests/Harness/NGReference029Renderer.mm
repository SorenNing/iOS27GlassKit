// Test-only independent 029 oracle. No production renderer/cache/command helpers.
#import "NGTheseusClearRenderer.h"
#include <math.h>

extern "C" void NGBaseline027ExpectedBuildClearParams(float, float, float, float, bool, bool, bool,
                                                     NGTheseusGlassParams *);
extern "C" void NGReference029BuildClearParams(float, float, float, float, bool, bool, bool,
                                               NGTheseusGlassParams *);

// 027's frozen optical uniforms are exactly 028's. Apply the independent user
// specification to those bytes, never to uniforms obtained from production 029.
void NGReference029BuildClearParams(float widthPx, float heightPx, float radiusPt, float pixelsPerPoint,
                                    bool isDark, bool continuousCapsule, bool hasCoarseBlur,
                                    NGTheseusGlassParams *outParams) {
    if (!outParams) return;
    NGBaseline027ExpectedBuildClearParams(widthPx, heightPx, radiusPt, pixelsPerPoint,
                                        isDark, continuousCapsule, hasCoarseBlur, outParams);
    outParams->glassBlur.w = 0.0f;
    outParams->chainInner.x *= 0.75f;
    outParams->glassOuter.x *= 0.75f;
    outParams->mergeParams.w *= 0.75f;
    outParams->glassShadow.x = 0.06f * 1.8f * 0.8f;
    outParams->glassRim.w = -0.3f; // Independent upstream Clear default.
}

extern "C" BOOL NGReference029RenderToDestination(id<MTLDevice> device, id<MTLLibrary> library,
    id<MTLCommandBuffer> cb, id<MTLTexture> input, id<MTLTexture> output,
    const NGDockGeometryState *geometry, bool dark, bool zeroBias) {
    if (!device || !library || !cb || !input || !output) return NO;
    // Deliberately uncached and independent of production pipeline/uniform code.
    MTLRenderPipelineDescriptor *pd = [MTLRenderPipelineDescriptor new];
    pd.vertexFunction = [library newFunctionWithName:@"vertexPassthrough"];
    pd.fragmentFunction = [library newFunctionWithName:@"glassRenderFragment"];
    MTLRenderPipelineColorAttachmentDescriptor *ca = pd.colorAttachments[0];
    ca.pixelFormat = output.pixelFormat;
    ca.blendingEnabled = YES;
    ca.rgbBlendOperation = MTLBlendOperationAdd;
    ca.alphaBlendOperation = MTLBlendOperationAdd;
    ca.sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
    ca.sourceAlphaBlendFactor = MTLBlendFactorOne;
    ca.destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    ca.destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    NSError *error = nil;
    id<MTLRenderPipelineState> pipeline = [device newRenderPipelineStateWithDescriptor:pd error:&error];
    if (!pipeline) return NO;
    const NGTheseusQuadVertex vertices[] = {
        {{-1.f,-1.f},{0.f,1.f}}, {{1.f,-1.f},{1.f,1.f}},
        {{-1.f,1.f},{0.f,0.f}}, {{1.f,1.f},{1.f,0.f}}
    };
    id<MTLBuffer> quad = [device newBufferWithBytes:vertices length:sizeof(vertices)
                                         options:MTLResourceStorageModeShared];
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                               width:1 height:1 mipmapped:NO];
    td.usage = MTLTextureUsageShaderRead;
    td.storageMode = MTLStorageModeShared;
    id<MTLTexture> empty = [device newTextureWithDescriptor:td];
    if (!quad || !empty) return NO;
    const uint32_t zero = 0;
    [empty replaceRegion:MTLRegionMake2D(0,0,1,1) mipmapLevel:0 withBytes:&zero bytesPerRow:4];
    const float w = (float)MIN(input.width, output.width), h = (float)MIN(input.height, output.height);
    float scale = 3.f, radius = fminf(w,h) / 3.f * 0.35f;
    bool capsule = false;
    if (geometry && geometry->valid && geometry->widthPt >= 1.f && geometry->heightPt >= 1.f) {
        scale = fminf(fmaxf(0.5f * (w / geometry->widthPt + h / geometry->heightPt), 0.5f), 4.f);
        radius = geometry->cornerRadiusPt;
        capsule = geometry->continuousCapsule;
    }
    NGTheseusGlassParams params;
    NGReference029BuildClearParams(w,h,radius,scale,dark,capsule,false,&params);
    if (zeroBias) params.glassRim.w = 0.0f;
    NGTheseusMergeShape shapes[8] = {};
    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture = output;
    pass.colorAttachments[0].loadAction = MTLLoadActionClear;
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    pass.colorAttachments[0].clearColor = MTLClearColorMake(0,0,0,0);
    id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:pass];
    if (!enc) return NO;
    MTLViewport vp = {output.width > input.width ? (output.width-input.width)*0.5 : 0,
                     output.height > input.height ? (output.height-input.height)*0.5 : 0, w,h,0,1};
    [enc setViewport:vp];
    [enc setRenderPipelineState:pipeline];
    [enc setVertexBuffer:quad offset:0 atIndex:0];
    for (NSUInteger slot = 0; slot < 5; ++slot) {
        [enc setFragmentTexture:(slot == 2 || slot == 4) ? empty : input atIndex:slot];
    }
    [enc setFragmentBytes:&params length:sizeof(params) atIndex:0];
    [enc setFragmentBytes:shapes length:sizeof(shapes) atIndex:1];
    [enc drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
    [enc endEncoding];
    return YES;
}
