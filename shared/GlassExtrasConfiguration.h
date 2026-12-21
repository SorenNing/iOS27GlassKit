#pragma once
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>

#define I27GLASS3D_KEY CFSTR("Glass3DEnabled")
#define I27POPUPGLASS_KEY CFSTR("PopupGlassEnabled")
#define I27EXTRAS_DOMAIN CFSTR("com.ning.ios2627anims")

#ifdef __cplusplus
extern "C" {
#endif
static inline BOOL I27GlassFlag(CFStringRef key) {
    id saved = CFBridgingRelease(CFPreferencesCopyAppValue(key, I27EXTRAS_DOMAIN));
    return [saved isKindOfClass:NSNumber.class] && [saved boolValue];
}
void I27Publish3D(BOOL reset);
void I27PublishPopup(BOOL reset);
#ifdef __cplusplus
}
#endif
