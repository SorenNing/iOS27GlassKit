#import "../../shared/GlassExtrasConfiguration.h"
#import "../GlassExtras/Upstream/liquid-3D/Prefs/Liquid3DPrefsController.m"

static NSMutableDictionary *I27MenuValues(void) {
    NSMutableDictionary *values = [L3SettingsValues() mutableCopy];
    values[@"Enabled"] = @(I27GlassFlag(I27GLASS3D_KEY));
    return values;
}

void I27Publish3D(BOOL reset) {
    if (reset) {
        NSArray *keys = @[@"HideSeparators", @"Glow", @"Pill", @"CornerRadius", @"Transparency"];
        CFPreferencesSetMultiple(NULL, (__bridge CFArrayRef)keys, L3_DOMAIN,
            kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        CFPreferencesAppSynchronize(L3_DOMAIN);
    }
    if (!PublishValues(I27MenuValues())) NSLog(@"[27] 3D configuration not published");
}

@interface I27Glass3DPage : Liquid3DPrefsController
@end
@implementation I27Glass3DPage
- (NSArray *)specifiers {
    if (!_specifiers) _specifiers = [self loadSpecifiersFromPlistName:@"Glass3D" target:self];
    return _specifiers;
}
- (NSMutableDictionary *)currentValues {
    // Opening a detail page is a read, not a cross-process change.
    if (!self.pageValues) self.pageValues = I27MenuValues();
    return self.pageValues;
}
@end
