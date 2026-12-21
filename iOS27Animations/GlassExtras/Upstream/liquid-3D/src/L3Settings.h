#pragma once

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <math.h>
#import <notify.h>

#define L3_NOTIFY "com.ning.liquid3d.changed"
#define L3_DOMAIN CFSTR("com.ning.liquid3d")
#define L3_STATE "com.ning.liquid3d.settings.v2"

typedef struct {
    BOOL enabled, hideSeparators, glow, pill;
    CGFloat radius, transparency;
} L3Config;

static inline NSDictionary *L3Preferences(void) {
    CFPreferencesAppSynchronize(L3_DOMAIN);
    return CFBridgingRelease(CFPreferencesCopyMultiple(NULL, L3_DOMAIN,
        kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
}

static inline CGFloat L3Number(id value, CGFloat fallback, CGFloat upper) {
    if (![value isKindOfClass:[NSNumber class]]) return fallback;
    CGFloat n = [value doubleValue];
    return isfinite(n) ? MIN(upper, MAX(0.0, n)) : fallback;
}

static inline L3Config L3ConfigFromValues(NSDictionary *values) {
    L3Config config = {
        L3Number(values[@"Enabled"], 1, 1) != 0,
        L3Number(values[@"HideSeparators"], 1, 1) != 0,
        L3Number(values[@"Glow"], 1, 1) != 0,
        L3Number(values[@"Pill"], 1, 1) != 0,
        L3Number(values[@"CornerRadius"], 20, 44),
        L3Number(values[@"Transparency"], 25, 100)
    };
    return config;
}

// One atomic payload: version, two bounded fixed-point values and four switches.
static inline uint64_t L3Pack(L3Config c) {
    return (0x4c37ULL << 48) | ((uint64_t)llround(c.radius*10000) << 24) |
           ((uint64_t)llround(c.transparency*10000) << 4) |
           (c.pill ? 8ULL : 0ULL) | (c.glow ? 4ULL : 0ULL) |
           (c.hideSeparators ? 2ULL : 0ULL) | (c.enabled ? 1ULL : 0ULL);
}
static inline L3Config L3Current(int token) {
    uint64_t word = 0;
    L3Config off = {NO,NO,NO,NO,20,25};
    if (token < 0 || notify_get_state(token,&word) != NOTIFY_STATUS_OK || (word >> 48) != 0x4c37) {
        NSDictionary *vals = L3Preferences();
        return vals ? L3ConfigFromValues(vals) : off;
    }
    CGFloat radius = ((word >> 24) & 0xffffff) / 10000.0;
    CGFloat transparency = ((word >> 4) & 0xfffff) / 10000.0;
    if (radius > 44 || transparency > 100) return off;
    L3Config c = {(word&1)!=0,(word&2)!=0,(word&4)!=0,(word&8)!=0,radius,transparency};
    return c;
}
static inline BOOL L3Publish(int token, L3Config c) {
    uint64_t word = L3Pack(c), seen = 0;
    if (token < 0 || notify_set_state(token,word) != NOTIFY_STATUS_OK ||
        notify_get_state(token,&seen) != NOTIFY_STATUS_OK || seen != word) return NO;
    return notify_post(L3_NOTIFY) == NOTIFY_STATUS_OK;
}
