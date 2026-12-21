#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <notify.h>
#import <unistd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#import "GFFolderIPC.h"
#include "GFFolderSlots.h"
static bool GFUsedSlots[GF_FOLDER_MAX_SLOTS] = {};

// No private SpringBoard selectors are invoked. Private CAFilter/CABackdropLayer
// ABI and keys are taken verbatim from the pinned 0.1.25 source.
static char GFBindingKey, GFLifecycleKey, GFMaterialBindingKey, GFLayerBindingKey;
@class GFFolderBinding;
@class GFFolderLifecycle;
@class GFSmallBackdropView;
static Class GFMaterialClass(void);
static Class GFBackdropLayerClass(void);
static Class GFFilterClass(void);
static Class GFSmallFolderClass(void);
static Class GFAdditionalItemsIndicatorClass(void);
static Class GFLibraryPodClass(void);
static SEL GFTypeSelector(void);
static SEL GFFilterWithTypeSelector(void);
static SEL GFGroupNameSelector(void);
static SEL GFContinuousCornerRadiusSelector(void);
static SEL GFBackgroundViewSelector(void);
static SEL GFSetBackgroundViewSelector(void);
static BOOL GFIsSmallFolderView(UIView *view);
static BOOL GFIsLibraryView(UIView *view);
static BOOL GFSignature(Method method, unsigned count);
static CGFloat GFSmallFolderRadius(UIView *view, UIView *material, GFFolderLifecycle *lifecycle);
static UIView *GFEnsureSmallFolderBackdrop(UIView *view, GFFolderLifecycle *lifecycle);
static void GFRestoreSmallFolderBackdrop(UIView *view, GFFolderLifecycle *lifecycle);
static void GFRefresh(UIView *view);
static void GFRestore(GFFolderBinding *binding);
static void GFTickAll(void);
static uint64_t GFReadyState(void);
static BOOL GFEnabled(void);
static NSHashTable<UIView *> *GFSeen(void);

// Only the uniquely identified native layer is edited. UIKit retains ownership
// of its geometry, mask, corner treatment, opacity, animations and hit testing.
static BOOL GFApply(GFFolderBinding *binding,NSString *name,BOOL probe);
static void GFInstallLayerHook(void);
static void GFInstallLibraryLayerClass(void);
static void GFInstallLibraryStylingHook(void);
static BOOL GFNativeUpdating(UIView *owner);
static void GFApplyVisualStylingSuppression(GFFolderBinding *binding,CALayer *layer);
static void GFRestoreVisualStyling(GFFolderBinding *binding,CALayer *layer);
static void GFRefreshBody(UIView *view,GFFolderLifecycle *lifecycle);

static Class GFMaterialClass(void) {
    static Class cls; static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"MTMaterialView"); });
    return cls;
}
static Class GFBackdropLayerClass(void) {
    static Class cls; static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"CABackdropLayer"); });
    return cls;
}
static Class GFFilterClass(void) {
    static Class cls; static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"CAFilter"); });
    return cls;
}
static Class GFSmallFolderClass(void) {
    static Class cls; static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"SBFolderIconImageView"); });
    return cls;
}
static Class GFAdditionalItemsIndicatorClass(void) {
    static Class cls; static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"SBHLibraryAdditionalItemsIndicatorIconImageView"); });
    return cls;
}
static Class GFLibraryPodClass(void) {
    static Class cls; static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"SBHLibraryCategoryPodBackgroundView"); });
    return cls;
}
static SEL GFTypeSelector(void) {
    static SEL sel; static dispatch_once_t once;
    dispatch_once(&once, ^{ sel = NSSelectorFromString(@"type"); });
    return sel;
}
static SEL GFFilterWithTypeSelector(void) {
    static SEL sel; static dispatch_once_t once;
    dispatch_once(&once, ^{ sel = NSSelectorFromString(@"filterWithType:"); });
    return sel;
}
static SEL GFGroupNameSelector(void) {
    static SEL sel; static dispatch_once_t once;
    dispatch_once(&once, ^{ sel = NSSelectorFromString(@"groupName"); });
    return sel;
}
static SEL GFContinuousCornerRadiusSelector(void) {
    static SEL sel; static dispatch_once_t once;
    dispatch_once(&once, ^{ sel = NSSelectorFromString(@"continuousCornerRadius"); });
    return sel;
}
static SEL GFBackgroundViewSelector(void) {
    static SEL sel; static dispatch_once_t once;
    dispatch_once(&once, ^{ sel = NSSelectorFromString(@"backgroundView"); });
    return sel;
}
static SEL GFSetBackgroundViewSelector(void) {
    static SEL sel; static dispatch_once_t once;
    dispatch_once(&once, ^{ sel = NSSelectorFromString(@"setBackgroundView:"); });
    return sel;
}
static BOOL GFIsSmallFolderView(UIView *view) {
    Class smallCls = GFSmallFolderClass();
    if (!view || !smallCls || ![view isKindOfClass:smallCls]) return NO;
    Class indicatorCls = GFAdditionalItemsIndicatorClass();
    if (indicatorCls && [view isKindOfClass:indicatorCls]) return NO;
    return YES;
}
static BOOL GFIsLibraryView(UIView *view) {
    Class library = GFLibraryPodClass();
    return view && library && [view isKindOfClass:library];
}

// Pure CABackdropLayer background view installed via SBFolderIconImageView's
// native setBackgroundView: API so Home Screen small folders are completely free
// of MTMaterialView's shared groupName merging (1487x567 / 325x701).
@interface GFSmallBackdropView : UIView
@end
@implementation GFSmallBackdropView
+ (Class)layerClass { return GFBackdropLayerClass() ?: CALayer.class; }
@end

