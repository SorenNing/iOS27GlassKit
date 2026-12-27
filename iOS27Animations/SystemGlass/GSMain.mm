#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <notify.h>
#import <QuartzCore/QuartzCore.h>
#import <string.h>
#import "../../shared/SystemGlassConfiguration.h"

extern "C" void *I27GSCreatePlatter(void);
extern "C" void *I27GSCreateNavBarPlatter(void);
extern "C" void I27GSConfigurePlatter(void *pointer,double radius,double transparency,double glow,double shade,double shadow);
extern "C" bool I27GSConfigurePlatterIfNeeded(void *pointer,double radius,double transparency,double glow,double shade,double shadow);

static I27GSConfig gsConfig;
static BOOL gsHasValidConfig=NO;
static NSString *gsExcludeStr=@"";
static NSString *bundle;
static BOOL excluded;
static BOOL gGSReduceTrans;
static BOOL gGSLiveEnabled;
static BOOL gGSNavOn;
static BOOL gGSSearchOn;
static BOOL gGSFloatingOn;
static BOOL gGSLibraryOn;
static BOOL gGSSpotlightOn;
static BOOL gGSDiagOn;
static BOOL gGSIsSpringBoard;
static BOOL gGSIsSpotlight;
static BOOL gGSIsSafari;
static BOOL gGSIsPhotos;
static BOOL gGSKeepTopFixedBundle;
static NSInteger gGSSearchSuppressedCount;
static Class gGSPlatterCls;
static NSMutableDictionary<NSString *,NSNumber *> *gsLogStamp;
static NSUInteger gsLogPending;

