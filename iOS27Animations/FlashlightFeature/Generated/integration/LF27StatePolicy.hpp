// Copyright (c) Ning. Pure compatibility state policy; no Apple preference keys or power commands.
#pragma once
#include <cmath>
#include <cstring>

namespace LF27Policy {
constexpr double minimumIntensity = 0.02; // 27.3 Settings.setDefaultValues, 0x22a5cfb78..90
constexpr double persistenceDelay = 0.75;
constexpr double persistenceTolerance = persistenceDelay * 0.05;

struct TorchState { double intensity = 1.0, width = 1.0; };

inline bool valid(const TorchState &s) {
    return std::isfinite(s.intensity) && std::isfinite(s.width) &&
        s.intensity >= minimumIntensity && s.intensity <= 1 && s.width >= 0 && s.width <= 1;
}

inline bool mainDisplay(bool main, bool external) { return main && !external; }

// UI presentation depends on system torch availability/readability/writes and host suppression.
// Optional media ISP beam-width binding must NEVER block displaying the 27.3 Dynamic Island UI.
inline bool canPresent(bool available, bool readable, bool writes, bool suppressed) {
    return available && readable && writes && !suppressed;
}

inline bool cameraBundle(const char *bundle) { return bundle && std::strcmp(bundle, "com.apple.camera") == 0; }

class LastOnState {
public:
    TorchState value;
    bool hasValue = false, dirty = false;
    double deadline = 0;
    bool restore(TorchState s) {
        if (!valid(s)) return false;
        value = s; hasValue = true; dirty = false; deadline = 0; return true;
    }
    bool observe(TorchState s, bool ready, double now) {
        if (!ready || !valid(s) || !std::isfinite(now)) return false;
        if (hasValue && std::fabs(value.intensity - s.intensity) <= 0.0000005 &&
            std::fabs(value.width - s.width) <= 0.0000005) return false;
        value = s; hasValue = true; dirty = true; deadline = now + persistenceDelay; return true;
    }
    bool due(double now) const { return dirty && std::isfinite(now) && now >= deadline; }
    void didSave() { dirty = false; deadline = 0; }
};

// One policy-driven retry per actual OFF -> ON cycle, never a polling/re-registration loop.
class Recovery {
public:
    unsigned remaining = 1;
    void newOnCycle() { remaining = 1; }
    bool consume(bool suppressed, bool eligible) {
        if (!suppressed || !eligible || !remaining) return false;
        --remaining; return true;
    }
};
}