@interface GFFolderBinding : NSObject
@property(nonatomic) uint32_t slot;
@property(nonatomic) int token;
@property(nonatomic) uint64_t packed;
@property(nonatomic) BOOL active;
@property(nonatomic) BOOL needsConfigSync;
@property(nonatomic) BOOL backdropIsMaterialRoot;
@property(nonatomic) BOOL suppressVisualStyling;
@property(nonatomic,weak) UIView *owner;
@property(nonatomic,weak) UIView *material;
@property(nonatomic,weak) CALayer *backdrop;
@property(nonatomic,copy) NSString *filterName;
@property(nonatomic,copy) NSString *groupName;
@property(nonatomic,strong) id cachedFilter;
@property(nonatomic,copy) NSArray *originalFilters;
@property(nonatomic,strong) id originalScale;
@property(nonatomic,strong) id originalEnabled;
@property(nonatomic,strong) NSMutableDictionary<NSString *,id> *originalConfiguration;
@property(nonatomic) CGColorRef originalBackgroundColor;
@property(nonatomic,strong) id originalCompositingFilter;
@property(nonatomic) BOOL probe;
@property(nonatomic) BOOL applying;
@end
@interface GFWeakBinding : NSObject
@property(nonatomic,weak) GFFolderBinding *binding;
@end
@implementation GFWeakBinding
@end
static GFFolderBinding *GFAssociatedBinding(id object,const void *key) {
    return ((GFWeakBinding *)objc_getAssociatedObject(object,key)).binding;
}
static void GFSetWeakBinding(id object,const void *key,GFFolderBinding *binding) {
    if (!object) return;
    GFWeakBinding *box = binding ? [GFWeakBinding new] : nil;
    box.binding = binding;
    objc_setAssociatedObject(object,key,box,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static NSArray<NSString *> *GFConfigurationKeys(void) {
    static NSArray<NSString *> *keys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        keys = @[@"scale",@"enabled",@"groupName",@"groupNamespace",
                 @"usesGlobalGroupNamespace",@"layerUsesCoreImageFilters",
                 @"windowServerAware",@"ignoresScreenClip",@"marginWidth",
                 @"zoom",@"allowsInPlaceFiltering",@"reducesCaptureBitDepth",
                 @"zoomEnabled"];
    });
    return keys;
}
static NSMutableDictionary<NSString *,id> *GFCopyConfiguration(CALayer *layer) {
    NSMutableDictionary<NSString *,id> *out = [NSMutableDictionary dictionaryWithCapacity:13];
    for (NSString *key in GFConfigurationKeys()) {
        @try { out[key] = [layer valueForKey:key] ?: NSNull.null; }
        @catch (__unused NSException *exception) {}
    }
    return out;
}
static void GFRestoreConfiguration(CALayer *layer, NSDictionary *configuration) {
    for (NSString *key in configuration) {
        @try { id value=configuration[key]; [layer setValue:value==NSNull.null?nil:value forKey:key]; }
        @catch (__unused NSException *exception) {}
    }
}
@implementation GFFolderBinding
- (void)setOriginalBackgroundColor:(CGColorRef)color {
    if (_originalBackgroundColor == color) return;
    CGColorRelease(_originalBackgroundColor);
    _originalBackgroundColor = color ? CGColorRetain(color) : NULL;
}
- (void)dealloc {
    int token = _token; uint32_t slot = _slot;
    CALayer *layer = _backdrop;
    NSArray *filters = _originalFilters;
    NSDictionary *configuration = _originalConfiguration;
    BOOL restore = _active;
    BOOL restoreStyling = restore && _suppressVisualStyling;
    CGColorRef bgColor = (restoreStyling && _originalBackgroundColor) ? CGColorRetain(_originalBackgroundColor) : NULL;
    id compFilter = restoreStyling ? _originalCompositingFilter : nil;
    CGColorRelease(_originalBackgroundColor);
    _originalBackgroundColor = NULL;
    void (^cleanup)(void) = ^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [CATransaction setCompletionBlock:^{
            dispatch_async(dispatch_get_main_queue(),^{
                GFFolderReleaseSlot(GFUsedSlots, GF_FOLDER_MAX_SLOTS, slot);
            });
        }];
        if (token >= 0) {
            notify_set_state(token,0);
            char name[128];
            snprintf(name,sizeof(name),GF_FOLDER_STATE_SLOT_PREFIX "%u",slot);
            notify_post(name); notify_cancel(token);
        }
        // Do not undo a newer owner's replacement if destruction was deferred.
        if (restore && layer && !GFAssociatedBinding(layer,&GFLayerBindingKey)) {
            @try {
                layer.filters = filters;
                GFRestoreConfiguration(layer,configuration);
                if (restoreStyling) {
                    layer.backgroundColor = bgColor;
                    layer.compositingFilter = compFilter;
                }
            } @catch (__unused NSException *exception) {}
        }
        CGColorRelease(bgColor);
        [CATransaction commit];
    };
    if ([NSThread isMainThread]) cleanup();
    else dispatch_async(dispatch_get_main_queue(),cleanup);
}
@end
static void GFSetIfChanged(CALayer *layer,NSString *key,id value) {
    @try {
        id old=[layer valueForKey:key];
        if ((old==value) || [old isEqual:value]) return;
        [layer setValue:value forKey:key];
    } @catch (__unused NSException *exception) {}
}
static IMP GFOriginalFilters, GFOriginalEnabled, GFOriginalScale;
static IMP GFOriginalIgnoresScreenClip, GFOriginalMarginWidth, GFOriginalZoom, GFOriginalAllowsInPlace;
static IMP GFOriginalGroupName, GFOriginalGroupNamespace, GFOriginalUsesGlobalGroupNamespace;
static IMP GFOriginalBackgroundColor, GFOriginalCompositingFilter;
static void GFApplyVisualStylingSuppression(GFFolderBinding *binding,CALayer *layer) {
    if (!binding || !binding.suppressVisualStyling || !layer) return;
    if (layer.backgroundColor != NULL) {
        if (GFOriginalBackgroundColor)
            ((void(*)(id,SEL,CGColorRef))GFOriginalBackgroundColor)(layer,@selector(setBackgroundColor:),NULL);
        else
            layer.backgroundColor = NULL;
    }
    if (layer.compositingFilter != nil) {
        if (GFOriginalCompositingFilter)
            ((void(*)(id,SEL,id))GFOriginalCompositingFilter)(layer,@selector(setCompositingFilter:),nil);
        else
            layer.compositingFilter = nil;
    }
}
static void GFRestoreVisualStyling(GFFolderBinding *binding,CALayer *layer) {
    if (!binding || !binding.suppressVisualStyling || !layer) return;
    layer.backgroundColor = binding.originalBackgroundColor;
    layer.compositingFilter = binding.originalCompositingFilter;
}
static BOOL GFApply(GFFolderBinding *binding,NSString *name,BOOL probe) {
    CALayer *layer = binding.backdrop;
    if (!layer || binding.applying || !name) return NO;
    // Steady-state fast-path: skip CATransaction and KVC queries when active
    // filter identity, styling suppression, and isolated groupName are intact.
    if (binding.active && !binding.needsConfigSync && binding.probe == probe &&
        binding.cachedFilter && [binding.filterName isEqualToString:name]) {
        NSArray *existingFilters = layer.filters;
        BOOL filterIntact = existingFilters.count == 1 && existingFilters.firstObject == binding.cachedFilter;
        BOOL stylingIntact = !binding.suppressVisualStyling ||
            (layer.backgroundColor == NULL && layer.compositingFilter == nil);
        BOOL groupIntact = YES;
        SEL groupSel = GFGroupNameSelector();
        if ([layer respondsToSelector:groupSel]) {
            id currentGroup = ((id(*)(id,SEL))objc_msgSend)(layer, groupSel);
            groupIntact = [currentGroup isKindOfClass:NSString.class] &&
                [currentGroup isEqualToString:binding.groupName];
        } else {
            @try {
                id currentGroup = [layer valueForKey:@"groupName"];
                groupIntact = [currentGroup isKindOfClass:NSString.class] &&
                    [currentGroup isEqualToString:binding.groupName];
            } @catch (__unused NSException *exception) {}
        }
        if (filterIntact && stylingIntact && groupIntact) return YES;
        if (!groupIntact) binding.needsConfigSync = YES;
    }
    binding.applying = YES;
    BOOL success = NO;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    @try {
        // Never rewrite stable CA properties on every animated layout callback.
        // Repeated KVC assignments invalidate backdrop caches and can flash.
        if (binding.needsConfigSync) {
            GFSetIfChanged(layer,@"enabled",@YES);
            GFSetIfChanged(layer,@"scale",@1);
            // Verified iOS 17.2 CABackdropLayer/MTMaterialLayer properties:
            // keep ignoresScreenClip = NO so QuartzCore hardware-clips offscreen
            // right/bottom display bounds instead of feeding (0,0,0) offscreen black
            // pixels into blur & inward lens refraction (both Home Screen & App Library).
            // Also disable blur margin expansion, material zoom, shared group merging,
            // and in-place filtering.
            GFSetIfChanged(layer,@"ignoresScreenClip",@NO);
            GFSetIfChanged(layer,@"marginWidth",@0);
            GFSetIfChanged(layer,@"zoom",@0);
            GFSetIfChanged(layer,@"allowsInPlaceFiltering",@NO);
            GFSetIfChanged(layer,@"reducesCaptureBitDepth",@NO);
            GFSetIfChanged(layer,@"zoomEnabled",@NO);
            GFSetIfChanged(layer,@"usesGlobalGroupNamespace",@NO);
            GFSetIfChanged(layer,@"layerUsesCoreImageFilters",@NO);
            GFSetIfChanged(layer,@"windowServerAware",@NO);
            GFSetIfChanged(layer,@"groupName",binding.groupName);
            GFSetIfChanged(layer,@"groupNamespace",@"com.ning.glassfolder.glass");
            GFApplyVisualStylingSuppression(binding,layer);
        } else if (binding.suppressVisualStyling) {
            GFApplyVisualStylingSuppression(binding,layer);
        }
        NSArray *filters = layer.filters;
        id current = filters.count == 1 ? filters.firstObject : nil;
        SEL type = GFTypeSelector();
        BOOL matches = binding.probe==probe &&
            ((binding.cachedFilter && current == binding.cachedFilter) ||
             ([current respondsToSelector:type] &&
              [((id(*)(id,SEL))objc_msgSend)(current,type) isEqualToString:name]));
        if (!matches) {
            Class cls = GFFilterClass();
            SEL selector = GFFilterWithTypeSelector();
            id filter = [cls respondsToSelector:selector] ?
                ((id(*)(id,SEL,id))objc_msgSend)(cls,selector,name) : nil;
            if (filter) {
                if (probe) [filter setValue:@0.01 forKey:@"inputRadius"];
                layer.filters = @[filter];
                binding.cachedFilter = filter;
                matches = YES;
            }
        } else if (!binding.cachedFilter && current) {
            binding.cachedFilter = current;
        }
        if (matches) {
            binding.filterName = name;
            binding.probe = probe;
            binding.active = YES;
            binding.needsConfigSync = NO;
            success = YES;
        }
    } @catch (__unused NSException *exception) {}
    @finally { [CATransaction commit]; binding.applying = NO; }
    return success;
}
// Never swizzle CALayer's inherited setter. Add an owned CABackdropLayer entry.
static BOOL GFHasOwnFilters(NSArray *filters) {
    if (filters.count != 1) return NO;
    @try {
        id type=[filters.firstObject valueForKey:@"type"];
        return [type isKindOfClass:NSString.class] && [type hasPrefix:@GF_FOLDER_FILTER_PREFIX];
    } @catch (__unused NSException *exception) { return NO; }
}
static void GFSetFilters(CALayer *layer,SEL command,NSArray *filters) {
    GFFolderBinding *binding = GFAssociatedBinding(layer,&GFLayerBindingKey);
    // Save recipe changes without ever submitting a stock/empty filter between
    // two custom frames. Explicit disable clears ownership before restoring it.
    if (NSThread.isMainThread && binding.active && !binding.applying &&
        binding.backdrop==layer && !GFHasOwnFilters(filters)) {
        binding.originalFilters = filters;
        return;
    }
    ((void(*)(id,SEL,id))GFOriginalFilters)(layer,command,filters);
    if (!binding.active || binding.applying || binding.backdrop != layer) return;
    if (!GFHasOwnFilters(filters)) {
        binding.originalFilters = filters;
        binding.cachedFilter = nil;
    }
    if (GFNativeUpdating(binding.owner)) return;
    // Stay on this native layer even during a hidden/transition transaction.
    if (NSThread.isMainThread) GFApply(binding,binding.filterName,binding.probe);
    else {
        __weak GFFolderBinding *weakBinding=binding;
        dispatch_async(dispatch_get_main_queue(), ^{
            GFFolderBinding *live=weakBinding;
            if (live.active && GFAssociatedBinding(live.backdrop,&GFLayerBindingKey)==live)
                GFApply(live,live.filterName,live.probe);
        });
    }
}
static void GFSetEnabled(CALayer *layer,SEL command,BOOL enabled) {
    GFFolderBinding *binding = GFAssociatedBinding(layer,&GFLayerBindingKey);
    if (binding.active && !binding.applying && binding.backdrop == layer) {
        if (NSThread.isMainThread && !enabled)
            binding.originalConfiguration[@"enabled"] = @(enabled);
        ((void(*)(id,SEL,BOOL))GFOriginalEnabled)(layer,command,YES);
        return;
    }
    ((void(*)(id,SEL,BOOL))GFOriginalEnabled)(layer,command,enabled);
}
static void GFSetScale(CALayer *layer,SEL command,double scale) {
    GFFolderBinding *binding = GFAssociatedBinding(layer,&GFLayerBindingKey);
    if (binding.active && !binding.applying && binding.backdrop == layer) {
        if (NSThread.isMainThread && fabs(scale - 1.0) > 0.0001)
            binding.originalConfiguration[@"scale"] = @(scale);
        ((void(*)(id,SEL,double))GFOriginalScale)(layer,command,1.0);
        return;
    }
    ((void(*)(id,SEL,double))GFOriginalScale)(layer,command,scale);
}
static void GFSetIgnoresScreenClip(CALayer *layer,SEL command,BOOL ignores) {
    GFFolderBinding *binding = GFAssociatedBinding(layer,&GFLayerBindingKey);
    if (binding.active && !binding.applying && binding.backdrop == layer) {
        if (NSThread.isMainThread && ignores)
            binding.originalConfiguration[@"ignoresScreenClip"] = @(ignores);
        ((void(*)(id,SEL,BOOL))GFOriginalIgnoresScreenClip)(layer,command,NO);
        return;
    }
    ((void(*)(id,SEL,BOOL))GFOriginalIgnoresScreenClip)(layer,command,ignores);
}
static void GFSetMarginWidth(CALayer *layer,SEL command,double width) {
    GFFolderBinding *binding = GFAssociatedBinding(layer,&GFLayerBindingKey);
    if (binding.active && !binding.applying && binding.backdrop == layer) {
        if (NSThread.isMainThread && fabs(width) > 0.0001)
            binding.originalConfiguration[@"marginWidth"] = @(width);
        ((void(*)(id,SEL,double))GFOriginalMarginWidth)(layer,command,0.0);
        return;
    }
    ((void(*)(id,SEL,double))GFOriginalMarginWidth)(layer,command,width);
}
static void GFSetZoom(CALayer *layer,SEL command,double zoom) {
    GFFolderBinding *binding = GFAssociatedBinding(layer,&GFLayerBindingKey);
    if (binding.active && !binding.applying && binding.backdrop == layer) {
        if (NSThread.isMainThread && fabs(zoom) > 0.0001)
            binding.originalConfiguration[@"zoom"] = @(zoom);
        ((void(*)(id,SEL,double))GFOriginalZoom)(layer,command,0.0);
        return;
    }
    ((void(*)(id,SEL,double))GFOriginalZoom)(layer,command,zoom);
}
static void GFSetAllowsInPlace(CALayer *layer,SEL command,BOOL allows) {
    GFFolderBinding *binding = GFAssociatedBinding(layer,&GFLayerBindingKey);
    if (binding.active && !binding.applying && binding.backdrop == layer) {
        if (NSThread.isMainThread && allows)
            binding.originalConfiguration[@"allowsInPlaceFiltering"] = @(allows);
        ((void(*)(id,SEL,BOOL))GFOriginalAllowsInPlace)(layer,command,NO);
        return;
    }
    ((void(*)(id,SEL,BOOL))GFOriginalAllowsInPlace)(layer,command,allows);
}
static void GFSetGroupName(CALayer *layer,SEL command,NSString *groupName) {
    GFFolderBinding *binding = GFAssociatedBinding(layer,&GFLayerBindingKey);
    if (binding.active && !binding.applying && binding.backdrop == layer && binding.groupName) {
        if (NSThread.isMainThread && (!groupName || ![groupName isEqualToString:binding.groupName]))
            binding.originalConfiguration[@"groupName"] = groupName ? [groupName copy] : NSNull.null;
        ((void(*)(id,SEL,id))GFOriginalGroupName)(layer,command,binding.groupName);
        return;
    }
    ((void(*)(id,SEL,id))GFOriginalGroupName)(layer,command,groupName);
}
static void GFSetGroupNamespace(CALayer *layer,SEL command,NSString *ns) {
    GFFolderBinding *binding = GFAssociatedBinding(layer,&GFLayerBindingKey);
    if (binding.active && !binding.applying && binding.backdrop == layer) {
        if (NSThread.isMainThread && (!ns || ![ns isEqualToString:@"com.ning.glassfolder.glass"]))
            binding.originalConfiguration[@"groupNamespace"] = ns ? [ns copy] : NSNull.null;
        ((void(*)(id,SEL,id))GFOriginalGroupNamespace)(layer,command,@"com.ning.glassfolder.glass");
        return;
    }
    ((void(*)(id,SEL,id))GFOriginalGroupNamespace)(layer,command,ns);
}
static void GFSetUsesGlobalGroupNamespace(CALayer *layer,SEL command,BOOL usesGlobal) {
    GFFolderBinding *binding = GFAssociatedBinding(layer,&GFLayerBindingKey);
    if (binding.active && !binding.applying && binding.backdrop == layer) {
        if (NSThread.isMainThread && usesGlobal)
            binding.originalConfiguration[@"usesGlobalGroupNamespace"] = @(usesGlobal);
        ((void(*)(id,SEL,BOOL))GFOriginalUsesGlobalGroupNamespace)(layer,command,NO);
        return;
    }
    ((void(*)(id,SEL,BOOL))GFOriginalUsesGlobalGroupNamespace)(layer,command,usesGlobal);
}
static void GFSetBackgroundColor(CALayer *layer,SEL command,CGColorRef color) {
    GFFolderBinding *binding = GFAssociatedBinding(layer,&GFLayerBindingKey);
    if (binding.active && !binding.applying && binding.backdrop == layer && binding.suppressVisualStyling) {
        if (NSThread.isMainThread) binding.originalBackgroundColor = color;
        ((void(*)(id,SEL,CGColorRef))GFOriginalBackgroundColor)(layer,command,NULL);
        return;
    }
    ((void(*)(id,SEL,CGColorRef))GFOriginalBackgroundColor)(layer,command,color);
}
static void GFSetCompositingFilter(CALayer *layer,SEL command,id filter) {
    GFFolderBinding *binding = GFAssociatedBinding(layer,&GFLayerBindingKey);
    if (binding.active && !binding.applying && binding.backdrop == layer && binding.suppressVisualStyling) {
        if (NSThread.isMainThread) binding.originalCompositingFilter = filter;
        ((void(*)(id,SEL,id))GFOriginalCompositingFilter)(layer,command,nil);
        return;
    }
    ((void(*)(id,SEL,id))GFOriginalCompositingFilter)(layer,command,filter);
}
static void GFInstallLayerSetter(Class cls,SEL selector,const char *acceptedTypes,IMP replacement,IMP *originalOut) {
    Method method = class_getInstanceMethod(cls,selector);
    if (!cls || cls == CALayer.class || !method || method_getNumberOfArguments(method) != 3) return;
    char type[32]; method_getReturnType(method,type,sizeof(type));
    if (strcmp(type,"v")) return;
    method_getArgumentType(method,2,type,sizeof(type));
    if (!strchr(acceptedTypes,type[0])) return;
    class_addMethod(cls,selector,method_getImplementation(method),method_getTypeEncoding(method));
    unsigned count = 0; Method *owned = class_copyMethodList(cls,&count); Method local = NULL;
    for (unsigned i=0;i<count;++i) if (method_getName(owned[i]) == selector) local = owned[i];
    free(owned);
    if (!local) return;
    *originalOut = method_setImplementation(local,replacement);
}
static void GFInstallLayerHook(void) {
    static BOOL installed = NO;
    if (installed) return;
    Class cls = GFBackdropLayerClass();
    if (!cls || cls == CALayer.class) return;
    SEL filtersSel = @selector(setFilters:);
    Method method = class_getInstanceMethod(cls,filtersSel);
    if (!method || method_getNumberOfArguments(method) != 3) return;
    char type[32]; method_getReturnType(method,type,sizeof(type));
    if (strcmp(type,"v")) return;
    method_getArgumentType(method,2,type,sizeof(type)); if (type[0] != '@') return;
    class_addMethod(cls,filtersSel,method_getImplementation(method),method_getTypeEncoding(method));
    unsigned count = 0; Method *owned = class_copyMethodList(cls,&count); Method local = NULL;
    for (unsigned i=0;i<count;++i) if (method_getName(owned[i]) == filtersSel) local = owned[i];
    free(owned);
    if (!local) return;
    GFOriginalFilters = method_setImplementation(local,(IMP)GFSetFilters);
    GFInstallLayerSetter(cls,@selector(setEnabled:),"Bc",(IMP)GFSetEnabled,&GFOriginalEnabled);
    GFInstallLayerSetter(cls,@selector(setScale:),"d",(IMP)GFSetScale,&GFOriginalScale);
    GFInstallLayerSetter(cls,NSSelectorFromString(@"setIgnoresScreenClip:"),"Bc",(IMP)GFSetIgnoresScreenClip,&GFOriginalIgnoresScreenClip);
    GFInstallLayerSetter(cls,NSSelectorFromString(@"setMarginWidth:"),"d",(IMP)GFSetMarginWidth,&GFOriginalMarginWidth);
    GFInstallLayerSetter(cls,NSSelectorFromString(@"setZoom:"),"d",(IMP)GFSetZoom,&GFOriginalZoom);
    GFInstallLayerSetter(cls,NSSelectorFromString(@"setAllowsInPlaceFiltering:"),"Bc",(IMP)GFSetAllowsInPlace,&GFOriginalAllowsInPlace);
    GFInstallLayerSetter(cls,NSSelectorFromString(@"setGroupName:"),"@",(IMP)GFSetGroupName,&GFOriginalGroupName);
    GFInstallLayerSetter(cls,NSSelectorFromString(@"setGroupNamespace:"),"@",(IMP)GFSetGroupNamespace,&GFOriginalGroupNamespace);
    GFInstallLayerSetter(cls,NSSelectorFromString(@"setUsesGlobalGroupNamespace:"),"Bc",(IMP)GFSetUsesGlobalGroupNamespace,&GFOriginalUsesGlobalGroupNamespace);
    GFInstallLayerSetter(cls,@selector(setBackgroundColor:),"^",(IMP)GFSetBackgroundColor,&GFOriginalBackgroundColor);
    GFInstallLayerSetter(cls,@selector(setCompositingFilter:),"@",(IMP)GFSetCompositingFilter,&GFOriginalCompositingFilter);
    installed = YES;
}

