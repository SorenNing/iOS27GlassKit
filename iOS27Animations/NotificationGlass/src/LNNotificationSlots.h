#pragma once
#include <stdint.h>
#include <stdbool.h>

static inline int LNAcquireSlotInRange(bool *used, uint32_t capacity, uint32_t start, uint32_t end) {
    if (end > capacity) end = capacity;
    for (uint32_t i = start; i < end; ++i) {
        if (!used[i]) {
            used[i] = true;
            return (int)i;
        }
    }
    return -1;
}

static inline void LNReleaseSlot(bool *used, uint32_t capacity, uint32_t slot) {
    if (slot < capacity) used[slot] = false;
}
