#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef uint32_t (*GFInternAtomFn)(const char *name);
typedef void (*GFAddFilterFn)(uint32_t atom, const void *descriptor);
typedef void (*GFStopEncodersFn)(void *context);

typedef struct GFBackboardResolvedSymbols {
    GFInternAtomFn internAtom;
    GFAddFilterFn addFilter;
    GFStopEncodersFn stopEncoders;
    const void *gaussianDescriptor;
    const uintptr_t *gaussianVtable;
    const uintptr_t *filterTableSlot;
    int renderSlot;
    int edgeInfoSlot;
    ptrdiff_t commandBufferOffset;
} GFBackboardResolvedSymbols;

uintptr_t GFBackboardStripCode(uintptr_t p);
uintptr_t GFBackboardStripData(uintptr_t p);
void *GFBackboardMakeCallable(uintptr_t p);
bool GFBackboardResolveSymbols(GFBackboardResolvedSymbols *out, unsigned osMajor);
const char *GFBackboardResolverLastError(void);

#ifdef __cplusplus
}
#endif
