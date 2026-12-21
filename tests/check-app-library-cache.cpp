#include "../iOS27Animations/LiquidDesktopFeature/I27LDTextureAdmission.h"
#include <cassert>
#include <cstdio>
#include <vector>

struct Slot {
    int size;
    bool fullPod;
    bool inUse;
    std::uint64_t lastUsedFrame;
};

int main() {
    struct Item { int texture; bool inUse; };
    for (int shift=0; shift<48; ++shift) for (int mask=0; mask<16; ++mask) {
        std::vector<Item> pool;
        for (int i=0;i<48;++i) pool.push_back({1+(i+shift)%48, (i%3)!=0});
        auto before=pool;
        const int a=(mask&1)?1:0, b=(mask&2)?10:0, c=(mask&4)?35:0, crop=(mask&8)?48:0;
        I27LD::releaseCompleted(pool,a,b,c,crop);
        for (int i=0;i<48;++i) {
            const auto k=before[i].texture;
            assert(pool[i].inUse==(before[i].inUse && k!=a && k!=b && k!=c && k!=crop));
        }
    }
    std::puts("PASS: 768 completion cases; 36864 ownership checks");
    // Model clipped cards with varying sizes interleaved with a recurring set
    // of complete cards. No rendering, frame-rate or power claim is implied.
    std::vector<Slot> lru, guarded;
    std::uint64_t seq = 0;
    unsigned lruPodMiss = 0, guardedPodMiss = 0;
    auto use = [&](auto &pool, int size, bool pod, bool protect, unsigned &miss) {
        for (auto &slot : pool) {
            if (!slot.inUse && slot.size == size) {
                slot.fullPod |= pod;
                slot.lastUsedFrame = ++seq;
                return;
            }
        }
        if (pod) ++miss;
        if (pool.size() == 48) {
            auto victim = protect ? I27LD::textureVictim(pool, pod) : pool.size();
            if (!protect) {
                for (std::size_t i = 0; i < pool.size(); ++i) {
                    if (!pool[i].inUse && (victim == pool.size() ||
                        pool[i].lastUsedFrame < pool[victim].lastUsedFrame)) victim = i;
                }
            }
            if (victim == pool.size()) return; // uncached checkout
            assert(!pool[victim].inUse);
            pool.erase(pool.begin() + victim);
        }
        pool.push_back({size, pod, false, ++seq});
    };
    for (int pass = 0; pass < 10; ++pass) {
        for (int i = 0; i < 12; ++i) {
            use(lru, i, true, false, lruPodMiss);
            use(guarded, i, true, true, guardedPodMiss);
        }
        for (int i = 0; i < 60; ++i) {
            const int size = 100 + pass * 60 + i;
            use(lru, size, false, false, lruPodMiss);
            use(guarded, size, false, true, guardedPodMiss);
        }
    }
    assert(lruPodMiss == 120 && guardedPodMiss == 12);
    assert(lru.size() == 48 && guarded.size() == 48);

    // Never recycle anything still owned by an unfinished command buffer.
    for (auto &slot : guarded) slot.inUse = true;
    assert(I27LD::textureVictim(guarded, false) == guarded.size());
    assert(I27LD::textureVictim(guarded, true) == guarded.size());
    std::vector<Slot> busy(48, {0, false, true, 10});
    for (std::size_t i = 0; i < I27LD::kReservedPodTextures; ++i)
        busy[i] = {0, true, false, i};
    assert(I27LD::textureVictim(busy, false) == busy.size());
    assert(I27LD::textureVictim(busy, true) == 0);
    busy[16] = {0, true, false, 100};
    assert(I27LD::textureVictim(busy, false) == 0);

    // Verify 48-slot cap strictly exceeds 16 reserved slots (no victim deadlock),
    // bucketed App Library scrolling has zero post-warmup allocations, and
    // memory-pressure trim releases all idle textures cleanly.
    static_assert(I27LD::kMaxPooledTexturesCap == 48, "48-slot pool cap required");
    static_assert(I27LD::kMaxPooledTexturesCap > I27LD::kReservedPodTextures, "pool cap must exceed reservation");
    struct BSlot { std::size_t width, height; int format; bool inUse; std::uint64_t lastUsedFrame; bool fullPod; };
    struct ActiveTriple { std::uintptr_t cmdKey; std::size_t width, height; int format; };
    std::vector<BSlot> bpool;
    std::uint64_t bseq = 0;
    unsigned totalAllocs = 0;
    for (int frame = 0; frame < 120; ++frame) {
        std::vector<ActiveTriple> active;
        const std::uintptr_t cmd = static_cast<std::uintptr_t>(frame + 1);
        const std::size_t heights[12] = { 246, 246, 246, 246, 246, 246, 246, 246, 180, 120, 72, 48 };
        for (int pod = 0; pod < 12; ++pod) {
            const std::size_t bw = 246, bh = heights[pod];
            const bool full = (bh == 246);
            if (I27LD::findActiveCmdScratch(active, cmd, bw, bh, 80, 80) != active.size()) continue;
            auto hit = I27LD::findReusableScratch(bpool, bw, bh, 80, full);
            if (hit != bpool.size()) {
                bpool[hit].inUse = true;
                bpool[hit].lastUsedFrame = ++bseq;
                active.push_back({cmd, bpool[hit].width, bpool[hit].height, 80});
                continue;
            }
            auto dims = I27LD::scratchBucketDims(bw, bh, full);
            for (int t = 0; t < 3; ++t) {
                ++totalAllocs;
                bpool.push_back({dims.width, dims.height, 80, true, ++bseq, full});
            }
            active.push_back({cmd, dims.width, dims.height, 80});
        }
        assert(active.size() == 1);
        for (auto &s : bpool) s.inUse = false;
    }
    assert(totalAllocs == 3 && bpool.size() == 3);
    assert(I27LD::trimIdleTextures(bpool, 0) == 3 && bpool.empty());
    std::printf("Synthetic scrolling trace: %u -> %u complete-card allocation misses; 48-slot cap, bucket reuse (3 allocs/120 frames), and memory-pressure trim verified\n", lruPodMiss, guardedPodMiss);
}