static void gsRefreshCachedFlagsGS(void){
    if(@available(iOS 17.0, *)){
        gGSReduceTrans=UIAccessibilityIsReduceTransparencyEnabled();
        BOOL base=!excluded && !gGSReduceTrans && gsConfig.enabled;
        gGSLiveEnabled=base;
        gGSNavOn=base && gsConfig.navigation;
        gGSSearchOn=base && gsConfig.search;
        gGSFloatingOn=base && gsConfig.floating;
        gGSLibraryOn=base && gsConfig.library;
        gGSSpotlightOn=base && gsConfig.spotlight;
        gGSDiagOn=!excluded && gsConfig.enabled && gsConfig.diagnostics;
    }else{
        gGSLiveEnabled=NO;gGSNavOn=NO;gGSSearchOn=NO;gGSFloatingOn=NO;
        gGSLibraryOn=NO;gGSSpotlightOn=NO;gGSDiagOn=NO;
    }
}
static void reloadGS(void){
    if(@available(iOS 17.0, *)){
        (void)I27GSAcquireReadAccess();
        I27GSConfig nextCfg=I27GSDefaultConfig();
        NSString *nextExclude=@"";
        if(I27GSReadSnapshotConfig(&nextCfg,&nextExclude)){
            gsHasValidConfig=YES;
            gsConfig=nextCfg;
            gsExcludeStr=nextExclude ?: @"";
        }else if(!gsHasValidConfig){
            gsConfig=nextCfg;
            gsExcludeStr=nextExclude ?: @"";
        }
        excluded=NO;
        for(NSString *x in [gsExcludeStr componentsSeparatedByString:@","]){
            NSString *trimmed=[x stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if(trimmed.length && [trimmed isEqual:bundle])excluded=YES;
        }
        gsRefreshCachedFlagsGS();
    }
}
static BOOL GSOn(NSString *key){
    if(!gGSLiveEnabled || !key)return NO;
    unichar c=[key characterAtIndex:0];
    if(c=='N' && [key isEqualToString:@"Navigation"])return gGSNavOn;
    if(c=='S'){
        if([key isEqualToString:@"Search"])return gGSSearchOn;
        if([key isEqualToString:@"Spotlight"])return gGSSpotlightOn;
    }
    if(c=='F' && [key isEqualToString:@"Floating"])return gGSFloatingOn;
    if(c=='L' && [key isEqualToString:@"Library"])return gGSLibraryOn;
    if(c=='E' && [key isEqualToString:@"Enabled"])return gGSLiveEnabled;
    return NO;
}
static BOOL GSDiagOn(void){
    return gGSDiagOn;
}
static BOOL gsClassNameContainsGS(Class cls,const char *needle){
    const char *n=cls?class_getName(cls):NULL;
    return n && needle && strstr(n,needle)!=NULL;
}
static BOOL gsClassNameEqualsGS(Class cls,const char *exact){
    const char *n=cls?class_getName(cls):NULL;
    return n && exact && strcmp(n,exact)==0;
}
static Class gsClsUIBarBackgroundGS(void){
    static Class c;static dispatch_once_t once;
    dispatch_once(&once,^{c=NSClassFromString(@"_UIBarBackground");});
    return c;
}
static Class gsClsNavBarContentGS(void){
    static Class c;static dispatch_once_t once;
    dispatch_once(&once,^{c=NSClassFromString(@"_UINavigationBarContentView");});
    return c;
}
static Class gsClsButtonBarButtonGS(void){
    static Class c;static dispatch_once_t once;
    dispatch_once(&once,^{c=NSClassFromString(@"_UIButtonBarButton");});
    return c;
}
static Class gsClsButtonBarStackGS(void){
    static Class c;static dispatch_once_t once;
    dispatch_once(&once,^{c=NSClassFromString(@"_UIButtonBarStackView");});
    return c;
}
static Class gsClsModernBarButtonGS(void){
    static Class c;static dispatch_once_t once;
    dispatch_once(&once,^{c=NSClassFromString(@"_UIModernBarButton");});
    return c;
}
static Class gsClsToolbarContentGS(void){
    static Class c;static dispatch_once_t once;
    dispatch_once(&once,^{c=NSClassFromString(@"_UIToolbarContentView");});
    return c;
}
static Class gsClsSystemBgGS(void){
    static Class c;static dispatch_once_t once;
    dispatch_once(&once,^{c=NSClassFromString(@"_UISystemBackgroundView");});
    return c;
}
static Class gsClsNavTitleControlGS(void){
    static Class c;static dispatch_once_t once;
    dispatch_once(&once,^{c=NSClassFromString(@"_UINavigationBarTitleControl");});
    return c;
}
static Class gsClsNavTitleViewGS(void){
    static Class c;static dispatch_once_t once;
    dispatch_once(&once,^{c=NSClassFromString(@"_UINavigationBarTitleView");});
    return c;
}
static Class gsClsNavLargeTitleGS(void){
    static Class c;static dispatch_once_t once;
    dispatch_once(&once,^{c=NSClassFromString(@"_UINavigationBarLargeTitleView");});
    return c;
}
static Class gsClsPhotoOverlayBtnGS(void){
    if(!gGSIsPhotos)return nil;
    static Class c;
    if(!c)c=NSClassFromString(@"PXCuratedLibraryOverlayButton");
    return c;
}
static Class gsClsTabOverviewToolbarGS(void){
    if(!gGSIsSafari)return nil;
    static Class c;
    if(!c)c=NSClassFromString(@"TabOverviewToolbar");
    return c;
}
static Class gsClsCapsuleViewGS(void){
    static Class c;
    if(!c)c=NSClassFromString(@"SFCapsuleView");
    return c;
}
static Class gsClsCapsuleCollectionViewGS(void){
    static Class c;
    if(!c)c=NSClassFromString(@"SFCapsuleCollectionView");
    return c;
}
static Class gsClsCapsuleActionViewGS(void){
    static Class c;
    if(!c)c=NSClassFromString(@"SFCapsuleCollectionActionView");
    return c;
}
static Class gsClsMTMaterialGS(void){
    static Class c;
    if(!c)c=NSClassFromString(@"MTMaterialView");
    return c;
}
static Class gsClsSPUIHeaderBlurGS(void){
    if(!gGSIsSpringBoard && !gGSIsSpotlight)return nil;
    static Class c;
    if(!c)c=NSClassFromString(@"SPUIHeaderBlurView");
    return c;
}
static Class gsClsSBHSearchBarGS(void){
    if(!gGSIsSpringBoard)return nil;
    static Class c;
    if(!c)c=NSClassFromString(@"SBHSearchBar");
    return c;
}
static Class gsClsSBHSearchTextFieldGS(void){
    if(!gGSIsSpringBoard)return nil;
    static Class c;
    if(!c)c=NSClassFromString(@"SBHSearchTextField");
    return c;
}
static void GSLog(NSString *mod,NSString *reason,NSString *detail){
    if(!GSDiagOn())return;
    CFTimeInterval now=CACurrentMediaTime();
    if(!gsLogStamp)gsLogStamp=[NSMutableDictionary dictionary];
    else if(gsLogStamp.count>64)[gsLogStamp removeAllObjects];
    NSString *dedupKey=[NSString stringWithFormat:@"%@|%@",mod ?: @"-",reason ?: @"-"];
    NSNumber *prev=gsLogStamp[dedupKey];
    if(prev && (now-prev.doubleValue)<1.5)return;
    gsLogStamp[dedupKey]=@(now);
    if(gsLogPending>=6)return;
    gsLogPending++;
    static NSDateFormatter *fmt;static dispatch_once_t fmtOnce;
    dispatch_once(&fmtOnce,^{fmt=[[NSDateFormatter alloc] init];fmt.dateFormat=@"HH:mm:ss";});
    NSString *line=[NSString stringWithFormat:@"[%@] %@ %@ reason=%@ %@",[fmt stringFromDate:[NSDate date]],bundle ?: @"?",mod ?: @"-",reason ?: @"-",detail ?: @""];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        NSUserDefaults *d=[[NSUserDefaults alloc] initWithSuiteName:I27GSDomain];
        NSArray *existing=[d arrayForKey:I27GSDiagnosticLogsKey];
        NSMutableArray *list=[existing isKindOfClass:NSArray.class]?[existing mutableCopy]:[NSMutableArray array];
        [list addObject:line];
        if(list.count>120)[list removeObjectsInRange:NSMakeRange(0,list.count-120)];
        [d setObject:list forKey:I27GSDiagnosticLogsKey];
        [d synchronize];
        dispatch_async(dispatch_get_main_queue(),^{if(gsLogPending>0)gsLogPending--;});
    });
}
@interface GSUBreakerState : NSObject
@property(nonatomic) CFTimeInterval windowStart;
@property(nonatomic) CFTimeInterval cooldownUntil;
@property(nonatomic) NSUInteger count;
@property(nonatomic) BOOL tripped;
@end
@implementation GSUBreakerState
@end
static BOOL gsCircuitCheckGS(id target,const void *key,NSUInteger limit,CFTimeInterval windowSec,NSString *mod){
    if(!target)return NO;
    GSUBreakerState *st=objc_getAssociatedObject(target,key);
    if(!st){st=[GSUBreakerState new];objc_setAssociatedObject(target,key,st,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
    CFTimeInterval now=CACurrentMediaTime();
    if(st.tripped){
        if(now<st.cooldownUntil)return NO;
        st.tripped=NO;st.windowStart=now;st.count=1;return YES;
    }
    if(st.windowStart<=0 || (now-st.windowStart)>windowSec){
        st.windowStart=now;st.count=1;return YES;
    }
    st.count++;
    if(st.count>limit){
        st.tripped=YES;
        st.cooldownUntil=now+2.0;
        GSLog(mod,@"circuit-break",[NSString stringWithFormat:@"cls=%@ count=%lu",NSStringFromClass([target class]),(unsigned long)st.count]);
        return NO;
    }
    return YES;
}
static UIView *ancestorGS(UIView *v,Class cls){
    if(!v || !cls)return nil;
    for(;v;v=v.superview)if([v isKindOfClass:cls])return v;
    return nil;
}
static char gsPlatterKey;
static UIView *GSPlatterApply(UIView *host,CGRect frame,CGFloat radius,double transparency,double glow,double shade,double shadow){
    if(!host || CGRectIsEmpty(frame) || !isfinite(frame.size.width) || !isfinite(frame.size.height))return nil;
    UIView *glass=objc_getAssociatedObject(host,&gsPlatterKey);
    BOOL created=NO;
    if(!glass){
        glass=(__bridge_transfer UIView *)I27GSCreatePlatter();
        glass.userInteractionEnabled=NO;
        if(!gGSPlatterCls)gGSPlatterCls=glass.class;
        objc_setAssociatedObject(host,&gsPlatterKey,glass,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        created=YES;
    }
    BOOL needAttach=(glass.superview!=host);
    BOOL needBack=(!needAttach && host.subviews.firstObject!=glass);
    BOOL needFrame=!CGRectEqualToRect(glass.frame,frame);
    bool cfgChanged=I27GSConfigurePlatterIfNeeded((__bridge void *)glass,radius,transparency,glow,shade,shadow);
    if(!created && !needAttach && !needBack && !needFrame && !cfgChanged){
        return glass;
    }
    [UIView performWithoutAnimation:^{
        if(needAttach){
            [glass removeFromSuperview];
            [host insertSubview:glass atIndex:0];
        }else if(needBack){
            [host sendSubviewToBack:glass];
        }
        if(needFrame)glass.frame=frame;
        if(created || needAttach || needFrame || cfgChanged){
            [glass setNeedsLayout];
            [glass layoutIfNeeded];
        }
    }];
    return glass;
}
static void GSPlatterRemove(UIView *host){
    if(!host)return;
    UIView *glass=objc_getAssociatedObject(host,&gsPlatterKey);
    if(glass){
        [glass removeFromSuperview];
        objc_setAssociatedObject(host,&gsPlatterKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
static BOOL gsIsPlatterViewGS(UIView *v){
    if(!v)return NO;
    if(gGSPlatterCls)return [v isKindOfClass:gGSPlatterCls];
    if(gsClassNameContainsGS(object_getClass(v),"I27GSGlassPlatterView")){
        gGSPlatterCls=v.class;
        return YES;
    }
    return NO;
}
static void hookSearchAlphaLockGS(Class c);
#include "Navigation.inc"
#include "Search.inc"
#include "Safari.inc"
static char gsHooksKey;
static BOOL gsHooksInstalled=NO;
static BOOL claimHookGS(Class c,SEL sel,NSUInteger arguments){
    if(!c)return NO;
    Method m=class_getInstanceMethod(c,sel);
    if(!m || method_getNumberOfArguments(m)!=arguments)return NO;
    char *returnType=method_copyReturnType(m);BOOL valid=returnType && returnType[0]=='v';free(returnType);
    if(!valid)return NO;
    NSMutableSet *keys=objc_getAssociatedObject(c,&gsHooksKey);
    if(!keys){keys=[NSMutableSet set];objc_setAssociatedObject(c,&gsHooksKey,keys,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
    NSString *key=NSStringFromSelector(sel);if([keys containsObject:key])return NO;
    [keys addObject:key];return YES;
}
static void afterLayoutGS(Class c,SEL sel,void (^action)(id)){
    if(!claimHookGS(c,sel,2))return;
    Method m=class_getInstanceMethod(c,sel);IMP orig=method_getImplementation(m);
    IMP next=imp_implementationWithBlock(^(id view){((void(*)(id,SEL))orig)(view,sel);action(view);});
    class_replaceMethod(c,sel,next,method_getTypeEncoding(m));
}
static void afterBoolGS(Class c,SEL sel,void (^action)(id)){
    if(!claimHookGS(c,sel,3))return;
    Method m=class_getInstanceMethod(c,sel);IMP orig=method_getImplementation(m);
    IMP next=imp_implementationWithBlock(^(id view,BOOL value){((void(*)(id,SEL,BOOL))orig)(view,sel,value);action(view);});
    class_replaceMethod(c,sel,next,method_getTypeEncoding(m));
}
static void afterBoolBoolGS(Class c,SEL sel,void (^action)(id)){
    if(!claimHookGS(c,sel,4))return;
    Method m=class_getInstanceMethod(c,sel);IMP orig=method_getImplementation(m);
    IMP next=imp_implementationWithBlock(^(id view,BOOL first,BOOL second){((void(*)(id,SEL,BOOL,BOOL))orig)(view,sel,first,second);action(view);});
    class_replaceMethod(c,sel,next,method_getTypeEncoding(m));
}
static void afterIdGS(Class c,SEL sel,void (^action)(id,id)){
    if(!claimHookGS(c,sel,3))return;
    Method m=class_getInstanceMethod(c,sel);IMP orig=method_getImplementation(m);
    IMP next=imp_implementationWithBlock(^(id view,id arg){((void(*)(id,SEL,id))orig)(view,sel,arg);action(view,arg);});
    class_replaceMethod(c,sel,next,method_getTypeEncoding(m));
}
static void afterIdBoolGS(Class c,SEL sel,void (^action)(id)){
    if(!claimHookGS(c,sel,4))return;
    Method m=class_getInstanceMethod(c,sel);IMP orig=method_getImplementation(m);
    IMP next=imp_implementationWithBlock(^(id view,id arg,BOOL flag){((void(*)(id,SEL,id,BOOL))orig)(view,sel,arg,flag);action(view);});
    class_replaceMethod(c,sel,next,method_getTypeEncoding(m));
}
static void afterFloatGS(Class c,SEL sel,void (^action)(id)){
    if(!claimHookGS(c,sel,3))return;
    Method m=class_getInstanceMethod(c,sel);IMP orig=method_getImplementation(m);
    IMP next=imp_implementationWithBlock(^(id view,CGFloat val){((void(*)(id,SEL,CGFloat))orig)(view,sel,val);action(view);});
    class_replaceMethod(c,sel,next,method_getTypeEncoding(m));
}
static void afterIntegerGS(Class c,SEL sel,void (^action)(id)){
    if(!claimHookGS(c,sel,3))return;
    Method m=class_getInstanceMethod(c,sel);IMP orig=method_getImplementation(m);
    IMP next=imp_implementationWithBlock(^(id view,NSInteger val){((void(*)(id,SEL,NSInteger))orig)(view,sel,val);action(view);});
    class_replaceMethod(c,sel,next,method_getTypeEncoding(m));
}
static BOOL gsQuickRejectNonNavGS(UIView *v){
    UIView *sup=v.superview;
    if(!sup)return NO;
    if([sup isKindOfClass:UITableViewCell.class] || [sup isKindOfClass:UICollectionViewCell.class] ||
       [sup isKindOfClass:UIScrollView.class])return YES;
    UIView *grand=sup.superview;
    if(grand && ([grand isKindOfClass:UITableViewCell.class] || [grand isKindOfClass:UICollectionViewCell.class]))return YES;
    return NO;
}
static void hookTintLockGS(Class c){
    SEL sel=@selector(setTintColor:);
    if(!claimHookGS(c,sel,3))return;
    Method m=class_getInstanceMethod(c,sel);IMP orig=method_getImplementation(m);
    IMP next=imp_implementationWithBlock(^(UIView *selfV,UIColor *color){
        if(!gGSNavOn || gNavRestoringColor || gsQuickRejectNonNavGS(selfV) ||
           (!selfV.superview && ![selfV isKindOfClass:UINavigationBar.class] && ![selfV isKindOfClass:UIToolbar.class])){
            ((void(*)(id,SEL,UIColor *))orig)(selfV,sel,color);return;
        }
        UIColor *out=gsIsNavButtonScopeGS(selfV)?UIColor.labelColor:color;
        ((void(*)(id,SEL,UIColor *))orig)(selfV,sel,out);
    });
    class_replaceMethod(c,sel,next,method_getTypeEncoding(m));
}
static void hookButtonTitleColorLockGS(Class c){
    SEL sel=@selector(setTitleColor:forState:);
    if(!claimHookGS(c,sel,4))return;
    Method m=class_getInstanceMethod(c,sel);IMP orig=method_getImplementation(m);
    IMP next=imp_implementationWithBlock(^(UIButton *selfB,UIColor *color,UIControlState state){
        if(!gGSNavOn || gNavRestoringColor || state==UIControlStateDisabled || !selfB.superview || gsQuickRejectNonNavGS(selfB)){
            ((void(*)(id,SEL,UIColor *,UIControlState))orig)(selfB,sel,color,state);return;
        }
        UIColor *out=gsIsNavButtonScopeGS(selfB)?UIColor.labelColor:color;
        ((void(*)(id,SEL,UIColor *,UIControlState))orig)(selfB,sel,out,state);
    });
    class_replaceMethod(c,sel,next,method_getTypeEncoding(m));
}
static void hookLabelColorLockGS(void){
    Class c=UILabel.class;
    SEL sel=@selector(setTextColor:);
    if(!claimHookGS(c,sel,3))return;
    Method m=class_getInstanceMethod(c,sel);IMP orig=method_getImplementation(m);
    IMP next=imp_implementationWithBlock(^(UILabel *selfL,UIColor *color){
        if(!gGSNavOn || gNavRestoringColor || !selfL.superview || gsQuickRejectNonNavGS(selfL)){
            ((void(*)(id,SEL,UIColor *))orig)(selfL,sel,color);return;
        }
        UIColor *out=gsIsNavButtonScopeGS(selfL)?UIColor.labelColor:color;
        ((void(*)(id,SEL,UIColor *))orig)(selfL,sel,out);
    });
    class_replaceMethod(c,sel,next,method_getTypeEncoding(m));
}
static void hookNavBgVevReplaceGS(void){
    Class c=UIVisualEffectView.class;
    SEL bgSel=@selector(setBackgroundEffects:);
    if(claimHookGS(c,bgSel,3)){
        Method m=class_getInstanceMethod(c,bgSel);IMP orig=method_getImplementation(m);
        IMP next=imp_implementationWithBlock(^(UIVisualEffectView *selfV,NSArray<UIVisualEffect *> *effects){
            if(!gGSNavOn || gNavBypassVevHook || !selfV.superview || gsIsPlatterViewGS(selfV.superview) || gsQuickRejectNonNavGS(selfV)){
                ((void(*)(id,SEL,NSArray<UIVisualEffect *> *))orig)(selfV,bgSel,effects);return;
            }
            NSArray<UIVisualEffect *> *out=gsInterceptNavBgEffectsGS(selfV,effects)?@[]:effects;
            ((void(*)(id,SEL,NSArray<UIVisualEffect *> *))orig)(selfV,bgSel,out);
        });
        class_replaceMethod(c,bgSel,next,method_getTypeEncoding(m));
    }
    SEL efSel=@selector(setEffect:);
    if(claimHookGS(c,efSel,3)){
        Method m=class_getInstanceMethod(c,efSel);IMP orig=method_getImplementation(m);
        IMP next=imp_implementationWithBlock(^(UIVisualEffectView *selfV,UIVisualEffect *effect){
            if(!gGSNavOn || gNavBypassVevHook || !selfV.superview || gsIsPlatterViewGS(selfV.superview) || gsQuickRejectNonNavGS(selfV)){
                ((void(*)(id,SEL,UIVisualEffect *))orig)(selfV,efSel,effect);return;
            }
            UIVisualEffect *out=gsInterceptNavEffectGS(selfV,effect)?nil:effect;
            ((void(*)(id,SEL,UIVisualEffect *))orig)(selfV,efSel,out);
        });
        class_replaceMethod(c,efSel,next,method_getTypeEncoding(m));
    }
}
static void hookSearchAlphaLockGS(Class c){
    SEL sel=@selector(setAlpha:);
    if(!claimHookGS(c,sel,3))return;
    Method m=class_getInstanceMethod(c,sel);IMP orig=method_getImplementation(m);
    IMP next=imp_implementationWithBlock(^(UIView *selfV,CGFloat alpha){
        if(alpha<=0.001 || gSearchRestoringAlpha || (!gGSSearchSuppressedCount && !(gGSSearchOn && gGSSpotlightOn && (gGSIsSpringBoard || gGSIsSpotlight)))){
            ((void(*)(id,SEL,CGFloat))orig)(selfV,sel,alpha);return;
        }
        CGFloat out=gsIsSearchSuppressedGS(selfV)?0.0:alpha;
        ((void(*)(id,SEL,CGFloat))orig)(selfV,sel,out);
    });
    class_replaceMethod(c,sel,next,method_getTypeEncoding(m));
}
static void hookSpotlightBlurEffectLockGS(Class c){
    SEL efSel=@selector(setEffect:);
    if(claimHookGS(c,efSel,3)){
        Method m=class_getInstanceMethod(c,efSel);IMP orig=method_getImplementation(m);
        IMP next=imp_implementationWithBlock(^(UIVisualEffectView *selfV,UIVisualEffect *effect){
            UIVisualEffect *out=(GSOn(@"Search") && GSOn(@"Spotlight"))?nil:effect;
            ((void(*)(id,SEL,UIVisualEffect *))orig)(selfV,efSel,out);
        });
        class_replaceMethod(c,efSel,next,method_getTypeEncoding(m));
    }
    SEL bgSel=@selector(setBackgroundEffects:);
    if(claimHookGS(c,bgSel,3)){
        Method m=class_getInstanceMethod(c,bgSel);IMP orig=method_getImplementation(m);
        IMP next=imp_implementationWithBlock(^(UIVisualEffectView *selfV,NSArray<UIVisualEffect *> *effects){
            NSArray<UIVisualEffect *> *out=(GSOn(@"Search") && GSOn(@"Spotlight"))?@[]:effects;
            ((void(*)(id,SEL,NSArray<UIVisualEffect *> *))orig)(selfV,bgSel,out);
        });
        class_replaceMethod(c,bgSel,next,method_getTypeEncoding(m));
    }
}
static void installSpotlightGS(void){
    static BOOL fieldReady=NO,blurReady=NO;static id listener;
    if(fieldReady && blurReady)return;
    Class spField=NSClassFromString(@"SPUITextField");
    Class spBlur=NSClassFromString(@"SPUIHeaderBlurView");
    if(spField && !fieldReady){
        fieldReady=YES;
        afterLayoutGS(spField,@selector(layoutSubviews),^(id f){GSField(f);});
        afterLayoutGS(spField,@selector(didMoveToWindow),^(id f){GSField(f);});
        afterIdGS(spField,@selector(willMoveToWindow:),^(id f,id w){if(w)GSField(f);});
        afterIdGS(spField,@selector(didAddSubview:),^(id f,__unused id s){GSField(f);});
    }
    if(spBlur && !blurReady){
        blurReady=YES;
        hookSearchAlphaLockGS(spBlur);
        hookSpotlightBlurEffectLockGS(spBlur);
        afterLayoutGS(spBlur,@selector(didMoveToWindow),^(id v){gsSuppressSpotlightBlurViewGS(v);});
        afterLayoutGS(spBlur,@selector(layoutSubviews),^(id v){gsSuppressSpotlightBlurViewGS(v);});
        afterIdGS(spBlur,@selector(willMoveToSuperview:),^(id v,__unused id s){gsSuppressSpotlightBlurViewGS(v);});
    }
    if(fieldReady && blurReady){if(listener){[NSNotificationCenter.defaultCenter removeObserver:listener];listener=nil;}return;}
    if(!listener)listener=[NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(__unused NSNotification *n){dispatch_async(dispatch_get_main_queue(),^{installSpotlightGS();});}];
}
static void installPhotoNavGS(void){
    static BOOL installed=NO;static id listener;
    if(installed)return;
    Class button=NSClassFromString(@"PXCuratedLibraryOverlayButton");
    if(button){
        installed=YES;
        afterLayoutGS(button,@selector(didMoveToWindow),^(id v){navGS(v);});
        afterLayoutGS(button,@selector(layoutSubviews),^(id v){navGS(v);});
        if(listener){[NSNotificationCenter.defaultCenter removeObserver:listener];listener=nil;}return;
    }
    if(!listener)listener=[NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(__unused NSNotification *n){dispatch_async(dispatch_get_main_queue(),^{installPhotoNavGS();});}];
}
static void installLibraryGS(void){
    static BOOL barReady=NO,fieldReady=NO;static id listener;
    if(barReady && fieldReady)return;
    Class bar=NSClassFromString(@"SBHSearchBar");
    Class field=NSClassFromString(@"SBHSearchTextField");
    if(bar && !barReady){
        barReady=YES;
        afterLayoutGS(bar,@selector(layoutSubviews),^(UIView *v){libraryGS(v,nil);});
        afterLayoutGS(bar,@selector(didMoveToWindow),^(UIView *v){libraryGS(v,nil);});
        afterIdGS(bar,@selector(didAddSubview:),^(UIView *v,__unused id sub){libraryGS(v,nil);});
        afterIdGS(bar,@selector(willMoveToWindow:),^(UIView *v,id window){if(window)libraryGS(v,nil);});
    }
    if(field && !fieldReady){
        fieldReady=YES;
        afterLayoutGS(field,@selector(layoutSubviews),^(UITextField *f){GSField(f);});
        afterLayoutGS(field,@selector(didMoveToWindow),^(UITextField *f){GSField(f);});
    }
    if(barReady && fieldReady){if(listener){[NSNotificationCenter.defaultCenter removeObserver:listener];listener=nil;}return;}
    if(!listener)listener=[NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(__unused NSNotification *n){dispatch_async(dispatch_get_main_queue(),^{installLibraryGS();});}];
}
static void hookSafariCapsuleTouchGS(Class capCls){
    if(!capCls)return;
    NSMutableSet *keys=objc_getAssociatedObject(capCls,&gsHooksKey);
    if(!keys){keys=[NSMutableSet set];objc_setAssociatedObject(capCls,&gsHooksKey,keys,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
    SEL hitSel=@selector(hitTest:withEvent:);
    if(![keys containsObject:@"hitTest:withEvent:"]){
        Method m=class_getInstanceMethod(capCls,hitSel);
        if(m && method_getNumberOfArguments(m)==4){
            [keys addObject:@"hitTest:withEvent:"];
            IMP orig=method_getImplementation(m);
            IMP next=imp_implementationWithBlock(^UIView *(UIView *selfV,CGPoint pt,UIEvent *ev){
                UIView *hit=gsSafariHitTestGS(selfV,pt,ev);
                if(hit)return hit;
                return ((UIView *(*)(id,SEL,CGPoint,UIEvent *))orig)(selfV,hitSel,pt,ev);
            });
            class_replaceMethod(capCls,hitSel,next,method_getTypeEncoding(m));
        }
    }
    SEL piSel=@selector(pointInside:withEvent:);
    if(![keys containsObject:@"pointInside:withEvent:"]){
        Method m=class_getInstanceMethod(capCls,piSel);
        if(m && method_getNumberOfArguments(m)==4){
            [keys addObject:@"pointInside:withEvent:"];
            IMP orig=method_getImplementation(m);
            IMP next=imp_implementationWithBlock(^BOOL(UIView *selfV,CGPoint pt,UIEvent *ev){
                if(gsSafariPointInsideGS(selfV,pt,ev))return YES;
                return ((BOOL(*)(id,SEL,CGPoint,UIEvent *))orig)(selfV,piSel,pt,ev);
            });
            class_replaceMethod(capCls,piSel,next,method_getTypeEncoding(m));
        }
    }
    SEL recSel=@selector(gestureRecognizer:shouldReceiveTouch:);
    if(![keys containsObject:@"gestureRecognizer:shouldReceiveTouch:"]){
        Method m=class_getInstanceMethod(capCls,recSel);
        if(m && method_getNumberOfArguments(m)==4){
            [keys addObject:@"gestureRecognizer:shouldReceiveTouch:"];
            IMP orig=method_getImplementation(m);
            IMP next=imp_implementationWithBlock(^BOOL(UIView *selfV,UIGestureRecognizer *rec,UITouch *touch){
                if(gsSafariShouldIgnoreTouchGS(selfV,touch))return NO;
                return ((BOOL(*)(id,SEL,id,id))orig)(selfV,recSel,rec,touch);
            });
            class_replaceMethod(capCls,recSel,next,method_getTypeEncoding(m));
        }
    }
    SEL frmSel=@selector(selectedCapsuleFrame);
    if(![keys containsObject:@"selectedCapsuleFrame"]){
        Method m=class_getInstanceMethod(capCls,frmSel);
        if(m && method_getNumberOfArguments(m)==2){
            [keys addObject:@"selectedCapsuleFrame"];
            IMP orig=method_getImplementation(m);
            IMP next=imp_implementationWithBlock(^CGRect(UIView *selfV){
                CGRect r=((CGRect(*)(id,SEL))orig)(selfV,frmSel);
                return gsSafariSelectedCapsuleFrameGS(selfV,r);
            });
            class_replaceMethod(capCls,frmSel,next,method_getTypeEncoding(m));
        }
    }
    SEL capHitSel=@selector(hitTest:forCapsuleFrameWithEvent:);
    if(![keys containsObject:@"hitTest:forCapsuleFrameWithEvent:"]){
        Method m=class_getInstanceMethod(capCls,capHitSel);
        if(m && method_getNumberOfArguments(m)==4){
            [keys addObject:@"hitTest:forCapsuleFrameWithEvent:"];
            IMP orig=method_getImplementation(m);
            IMP next=imp_implementationWithBlock(^UIView *(UIView *selfV,CGPoint pt,UIEvent *ev){
                UIView *hit=gsSafariHitTestCapsuleFrameGS(selfV,pt);
                if(hit)return hit;
                return ((UIView *(*)(id,SEL,CGPoint,UIEvent *))orig)(selfV,capHitSel,pt,ev);
            });
            class_replaceMethod(capCls,capHitSel,next,method_getTypeEncoding(m));
        }
    }
    SEL peekTapSel=NSSelectorFromString(@"_didReceiveTapOnPeekCapsule:");
    if(peekTapSel && ![keys containsObject:@"_didReceiveTapOnPeekCapsule:"]){
        Method m=class_getInstanceMethod(capCls,peekTapSel);
        if(m && method_getNumberOfArguments(m)==3){
            [keys addObject:@"_didReceiveTapOnPeekCapsule:"];
            IMP orig=method_getImplementation(m);
            IMP next=imp_implementationWithBlock(^(UIView *selfV,id arg){
                if(gsSafariIsCustomBarActiveGS(selfV))return;
                ((void(*)(id,SEL,id))orig)(selfV,peekTapSel,arg);
            });
            class_replaceMethod(capCls,peekTapSel,next,method_getTypeEncoding(m));
        }
    }
    SEL crSel=NSSelectorFromString(@"capsuleBackgroundCornerRadius");
    if(crSel && ![keys containsObject:@"capsuleBackgroundCornerRadius"]){
        Method m=class_getInstanceMethod(capCls,crSel);
        if(m && method_getNumberOfArguments(m)==2){
            [keys addObject:@"capsuleBackgroundCornerRadius"];
            IMP orig=method_getImplementation(m);
            IMP next=imp_implementationWithBlock(^double(UIView *selfV){
                double r=((double(*)(id,SEL))orig)(selfV,crSel);
                if(GSOn(@"Navigation") && r>0.0)return 22.0;
                return r;
            });
            class_replaceMethod(capCls,crSel,next,method_getTypeEncoding(m));
        }
    }
}
static void hookSafariPreviewClassGS(Class cls){
    if(!cls)return;
    NSMutableSet *keys=objc_getAssociatedObject(cls,&gsHooksKey);
    if(!keys){keys=[NSMutableSet set];objc_setAssociatedObject(cls,&gsHooksKey,keys,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
    SEL sels[2]={
        @selector(contextMenuInteraction:configuration:highlightPreviewForItemWithIdentifier:),
        @selector(contextMenuInteraction:configuration:dismissalPreviewForItemWithIdentifier:)
    };
    NSString *names[2]={@"cmHighlightPreview",@"cmDismissalPreview"};
    for(int i=0;i<2;i++){
        if(![keys containsObject:names[i]]){
            Method m=class_getInstanceMethod(cls,sels[i]);
            if(m && method_getNumberOfArguments(m)==5){
                [keys addObject:names[i]];
                IMP orig=method_getImplementation(m);
                SEL s=sels[i];
                IMP next=imp_implementationWithBlock(^UITargetedPreview *(id selfO,id inter,id cfg,id ident){
                    UITargetedPreview *p=((UITargetedPreview *(*)(id,SEL,id,id,id))orig)(selfO,s,inter,cfg,ident);
                    return gsSafariFixPreviewGS(p);
                });
                class_replaceMethod(cls,s,next,method_getTypeEncoding(m));
            }
        }
    }
}
static void hookSafariCapsuleViewGS(Class viewCls){
    if(!viewCls)return;
    NSMutableSet *keys=objc_getAssociatedObject(viewCls,&gsHooksKey);
    if(!keys){keys=[NSMutableSet set];objc_setAssociatedObject(viewCls,&gsHooksKey,keys,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
    SEL sel=@selector(setBackgroundCornerRadius:);
    if(![keys containsObject:@"setBackgroundCornerRadius:"]){
        Method m=class_getInstanceMethod(viewCls,sel);
        if(m && method_getNumberOfArguments(m)==3){
            [keys addObject:@"setBackgroundCornerRadius:"];
            IMP orig=method_getImplementation(m);
            IMP next=imp_implementationWithBlock(^(UIView *selfV,double r){
                double out=r;
                if(GSOn(@"Navigation") && navRectGS(selfV.bounds) && selfV.bounds.size.height>=24.0){
                    out=MIN(22.0,selfV.bounds.size.height*0.5);
                }
                ((void(*)(id,SEL,double))orig)(selfV,sel,out);
            });
            class_replaceMethod(viewCls,sel,next,method_getTypeEncoding(m));
        }
    }
}
static void installSafariGS(void){
    static BOOL capReady=NO,tabTbReady=NO,navVCReady=NO,tgVCReady=NO,capViewReady=NO;static id listener;
    if(capReady && tabTbReady && navVCReady && tgVCReady && capViewReady)return;
    Class capCls=NSClassFromString(@"SFCapsuleCollectionView");
    Class capViewCls=NSClassFromString(@"SFCapsuleView");
    Class tabTbCls=NSClassFromString(@"TabOverviewToolbar");
    Class navVCCls=NSClassFromString(@"CapsuleNavigationBarViewController");
    Class tgVCCls=NSClassFromString(@"TabGroupSwitcherViewController");
    if(capCls && !capReady){
        capReady=YES;
        hookSafariCapsuleTouchGS(capCls);
        afterLayoutGS(capCls,@selector(layoutSubviews),^(id v){gsSafariCapsuleLayoutGS(v);});
        afterLayoutGS(capCls,@selector(didMoveToWindow),^(id v){gsSafariCapsuleLayoutGS(v);});
        afterLayoutGS(capCls,@selector(safeAreaInsetsDidChange),^(id v){gsSafariCapsuleLayoutGS(v);});
        afterLayoutGS(capCls,NSSelectorFromString(@"_updateCapsuleAlpha"),^(id v){gsSafariCapsuleLayoutGS(v);});
        afterLayoutGS(capCls,NSSelectorFromString(@"_updateTrailingCapsule"),^(id v){gsSafariCapsuleLayoutGS(v);});
        afterLayoutGS(capCls,NSSelectorFromString(@"installAlternateToolbarContentIfNeeded"),^(id v){gsSafariCapsuleLayoutGS(v);});
    }
    if(capViewCls && !capViewReady){
        capViewReady=YES;
        hookSafariCapsuleViewGS(capViewCls);
    }
    if(tabTbCls && !tabTbReady){
        tabTbReady=YES;
        hookTintLockGS(tabTbCls);
        afterLayoutGS(tabTbCls,@selector(layoutSubviews),^(id v){gsSafariTabOverviewToolbarGS(v);});
        afterLayoutGS(tabTbCls,@selector(didMoveToWindow),^(id v){gsSafariTabOverviewToolbarGS(v);});
    }
    if(navVCCls && !navVCReady){
        navVCReady=YES;
        hookSafariPreviewClassGS(navVCCls);
    }
    if(tgVCCls && !tgVCReady){
        tgVCReady=YES;
        hookSafariPreviewClassGS(tgVCCls);
    }
    if(capReady && tabTbReady && navVCReady && tgVCReady && capViewReady){if(listener){[NSNotificationCenter.defaultCenter removeObserver:listener];listener=nil;}return;}
    if(!listener)listener=[NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(__unused NSNotification *n){dispatch_async(dispatch_get_main_queue(),^{installSafariGS();});}];
}
static BOOL gsIsHardExcludedBundleGS(NSString *bid){
    NSBundle *main=NSBundle.mainBundle;
    NSString *proc=NSProcessInfo.processInfo.processName;
    if(!bid.length)return YES;
    NSDictionary *ext=main.infoDictionary[@"NSExtension"];
    if([ext isKindOfClass:NSDictionary.class]){
        NSString *pt=ext[@"NSExtensionPointIdentifier"];
        if([pt isKindOfClass:NSString.class] && [pt isEqualToString:@"com.apple.keyboard-service"])return YES;
    }
    if([proc isEqualToString:@"InputUI"] || [bid isEqualToString:@"com.apple.InputUI"])return YES;
    if([@[@"com.tencent.xin",@"com.tencent.ning.xin",@"com.tencent.mqq",@"com.tencent.tim",@"com.unionpay.chsp",@"com.tencent.wetype",@"com.ss.iphone.ugc.Aweme"] containsObject:bid])return YES;
    if([bid hasPrefix:@"com.unionpay."] || [bid hasPrefix:@"com.tencent.wetype."])return YES;
    return NO;
}
static BOOL gsInstallHooksIfNeeded(void){
    if(gsHooksInstalled || !GSOn(@"Enabled"))return gsHooksInstalled;
    gsHooksInstalled=YES;
    GSLog(@"core",@"installed",[NSString stringWithFormat:@"v=0.1.39-i27 en=%d nav=%d srch=%d flt=%d lib=%d sp=%d",
        GSOn(@"Enabled"),GSOn(@"Navigation"),GSOn(@"Search"),GSOn(@"Floating"),GSOn(@"Library"),GSOn(@"Spotlight")]);
        hookSearchAlphaLockGS(UIVisualEffectView.class);
        hookSearchAlphaLockGS(NSClassFromString(@"MTMaterialView"));
        hookSearchAlphaLockGS(NSClassFromString(@"TLKProminenceView"));
        hookSearchAlphaLockGS(NSClassFromString(@"SPUITextFieldBackgroundView"));
        hookSearchAlphaLockGS(NSClassFromString(@"_UISearchBarSearchFieldBackgroundView"));
        hookSearchAlphaLockGS(NSClassFromString(@"_UITextFieldRoundedRectBackgroundViewNeue"));
        afterLayoutGS(UISearchTextField.class,@selector(layoutSubviews),^(id f){GSField(f);});
        afterLayoutGS(UISearchTextField.class,@selector(didMoveToWindow),^(id f){GSField(f);});
        afterIdGS(UISearchTextField.class,@selector(traitCollectionDidChange:),^(id f,id prev){
            UIView *v=(UIView *)f;
            if(v.window && [v.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:(UITraitCollection *)prev])GSField(f);
        });
        afterIdGS(UISearchTextField.class,@selector(willMoveToWindow:),^(id f,id w){if(w)GSField(f);});
        afterIdGS(UISearchTextField.class,@selector(didAddSubview:),^(id f,__unused id s){GSField(f);});
        if(gGSIsSpringBoard || gGSIsSpotlight){
            installSpotlightGS();
            installLibraryGS();
            return YES;
        }
        hookNavBgVevReplaceGS();
        hookTintLockGS(UINavigationBar.class);
        hookTintLockGS(UIToolbar.class);
        hookTintLockGS(UIButton.class);
        hookTintLockGS(NSClassFromString(@"_UIButtonBarButton"));
        hookTintLockGS(NSClassFromString(@"_UIModernBarButton"));
        hookButtonTitleColorLockGS(UIButton.class);
        hookButtonTitleColorLockGS(NSClassFromString(@"_UIModernBarButton"));
        hookLabelColorLockGS();
        afterLayoutGS(UINavigationBar.class,@selector(didMoveToWindow),^(id v){navGS(v);});
        afterLayoutGS(UINavigationBar.class,@selector(layoutSubviews),^(id v){navGS(v);});
        afterIdGS(UINavigationBar.class,@selector(traitCollectionDidChange:),^(id v,id prev){
            UIView *bar=(UIView *)v;
            if(bar.window && [bar.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:(UITraitCollection *)prev])navGS(v);
        });
        afterIdGS(UIToolbar.class,@selector(traitCollectionDidChange:),^(id v,id prev){
            UIView *tb=(UIView *)v;
            if(tb.window && [tb.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:(UITraitCollection *)prev])navGS(v);
        });
        Class navVpCls=NSClassFromString(@"_UINavigationBarVisualProviderModernIOS");
        if(navVpCls){
            afterLayoutGS(navVpCls,NSSelectorFromString(@"_enforceLayoutOrdering"),^(id vp){
                if(!gGSNavOn)return;
                if([vp respondsToSelector:@selector(navigationBar)]){
                    UINavigationBar *bar=((UINavigationBar *(*)(id,SEL))objc_msgSend)(vp,@selector(navigationBar));
                    if([bar isKindOfClass:UINavigationBar.class])gsEnforceNavPillsHostOrderGS(bar);
                }
            });
            afterFloatGS(navVpCls,NSSelectorFromString(@"setTitleAlpha:"),^(id vp){
                if(!gGSNavOn)return;
                if([vp respondsToSelector:@selector(navigationBar)]){
                    UINavigationBar *bar=((UINavigationBar *(*)(id,SEL))objc_msgSend)(vp,@selector(navigationBar));
                    if([bar isKindOfClass:UINavigationBar.class])navTitleAlphaChangedGS(bar);
                }
            });
        }
        afterIdGS(UINavigationBar.class,@selector(didAddSubview:),^(id v,id s){if(s && !gsIsPlatterViewGS(s) && ![s isKindOfClass:GSUNavPillsHost.class]){if(gGSNavOn)gsEnforceNavPillsHostOrderGS((UINavigationBar *)v);navTransitionKickIfActiveGS(v);}});
        afterIdGS(UINavigationBar.class,@selector(willRemoveSubview:),^(id v,id s){if(s && !gsIsPlatterViewGS(s) && ![s isKindOfClass:GSUNavPillsHost.class])navTransitionKickIfActiveGS(v);});
        afterIdBoolGS(UINavigationBar.class,@selector(pushNavigationItem:animated:),^(id v){navTransitionKickGS(v);});
        afterIdBoolGS(UINavigationBar.class,@selector(setItems:animated:),^(id v){navTransitionKickGS(v);});
        afterLayoutGS(NSClassFromString(@"_UINavigationBarContentView"),@selector(layoutSubviews),^(id v){navGS(v);});
        afterFloatGS(NSClassFromString(@"_UINavigationBarContentView"),NSSelectorFromString(@"setInlineTitleViewAlpha:"),^(id v){navTitleAlphaChangedGS(v);});
        afterLayoutGS(NSClassFromString(@"_UINavigationBarTitleControl"),@selector(layoutSubviews),^(id v){navGS(v);});
        afterFloatGS(NSClassFromString(@"_UINavigationBarTitleControl"),@selector(setAlpha:),^(id v){navTitleAlphaChangedGS(v);});
        afterFloatGS(NSClassFromString(@"_UINavigationBarTitleControl"),@selector(setContentAlpha:),^(id v){navTitleAlphaChangedGS(v);});
        afterLayoutGS(NSClassFromString(@"_UINavigationBarTitleControl"),NSSelectorFromString(@"_updateContentAlpha"),^(id v){navTitleAlphaChangedGS(v);});
        afterBoolGS(NSClassFromString(@"_UINavigationBarTitleControl"),@selector(setHidden:),^(id v){navTitleAlphaChangedGS(v);});
        afterLayoutGS(UISegmentedControl.class,@selector(layoutSubviews),^(id v){if(gGSNavOn && ancestorGS(v,UINavigationBar.class))navGS(v);});
        afterLayoutGS(UISegmentedControl.class,@selector(didMoveToWindow),^(id v){if(gGSNavOn && ancestorGS(v,UINavigationBar.class))navGS(v);});
        afterLayoutGS(UISegmentedControl.class,NSSelectorFromString(@"_updateSelectionIndicator"),^(id v){if(gGSNavOn && ancestorGS(v,UINavigationBar.class))navGS(v);});
        afterIntegerGS(UISegmentedControl.class,@selector(setSelectedSegmentIndex:),^(id v){if(gGSNavOn && ancestorGS(v,UINavigationBar.class))navGS(v);});
        afterIdGS(NSClassFromString(@"_UINavigationBarContentView"),@selector(didAddSubview:),^(id v,id s){if(s && !gsIsPlatterViewGS(s) && ![s isKindOfClass:GSUNavPillsHost.class])navTransitionKickIfActiveGS(v);});
        afterIdGS(NSClassFromString(@"_UINavigationBarContentView"),@selector(willRemoveSubview:),^(id v,id s){if(s && !gsIsPlatterViewGS(s) && ![s isKindOfClass:GSUNavPillsHost.class])navTransitionKickIfActiveGS(v);});
        afterLayoutGS(NSClassFromString(@"_UIBarBackground"),@selector(didMoveToWindow),^(id v){navGS(v);});
        afterLayoutGS(NSClassFromString(@"_UIBarBackground"),@selector(layoutSubviews),^(id v){navGS(v);});
        afterLayoutGS(NSClassFromString(@"_UIButtonBarButton"),@selector(didMoveToWindow),^(id v){navGS(v);});
        afterLayoutGS(NSClassFromString(@"_UIButtonBarButton"),@selector(layoutSubviews),^(id v){navGS(v);});
        afterLayoutGS(NSClassFromString(@"_UIButtonBarButton"),@selector(tintColorDidChange),^(id v){navGS(v);});
        afterIdGS(NSClassFromString(@"_UIButtonBarButton"),@selector(willMoveToSuperview:),^(id v,id s){navButtonWillMoveGS(v,s);});
        afterBoolGS(NSClassFromString(@"_UIButtonBarButton"),@selector(setHidden:),^(id v){navButtonStateChangedGS(v);});
        afterFloatGS(NSClassFromString(@"_UIButtonBarButton"),@selector(setAlpha:),^(id v){navButtonStateChangedGS(v);});
        afterBoolGS(NSClassFromString(@"_UIButtonBarButton"),@selector(setEnabled:),^(id v){navButtonStateChangedGS(v);});
        afterLayoutGS(NSClassFromString(@"_UIModernBarButton"),@selector(layoutSubviews),^(id v){navGS(v);});
        afterLayoutGS(NSClassFromString(@"_UIButtonBarStackView"),@selector(layoutSubviews),^(id v){navGS(v);});
        afterLayoutGS(UIToolbar.class,@selector(didMoveToWindow),^(id v){toolbarGS(v);scheduleDockForViewGS(v);});
        afterLayoutGS(UIToolbar.class,@selector(layoutSubviews),^(id v){toolbarGS(v);scheduleDockForViewGS(v);});
        afterBoolGS(UIToolbar.class,@selector(setHidden:),^(id v){toolbarGS(v);scheduleDockForViewGS(v);});
        afterFloatGS(UIToolbar.class,@selector(setAlpha:),^(id v){toolbarGS(v);scheduleDockForViewGS(v);});
        afterIdBoolGS(UIToolbar.class,@selector(setItems:animated:),^(id v){toolbarGS(v);scheduleDockForViewGS(v);});
        afterLayoutGS(NSClassFromString(@"_UIToolbarContentView"),@selector(layoutSubviews),^(id v){toolbarGS(v);});
        if([bundle isEqual:@"com.apple.mobileslideshow"])installPhotoNavGS();
        if([bundle isEqual:@"com.apple.mobilesafari"])installSafariGS();
        afterLayoutGS(UISearchBar.class,@selector(didMoveToWindow),^(id v){registerBarGS(v);});
        afterLayoutGS(UISearchBar.class,@selector(layoutSubviews),^(id v){registerBarGS(v);});
        afterLayoutGS(UINavigationController.class,@selector(viewDidLayoutSubviews),^(id n){scheduleDockGS(n);});
        afterBoolGS(UINavigationController.class,@selector(viewWillAppear:),^(id n){scheduleDockGS(n);});
        afterBoolGS(UINavigationController.class,@selector(viewDidAppear:),^(id n){scheduleDockGS(n);});
        afterIdBoolGS(UINavigationController.class,@selector(pushViewController:animated:),^(id n){scheduleDockGS(n);});
        afterBoolGS(UINavigationController.class,@selector(setToolbarHidden:),^(id n){scheduleDockGS(n);});
        afterBoolBoolGS(UINavigationController.class,@selector(setToolbarHidden:animated:),^(id n){scheduleDockGS(n);});
        afterBoolBoolGS(UIViewController.class,@selector(setEditing:animated:),^(id vc){scheduleDockForVCGS(vc);});
        afterBoolBoolGS(UITableView.class,@selector(setEditing:animated:),^(id v){scheduleDockForViewGS(v);});
        afterBoolBoolGS(UICollectionView.class,@selector(setEditing:animated:),^(id v){scheduleDockForViewGS(v);});
        afterLayoutGS(UISearchController.class,@selector(viewDidLayoutSubviews),^(id sc){searchControllerGS(sc);});
        afterBoolGS(UISearchController.class,@selector(setActive:),^(id sc){searchControllerGS(sc);});
        afterBoolGS(UISearchController.class,@selector(viewDidAppear:),^(id sc){searchControllerGS(sc);});
        afterBoolGS(UISearchController.class,@selector(viewDidDisappear:),^(id sc){searchControllerGS(sc);});
    return YES;
}
static void gsRefreshAfterChangeGS(BOOL force){
    BOOL prevLive=gGSLiveEnabled,prevNav=gGSNavOn,prevSrch=gGSSearchOn,prevFlt=gGSFloatingOn,prevLib=gGSLibraryOn,prevSp=gGSSpotlightOn,prevDiag=gGSDiagOn,prevExcl=excluded;
    reloadGS();
    BOOL changed=force || prevLive!=gGSLiveEnabled || prevNav!=gGSNavOn || prevSrch!=gGSSearchOn || prevFlt!=gGSFloatingOn || prevLib!=gGSLibraryOn || prevSp!=gGSSpotlightOn || prevDiag!=gGSDiagOn || prevExcl!=excluded;
    if(gsHooksInstalled){
        if(!changed)return;
        navSettingsChangedGS();
        gsSearchSettingsChangedGS();
        gsSafariSettingsChangedGS();
    }else if(gsInstallHooksIfNeeded()){
        dispatch_async(dispatch_get_main_queue(),^{
            for(UIScene *scene in UIApplication.sharedApplication.connectedScenes){
                if(![scene isKindOfClass:UIWindowScene.class])continue;
                for(UIWindow *w in ((UIWindowScene *)scene).windows){
                    for(UIView *sub in w.subviews)[sub setNeedsLayout];
                }
            }
        });
    }
}
static void installGS(void){
    if(@available(iOS 17.0, *)){
        static dispatch_once_t once;
        dispatch_once(&once,^{
            bundle=NSBundle.mainBundle.bundleIdentifier;
            if(gsIsHardExcludedBundleGS(bundle))return;
            gGSIsSpringBoard=[bundle isEqualToString:@"com.apple.springboard"];
            gGSIsSpotlight=[bundle.lowercaseString containsString:@"spotlight"];
            gGSIsSafari=[bundle isEqualToString:@"com.apple.mobilesafari"];
            gGSIsPhotos=[bundle isEqualToString:@"com.apple.mobileslideshow"];
            gGSKeepTopFixedBundle=gGSIsSpringBoard || gGSIsSpotlight || gGSIsSafari || gGSIsPhotos || [bundle isEqualToString:@"com.apple.AppStore"];
            reloadGS();
            static int token;
            notify_register_dispatch(I27GSChanged.UTF8String,&token,dispatch_get_main_queue(),^(__unused int t){
                gsRefreshAfterChangeGS(YES);
            });
            [NSNotificationCenter.defaultCenter addObserverForName:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *n){
                gsRefreshAfterChangeGS(YES);
            }];
            [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *n){
                gsRefreshAfterChangeGS(NO);
            }];
            (void)gsInstallHooksIfNeeded();
        });
    }
}
__attribute__((constructor)) static void beginGS(void){
    @autoreleasepool {
        if(@available(iOS 17.0, *)){
            installGS();
        }
    }
}
