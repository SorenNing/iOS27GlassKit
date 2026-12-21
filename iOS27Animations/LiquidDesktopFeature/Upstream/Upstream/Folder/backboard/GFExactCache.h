#pragma once
#include <stddef.h>
#include <stdint.h>
#include <string.h>

// Use with thread-local ownership or external synchronization. Stores immutable uniforms,
// NEVER captured pixels, textures, geometry samples or presentation timestamps.
template <typename Key, typename Value, size_t Capacity>
class GFExactCache {
    struct Entry { Key key{}; Value value{}; uint64_t used = 0; bool valid = false; };
    Entry entries_[Capacity]{};
    uint64_t sequence_ = 0;
    size_t recent_ = 0;
public:
    void clear() {
        for (auto &e : entries_) e.valid = false;
        sequence_ = 0;
        recent_ = 0;
    }
    template <typename Builder>
    const Value &get(const Key &key, Builder build) {
        Entry *recent = &entries_[recent_];
        if (recent->valid && recent->key == key) {
            recent->used = ++sequence_;
            return recent->value;
        }
        Entry *victim = &entries_[0];
        for (auto &e : entries_) {
            if (&e != recent && e.valid && e.key == key) {
                e.used = ++sequence_;
                recent_ = (size_t)(&e - entries_);
                return e.value;
            }
            if (!e.valid || (victim->valid && e.used < victim->used)) victim = &e;
        }
        victim->value = build(key);
        victim->key = key;
        victim->valid = true;
        victim->used = ++sequence_;
        recent_ = (size_t)(victim - entries_);
        return victim->value;
    }
};

static inline uint32_t GFFloatBits(float value) {
    uint32_t bits;
    memcpy(&bits, &value, sizeof(bits));
    return bits;
}

struct GFRenderUniformKey {
    float width, height, radius, scale, blurScale;
    bool isDark, continuousCapsule;
    bool operator==(const GFRenderUniformKey &o) const {
        return GFFloatBits(width) == GFFloatBits(o.width) &&
               GFFloatBits(height) == GFFloatBits(o.height) &&
               GFFloatBits(radius) == GFFloatBits(o.radius) &&
               GFFloatBits(scale) == GFFloatBits(o.scale) &&
               GFFloatBits(blurScale) == GFFloatBits(o.blurScale) &&
               isDark == o.isDark && continuousCapsule == o.continuousCapsule;
    }
};
