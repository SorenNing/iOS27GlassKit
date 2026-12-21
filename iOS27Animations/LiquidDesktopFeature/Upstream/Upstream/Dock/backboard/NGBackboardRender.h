#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct NGBackboardRoute {
    bool isFloating;
    bool isDark;
} NGBackboardRoute;

typedef struct NGBackboardRenderLayout {
    ptrdiff_t filterAtomOffset;
    ptrdiff_t sourceTextureOffset;
    ptrdiff_t destinationTextureOffset;
    ptrdiff_t contextDestinationOffset;
    ptrdiff_t commandBufferOffset;
} NGBackboardRenderLayout;

typedef void (*NGGaussianRender13Fn)(
    void *self, void *filter, uintptr_t opaque2, void *context, float opacity,
    void *sourceSurface, float scale, uintptr_t flags,
    uintptr_t opaque6, uintptr_t opaque7, uintptr_t opaque8);

typedef void (*NGGaussianRender14Fn)(
    void *self, void *filter, uintptr_t opaque2, void *context, float opacity,
    void *sourceSurface, float scale, double opaqueD2,
    uintptr_t opaque5, uintptr_t opaque6, uintptr_t opaque7);

typedef void (*NGBackboardStopEncodersFn)(void *context);
typedef bool (*NGBackboardLookupRouteFn)(uint32_t atom, NGBackboardRoute *outRoute);

typedef struct NGBackboardRenderBindings {
    NGBackboardRenderLayout layout;
    NGGaussianRender13Fn previousRender13;
    NGGaussianRender14Fn previousRender14;
    NGBackboardStopEncodersFn stopEncoders;
    NGBackboardLookupRouteFn lookupRoute;
} NGBackboardRenderBindings;

NGBackboardRenderLayout NGBackboardLayoutForOS(unsigned major, ptrdiff_t commandBufferOffset);
bool NGBackboardRenderConfigure(const NGBackboardRenderBindings *bindings);
void NGBackboardRender13(void *self, void *filter, uintptr_t opaque2, void *context,
                         float opacity, void *sourceSurface, float scale, uintptr_t flags,
                         uintptr_t opaque6, uintptr_t opaque7, uintptr_t opaque8);
void NGBackboardRender14(void *self, void *filter, uintptr_t opaque2, void *context,
                         float opacity, void *sourceSurface, float scale, double opaqueD2,
                         uintptr_t opaque5, uintptr_t opaque6, uintptr_t opaque7);
void NGBackboardRenderShutdown(void);

#ifdef __cplusplus
}
#endif
