#pragma once
#include <stddef.h>
#include <stdint.h>
#include <string.h>

// Call only while the renderer resource lock is held. Stores immutable uniforms,
// NEVER captured pixels, textures, geometry samples or presentation timestamps.
template <typename Key, typename Value, size_t Capacity>
class NGExactCache {
    struct Entry { Key key{}; Value value{}; uint64_t used = 0; bool valid = false; };
    Entry entries_[Capacity]{};
    uint64_t sequence_ = 0;
    size_t lastHit_ = 0;
public:
    void clear() {
        for (auto &e : entries_) e.valid = false;
        sequence_ = 0;
        lastHit_ = 0;
    }
    template <typename Builder>
    const Value &get(const Key &key, Builder build) {
        Entry &mru = entries_[lastHit_];
        if (mru.valid && mru.key == key) {
            mru.used = ++sequence_;
            return mru.value;
        }
        size_t victim = 0;
        for (size_t i = 0; i < Capacity; ++i) {
            Entry &e = entries_[i];
            if (i != lastHit_ && e.valid && e.key == key) {
                e.used = ++sequence_;
                lastHit_ = i;
                return e.value;
            }
            if (!e.valid || (entries_[victim].valid && e.used < entries_[victim].used)) victim = i;
        }
        Entry &e = entries_[victim];
        e.value = build(key);
        e.key = key;
        e.valid = true;
        e.used = ++sequence_;
        lastHit_ = victim;
        return e.value;
    }
};

static inline uint32_t NGFloatBits(float value) {
    uint32_t bits;
    memcpy(&bits, &value, sizeof(bits));
    return bits;
}

struct NGRenderUniformKey {
    float width, height, radius, scale, blurScale;
    bool isDark, continuousCapsule;
    bool operator==(const NGRenderUniformKey &o) const {
        return NGFloatBits(width) == NGFloatBits(o.width) &&
               NGFloatBits(height) == NGFloatBits(o.height) &&
               NGFloatBits(radius) == NGFloatBits(o.radius) &&
               NGFloatBits(scale) == NGFloatBits(o.scale) &&
               NGFloatBits(blurScale) == NGFloatBits(o.blurScale) &&
               isDark == o.isDark && continuousCapsule == o.continuousCapsule;
    }
};
