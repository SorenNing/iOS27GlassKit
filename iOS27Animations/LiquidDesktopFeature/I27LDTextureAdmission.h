#pragma once
#include <cstddef>
#include <cstdint>

namespace I27LD {
// Called with the renderer lock held and only by the completion of the
// owning command buffer. Unpooled textures and old devices may be absent.
template<class Slots, class Texture>
void releaseCompleted(Slots &slots, Texture a, Texture b, Texture c, Texture crop) {
    unsigned remaining = !!a + !!b + !!c + !!crop;
    if (!remaining) return;
    for (auto &slot : slots) {
        if (!slot.inUse) continue;
        if (slot.texture == a || slot.texture == b || slot.texture == c || slot.texture == crop) {
            slot.inUse = false;
            if (!--remaining) break;
        }
    }
}

// Preserve a bounded working set for fully visible pods when scrolling creates
// many one-off clipped sizes. Keep 48-slot pool cap strictly > 16 reserved slots
// so victim eviction can never deadlock.
inline constexpr std::size_t kReservedPodTextures = 16;
inline constexpr std::size_t kMaxPooledTexturesCap = 48;
inline constexpr std::size_t kScratchBucketStep = 64;

template<class Slots>
std::size_t textureVictim(const Slots &slots, bool fullPod) {
    const auto end = slots.size();
    auto transient = end, pod = end;
    std::size_t pods = 0;
    for (std::size_t i = 0; i < end; ++i) {
        const auto &s = slots[i];
        pods += s.fullPod;
        if (s.inUse) continue;
        auto &oldest = s.fullPod ? pod : transient;
        if (oldest == end || s.lastUsedFrame < slots[oldest].lastUsedFrame) oldest = i;
    }
    // A clipped request cannot reduce the complete-pod working set below
    // the reservation. Beyond that floor, keep the normal LRU policy.
    if ((fullPod && pods < kReservedPodTextures) ||
        (!fullPod && pods <= kReservedPodTextures)) {
        if (transient != end || !fullPod) return transient;
    }
    if (transient == end) return pod;
    if (pod == end) return transient;
    return slots[pod].lastUsedFrame < slots[transient].lastUsedFrame ? pod : transient;
}

struct BucketDims {
    std::size_t width;
    std::size_t height;
};

inline std::size_t alignBucket(std::size_t value, std::size_t step = kScratchBucketStep) {
    if (value == 0) return step;
    return ((value + step - 1) / step) * step;
}

// Quantize half-res blur dimensions so scrolling clipped pods share the exact
// same backing textures as complete pods (zero allocations during scroll).
inline BucketDims scratchBucketDims(std::size_t blurW, std::size_t blurH, bool isPodContext) {
    std::size_t bw = alignBucket(blurW);
    std::size_t bh = alignBucket(blurH);
    if (isPodContext && bw >= 128 && bw <= 320 && bh < bw) {
        bh = bw;
    }
    return {bw, bh};
}

// Reuse the smallest idle pooled texture that covers (minW, minH) without
// grossly oversizing.
template<class Slots, class Format>
std::size_t findReusableScratch(const Slots &slots, std::size_t minW, std::size_t minH, Format format,
                                bool isPodContext = false) {
    const BucketDims target = scratchBucketDims(minW, minH, isPodContext);
    const std::size_t rawMaxW = minW * 2 + kScratchBucketStep;
    const std::size_t rawMaxH = minH * 2 + kScratchBucketStep;
    const std::size_t maxW = rawMaxW > target.width ? rawMaxW : target.width;
    const std::size_t maxH = rawMaxH > target.height ? rawMaxH : target.height;
    std::size_t best = slots.size();
    std::size_t bestArea = 0;
    for (std::size_t i = 0; i < slots.size(); ++i) {
        const auto &s = slots[i];
        if (s.inUse || s.format != format) continue;
        if (s.width < minW || s.height < minH) continue;
        if (s.width > maxW || s.height > maxH) continue;
        const std::size_t area = static_cast<std::size_t>(s.width) * static_cast<std::size_t>(s.height);
        if (best == slots.size() || area < bestArea ||
            (area == bestArea && s.lastUsedFrame > slots[best].lastUsedFrame)) {
            best = i;
            bestArea = area;
        }
    }
    return best;
}

// Reuse any already-checked-out scratch triple in the same MTLCommandBuffer
// whose backing dimensions cover (minW, minH).
template<class Entries, class Format>
std::size_t findActiveCmdScratch(const Entries &entries, std::uintptr_t cmdKey,
                                 std::size_t minW, std::size_t minH, Format format,
                                 Format fallbackFormat) {
    std::size_t best = entries.size();
    std::size_t bestArea = 0;
    for (std::size_t i = 0; i < entries.size(); ++i) {
        const auto &e = entries[i];
        if (e.cmdKey != cmdKey) continue;
        if (e.format != format && e.format != fallbackFormat) continue;
        if (e.width < minW || e.height < minH) continue;
        const std::size_t area = static_cast<std::size_t>(e.width) * static_cast<std::size_t>(e.height);
        if (best == entries.size() || area < bestArea) {
            best = i;
            bestArea = area;
        }
    }
    return best;
}

// Release idle textures on system memory pressure warnings (never timer-driven).
template<class Slots>
std::size_t trimIdleTextures(Slots &slots, std::size_t keepMax = 0) {
    std::size_t removed = 0;
    while (slots.size() > keepMax) {
        std::size_t oldest = slots.size();
        for (std::size_t i = 0; i < slots.size(); ++i) {
            if (!slots[i].inUse &&
                (oldest == slots.size() || slots[i].lastUsedFrame < slots[oldest].lastUsedFrame)) {
                oldest = i;
            }
        }
        if (oldest == slots.size()) break;
        slots.erase(slots.begin() + oldest);
        ++removed;
    }
    return removed;
}
}
