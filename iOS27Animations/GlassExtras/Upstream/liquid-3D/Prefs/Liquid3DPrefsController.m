#import <UIKit/UIKit.h>
#import "../src/L3Settings.h"

@interface PSSpecifier : NSObject
- (id)propertyForKey:(NSString *)key;
@end

@interface PSListController : UIViewController {
    NSArray *_specifiers;
}
- (NSArray *)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
@end

@interface Liquid3DPrefsController : PSListController
@property(nonatomic,strong) NSMutableDictionary *pageValues;
@end

static BOOL PublishValues(NSDictionary *values) {
    static int token = -1;
    if (token < 0 && notify_register_check(L3_STATE,&token) != NOTIFY_STATUS_OK) return NO;
    return L3Publish(token,L3ConfigFromValues(values));
}
static NSDictionary *L3SettingsValues(void) {
    L3Config c = L3ConfigFromValues(L3Preferences());
    return @{@"Enabled": @(c.enabled), @"HideSeparators": @(c.hideSeparators),
             @"Glow": @(c.glow), @"Pill": @(c.pill),
             @"CornerRadius": @(c.radius), @"Transparency": @(c.transparency)};
}

@implementation Liquid3DPrefsController
- (NSArray *)specifiers {
    if (!_specifiers) _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    return _specifiers;
}

- (NSMutableDictionary *)currentValues {
    if (!_pageValues) {
        _pageValues = [L3SettingsValues() mutableCopy];
        PublishValues(_pageValues);
    }
    return _pageValues;
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    _pageValues = nil;
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    return key ? [self currentValues][key] : [specifier propertyForKey:@"default"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key || ![value isKindOfClass:[NSNumber class]]) return;
    NSMutableDictionary *values = [self currentValues];
    if (!values[key]) return;
    if ([key isEqualToString:@"CornerRadius"]) value = @(L3Number(value, 20, 44));
    else if ([key isEqualToString:@"Transparency"]) value = @(L3Number(value, 25, 100));
    else value = @([value boolValue]);
    if ([values[key] isEqual:value]) return;
    CFPreferencesSetValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value,
                          L3_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (!CFPreferencesSynchronize(L3_DOMAIN,kCFPreferencesCurrentUser,kCFPreferencesAnyHost)) {
        _pageValues = nil;
        return;
    }
    values[key] = value;
    if (!PublishValues(values)) {
        _pageValues = nil;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"liquid 3D"
            message:@"设置已保存，但未能同步。请重新打开设置页。" preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    }
}
@end
