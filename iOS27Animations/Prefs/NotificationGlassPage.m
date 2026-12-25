#import "CG27PageController.h"
#import <CoreFoundation/CoreFoundation.h>

@interface PSListController (I27NotificationGlass)
- (void)reloadSpecifiers;
@end

@interface I27NotificationGlassPage : CG27PageController
@end

static NSString *const kI27LNGDomain = @"com.ning.liquidnotification";
static CFStringRef const kI27LNGChanged = CFSTR("com.ning.liquidnotification/changed");

@implementation I27NotificationGlassPage

- (NSUserDefaults *)lnStore {
    return [[NSUserDefaults alloc] initWithSuiteName:kI27LNGDomain];
}

- (void)lnNotifyChanged {
    CFNotificationCenterPostNotification(
        CFNotificationCenterGetDarwinNotifyCenter(),
        kI27LNGChanged,
        NULL, NULL, YES
    );
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key.length) return [super readPreferenceValue:specifier];
    id val = [self.lnStore objectForKey:key];
    return val ?: [specifier propertyForKey:@"default"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key.length) {
        [super setPreferenceValue:value specifier:specifier];
        return;
    }
    NSUserDefaults *defaults = self.lnStore;
    [defaults setObject:value forKey:key];
    [defaults synchronize];
    [self lnNotifyChanged];
}

- (void)showHintLNG:(NSString *)text {
    UIView *host = self.navigationController.view ?: self.view;
    if (!host) return;
    UILabel *pill = [[UILabel alloc] init];
    pill.text = text;
    pill.textColor = UIColor.whiteColor;
    pill.backgroundColor = [UIColor colorWithWhite:0.1 alpha:0.82];
    pill.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    pill.textAlignment = NSTextAlignmentCenter;
    pill.layer.cornerRadius = 16;
    pill.clipsToBounds = YES;
    [pill sizeToFit];
    CGFloat w = MIN(host.bounds.size.width - 40, pill.bounds.size.width + 28);
    pill.frame = CGRectMake((host.bounds.size.width - w) * 0.5,
                            host.bounds.size.height - host.safeAreaInsets.bottom - 76, w, 32);
    pill.alpha = 0;
    [host addSubview:pill];
    [UIView animateWithDuration:0.18 animations:^{ pill.alpha = 1; } completion:^(__unused BOOL f) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [UIView animateWithDuration:0.2 animations:^{ pill.alpha = 0; } completion:^(__unused BOOL d) {
                [pill removeFromSuperview];
            }];
        });
    }];
}

- (void)resetNotificationGlass {
    NSArray<NSString *> *styleKeys = @[
        @"MaterialMode",
        @"ForceWhiteText",
        @"MilkyEnabled",
        @"MilkyOpacity",
        @"JellyStrength",
        @"RefractionStrength",
        @"BlurStrength",
        @"RimDarkness",
    ];
    NSUserDefaults *defaults = self.lnStore;
    for (NSString *k in styleKeys) {
        [defaults removeObjectForKey:k];
    }
    [defaults synchronize];
    [self lnNotifyChanged];
    [self reloadSpecifiers];
    [self showHintLNG:@"已恢复通知液态玻璃默认参数"];
}

@end
