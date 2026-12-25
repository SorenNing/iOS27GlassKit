#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct GFBackboardRoute {
    uint32_t slot;
    bool isDark;
} GFBackboardRoute;

typedef struct GFBackboardRenderLayout {
    ptrdiff_t filterAtomOffset;
    ptrdiff_t sourceTextureOffset;
    ptrdiff_t destinationTextureOffset;
    ptrdiff_t contextDestinationOffset;
    ptrdiff_t commandBufferOffset;
} GFBackboardRenderLayout;

typedef void (*GFGaussianRender13Fn)(
    void *self, void *filter, uintptr_t opaque2, void *context, float opacity,
    void *sourceSurface, float scale, uintptr_t flags,
    uintptr_t opaque6, uintptr_t opaque7, uintptr_t opaque8);

typedef void (*GFGaussianRender14Fn)(
    void *self, void *filter, uintptr_t opaque2, void *context, float opacity,
    void *sourceSurface, float scale, double opaqueD2,
    uintptr_t opaque5, uintptr_t opaque6, uintptr_t opaque7);

typedef void (*GFBackboardStopEncodersFn)(void *context);
typedef bool (*GFBackboardLookupRouteFn)(uint32_t atom, GFBackboardRoute *outRoute);

typedef struct GFBackboardRenderBindings {
    GFBackboardRenderLayout layout;
    GFGaussianRender13Fn previousRender13;
    GFGaussianRender14Fn previousRender14;
    GFBackboardStopEncodersFn stopEncoders;
    GFBackboardLookupRouteFn lookupRoute;
} GFBackboardRenderBindings;

GFBackboardRenderLayout GFBackboardLayoutForOS(unsigned major, ptrdiff_t commandBufferOffset);
bool GFBackboardRenderConfigure(const GFBackboardRenderBindings *bindings);
void GFBackboardRender13(void *self, void *filter, uintptr_t opaque2, void *context,
                         float opacity, void *sourceSurface, float scale, uintptr_t flags,
                         uintptr_t opaque6, uintptr_t opaque7, uintptr_t opaque8, GFBackboardRoute route);
void GFBackboardRender14(void *self, void *filter, uintptr_t opaque2, void *context,
                         float opacity, void *sourceSurface, float scale, double opaqueD2,
                         uintptr_t opaque5, uintptr_t opaque6, uintptr_t opaque7, GFBackboardRoute route);
void GFBackboardRenderUIGlass13(void *self, void *filter, uintptr_t opaque2, void *context,
                                float opacity, void *sourceSurface, float scale, uintptr_t flags,
                                uintptr_t opaque6, uintptr_t opaque7, uintptr_t opaque8, GFBackboardRoute route);
void GFBackboardRenderUIGlass14(void *self, void *filter, uintptr_t opaque2, void *context,
                                float opacity, void *sourceSurface, float scale, double opaqueD2,
                                uintptr_t opaque5, uintptr_t opaque6, uintptr_t opaque7, GFBackboardRoute route);
void GFBackboardRenderLens13(void *self, void *filter, uintptr_t opaque2, void *context,
                             float opacity, void *sourceSurface, float scale, uintptr_t flags,
                             uintptr_t opaque6, uintptr_t opaque7, uintptr_t opaque8,
                             uint32_t inputLensAtom, uint32_t inputColorMatrixAtom);
void GFBackboardRenderLens14(void *self, void *filter, uintptr_t opaque2, void *context,
                             float opacity, void *sourceSurface, float scale, double opaqueD2,
                             uintptr_t opaque5, uintptr_t opaque6, uintptr_t opaque7,
                             uint32_t inputLensAtom, uint32_t inputColorMatrixAtom);
void GFBackboardRenderShutdown(void);

#ifdef __cplusplus
}
#endif
