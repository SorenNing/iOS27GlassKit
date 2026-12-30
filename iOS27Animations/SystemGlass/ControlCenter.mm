#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <notify.h>
extern "C" void *I27GSCreatePlatter(void);
extern "C" bool I27GSConfigurePlatterIfNeeded(void *,double,double,double,double,double);

static char ccGlassKey, ccInstalled, ccMutedMaterialsKey;
static BOOL ccEnabled;
static NSHashTable<UIView *> *ccHosts;
static void ccRestoreNativeMaterial(UIView *host) {
    NSMapTable<UIView *,NSNumber *> *saved=objc_getAssociatedObject(host,&ccMutedMaterialsKey);
    for (UIView *view in saved.keyEnumerator) view.alpha=[[saved objectForKey:view] doubleValue];
    objc_setAssociatedObject(host,&ccMutedMaterialsKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void ccReplaceNativeSliderMaterial(UIView *host) {
    if(![NSStringFromClass(host.class) containsString:@"Slider"])return;
    NSMapTable<UIView *,NSNumber *> *saved=objc_getAssociatedObject(host,&ccMutedMaterialsKey);
    if(!saved)saved=[NSMapTable weakToStrongObjectsMapTable];
    NSMutableArray<UIView *> *todo=[NSMutableArray arrayWithArray:host.subviews];
    NSInteger budget=72;
    while(todo.count && budget-->0){
        UIView *view=todo.lastObject;[todo removeLastObject];
        if([NSStringFromClass(view.class) containsString:@"MTMaterialView"] &&
           fabs(view.bounds.size.width-host.bounds.size.width)<2.0 && fabs(view.bounds.size.height-host.bounds.size.height)<2.0){
            if(![saved objectForKey:view])[saved setObject:@(view.alpha) forKey:view];
            view.alpha=0;
        }
        [todo addObjectsFromArray:view.subviews];
    }
    if(saved.count)objc_setAssociatedObject(host,&ccMutedMaterialsKey,saved,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// Use the native view as the coordinate space and animation owner. Never intercept touches.
static void ccUpdate(UIView *host) {
    UIView *glass=objc_getAssociatedObject(host,&ccGlassKey);
    if (!ccEnabled || !host.window || CGRectIsEmpty(host.bounds)) {
        ccRestoreNativeMaterial(host);
        [glass removeFromSuperview];
        objc_setAssociatedObject(host,&ccGlassKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!glass) {
        glass=(__bridge_transfer UIView *)I27GSCreatePlatter();
        if (!glass) return;
        glass.userInteractionEnabled=NO;
        glass.accessibilityElementsHidden=YES;
        objc_setAssociatedObject(host,&ccGlassKey,glass,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [glass setValue:@(6) forKey:@"featureModule"];
    ccReplaceNativeSliderMaterial(host);
    if (host.subviews.firstObject!=glass) [host insertSubview:glass atIndex:0];
    if (!CGRectEqualToRect(glass.frame,host.bounds)) glass.frame=host.bounds;
    CGFloat half=MIN(CGRectGetWidth(host.bounds),CGRectGetHeight(host.bounds))*0.5;
    CGFloat radius=host.layer.cornerRadius;
    NSString *name=NSStringFromClass(host.class);
    if (radius<=0 && ![name containsString:@"Overlay"]) {
        radius=([name containsString:@"Button"] || [name containsString:@"Slider"]) ? half : MIN(half,30.0);
    }
    I27GSConfigurePlatterIfNeeded((__bridge void *)glass,MIN(radius,half),24,85,68,55);
}

static void ccInstall(void) {
    for (NSString *name in @[@"CCUIModularControlCenterOverlayView", @"CCUIContentModuleContainerView",
            @"CCUIRoundButton", @"CCUIContinuousSliderView", @"CCUIExpandedModuleBackgroundView"]) {
        Class cls=NSClassFromString(name);
        if (!cls || ![cls isSubclassOfClass:UIView.class] || objc_getAssociatedObject(cls,&ccInstalled)) continue;
        SEL sel=@selector(layoutSubviews);
        Method m=class_getInstanceMethod(cls,sel);
        if (!m) continue;
        IMP original=method_getImplementation(m);
        IMP replacement=imp_implementationWithBlock(^(UIView *host){
            ((void (*)(id,SEL))original)(host,sel);
            [ccHosts addObject:host];
            if (ccEnabled || objc_getAssociatedObject(host,&ccGlassKey)) ccUpdate(host);
        });
        class_replaceMethod(cls,sel,replacement,method_getTypeEncoding(m));
        objc_setAssociatedObject(cls,&ccInstalled,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
static void ccReload(void) {
    CFStringRef domain=CFSTR("com.ning.ios2627anims");
    CFPreferencesAppSynchronize(domain);
    ccEnabled=CFPreferencesGetAppBooleanValue(CFSTR("ControlCenterGlassEnabled"),domain,NULL) && !UIAccessibilityIsReduceTransparencyEnabled();
    ccInstall();
    for (UIView *host in ccHosts.allObjects) ccUpdate(host);
}
__attribute__((constructor)) static void ccStart(void) {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
        dispatch_async(dispatch_get_main_queue(),^{
            ccHosts=[NSHashTable weakObjectsHashTable];
            ccReload();
            static int token;
            notify_register_dispatch("com.ning.ios2627anims/changed",&token,dispatch_get_main_queue(),^(int){ccReload();});
            for (NSString *event in @[UIAccessibilityReduceTransparencyStatusDidChangeNotification,NSBundleDidLoadNotification,UIApplicationDidFinishLaunchingNotification]) {
                [NSNotificationCenter.defaultCenter addObserverForName:event object:nil queue:nil usingBlock:^(NSNotification *note){
                    dispatch_async(dispatch_get_main_queue(),^{
                        if ([note.name isEqualToString:NSBundleDidLoadNotification]) ccInstall(); else ccReload();
                    });
                }];
            }
        });
    }
}
