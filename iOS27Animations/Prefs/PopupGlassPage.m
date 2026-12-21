#import "../../shared/GlassExtrasConfiguration.h"
#import "../GlassExtras/PopupConfig.h"
#import "../GlassExtras/Upstream/LiquidAlert/Prefs/LiquidAlertPrefsController.m"

// Save only the edited keys, keeping unrelated standalone preferences intact.
static void I27SavePopup(NSDictionary *updates) {
    CFStringRef domain = (__bridge CFStringRef)LA_PREFS_DOMAIN;
    NSMutableDictionary *delta = updates.mutableCopy;
    delta[LA_KEY_ENABLED] = @(I27GlassFlag(I27POPUPGLASS_KEY));
    CFPreferencesSetMultiple((__bridge CFDictionaryRef)delta, NULL, domain,
                             kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFPreferencesAppSynchronize(domain);
    NSDictionary *saved = CFBridgingRelease(CFPreferencesCopyMultiple(NULL, domain,
        kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
    if (!saved) { NSLog(@"[27] Alert configuration unavailable"); return; }
    LAWriteConfigSnapshot(saved);
    notify_post(LA_NOTIFY_CHANGED);
}

void I27PublishPopup(BOOL reset) {
    NSDictionary *defaults = @{
        LA_KEY_DESKTOP_DIAGNOSTICS: @(LA_DEFAULT_DESKTOP_DIAGNOSTICS),
        LA_KEY_SPRING_MOTION: @(LA_DEFAULT_SPRING_MOTION),
        LA_KEY_CAPSULE_BUTTONS: @(LA_DEFAULT_CAPSULE_BUTTONS),
        LA_KEY_CORNER_RADIUS: @(LA_DEFAULT_CORNER_RADIUS),
        LA_KEY_GLASS_TRANSPARENCY: @(LA_DEFAULT_GLASS_TRANSPARENCY),
        LA_KEY_RIM_GLOW: @(LA_DEFAULT_GLASS_GAIN), LA_KEY_RIM_SHADE: @(LA_DEFAULT_GLASS_GAIN),
        LA_KEY_CARD_SHADOW: @(LA_DEFAULT_GLASS_GAIN)
    };
    I27SavePopup(reset ? defaults : @{});
}

@interface I27PopupGlassPage : LiquidAlertPrefsController
@property(nonatomic,strong) NSMutableDictionary *values;
@end
@implementation I27PopupGlassPage
- (NSArray *)specifiers {
    if (!_specifiers) _specifiers = [self loadSpecifiersFromPlistName:@"PopupGlass" target:self];
    return _specifiers;
}
- (void)viewWillAppear:(BOOL)animated {
    self.values = LALoadMutablePrefs();
    [super viewWillAppear:animated];
}
- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!self.values) self.values = LALoadMutablePrefs();
    return (key ? self.values[key] : nil) ?: [specifier propertyForKey:@"default"];
}
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key || ![value isKindOfClass:NSNumber.class]) return;
    if (!self.values) self.values = LALoadMutablePrefs();
    if ([self.values[key] isEqual:value]) return;
    self.values[key] = value;
    I27SavePopup(@{key:value});
}
- (void)resetDefaults:(PSSpecifier *)specifier {
    (void)specifier;
    I27PublishPopup(YES);
    self.values = nil;
    [self reloadSpecifiers];
}
@end
