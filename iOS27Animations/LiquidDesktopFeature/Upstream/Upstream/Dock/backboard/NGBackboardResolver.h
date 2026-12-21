#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef uint32_t (*NGInternAtomFn)(const char *name);
typedef void (*NGAddFilterFn)(uint32_t atom, const void *descriptor);
typedef void (*NGStopEncodersFn)(void *context);

typedef struct NGBackboardResolvedSymbols {
    NGInternAtomFn internAtom;
    NGAddFilterFn addFilter;
    NGStopEncodersFn stopEncoders;
    const void *gaussianDescriptor;
    const uintptr_t *gaussianVtable;
    const uintptr_t *filterTableSlot;
    int renderSlot;
    int edgeInfoSlot;
    ptrdiff_t commandBufferOffset;
} NGBackboardResolvedSymbols;

uintptr_t NGBackboardStripCode(uintptr_t p);
uintptr_t NGBackboardStripData(uintptr_t p);
void *NGBackboardMakeCallable(uintptr_t p);
bool NGBackboardResolveSymbols(NGBackboardResolvedSymbols *out, unsigned osMajor);
const char *NGBackboardResolverLastError(void);

#ifdef __cplusplus
}
#endif
