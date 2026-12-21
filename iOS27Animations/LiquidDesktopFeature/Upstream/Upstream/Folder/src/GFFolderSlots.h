#pragma once
#include <stdint.h>
#include <stdbool.h>
// Main-thread-only bounded active-instance allocator; no lifetime exhaustion.
static inline int GFFolderAcquireSlot(bool *used, uint32_t capacity) {
    for (uint32_t i=0; i<capacity; ++i) if (!used[i]) { used[i]=true; return (int)i; }
    return -1;
}
static inline void GFFolderReleaseSlot(bool *used, uint32_t capacity, uint32_t slot) {
    if (slot < capacity) used[slot]=false;
}
