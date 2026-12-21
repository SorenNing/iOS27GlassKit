#import "NGHarness.h"
#import <objc/message.h>

static id<MTLRenderPipelineState> NGPipeline(NGRecorder *r, id<MTLDevice> device, id<MTLLibrary> library,
                                           NSString *prefix, NSString *vertex, NSString *fragment) {
    MTLRenderPipelineDescriptor *desc = [MTLRenderPipelineDescriptor new];
    desc.vertexFunction = [library newFunctionWithName:vertex]; desc.fragmentFunction = [library newFunctionWithName:fragment];
    desc.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    NSError *error = nil;
    id<MTLRenderPipelineState> state = desc.vertexFunction && desc.fragmentFunction ? [device newRenderPipelineStateWithDescriptor:desc error:&error] : nil;
    [r check:state != nil name:[NSString stringWithFormat:@"resource.%@.pipeline.%@", prefix, fragment]
       evidence:@{@"vertex": vertex, @"fragment": fragment, @"error": error.description ?: @"none"}];
    return state;
}

void NGRunResourceTests(NGRecorder *r) {
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    [r check:device != nil name:@"resource.metal_device_required" evidence:@{@"device": device.name ?: @"unavailable"}];
    if (!device) return;
    NSArray<NSBundle *> *bundles = @[(id)NGBundleResources() ?: NSNull.null];
    NSArray *names = @[@"theseus"];
    NSMutableArray *libraries = [NSMutableArray array];
    for (NSUInteger index = 0; index < 1; index++) {
        NSBundle *bundle = bundles[index] == (id)NSNull.null ? nil : bundles[index];
        NSURL *url = [bundle URLForResource:@"default" withExtension:@"metallib"];
        NSError *error = nil;
        id<MTLLibrary> library = url ? [device newLibraryWithURL:url error:&error] : nil;
        [r check:bundle && url && library name:[NSString stringWithFormat:@"resource.%@.load_original_metallib", names[index]]
           evidence:@{@"bundle": bundle.bundlePath ?: @"missing", @"metallib": url.path ?: @"missing", @"functions": library.functionNames ?: @[], @"error": error.description ?: @"none"}];
        [libraries addObject:library ?: (id)NSNull.null];
    }
    id<MTLLibrary> theseus = libraries[0] == NSNull.null ? nil : libraries[0];
    if (theseus) for (NSString *fragment in @[@"gaussianBlurHorizontal", @"gaussianBlurVertical", @"glassRenderFragment"])
        NGPipeline(r, device, theseus, @"theseus", @"vertexPassthrough", fragment);
}
