#ifndef LIQUID_ALERT_CONFIG_H
#define LIQUID_ALERT_CONFIG_H

#import <Foundation/Foundation.h>

#define LA_BUNDLE_ID          @"com.ning.liquidalert"
#define LA_PREFS_DOMAIN       @"com.ning.liquidalert"
#define LA_NOTIFY_CHANGED     "com.ning.liquidalert/changed"
#define LA_SNAPSHOT_PATH      @"/var/mobile/Library/Accessibility/com.ning.liquidalert.plist"

#define LA_KEY_ENABLED            @"Enabled"
#define LA_KEY_SPRING_MOTION      @"SpringMotion"
#define LA_KEY_CAPSULE_BUTTONS    @"CapsuleButtons"
#define LA_KEY_CORNER_RADIUS      @"CornerRadius"
#define LA_KEY_GLASS_TRANSPARENCY @"GlassTransparency"
#define LA_DEFAULT_GLASS_TRANSPARENCY 0.0f

#define LA_DEFAULT_ENABLED          YES
#define LA_DEFAULT_SPRING_MOTION    YES
#define LA_DEFAULT_CAPSULE_BUTTONS  YES
#define LA_DEFAULT_CORNER_RADIUS    34.0f
#define LA_KEY_RIM_GLOW            @"RimGlow"
#define LA_KEY_RIM_SHADE           @"RimShade"
#define LA_KEY_CARD_SHADOW         @"CardShadow"
#define LA_DEFAULT_GLASS_GAIN      1.0f
#define LA_MAX_GLASS_GAIN          3.0f

#define LA_DESKTOP_DIAGNOSTICS_PATH @"/var/mobile/Library/Accessibility/com.ning.liquidalert.desktop-routes.txt"
#define LA_DESKTOP_DIAGNOSTICS_MAX_BYTES (24 * 256)
#define LA_KEY_DESKTOP_DIAGNOSTICS @"DesktopDiagnostics"
#define LA_DEFAULT_DESKTOP_DIAGNOSTICS NO

typedef struct {
    BOOL enabled;
    BOOL desktopDiagnostics;
    BOOL springMotion;
    BOOL capsuleButtons;
    float cornerRadius;
    float glassTransparency; // Percentage; zero keeps the original glass material.
    float rimGlow, rimShade, cardShadow;
} LAConfig;

#endif /* LIQUID_ALERT_CONFIG_H */