// Separate from render ownership: transient absence retains the native layer
// replacement and only queues bounded work until a real lifecycle event arrives.
@interface GFFolderLifecycle : NSObject
@property(nonatomic,weak) UIView *owner;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) NSUInteger attempts;
@property(nonatomic) CFTimeInterval deadline;
@property(nonatomic) BOOL pending;
@property(nonatomic) BOOL scheduled;
@property(nonatomic) BOOL refreshing;
@property(nonatomic) BOOL tracked;
@property(nonatomic) uint32_t diagnosticReasons;
@property(nonatomic) NSUInteger nativeDepth;
@property(nonatomic,strong) GFFolderBinding *previousBinding;
@property(nonatomic) NSUInteger previousGeneration;
@property(nonatomic,weak) CALayer *shadowHost;
@property(nonatomic,strong) CALayer *shadowBaseline;
@property(nonatomic) CGRect shadowRect;
@property(nonatomic) CGFloat shadowCorner;
@property(nonatomic,strong) GFSmallBackdropView *ownedSmallBackdropView;
@property(nonatomic) CGFloat savedSmallCornerRadius;
@end
@implementation GFFolderLifecycle
@end
static GFFolderLifecycle *GFLifecycle(UIView *view) {
    GFFolderLifecycle *state = objc_getAssociatedObject(view,&GFLifecycleKey);
    if (!state) {
        state = [GFFolderLifecycle new]; state.owner = view;
        objc_setAssociatedObject(view,&GFLifecycleKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}
static BOOL GFNativeUpdating(UIView *owner) {
    return owner && ((GFFolderLifecycle *)objc_getAssociatedObject(owner,&GFLifecycleKey)).nativeDepth>0;
}
static void GFCancelRetry(GFFolderLifecycle *state) {
    if (!state.pending && !state.scheduled) return;
    ++state.generation; state.pending = NO; state.scheduled = NO;
    state.attempts = 0; state.deadline = 0;
}
static void GFQueueRetry(GFFolderLifecycle *state) {
    if (state.scheduled || !state.pending || state.attempts >= 16 ||
        CACurrentMediaTime() >= state.deadline) return;
    state.scheduled = YES;
    NSUInteger generation = state.generation;
    __weak GFFolderLifecycle *weakState = state;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,125 * NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        GFFolderLifecycle *live = weakState;
        UIView *owner = live.owner;
        if (!owner || !live.pending || live.generation != generation ||
            objc_getAssociatedObject(owner,&GFLifecycleKey) != live) return;
        live.scheduled = NO;
        if (live.attempts >= 16 || CACurrentMediaTime() > live.deadline) return;
        ++live.attempts;
        GFRefresh(owner);
    });
}
static void GFQueuePreviousRetirement(GFFolderLifecycle *state,GFFolderBinding *binding) {
    if (!state || !binding) return;
    NSUInteger generation=++state.previousGeneration;
    __weak GFFolderLifecycle *weakState=state;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        GFFolderLifecycle *live=weakState;
        if (live && live.previousGeneration==generation && live.previousBinding==binding) {
            GFRestore(binding);
            live.previousBinding=nil;
        }
    });
}
static void GFDefer(UIView *view,GFFolderLifecycle *state) {
    // Transient absence never relinquishes an existing native-layer replacement.
    if (!view.window) return;
    if (!state.pending) {
        state.pending = YES; state.attempts = 0;
        state.deadline = CACurrentMediaTime() + 2.0;
    }
    GFQueueRetry(state);
}

