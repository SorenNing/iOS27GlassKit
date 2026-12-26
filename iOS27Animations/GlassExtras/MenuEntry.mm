// Use the pinned menu implementation verbatim. Only the SpringBoard seed
// and fallback preference read use the combined switch; the original
// process-local config cache remains.
#import "../../shared/GlassExtrasConfiguration.h"
#define L3Preferences I27OriginalL3Preferences
#define L3Current I27OriginalL3Current
#import "Integrated/Liquid3D/L3Settings.h"
#undef L3Current
#undef L3Preferences

static NSDictionary *I27MenuPreferences(void) {
    CFPreferencesAppSynchronize(I27EXTRAS_DOMAIN);
    NSMutableDictionary *values = [I27OriginalL3Preferences() mutableCopy] ?: [NSMutableDictionary dictionary];
    values[@"Enabled"] = @(I27GlassFlag(I27GLASS3D_KEY));
    return values;
}
static inline L3Config L3Current(int token) {
    uint64_t word = 0;
    L3Config off = {NO,NO,NO,NO,20,25};
    if (token < 0 || notify_get_state(token,&word) != NOTIFY_STATUS_OK || (word >> 48) != 0x4c37) {
        NSDictionary *vals = I27MenuPreferences();
        return vals ? L3ConfigFromValues(vals) : off;
    }
    return I27OriginalL3Current(token);
}
#define L3Preferences I27MenuPreferences
#import "Integrated/Liquid3D/L3Menu.mm"
#undef L3Preferences

// Only touch a menu when the corresponding integrated feature owns it.
@interface LGSurfaceFilter : NSObject
@end
@implementation LGSurfaceFilter
+ (BOOL)menusEnabled {
    EnsureConfig();
    return cfg.enabled && !UIAccessibilityIsReduceTransparencyEnabled();
}
+ (BOOL)install:(id)filter on:(CALayer *)layer {
    if(!filter || !layer)return NO;
    @try {
        layer.filters = @[filter];
        return layer.filters.count == 1;
    } @catch (__unused NSException *exception) { return NO; }
}
+ (void)blur:(CGFloat)radius on:(CALayer *)layer {
    // This filter is scoped to animated content; do not disturb other filters.
    @try {
        static char key;
        id owned = objc_getAssociatedObject(layer,&key);
        if(radius<=0.05){
            if(owned && layer.filters.count==1 && layer.filters.firstObject==owned)layer.filters=nil;
            objc_setAssociatedObject(layer,&key,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return;
        }
        if(layer.filters.count && (!owned || layer.filters.firstObject!=owned))return;
        Class cls=NSClassFromString(@"CAFilter");SEL sel=NSSelectorFromString(@"filterWithType:");
        if(![cls respondsToSelector:sel])return;
        if(!owned)owned=((id(*)(id,SEL,id))objc_msgSend)(cls,sel,@"gaussianBlur");
        if(!owned)return;
        [owned setValue:@(radius) forKey:@"inputRadius"];
        layer.filters=@[owned];
        objc_setAssociatedObject(layer,&key,layer.filters.firstObject,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } @catch (__unused NSException *exception) {}
}
@end