static NSHashTable<UIView *> *GFSeen(void) {
    static NSHashTable *seen;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ seen = [NSHashTable weakObjectsHashTable]; });
    return seen;
}
static BOOL GFPreferencesLoaded = NO;
static BOOL GFEnabledCache = YES;
static BOOL GFEnabled(void) {
    if (!GFPreferencesLoaded) {
        CFPropertyListRef v = CFPreferencesCopyAppValue(CFSTR("Enabled"), CFSTR(GF_FOLDER_PREFS_DOMAIN));
        GFEnabledCache = !v || CFGetTypeID(v) != CFBooleanGetTypeID() || CFBooleanGetValue((CFBooleanRef)v);
        if (v) CFRelease(v);
        GFPreferencesLoaded = YES;
    }
    return GFEnabledCache;
}
static uint64_t GFReadyState(void) {
    static int token = -1;
    static BOOL cached = NO;
    static uint64_t previous = 0;
    if (token < 0 && notify_register_check(GF_FOLDER_BACKBOARD_READY_STATE,&token) != NOTIFY_STATUS_OK) return 0;
    int changed = 0;
    if (cached && previous && notify_check(token,&changed) == NOTIFY_STATUS_OK && !changed) return previous;
    uint64_t state = 0;
    cached = notify_get_state(token,&state) == NOTIFY_STATUS_OK;
    previous = cached ? state : 0;
    return previous;
}
static UIView *GFMaterial(UIView *view) {
    Class material = GFMaterialClass();
    if (!material) return nil;
    // Deliberately no recursive search: do not capture minigrids, scroll content,
    // or the full-screen SBFolderControllerBackgroundView material.
    UIView *found = nil;
    for (UIView *child in view.subviews) {
        if ([child isKindOfClass:material]) {
            if (found) return nil; // ambiguous hierarchy: retain native material
            found = child;
        }
    }
    return found;
}
static CGFloat GFNativeRadius(UIView *target, UIView *material) {
    CGFloat radius = material.layer.cornerRadius;
    if (radius <= 0 && material.layer.mask && material.layer.mask.cornerRadius > 0)
        radius = material.layer.mask.cornerRadius;
    // Scale ancestor radius into the material's coordinate space. Only accept
    // ancestors whose rect matches the material, never a full-screen scrim.
    for (UIView *v = target; v && v != target.superview.superview; v = v.superview) {
        if (v.layer.cornerRadius <= 0 || !v.clipsToBounds) continue;
        CGRect r = [v convertRect:v.bounds toView:material];
        if (fabs(r.origin.x) <= 1 && fabs(r.origin.y) <= 1 &&
            fabs(r.size.width-material.bounds.size.width) <= 1 &&
            fabs(r.size.height-material.bounds.size.height) <= 1) {
            CGFloat scale = v.bounds.size.width > 0 ? r.size.width/v.bounds.size.width : 1;
            radius = MAX(radius,v.layer.cornerRadius*scale);
        }
    }
    return MIN(radius, MIN(material.bounds.size.width,material.bounds.size.height)*0.5);
}
static CALayer *GFNativeBackdrop(UIView *material) {
    Class backdrop = GFBackdropLayerClass();
    if (!material || !backdrop) return nil;
    CALayer *__unsafe_unretained queue[64]; unsigned depths[64];
    unsigned head=0,tail=1; queue[0]=material.layer; depths[0]=0;
    CALayer *found=nil;
    while (head<tail) {
        CALayer *layer=queue[head]; unsigned depth=depths[head++];
        if ([layer isKindOfClass:backdrop]) {
            if (found) return nil;
            found=layer; continue; // never search inside a renderable backdrop
        }
        NSArray<CALayer *> *children=layer.sublayers;
        if (depth>=6 && children.count) return nil;
        for (CALayer *child in children) {
            if (tail>=64) return nil;
            queue[tail]=child; depths[tail++]=depth+1;
        }
    }
    return found;
}
static BOOL GFSmallFolderSupportsBackgroundView(Class cls) {
    static Class cachedCls = Nil;
    static BOOL cachedSupported = NO;
    if (cls == cachedCls) return cachedSupported;
    SEL bgGet = GFBackgroundViewSelector();
    SEL bgSet = GFSetBackgroundViewSelector();
    Method getM = class_getInstanceMethod(cls, bgGet);
    Method setM = class_getInstanceMethod(cls, bgSet);
    BOOL ok = NO;
    if (getM && setM && GFSignature(setM, 3) && method_getNumberOfArguments(getM) == 2) {
        char rtype[32]; method_getReturnType(getM, rtype, sizeof(rtype));
        ok = (rtype[0] == '@');
    }
    cachedCls = cls;
    cachedSupported = ok;
    return ok;
}
static CGFloat GFSmallFolderRadius(UIView *view, UIView *material, GFFolderLifecycle *lifecycle) {
    CGFloat radius = 0;
    if (material) radius = GFNativeRadius(view, material);
    if (radius <= 0 && view) {
        static Class cachedRadCls = Nil;
        static BOOL cachedRadDouble = NO;
        SEL radSel = GFContinuousCornerRadiusSelector();
        if (view.class != cachedRadCls) {
            Method m = class_getInstanceMethod(view.class, radSel);
            BOOL ok = NO;
            if (m && method_getNumberOfArguments(m) == 2) {
                char rtype[32]; method_getReturnType(m, rtype, sizeof(rtype));
                ok = (rtype[0] == 'd');
            }
            cachedRadCls = view.class;
            cachedRadDouble = ok;
        }
        if (cachedRadDouble) {
            double r = ((double(*)(id,SEL))objc_msgSend)(view, radSel);
            if (isfinite(r) && r > 0) radius = (CGFloat)r;
        }
    }
    if (radius <= 0 && lifecycle && lifecycle.savedSmallCornerRadius > 0)
        radius = lifecycle.savedSmallCornerRadius;
    if (radius > 0 && lifecycle) lifecycle.savedSmallCornerRadius = radius;
    return radius;
}
static UIView *GFEnsureSmallFolderBackdrop(UIView *view, GFFolderLifecycle *lifecycle) {
    if (!GFIsSmallFolderView(view) || !lifecycle) return nil;
    if (!GFSmallFolderSupportsBackgroundView(view.class))
        return GFMaterial(view);
    SEL bgGet = GFBackgroundViewSelector();
    SEL bgSet = GFSetBackgroundViewSelector();
    UIView *currentBg = ((id(*)(id,SEL))objc_msgSend)(view, bgGet);
    if ([currentBg isKindOfClass:GFSmallBackdropView.class]) {
        CGFloat r = (lifecycle.savedSmallCornerRadius > 0 && currentBg == lifecycle.ownedSmallBackdropView)
            ? lifecycle.savedSmallCornerRadius
            : GFSmallFolderRadius(view, nil, lifecycle);
        if (r > 0 && fabs(currentBg.layer.cornerRadius - r) > 0.01) currentBg.layer.cornerRadius = r;
        if (!currentBg.layer.masksToBounds) currentBg.layer.masksToBounds = YES;
        if (currentBg.layer.cornerCurve != kCACornerCurveContinuous &&
            ![currentBg.layer.cornerCurve isEqualToString:kCACornerCurveContinuous])
            currentBg.layer.cornerCurve = kCACornerCurveContinuous;
        if (CGRectIsEmpty(currentBg.bounds) && !CGRectIsEmpty(view.bounds)) {
#ifndef GF_FRONTEND_TEST
            currentBg.frame = view.bounds;
#else
            currentBg.bounds = view.bounds;
            currentBg.layer.bounds = view.bounds;
#endif
        }
        return currentBg;
    }
    Class matCls = GFMaterialClass();
    if (!matCls || !currentBg || ![currentBg isKindOfClass:matCls]) {
        // Not a standard MTMaterialView folder background (e.g. Reduce Transparency
        // solid view or indicator without background): leave untouched.
        return nil;
    }
    CGFloat nativeRadius = GFSmallFolderRadius(view, currentBg, lifecycle);
    GFSmallBackdropView *pure = lifecycle.ownedSmallBackdropView;
    if (!pure) {
        pure = [GFSmallBackdropView new];
#ifndef GF_FRONTEND_TEST
        pure.userInteractionEnabled = NO;
        pure.opaque = NO;
        pure.backgroundColor = nil;
        pure.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
#endif
        pure.clipsToBounds = YES;
        pure.layer.masksToBounds = YES;
        pure.layer.cornerCurve = kCACornerCurveContinuous;
        lifecycle.ownedSmallBackdropView = pure;
    }
    CGRect targetBounds = !CGRectIsEmpty(currentBg.bounds) ? currentBg.bounds : view.bounds;
    if (!CGRectIsEmpty(targetBounds)) {
#ifndef GF_FRONTEND_TEST
        pure.frame = targetBounds;
#else
        pure.bounds = targetBounds;
        pure.layer.bounds = targetBounds;
#endif
    }
    if (nativeRadius > 0) pure.layer.cornerRadius = nativeRadius;
    ++lifecycle.nativeDepth;
    @try { ((void(*)(id,SEL,id))objc_msgSend)(view, bgSet, pure); }
    @finally { --lifecycle.nativeDepth; }
    UIView *after = ((id(*)(id,SEL))objc_msgSend)(view, bgGet);
    if (after == pure) {
        if (nativeRadius > 0 && fabs(pure.layer.cornerRadius - nativeRadius) > 0.01)
            pure.layer.cornerRadius = nativeRadius;
        if (!pure.layer.masksToBounds) pure.layer.masksToBounds = YES;
        if (pure.layer.cornerCurve != kCACornerCurveContinuous &&
            ![pure.layer.cornerCurve isEqualToString:kCACornerCurveContinuous])
            pure.layer.cornerCurve = kCACornerCurveContinuous;
        if (CGRectIsEmpty(pure.layer.bounds) && !CGRectIsEmpty(targetBounds)) {
#ifndef GF_FRONTEND_TEST
            pure.frame = targetBounds;
#else
            pure.bounds = targetBounds;
            pure.layer.bounds = targetBounds;
#endif
        }
        return pure;
    }
    return GFMaterial(view);
}
static void GFRestoreSmallFolderBackdrop(UIView *view, GFFolderLifecycle *lifecycle) {
    if (!view || !lifecycle || !lifecycle.ownedSmallBackdropView) return;
    if (!GFSmallFolderSupportsBackgroundView(view.class)) {
        lifecycle.ownedSmallBackdropView = nil;
        return;
    }
    SEL bgGet = GFBackgroundViewSelector();
    SEL bgSet = GFSetBackgroundViewSelector();
    UIView *currentBg = ((id(*)(id,SEL))objc_msgSend)(view, bgGet);
    if (currentBg == lifecycle.ownedSmallBackdropView) {
        ++lifecycle.nativeDepth;
        @try { ((void(*)(id,SEL,id))objc_msgSend)(view, bgSet, nil); }
        @finally { --lifecycle.nativeDepth; }
    }
    lifecycle.ownedSmallBackdropView = nil;
}
// Desktop small folders use SBFolderIconImageView's native setBackgroundView:
// with a pure CABackdropLayer view (free of MTMaterialView group merging).
// Expanded folders keep strict direct-MTMaterialView selection. App Library
// owns a dedicated background view upgraded via +layerClass.
static UIView *GFBackdropHost(UIView *view,GFFolderLifecycle *state) {
    if (GFIsLibraryView(view)) return view;
    if (GFIsSmallFolderView(view)) return GFEnsureSmallFolderBackdrop(view, state);
    return GFMaterial(view);
}
// The native host casts the external shadow. A backdrop filter is clipped by
// its own native mask and cannot synthesize pixels outside that mask. This does
// not mount another view/layer or interfere with the native material/animations.
static void GFRestoreNativeShadow(GFFolderLifecycle *state) {
    CALayer *host=state.shadowHost,*saved=state.shadowBaseline;
    if (host && saved) {
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        host.shadowColor=saved.shadowColor; host.shadowOpacity=saved.shadowOpacity;
        host.shadowRadius=saved.shadowRadius; host.shadowOffset=saved.shadowOffset;
        host.shadowPath=saved.shadowPath;
        [CATransaction commit];
    }
    state.shadowHost=nil; state.shadowBaseline=nil;
}
static CALayer *GFShadowHostLayer(UIView *view,UIView *material,CGRect *outRect) {
    CALayer *host=view.layer;
    CGRect rect = (view == material) ? material.bounds : [material convertRect:material.bounds toView:view];
    // App Library pods clip their own layer (`masksToBounds = YES`); host the outer
    // shadow on the unclipped pod container view when bounds match tightly.
    if (view == material && (view.clipsToBounds || view.layer.masksToBounds)) {
        UIView *container = view.superview;
        if (container && !container.clipsToBounds && !container.layer.masksToBounds &&
            fabs(container.bounds.size.width - view.bounds.size.width) <= 2.0 &&
            fabs(container.bounds.size.height - view.bounds.size.height) <= 2.0) {
            host = container.layer;
            rect = [material convertRect:material.bounds toView:container];
        }
    }
    if (outRect) *outRect = rect;
    return host;
}
static void GFUpdateNativeShadow(UIView *view,UIView *material,CGFloat radius,GFFolderLifecycle *state) {
    CGRect rect = CGRectZero;
    CALayer *host = GFShadowHostLayer(view,material,&rect);
    if (!host || CGRectIsEmpty(rect) || !isfinite(rect.origin.x) || !isfinite(rect.origin.y)) return;
    static CGColorRef black;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
        const CGFloat components[]={0,0,0,1};
        black=CGColorCreate(space,components);
        CGColorSpaceRelease(space);
    });
    if (state.shadowHost==host &&
        CGRectEqualToRect(state.shadowRect,rect) &&
        fabs(state.shadowCorner-radius)<0.0001 &&
        host.shadowOpacity==0.0156f &&
        fabs(host.shadowRadius-2.8)<=0.0001 &&
        fabs(host.shadowOffset.width)<=0.0001 &&
        fabs(host.shadowOffset.height-8.03)<=0.0001 &&
        host.shadowColor && (host.shadowColor==black || CGColorEqualToColor(host.shadowColor,black)) &&
        host.shadowPath!=NULL) {
        return;
    }
    if (state.shadowHost!=host) {
        GFRestoreNativeShadow(state);
        CALayer *saved=[CALayer layer]; // detached property snapshot, never inserted
        saved.shadowColor=host.shadowColor; saved.shadowOpacity=host.shadowOpacity;
        saved.shadowRadius=host.shadowRadius; saved.shadowOffset=host.shadowOffset;
        saved.shadowPath=host.shadowPath;
        state.shadowHost=host; state.shadowBaseline=saved;
        state.shadowRect=CGRectNull;
    }
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    if (host.shadowOpacity!=0.0156f) host.shadowOpacity=0.0156f;
    if (fabs(host.shadowRadius-2.8)>0.0001) host.shadowRadius=2.8;
    if (fabs(host.shadowOffset.width)>0.0001 || fabs(host.shadowOffset.height-8.03)>0.0001)
        host.shadowOffset=CGSizeMake(0,8.03);
    if (!host.shadowColor || !CGColorEqualToColor(host.shadowColor,black)) host.shadowColor=black;
    if (!CGRectEqualToRect(state.shadowRect,rect) || state.shadowCorner!=radius || !host.shadowPath) {
        CGPathRef path=CGPathCreateWithRoundedRect(rect,radius,radius,NULL);
        host.shadowPath=path; CGPathRelease(path);
        state.shadowRect=rect; state.shadowCorner=radius;
    }
    [CATransaction commit];
}
static void GFFrontendDiagnostic(UIView *view,UIView *host,GFFolderLifecycle *state,NSString *reason,unsigned code) {
    if (code>=32 || (state.diagnosticReasons&(1u<<code))) return;
    static unsigned desktopCount=0, libraryCount=0;
    BOOL isLibrary = GFIsLibraryView(view);
    unsigned &bucket = isLibrary ? libraryCount : desktopCount;
    unsigned limit = isLibrary ? 12 : 20;
    if (bucket>=limit) return;
    state.diagnosticReasons|=1u<<code; ++bucket;
    NSMutableArray *children=[NSMutableArray array],*layers=[NSMutableArray array];
    for (UIView *child in view.subviews) {
        if (children.count==16) break;
        [children addObject:NSStringFromClass(child.class)];
    }
    CALayer *root=host.layer ?: view.layer;
    [layers addObject:NSStringFromClass(root.class) ?: @"nil"];
    for (CALayer *child in root.sublayers) {
        if (layers.count==16) break;
        [layers addObject:NSStringFromClass(child.class)];
    }
    NSDictionary *event=@{@"reason":reason,@"ownerClass":NSStringFromClass(view.class),
        @"isLibrary":@(isLibrary),
        @"hostClass":host?NSStringFromClass(host.class):@"nil",@"directSubviews":children,
        @"layerClasses":layers,@"cornerRadius":@(root.cornerRadius),
        @"masksToBounds":@(root.masksToBounds),
        @"hasBackgroundColor":@(root.backgroundColor != NULL),
        @"time":@([NSDate date].timeIntervalSince1970)};
    static dispatch_queue_t queue; static dispatch_once_t once;
    dispatch_once(&once,^{queue=dispatch_queue_create("com.ning.glassfolder.frontend-diagnostic",DISPATCH_QUEUE_SERIAL);});
    dispatch_async(queue,^{
        static NSMutableArray *events; if (!events) events=[NSMutableArray array];
        [events addObject:event];
        NSData *data=[NSJSONSerialization dataWithJSONObject:@{@"version":@"0.1.18",@"events":events} options:0 error:nil];
        [data writeToFile:@"/var/mobile/Library/Accessibility/gf-frontend-state.json" options:NSDataWritingAtomic error:nil];
    });
}
static void GFRestore(GFFolderBinding *binding) {
    if (!binding) return;
    CALayer *layer=binding.backdrop;
    BOOL owns=GFAssociatedBinding(layer,&GFLayerBindingKey)==binding;
    binding.applying=YES;
    if (owns) {
        GFSetWeakBinding(layer,&GFLayerBindingKey,nil);
        if (binding.active) {
            [CATransaction begin]; [CATransaction setDisableActions:YES];
            @try {
                layer.filters=binding.originalFilters;
                GFRestoreConfiguration(layer,binding.originalConfiguration);
                GFRestoreVisualStyling(binding,layer);
            } @catch (__unused NSException *exception) {}
            [CATransaction commit];
        }
    }
    if (GFAssociatedBinding(binding.material,&GFMaterialBindingKey)==binding)
        GFSetWeakBinding(binding.material,&GFMaterialBindingKey,nil);
    binding.active=NO; binding.cachedFilter=nil; binding.applying=NO;
    if (binding.packed && binding.token>=0) {
        notify_set_state(binding.token,0);
        char name[128]; snprintf(name,sizeof(name),GF_FOLDER_STATE_SLOT_PREFIX "%u",binding.slot);
        notify_post(name);
    }
    binding.packed=0;
    UIView *owner=binding.owner;
    if (owner && objc_getAssociatedObject(owner,&GFBindingKey)==binding)
        objc_setAssociatedObject(owner,&GFBindingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void GFRefresh(UIView *view) {
    if (![NSThread isMainThread] || !view) return;
    GFFolderLifecycle *state = GFLifecycle(view);
    if (state.refreshing || state.nativeDepth) return;
    state.refreshing = YES;
    @try { GFRefreshBody(view,state); }
    @finally { state.refreshing = NO; }
}
static void GFRefreshBody(UIView *view,GFFolderLifecycle *lifecycle) {
    if (!lifecycle.tracked) {
        [GFSeen() addObject:view];
        lifecycle.tracked = YES;
    }
    GFFolderBinding *binding=objc_getAssociatedObject(view,&GFBindingKey);
    if (!GFEnabled()) {
        GFCancelRetry(lifecycle);
        GFRestoreNativeShadow(lifecycle);
        GFRestore(binding);
        GFRestore(lifecycle.previousBinding);
        lifecycle.previousBinding=nil;
        ++lifecycle.previousGeneration;
        GFRestoreSmallFolderBackdrop(view, lifecycle);
        return;
    }
    uint64_t ready=GFReadyState();
    // Readiness is only an admission check. A temporary notify read failure
    // cannot undo a replacement which was already successfully installed.
    if (ready!=GF_FOLDER_READY_IDENTITY_HOOKED && ready!=GF_FOLDER_READY_PROBE_FALLBACK) {
        if (!binding.active) GFDefer(view,lifecycle);
        return;
    }
    if (!view.window) {
        if (binding.active) GFApply(binding,binding.filterName,binding.probe);
        return; // keep the same native layer throughout window transitions
    }
    UIView *material=GFBackdropHost(view,lifecycle);
    if (!material || CGRectIsEmpty(material.bounds)) {
        GFFrontendDiagnostic(view,material,lifecycle,@"host-absent-or-empty",0);
        GFDefer(view,lifecycle); return;
    }
    CALayer *layer = nil;
    if (binding && binding.material == material && binding.backdrop) {
        if (binding.backdropIsMaterialRoot && material.layer == binding.backdrop) {
            layer = binding.backdrop;
        } else if (!binding.backdropIsMaterialRoot) {
            NSArray<CALayer *> *sublayers = material.layer.sublayers;
            if (sublayers.count == 1 && sublayers.firstObject == binding.backdrop &&
                [binding.backdrop isKindOfClass:GFBackdropLayerClass()]) {
                layer = binding.backdrop;
            }
        }
    }
    if (!layer) layer = GFNativeBackdrop(material);
    if (!layer || CGRectIsEmpty(layer.bounds)) {
        GFFrontendDiagnostic(view,material,lifecycle,@"backdrop-absent-ambiguous-or-empty",1);
        GFDefer(view,lifecycle); return;
    }
    GFFolderBinding *ownerOfLayer=GFAssociatedBinding(layer,&GFLayerBindingKey);
    if (ownerOfLayer && ownerOfLayer.owner!=view) {
        GFFrontendDiagnostic(view,material,lifecycle,@"backdrop-owned-by-another-target",2);
        GFDefer(view,lifecycle); return;
    }
    if (binding && (binding.material!=material || binding.backdrop!=layer)) {
        // Keep the outgoing filter through the transition; retire it once the
        // new native layer is active, or after a bounded two-second grace.
        if (lifecycle.previousBinding && lifecycle.previousBinding!=binding)
            GFRestore(lifecycle.previousBinding);
        lifecycle.previousBinding=binding;
        GFQueuePreviousRetirement(lifecycle,binding);
        binding=nil;
    }
    if (!binding) {
        GFFolderBinding *existing=GFAssociatedBinding(layer,&GFLayerBindingKey);
        if (existing.active && existing.owner==view) {
            if (lifecycle.previousBinding==existing) {
                lifecycle.previousBinding=nil;
                ++lifecycle.previousGeneration;
            }
            binding=existing;
            objc_setAssociatedObject(view,&GFBindingKey,binding,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    CGFloat radius=layer.cornerRadius;
    if (radius<=0) radius=GFNativeRadius(view,material);
    // The original native mask remains in place; zero is valid for a square
    // source and must not force a guessed radius or detach an existing binding.
    if (!isfinite(radius) || radius<0) { GFDefer(view,lifecycle); return; }
    const CGSize size=layer.bounds.size;
    CGFloat width=size.width,height=size.height;
    radius=MIN(radius,MIN(width,height)*0.5);
    if (!binding) {
        int slot=GFFolderAcquireSlot(GFUsedSlots,GF_FOLDER_MAX_SLOTS);
        if (slot<0) return;
        binding=[GFFolderBinding new]; binding.slot=(uint32_t)slot; binding.token=-1;
        char name[128]; snprintf(name,sizeof(name),GF_FOLDER_STATE_SLOT_PREFIX "%u",binding.slot);
        int token=-1;
        if (notify_register_check(name,&token)!=NOTIFY_STATUS_OK) {
            // A failed admission must not consume an unbounded slot.
            binding.token=-1;
            GFFolderReleaseSlot(GFUsedSlots, GF_FOLDER_MAX_SLOTS, (uint32_t)slot);
            return;
        }
        binding.token=token; binding.owner=view; binding.material=material; binding.backdrop=layer;
        binding.backdropIsMaterialRoot=(material.layer==layer);
        binding.suppressVisualStyling=GFIsLibraryView(view);
        binding.filterName=[NSString stringWithFormat:@GF_FOLDER_FILTER_PREFIX "%u.light.v0",binding.slot];
        binding.groupName=[NSString stringWithFormat:@"com.ning.glassfolder.p%d.slot%u",getpid(),binding.slot];
        binding.needsConfigSync=YES;
        binding.originalFilters = layer.filters;
        binding.originalConfiguration=GFCopyConfiguration(layer);
        if (binding.suppressVisualStyling) {
            binding.originalBackgroundColor = layer.backgroundColor;
            binding.originalCompositingFilter = layer.compositingFilter;
        }
        objc_setAssociatedObject(view,&GFBindingKey,binding,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        GFSetWeakBinding(material,&GFMaterialBindingKey,binding);
        GFSetWeakBinding(layer,&GFLayerBindingKey,binding);
    }
    BOOL dark=view.traitCollection.userInterfaceStyle==UIUserInterfaceStyleDark;
    uint64_t packed=GFFolderPackGeometryState(width,height,radius,view.window.screen.scale,dark,false);
    if (!packed) { GFDefer(view,lifecycle); return; }
    if (packed!=binding.packed) {
        if (notify_set_state(binding.token,packed)!=NOTIFY_STATUS_OK) { GFDefer(view,lifecycle); return; }
        binding.packed=packed;
        char name[128]; snprintf(name,sizeof(name),GF_FOLDER_STATE_SLOT_PREFIX "%u",binding.slot);
        notify_post(name);
    }
    // One stable atom per layer: size, color-mode and open/close changes update
    // the shared geometry state instead of swapping CAFilter identities.
    if (GFApply(binding,binding.filterName,ready==GF_FOLDER_READY_PROBE_FALLBACK)) {
        GFFrontendDiagnostic(view,material,lifecycle,@"bound-native-backdrop",3);
        GFCancelRetry(lifecycle);
        // Do not restore the outgoing native layer while UIKit may still be
        // cross-fading it. The bounded retirement above releases its IPC slot.
        GFUpdateNativeShadow(view,material,radius,lifecycle);
    } else GFDefer(view,lifecycle);
}
static void GFTickAll(void) {
    for (UIView *view in GFSeen().allObjects) GFRefresh(view);
}
static BOOL GFSignature(Method method, unsigned count) {
    if (!method || method_getNumberOfArguments(method) != count) return NO;
    char type[32]; method_getReturnType(method,type,sizeof(type));
    if (strcmp(type,"v")) return NO;
    if (count == 3) { method_getArgumentType(method,2,type,sizeof(type)); if (type[0] != '@') return NO; }
    return YES;
}
static BOOL GFLibraryLayerClassInstalled = NO;
static Class GFLibraryLayerClass(id self,SEL cmd) {
    (void)self; (void)cmd;
    return GFBackdropLayerClass() ?: CALayer.class;
}
static void GFInstallLibraryLayerClass(void) {
    if (GFLibraryLayerClassInstalled) return;
    Class cls = GFLibraryPodClass();
    if (!cls || cls == UIView.class || ![cls isSubclassOfClass:UIView.class]) return;
    Class meta = object_getClass(cls);
    SEL selector = @selector(layerClass);
    Method method = class_getClassMethod(cls,selector);
    if (!meta || !method || method_getNumberOfArguments(method) != 2) return;
    char type[32]; method_getReturnType(method,type,sizeof(type));
    if (type[0] != '#') return;
    if (class_addMethod(meta,selector,(IMP)GFLibraryLayerClass,method_getTypeEncoding(method))) {
        GFLibraryLayerClassInstalled = YES;
        return;
    }
    unsigned count = 0; Method *owned = class_copyMethodList(meta,&count); Method local = NULL;
    for (unsigned i=0;i<count;++i) if (method_getName(owned[i]) == selector) local = owned[i];
    free(owned);
    if (!local) return;
    method_setImplementation(local,(IMP)GFLibraryLayerClass);
    GFLibraryLayerClassInstalled = YES;
}
static IMP GFOriginalLibraryVisualStyling;
static void GFLibraryVisualStylingHook(UIView *s,SEL c) {
    if (GFOriginalLibraryVisualStyling)
        ((void(*)(id,SEL))GFOriginalLibraryVisualStyling)(s,c);
    if (objc_getAssociatedObject(s,&GFBindingKey) && !GFNativeUpdating(s))
        GFRefresh(s);
}
static void GFInstallLibraryStylingHook(void) {
    static BOOL installed = NO;
    if (installed) return;
    Class cls = GFLibraryPodClass();
    if (!cls || cls == UIView.class || ![cls isSubclassOfClass:UIView.class]) return;
    SEL selector = NSSelectorFromString(@"_updateVisualStyling");
    Method method = class_getInstanceMethod(cls,selector);
    if (!GFSignature(method,2)) return;
    class_addMethod(cls,selector,method_getImplementation(method),method_getTypeEncoding(method));
    unsigned count=0; Method *owned=class_copyMethodList(cls,&count); Method local=NULL;
    for (unsigned j=0;j<count;++j) if (method_getName(owned[j]) == selector) local=owned[j];
    free(owned);
    if (!local) return;
    GFOriginalLibraryVisualStyling = method_setImplementation(local,(IMP)GFLibraryVisualStylingHook);
    installed = YES;
}

// Each class gets an owned method entry before method_setImplementation. An
// inherited UIView IMP is copied, never replaced on UIView or a superclass.
typedef struct {
    __unsafe_unretained Class cls;
    IMP layout;
    IMP window;
    IMP traits;
    BOOL installed;
} GFHooks;
static GFHooks GFSmall, GFLarge, GFAppLibrary, GFMaterialHooks;
static IMP GFOriginalSmallCleanup, GFOriginalSmallAppearance;
static IMP GFOriginalSmallBgStyle, GFOriginalSmallRasterization, GFOriginalSmallReuse, GFOriginalSmallSetBgView;
static IMP GFOriginalLargeUpdateGlass, GFOriginalLargeUpdateEffect;
static void GFNativeCallback(UIView *s,SEL c,IMP original,UITraitCollection *previous,BOOL trait,BOOL windowOrMaterial) {
    GFFolderBinding *binding=windowOrMaterial?GFAssociatedBinding(s,&GFMaterialBindingKey):nil;
    UIView *owner=windowOrMaterial?binding.owner:s;
    if (trait) {
        GFFolderBinding *ownerBinding = owner ? objc_getAssociatedObject(owner,&GFBindingKey) : nil;
        if (ownerBinding) ownerBinding.needsConfigSync = YES;
    }
    GFFolderLifecycle *state=owner?GFLifecycle(owner):nil;
    if (state) ++state.nativeDepth;
    @try {
        if (trait) ((void(*)(id,SEL,id))original)(s,c,previous);
        else ((void(*)(id,SEL))original)(s,c);
    } @finally { if (state) --state.nativeDepth; }
    if (owner) GFRefresh(owner);
}
static void GFSmallLayout(UIView *s,SEL c) { GFNativeCallback(s,c,GFSmall.layout,nil,NO,NO); }
static void GFLargeLayout(UIView *s,SEL c) { GFNativeCallback(s,c,GFLarge.layout,nil,NO,NO); }
static void GFSmallWindow(UIView *s,SEL c) { GFNativeCallback(s,c,GFSmall.window,nil,NO,NO); }
static void GFLargeWindow(UIView *s,SEL c) { GFNativeCallback(s,c,GFLarge.window,nil,NO,NO); }
static void GFSmallTraits(UIView *s,SEL c,UITraitCollection *p) { GFNativeCallback(s,c,GFSmall.traits,p,YES,NO); }
static void GFLargeTraits(UIView *s,SEL c,UITraitCollection *p) { GFNativeCallback(s,c,GFLarge.traits,p,YES,NO); }
static void GFAppLibraryLayout(UIView *s,SEL c) { GFNativeCallback(s,c,GFAppLibrary.layout,nil,NO,NO); }
static void GFAppLibraryWindow(UIView *s,SEL c) { GFNativeCallback(s,c,GFAppLibrary.window,nil,NO,NO); }
static void GFAppLibraryTraits(UIView *s,SEL c,UITraitCollection *p) { GFNativeCallback(s,c,GFAppLibrary.traits,p,YES,NO); }
static void GFMaterialLayout(UIView *s,SEL c) { GFNativeCallback(s,c,GFMaterialHooks.layout,nil,NO,YES); }
static void GFMaterialWindow(UIView *s,SEL c) { GFNativeCallback(s,c,GFMaterialHooks.window,nil,NO,YES); }
static void GFMaterialTraits(UIView *s,SEL c,UITraitCollection *p) { GFNativeCallback(s,c,GFMaterialHooks.traits,p,YES,YES); }
static void GFSmallCleanupHook(UIView *s,SEL c) { GFNativeCallback(s,c,GFOriginalSmallCleanup,nil,NO,NO); }
static void GFSmallAppearanceHook(UIView *s,SEL c) { GFNativeCallback(s,c,GFOriginalSmallAppearance,nil,NO,NO); }
static void GFSmallBgStyleHook(UIView *s,SEL c) { GFNativeCallback(s,c,GFOriginalSmallBgStyle,nil,NO,NO); }
static void GFSmallRasterizationHook(UIView *s,SEL c) { GFNativeCallback(s,c,GFOriginalSmallRasterization,nil,NO,NO); }
static void GFSmallReuseHook(UIView *s,SEL c) { GFNativeCallback(s,c,GFOriginalSmallReuse,nil,NO,NO); }
static void GFSmallSetBgViewHook(UIView *s,SEL c,id bgView) {
    GFFolderLifecycle *state = s ? GFLifecycle(s) : nil;
    // During folder close crossfade / cleanup, SpringBoard may call
    // setBackgroundView:nil or setBackgroundView:MTMaterialView. Do not
    // detach our live GFSmallBackdropView only to re-attach it immediately —
    // detaching clears CABackdropLayer's compositor cache for 1 frame and
    // causes a visible rim/glass flash at close settle.
    if (s && state && !GFNativeUpdating(s) && GFEnabled() &&
        state.ownedSmallBackdropView &&
        GFSmallFolderSupportsBackgroundView(s.class)) {
        SEL bgGet = GFBackgroundViewSelector();
        UIView *currentBg = ((id(*)(id,SEL))objc_msgSend)(s, bgGet);
        Class matCls = GFMaterialClass();
        BOOL incomingIsStockOrNil = (!bgView || (matCls && [bgView isKindOfClass:matCls]));
        if (currentBg == state.ownedSmallBackdropView && incomingIsStockOrNil) {
            GFRefresh(s);
            return;
        }
    }
    if (state) ++state.nativeDepth;
    @try { ((void(*)(id,SEL,id))GFOriginalSmallSetBgView)(s,c,bgView); }
    @finally { if (state) --state.nativeDepth; }
    if (s && !GFNativeUpdating(s) && (!bgView || ![bgView isKindOfClass:GFSmallBackdropView.class]))
        GFRefresh(s);
}
static void GFLargeUpdateGlassHook(UIView *s,SEL c) { GFNativeCallback(s,c,GFOriginalLargeUpdateGlass,nil,NO,NO); }
static void GFLargeUpdateEffectHook(UIView *s,SEL c) { GFNativeCallback(s,c,GFOriginalLargeUpdateEffect,nil,NO,NO); }
static void GFInstallOptionalMethod(Class cls,NSString *selectorName,unsigned argCount,IMP replacement,IMP *originalOut) {
    if (!cls || cls == UIView.class || ![cls isSubclassOfClass:UIView.class] || *originalOut) return;
    SEL selector = NSSelectorFromString(selectorName);
    Method method = class_getInstanceMethod(cls,selector);
    if (!GFSignature(method,argCount)) return;
    class_addMethod(cls,selector,method_getImplementation(method),method_getTypeEncoding(method));
    unsigned count=0; Method *owned=class_copyMethodList(cls,&count); Method local=NULL;
    for (unsigned j=0;j<count;++j) if (method_getName(owned[j]) == selector) local=owned[j];
    free(owned);
    if (!local) return;
    *originalOut = method_setImplementation(local,replacement);
}
static void GFInstallOptionalVoid(Class cls,NSString *selectorName,IMP replacement,IMP *originalOut) {
    GFInstallOptionalMethod(cls,selectorName,2,replacement,originalOut);
}
static void GFInstall(GFHooks *h,NSString *name,IMP layout,IMP window,IMP traits) {
    if (h->installed) return;
    Class cls = NSClassFromString(name);
    if (!cls || cls == UIView.class || ![cls isSubclassOfClass:UIView.class]) return;
    SEL selectors[] = {@selector(layoutSubviews),@selector(didMoveToWindow),@selector(traitCollectionDidChange:)};
    IMP replacements[] = {layout,window,traits};
    IMP *originals[] = {&h->layout,&h->window,&h->traits};
    Method methods[3];
    for (unsigned i=0;i<3;++i) {
        methods[i] = class_getInstanceMethod(cls,selectors[i]);
        if (!GFSignature(methods[i],i == 2 ? 3 : 2)) return;
    }
    h->cls = cls;
    h->installed = YES;
    for (unsigned i=0;i<3;++i) {
        Method inherited = methods[i];
        class_addMethod(cls,selectors[i],method_getImplementation(inherited),method_getTypeEncoding(inherited));
        // The local ownership check makes parent-IMP mutation impossible even if
        // a future runtime refuses class_addMethod for an inherited selector.
        unsigned count=0; Method *owned=class_copyMethodList(cls,&count); Method local=NULL;
        for (unsigned j=0;j<count;++j) if (method_getName(owned[j]) == selectors[i]) local=owned[j];
        free(owned);
        if (!local) continue;
        *originals[i] = method_setImplementation(local,replacements[i]);
    }
}
static void GFInstallAllHooks(void) {
    GFInstallLayerHook();
    GFInstallLibraryLayerClass();
    GFInstallLibraryStylingHook();
    GFInstall(&GFMaterialHooks,@"MTMaterialView",(IMP)GFMaterialLayout,(IMP)GFMaterialWindow,(IMP)GFMaterialTraits);
    GFInstall(&GFSmall,@"SBFolderIconImageView",(IMP)GFSmallLayout,(IMP)GFSmallWindow,(IMP)GFSmallTraits);
    GFInstall(&GFLarge,@"SBFolderBackgroundView",(IMP)GFLargeLayout,(IMP)GFLargeWindow,(IMP)GFLargeTraits);
    GFInstall(&GFAppLibrary,@"SBHLibraryCategoryPodBackgroundView",(IMP)GFAppLibraryLayout,(IMP)GFAppLibraryWindow,(IMP)GFAppLibraryTraits);
    GFInstallOptionalVoid(GFSmall.cls,@"cleanupAfterFloatyFolderCrossfade",(IMP)GFSmallCleanupHook,&GFOriginalSmallCleanup);
    GFInstallOptionalVoid(GFSmall.cls,@"updateBackgroundAppearance",(IMP)GFSmallAppearanceHook,&GFOriginalSmallAppearance);
    GFInstallOptionalVoid(GFSmall.cls,@"_updateCurrentBackgroundStyle",(IMP)GFSmallBgStyleHook,&GFOriginalSmallBgStyle);
    GFInstallOptionalVoid(GFSmall.cls,@"_updateRasterization",(IMP)GFSmallRasterizationHook,&GFOriginalSmallRasterization);
    GFInstallOptionalVoid(GFSmall.cls,@"prepareForReuse",(IMP)GFSmallReuseHook,&GFOriginalSmallReuse);
    GFInstallOptionalMethod(GFSmall.cls,@"setBackgroundView:",3,(IMP)GFSmallSetBgViewHook,&GFOriginalSmallSetBgView);
    GFInstallOptionalVoid(GFLarge.cls,@"updateGlass",(IMP)GFLargeUpdateGlassHook,&GFOriginalLargeUpdateGlass);
    GFInstallOptionalVoid(GFLarge.cls,@"_updateCurrentEffect",(IMP)GFLargeUpdateEffectHook,&GFOriginalLargeUpdateEffect);
}
static void GFScan(UIView *v, NSUInteger *budget) {
    if (!v || !*budget) return;
    --*budget;
    if ((GFSmall.cls && [v isKindOfClass:GFSmall.cls]) || (GFLarge.cls && [v isKindOfClass:GFLarge.cls]) ||
        (GFAppLibrary.cls && [v isKindOfClass:GFAppLibrary.cls])) GFRefresh(v);
    for (UIView *child in v.subviews) GFScan(child,budget);
}
static void GFChanged(CFNotificationCenterRef c,void *o,CFStringRef n,const void *obj,CFDictionaryRef info) {
    (void)c;(void)o;(void)n;(void)obj;(void)info;
    dispatch_async(dispatch_get_main_queue(),^{ GFPreferencesLoaded = NO; GFTickAll(); });
}
static void GFVisualLifecycleChanged(CFNotificationCenterRef c,void *o,CFStringRef n,const void *obj,CFDictionaryRef info) {
    (void)c;(void)o;(void)n;(void)obj;(void)info;
    // Event-driven unlock/foreground repair; no periodic scan and no settings IO.
    dispatch_async(dispatch_get_main_queue(),^{ GFTickAll(); });
}
__attribute__((constructor)) static void GFInitialize(void) {
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        if ([NSThread isMainThread]) GFInstallAllHooks();
        dispatch_async(dispatch_get_main_queue(),^{
            GFInstallAllHooks();
            if (!GFAppLibrary.installed || !GFSmall.installed || !GFLarge.installed || !GFMaterialHooks.installed) {
                __block id bundleObserver = nil;
                bundleObserver = [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
                    dispatch_async(dispatch_get_main_queue(),^{
                        GFInstallAllHooks();
                        if (GFAppLibrary.installed && GFSmall.installed && GFLarge.installed && GFMaterialHooks.installed && bundleObserver) {
                            [NSNotificationCenter.defaultCenter removeObserver:bundleObserver];
                            bundleObserver = nil;
                        }
                    });
                }];
            }
            CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
            CFNotificationCenterAddObserver(center,NULL,GFChanged,CFSTR(GF_FOLDER_PREFS_CHANGED_NOTIFY),NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(center,NULL,GFChanged,CFSTR(GF_FOLDER_BACKBOARD_READY_NOTIFY),NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(center,NULL,GFChanged,CFSTR(GF_FOLDER_BACKBOARD_SAFEMODE_NOTIFY),NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(center,NULL,GFVisualLifecycleChanged,CFSTR("com.apple.springboard.lockstate"),NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
            [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
                dispatch_async(dispatch_get_main_queue(),^{ GFTickAll(); });
            }];
            NSUInteger budget=12000;
            for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
                if (![scene isKindOfClass:UIWindowScene.class]) continue;
                for (UIWindow *window in ((UIWindowScene *)scene).windows) GFScan(window,&budget);
            }
        });
    });
}
