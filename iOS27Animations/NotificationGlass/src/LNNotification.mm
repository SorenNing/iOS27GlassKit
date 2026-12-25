#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <notify.h>
#include <math.h>
#include <string.h>
#include <unistd.h>
#include <atomic>
#import "LNNotificationIPC.h"
#import "LNNotificationSlots.h"

@class GFFolderBinding;
@class GFFolderLifecycle;
static bool GFUsedSlots[LN_MAX_SLOTS] = {};

static char GFBindingKey, GFLifecycleKey, GFMaterialBindingKey, GFLayerBindingKey;
static std::atomic<int32_t> gI27LDActiveLayerHooks{0};
static char I27LDQuickHiddenKey, I27LDQuickSizedKey, I27LDOrigCornerCurveKey, I27LDOcclusionMaskKey, I27LDOcclusionGeomKey;
static char I27LDLegibilityOrigStyleKey, I27LDTextShadowOrigColorKey, I27LDTextShadowOrigOffsetKey, I27LDCollapsingContentHiddenKey;
static char I27LDStackScaleKey, I27LDDimSuppressedKey, I27LDDimOrigAlphaKey, I27LDDimOrigHiddenKey;
static char I27LDSharedUnderLayerKey;
static BOOL gI27LDOwnDimWrite = NO;

static Class GFMaterialClass(void);
static Class GFBackdropLayerClass(void);
static Class GFFilterClass(void);
static SEL GFTypeSelector(void);
static SEL GFFilterWithTypeSelector(void);
static SEL GFGroupNameSelector(void);
static BOOL GFSignature(Method method, unsigned count);
static void GFRefresh(UIView *view);
static void GFRestore(GFFolderBinding *binding);
static void GFTickAll(void);
static uint64_t GFReadyState(void);
static void I27LDFolderQueueRefresh(BOOL reload);
static BOOL I27LDNotifEnabled(void);
static BOOL I27LDNotifForceWhiteText(void);
static void LNReloadPrefs(BOOL forceRepublish);
static BOOL I27LDNotifIsClass(UIView *view, const char *name);
static UIView *I27LDNotifAncestor(UIView *view, const char *name);
static UIView *I27LDNotifReadView(UIView *view, const char *name);
static UIView *I27LDNotifReadIvarView(UIView *view, const char *name);
static BOOL I27LDNotifReadBool(id obj, const char *selName);
static BOOL I27LDNotifHasForegroundGraphic(UIView *view);
static void I27LDNotifFindLiveActivity(UIView *root, BOOL *hasCustom, BOOL *hasActivity, unsigned depth);
static BOOL I27LDIsNotifPlatter(UIView *view);
static BOOL I27LDIsNotifBannerView(UIView *view);
static BOOL I27LDIsNotifActionControl(UIView *view);
static BOOL I27LDIsQuickActionView(UIView *view);
static BOOL I27LDIsNotifView(UIView *view);
static BOOL I27LDNotifIsCapsuleControl(UIView *view);
static UIView *I27LDNotifMaterial(UIView *view);
static void I27LDNotifSyncQuickOverlays(UIView *material, CALayer *backdropLayer, BOOL hide);
static BOOL I27LDNotifIsPureDimView(UIView *view);
static void I27LDNotifSuppressDimNode(UIView *dimView, BOOL suppress);
static void I27LDNotifReconcileDimming(UIView *platter, BOOL suppress);
static BOOL I27LDNotifIsSubdued(UIView *view);
static BOOL I27LDNotifIsGroupedRearCard(UIView *view);
static BOOL I27LDNotifIsCollapsingRearCard(UIView *view);
static void I27LDNotifSyncCollapsingContent(UIView *view, BOOL hide);
static void I27LDNotifApplyCircularCurve(CALayer *layer, BOOL apply);
static UIView *I27LDNotifFindPlatterInSubtree(UIView *root, unsigned depth);
static CGFloat I27LDNotifNodeScale(UIView *node);
static void I27LDNotifClearOcclusionMask(UIView *material);
static void I27LDNotifSyncOcclusionMask(UIView *view, UIView *material, BOOL notifSubdued);
static NSHashTable<UIView *> *LNSharedGrounds(void);
static UIView *LNSharedListGroundView(UIView *view);
static NSString *LNSharedGroupNameForList(UIView *listView);
static NSString *LNSyncSharedUnderBackdrop(UIView *listView);
static void LNCleanupAllSharedUnderBackdrops(void);
static UIView *I27LDNotifLegibilityRoot(UIView *view);
static void I27LDNotifApplyTextShadow(UIView *root, BOOL apply, unsigned depth);
static void I27LDNotifSyncLegibility(UIView *view, BOOL apply);
static void I27LDNotifScanHosting(UIView *root, unsigned depth);
static void I27LDNotifScanList(UIView *root, unsigned depth);
static void I27LDNotifNativeCallback(UIView *s, SEL c, IMP original, UITraitCollection *previous, BOOL hasPrevious);
static void I27LDNotifPlatterLayout(UIView *s, SEL c);
static void I27LDNotifPlatterWindow(UIView *s, SEL c);
static void I27LDNotifPlatterTraits(UIView *s, SEL c, UITraitCollection *p);
static void I27LDNotifSummaryLayout(UIView *s, SEL c);
static void I27LDNotifSummaryWindow(UIView *s, SEL c);
static void I27LDNotifSummaryTraits(UIView *s, SEL c, UITraitCollection *p);
static void I27LDNotifActionLayout(UIView *s, SEL c);
static void I27LDNotifActionWindow(UIView *s, SEL c);
static void I27LDNotifActionTraits(UIView *s, SEL c, UITraitCollection *p);
static void I27LDNotifCellActionLayout(UIView *s, SEL c);
static void I27LDNotifCellActionWindow(UIView *s, SEL c);
static void I27LDNotifCellActionTraits(UIView *s, SEL c, UITraitCollection *p);
static void I27LDNotifToggleLayout(UIView *s, SEL c);
static void I27LDNotifToggleWindow(UIView *s, SEL c);
static void I27LDNotifToggleTraits(UIView *s, SEL c, UITraitCollection *p);
static void I27LDNotifClearAllLayout(UIView *s, SEL c);
static void I27LDNotifClearAllWindow(UIView *s, SEL c);
static void I27LDNotifClearAllTraits(UIView *s, SEL c, UITraitCollection *p);
static void I27LDNotifQuickLayout(UIView *s, SEL c);
static void I27LDNotifQuickWindow(UIView *s, SEL c);
static void I27LDNotifQuickTraits(UIView *s, SEL c, UITraitCollection *p);
static void I27LDNotifQuickSetSelected(UIView *s, SEL c, BOOL selected);
static CGFloat I27LDQuickActionsDiameter(UIView *s, SEL c);
static void I27LDNotifHostingLayout(UIView *s, SEL c);
static void I27LDNotifListLayout(UIView *s, SEL c);
static void I27LDNotifRecordStackTransform(UIView *s, CGAffineTransform t);
static void I27LDNotifResetReuseSubtree(UIView *root, unsigned depth);
static void I27LDNotifCellDimTransform(UIView *s, SEL c, CGAffineTransform t);
static void I27LDNotifDimmableTransform(UIView *s, SEL c, CGAffineTransform t);
static void I27LDNotifShortLookTransform(UIView *s, SEL c, CGAffineTransform t);
static void I27LDNotifVCViewDimTransform(UIView *s, SEL c, CGAffineTransform t);
static void I27LDNotifCellSetTransform(UIView *s, SEL c, CGAffineTransform t);
static void I27LDNotifCellDidMoveToSuperview(UIView *s, SEL c);
static void I27LDNotifCellPrepareReuse(UIView *s, SEL c);
static void I27LDDimBgSetAlpha(UIView *s, SEL c, CGFloat alpha);
static void I27LDDimBgSetHidden(UIView *s, SEL c, BOOL hidden);
static void I27LDDimOverlaySetAlpha(UIView *s, SEL c, CGFloat alpha);
static void I27LDDimOverlaySetHidden(UIView *s, SEL c, BOOL hidden);
static void GFMaterialLayout(UIView *s, SEL c);
static void GFMaterialWindow(UIView *s, SEL c);
static void GFMaterialTraits(UIView *s, SEL c, UITraitCollection *p);
static NSHashTable<UIView *> *GFSeen(void);
static BOOL GFApply(GFFolderBinding *binding, NSString *name, BOOL probe);
static void GFInstallLayerHook(void);
static BOOL GFNativeUpdating(UIView *owner);
static void GFApplyVisualStylingSuppression(GFFolderBinding *binding, CALayer *layer);
static void GFRestoreVisualStyling(GFFolderBinding *binding, CALayer *layer);
static void GFRefreshBody(UIView *view, GFFolderLifecycle *lifecycle);
static UIView *GFMaterial(UIView *view);
static CGFloat GFNativeRadius(UIView *target, UIView *material);
static CALayer *GFNativeBackdrop(UIView *material);
static UIView *GFBackdropHost(UIView *view, GFFolderLifecycle *state);
static GFFolderLifecycle *GFLifecycle(UIView *view);
static void GFCancelRetry(GFFolderLifecycle *state);
static void GFQueuePreviousRetirement(GFFolderLifecycle *state, GFFolderBinding *binding);
static void GFDefer(UIView *view, GFFolderLifecycle *state);
static GFFolderBinding *GFAssociatedBinding(id object, const void *key);
static void GFSetWeakBinding(id object, const void *key, GFFolderBinding *binding);
static NSMutableDictionary<NSString *, id> *GFCopyConfiguration(CALayer *layer);
static void GFRestoreConfiguration(CALayer *layer, NSDictionary *configuration);
static void GFSetIfChanged(CALayer *layer, NSString *key, id value);
static BOOL GFHasOwnFilters(NSArray *filters);
static void GFInstallOptionalMethod(Class cls, NSString *selectorName, unsigned argCount, IMP replacement, IMP *originalOut);
static void GFInstallOptionalVoid(Class cls, NSString *selectorName, IMP replacement, IMP *originalOut);
static void GFInstall(struct GFHooks *h, NSString *name, IMP layout, IMP window, IMP traits);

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
@property(nonatomic) CGSize lastLayerSize;
@property(nonatomic) CGFloat lastLayerCornerRadius;
@property(nonatomic) CGFloat lastScreenScale;
@property(nonatomic) BOOL lastDark;
@end
@interface GFWeakBinding : NSObject
@property(nonatomic,weak) GFFolderBinding *binding;
@property(nonatomic) BOOL countsLayerHook;
@end
@implementation GFWeakBinding
- (void)dealloc {
    if (_countsLayerHook) gI27LDActiveLayerHooks.fetch_sub(1, std::memory_order_relaxed);
}
@end
static GFFolderBinding *GFAssociatedBinding(id object,const void *key) {
    return ((GFWeakBinding *)objc_getAssociatedObject(object,key)).binding;
}
static void GFSetWeakBinding(id object,const void *key,GFFolderBinding *binding) {
    if (!object) return;
    GFWeakBinding *box = binding ? [GFWeakBinding new] : nil;
    if (box) {
        box.binding = binding;
        if (key == &GFLayerBindingKey) {
            box.countsLayerHook = YES;
            gI27LDActiveLayerHooks.fetch_add(1, std::memory_order_relaxed);
        }
    }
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
                LNReleaseSlot(GFUsedSlots, LN_MAX_SLOTS, slot);
            });
        }];
        if (token >= 0) {
            notify_set_state(token,0);
            char name[128];
            snprintf(name,sizeof(name),LN_STATE_SLOT_PREFIX "%u",slot);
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
        [binding.filterName isEqualToString:name]) {
        NSArray *existingFilters = layer.filters;
        id current = existingFilters.count == 1 ? existingFilters.firstObject : nil;
        BOOL filterIntact = current && current == binding.cachedFilter;
        if (!filterIntact && current) {
            SEL type = GFTypeSelector();
            filterIntact = [current respondsToSelector:type] &&
                [((id(*)(id,SEL))objc_msgSend)(current,type) isEqualToString:name];
        }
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
        if (filterIntact && stylingIntact && groupIntact) {
            if (binding.cachedFilter != current) binding.cachedFilter = current;
            return YES;
        }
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
            GFSetIfChanged(layer,@"groupNamespace",LN_GROUP_NAMESPACE);
            if (binding.slot >= 320U && binding.slot < 480U) {
                GFSetIfChanged(layer,@"disablesOccludedBackdropBlurs",@YES);
            }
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
    id first = filters.firstObject;
    SEL typeSel = GFTypeSelector();
    if (!first || ![first respondsToSelector:typeSel]) return NO;
    id type = ((id(*)(id,SEL))objc_msgSend)(first, typeSel);
    return [type isKindOfClass:NSString.class] && [type hasPrefix:@LN_FILTER_PREFIX];
}
static void GFSetFilters(CALayer *layer,SEL command,NSArray *filters) {
    if (__builtin_expect(gI27LDActiveLayerHooks.load(std::memory_order_relaxed) <= 0, 0)) {
        ((void(*)(id,SEL,id))GFOriginalFilters)(layer,command,filters);
        return;
    }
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
    if (__builtin_expect(gI27LDActiveLayerHooks.load(std::memory_order_relaxed) <= 0, 0)) {
        ((void(*)(id,SEL,BOOL))GFOriginalEnabled)(layer,command,enabled);
        return;
    }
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
    if (__builtin_expect(gI27LDActiveLayerHooks.load(std::memory_order_relaxed) <= 0, 0)) {
        ((void(*)(id,SEL,double))GFOriginalScale)(layer,command,scale);
        return;
    }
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
    if (__builtin_expect(gI27LDActiveLayerHooks.load(std::memory_order_relaxed) <= 0, 0)) {
        ((void(*)(id,SEL,BOOL))GFOriginalIgnoresScreenClip)(layer,command,ignores);
        return;
    }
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
    if (__builtin_expect(gI27LDActiveLayerHooks.load(std::memory_order_relaxed) <= 0, 0)) {
        ((void(*)(id,SEL,double))GFOriginalMarginWidth)(layer,command,width);
        return;
    }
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
    if (__builtin_expect(gI27LDActiveLayerHooks.load(std::memory_order_relaxed) <= 0, 0)) {
        ((void(*)(id,SEL,double))GFOriginalZoom)(layer,command,zoom);
        return;
    }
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
    if (__builtin_expect(gI27LDActiveLayerHooks.load(std::memory_order_relaxed) <= 0, 0)) {
        ((void(*)(id,SEL,BOOL))GFOriginalAllowsInPlace)(layer,command,allows);
        return;
    }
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
    if (__builtin_expect(gI27LDActiveLayerHooks.load(std::memory_order_relaxed) <= 0, 0)) {
        ((void(*)(id,SEL,id))GFOriginalGroupName)(layer,command,groupName);
        return;
    }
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
    if (__builtin_expect(gI27LDActiveLayerHooks.load(std::memory_order_relaxed) <= 0, 0)) {
        ((void(*)(id,SEL,id))GFOriginalGroupNamespace)(layer,command,ns);
        return;
    }
    GFFolderBinding *binding = GFAssociatedBinding(layer,&GFLayerBindingKey);
    if (binding.active && !binding.applying && binding.backdrop == layer) {
        if (NSThread.isMainThread && (!ns || ![ns isEqualToString:LN_GROUP_NAMESPACE]))
            binding.originalConfiguration[@"groupNamespace"] = ns ? [ns copy] : NSNull.null;
        ((void(*)(id,SEL,id))GFOriginalGroupNamespace)(layer,command,LN_GROUP_NAMESPACE);
        return;
    }
    ((void(*)(id,SEL,id))GFOriginalGroupNamespace)(layer,command,ns);
}
static void GFSetUsesGlobalGroupNamespace(CALayer *layer,SEL command,BOOL usesGlobal) {
    if (__builtin_expect(gI27LDActiveLayerHooks.load(std::memory_order_relaxed) <= 0, 0)) {
        ((void(*)(id,SEL,BOOL))GFOriginalUsesGlobalGroupNamespace)(layer,command,usesGlobal);
        return;
    }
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
    if (__builtin_expect(gI27LDActiveLayerHooks.load(std::memory_order_relaxed) <= 0, 0)) {
        ((void(*)(id,SEL,CGColorRef))GFOriginalBackgroundColor)(layer,command,color);
        return;
    }
    GFFolderBinding *binding = GFAssociatedBinding(layer,&GFLayerBindingKey);
    if (binding.active && !binding.applying && binding.backdrop == layer && binding.suppressVisualStyling) {
        if (NSThread.isMainThread) binding.originalBackgroundColor = color;
        ((void(*)(id,SEL,CGColorRef))GFOriginalBackgroundColor)(layer,command,NULL);
        return;
    }
    ((void(*)(id,SEL,CGColorRef))GFOriginalBackgroundColor)(layer,command,color);
}
static void GFSetCompositingFilter(CALayer *layer,SEL command,id filter) {
    if (__builtin_expect(gI27LDActiveLayerHooks.load(std::memory_order_relaxed) <= 0, 0)) {
        ((void(*)(id,SEL,id))GFOriginalCompositingFilter)(layer,command,filter);
        return;
    }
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
@property(nonatomic) NSUInteger nativeDepth;
@property(nonatomic,strong) GFFolderBinding *previousBinding;
@property(nonatomic) NSUInteger previousGeneration;
@property(nonatomic,weak) CALayer *shadowHost;
@property(nonatomic,strong) CALayer *shadowBaseline;
@property(nonatomic) CGRect shadowRect;
@property(nonatomic) CGFloat shadowCorner;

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
static uint64_t GFReadyState(void) {
    static int token = -1;
    static BOOL cached = NO;
    static uint64_t previous = 0;
    if (token < 0 && notify_register_check(LN_BACKBOARD_READY_STATE,&token) != NOTIFY_STATUS_OK) return 0;
    int changed = 0;
    if (cached && notify_check(token,&changed) == NOTIFY_STATUS_OK && !changed) return previous;
    uint64_t state = 0;
    cached = notify_get_state(token,&state) == NOTIFY_STATUS_OK;
    previous = cached ? state : 0;
    return previous;
}
static UIView *GFMaterial(UIView *view) {
    Class material = GFMaterialClass();
    if (!material) return nil;
    // Deliberately no recursive search: do not capture minigrids, scroll content,
    // or the full-screen unrelated material.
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

static UIView *GFBackdropHost(UIView *view, GFFolderLifecycle *state) {
    (void)state;
    return I27LDNotifMaterial(view);
}

static void GFRestore(GFFolderBinding *binding) {
    if (!binding) return;
    CALayer *layer=binding.backdrop;
    if (binding.material) I27LDNotifSyncQuickOverlays(binding.material, layer, NO);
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
        char name[128]; snprintf(name,sizeof(name),LN_STATE_SLOT_PREFIX "%u",binding.slot);
        notify_post(name);
    }
    binding.packed=0;
    UIView *owner=binding.owner;
    if (binding.backdrop) I27LDNotifApplyCircularCurve(binding.backdrop, NO);
    if (binding.material) {
        I27LDNotifApplyCircularCurve(binding.material.layer, NO);
        I27LDNotifClearOcclusionMask(binding.material);
    }
    if (owner) {
        I27LDNotifApplyCircularCurve(owner.layer, NO);
        I27LDNotifSyncCollapsingContent(owner, NO);
        I27LDNotifSyncLegibility(owner, NO);
    }
    if (owner && objc_getAssociatedObject(owner,&GFBindingKey)==binding)
        objc_setAssociatedObject(owner,&GFBindingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void GFRefresh(UIView *view) {
    if (!view || !NSThread.isMainThread) return;
    GFFolderLifecycle *state = objc_getAssociatedObject(view,&GFLifecycleKey);
    if (!I27LDIsNotifView(view)) return;
    if (!state && !I27LDNotifEnabled()) return;
    if (!state) state = GFLifecycle(view);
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
    const BOOL isNotif = YES;
    const BOOL isQuick = isNotif && I27LDIsQuickActionView(view);
    GFFolderBinding *binding=objc_getAssociatedObject(view,&GFBindingKey);
    const BOOL quickSelected = isQuick && [view isKindOfClass:UIControl.class] && [(UIControl *)view isSelected];
    if (!I27LDNotifEnabled() || quickSelected) {
        GFCancelRetry(lifecycle);
        GFRestore(binding);
        GFRestore(lifecycle.previousBinding);
        lifecycle.previousBinding=nil;
        ++lifecycle.previousGeneration;
        if (isNotif && !isQuick) I27LDNotifReconcileDimming(view, NO);
        if (!I27LDNotifEnabled()) LNCleanupAllSharedUnderBackdrops();

        return;
    }
    uint64_t ready=GFReadyState();
    // Readiness is only an admission check. A temporary notify read failure
    // cannot undo a replacement which was already successfully installed.
    if (ready!=LN_READY_IDENTITY_HOOKED && ready!=LN_READY_PROBE_FALLBACK) {
        if (!binding.active) GFDefer(view,lifecycle);
        return;
    }
    if (!view.window) {
        GFCancelRetry(lifecycle);
        if (!isQuick) I27LDNotifReconcileDimming(view, NO);
        GFRestore(binding);
        GFRestore(lifecycle.previousBinding);
        lifecycle.previousBinding=nil;
        ++lifecycle.previousGeneration;
        return; // keep the same native layer throughout window transitions
    }
    UIView *material=GFBackdropHost(view,lifecycle);
    if (!material || CGRectIsEmpty(material.bounds)) {

        GFDefer(view,lifecycle); return;
    }
    CALayer *layer = nil;
    CALayer *boundBackdrop = binding.material == material ? binding.backdrop : nil;
    if (boundBackdrop) {
        BOOL isRoot = binding.backdropIsMaterialRoot;
        if (isRoot && material.layer == boundBackdrop) {
            layer = boundBackdrop;
        } else if (!isRoot) {
            NSArray<CALayer *> *sublayers = material.layer.sublayers;
            if (sublayers.count == 1 && sublayers.firstObject == boundBackdrop &&
                [boundBackdrop isKindOfClass:GFBackdropLayerClass()]) {
                layer = boundBackdrop;
            }
        }
    }
    if (!layer) layer = GFNativeBackdrop(material);
    UIView *sharedGround = (isNotif && !isQuick) ? LNSharedListGroundView(view) : nil;
    NSString *sharedGroup = sharedGround ? LNSyncSharedUnderBackdrop(sharedGround) : nil;
    const BOOL notifSubdued = (isNotif && !isQuick) ? I27LDNotifIsSubdued(view) : NO;
    if (isNotif && !isQuick) {
        if (sharedGroup) {
            I27LDNotifSyncCollapsingContent(view, NO);
            I27LDNotifClearOcclusionMask(material);
        } else {
            I27LDNotifSyncCollapsingContent(view, notifSubdued && I27LDNotifIsCollapsingRearCard(view));
            I27LDNotifSyncOcclusionMask(view, material, notifSubdued);
        }
    }
    if (!layer || CGRectIsEmpty(layer.bounds)) {

        GFDefer(view,lifecycle); return;
    }
    GFFolderBinding *ownerOfLayer=GFAssociatedBinding(layer,&GFLayerBindingKey);
    if (ownerOfLayer && ownerOfLayer.owner!=view) {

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
        GFFolderBinding *existing=ownerOfLayer;
        if (existing.active && existing.owner==view) {
            if (lifecycle.previousBinding==existing) {
                lifecycle.previousBinding=nil;
                ++lifecycle.previousGeneration;
            }
            binding=existing;
            objc_setAssociatedObject(view,&GFBindingKey,binding,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    NSString *desiredGroupName = sharedGroup ?: (binding ? [NSString stringWithFormat:@LN_GROUP_NAME_FMT, getpid(), binding.slot] : nil);
    if (binding && desiredGroupName && (!binding.groupName || ![binding.groupName isEqualToString:desiredGroupName])) {
        binding.groupName = desiredGroupName;
        binding.needsConfigSync = YES;
    }
    const CGFloat rawLayerRadius = layer.cornerRadius;
    if (binding && binding.active && !binding.needsConfigSync && binding.packed != 0 &&
        binding.material == material && binding.backdrop == layer) {
        const CGSize curSize = layer.bounds.size;
        const CGFloat curScale = view.window.screen.scale;
        const BOOL curDark = ((view.window ? view.window.traitCollection : view.traitCollection).userInterfaceStyle == UIUserInterfaceStyleDark);
        const BOOL wantProbe = (ready == LN_READY_PROBE_FALLBACK);
        if (CGSizeEqualToSize(curSize, binding.lastLayerSize) &&
            fabs(rawLayerRadius - binding.lastLayerCornerRadius) <= 1e-3 &&
            fabs(curScale - binding.lastScreenScale) <= 1e-3 &&
            curDark == binding.lastDark &&
            binding.probe == wantProbe &&
            (!binding.suppressVisualStyling || (layer.backgroundColor == NULL && layer.compositingFilter == nil))) {
            NSArray *curFilters = layer.filters;
            const BOOL boundSubdued = (((binding.packed >> 55) & 1ULL) != 0ULL);
            if (curFilters.count == 1 && curFilters.firstObject == binding.cachedFilter &&
                boundSubdued == notifSubdued) {
                if (isQuick) I27LDNotifSyncQuickOverlays(material, layer, YES);
                
                return;
            }
        }
    }
    CGFloat radius=rawLayerRadius;
    if (radius<=0) radius=GFNativeRadius(view,material);
    if (isNotif) {
        if (isQuick) {
            radius = MIN(layer.bounds.size.width, layer.bounds.size.height) * 0.5;
        } else if (radius<=0.5) {
            CGFloat shortSide = MIN(layer.bounds.size.width, layer.bounds.size.height);
            radius = I27LDNotifIsCapsuleControl(view) ? (shortSide * 0.5) : MIN(23.5, shortSide * 0.28);
        }
    } else {
        CGFloat shortSide = MIN(layer.bounds.size.width, layer.bounds.size.height);
        CGFloat maxFolderRad = MIN(38.0, shortSide * 0.225);
        if (radius <= 0.5 && shortSide > 100.0) radius = maxFolderRad;
        else if (shortSide > 1.0 && radius > maxFolderRad) radius = maxFolderRad;
    }
    // The original native mask remains in place; zero is valid for a square
    // source and must not force a guessed radius or detach an existing binding.
    if (!isfinite(radius) || radius<0) { GFDefer(view,lifecycle); return; }
    const CGSize size=layer.bounds.size;
    CGFloat width=size.width,height=size.height;
    radius=MIN(radius,MIN(width,height)*0.5);
    if (!binding) {
        const BOOL isBanner = !isQuick && I27LDIsNotifBannerView(view);
        int slot = isQuick
            ? LNAcquireSlotInRange(GFUsedSlots, LN_MAX_SLOTS, LN_QUICK_ACTION_SLOT_BASE, LN_MAX_SLOTS)
            : (isBanner
                ? LNAcquireSlotInRange(GFUsedSlots, LN_MAX_SLOTS, 128U, LN_QUICK_ACTION_SLOT_BASE)
                : LNAcquireSlotInRange(GFUsedSlots, LN_MAX_SLOTS, 0U, 128U));
        if (slot<0) return;
        binding=[GFFolderBinding new]; binding.slot=(uint32_t)slot; binding.token=-1;
        char name[128]; snprintf(name,sizeof(name),LN_STATE_SLOT_PREFIX "%u",binding.slot);
        int token=-1;
        if (notify_register_check(name,&token)!=NOTIFY_STATUS_OK) {
            // A failed admission must not consume an unbounded slot.
            binding.token=-1;
            LNReleaseSlot(GFUsedSlots, LN_MAX_SLOTS, (uint32_t)slot);
            return;
        }
        binding.token=token; binding.owner=view; binding.material=material; binding.backdrop=layer;
        binding.backdropIsMaterialRoot=(material.layer==layer);
        binding.suppressVisualStyling=YES;
        binding.filterName=[NSString stringWithFormat:@LN_FILTER_PREFIX "%u.light.v0",binding.slot];
        binding.groupName=sharedGroup ?: [NSString stringWithFormat:@LN_GROUP_NAME_FMT,getpid(),binding.slot];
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
    BOOL dark=((view.window ? view.window.traitCollection : view.traitCollection).userInterfaceStyle==UIUserInterfaceStyleDark);
    const bool isCapsule = isNotif && (I27LDNotifIsCapsuleControl(view) || radius >= MIN(width, height) * 0.5 - 0.5);
    uint64_t packed=GFFolderPackGeometryState(width,height,radius,view.window.screen.scale,dark,isCapsule);
    if (notifSubdued && packed != 0ULL) packed |= (1ULL << 55);
    if (!packed) { GFDefer(view,lifecycle); return; }
    if (packed!=binding.packed) {
        if (notify_set_state(binding.token,packed)!=NOTIFY_STATUS_OK) { GFDefer(view,lifecycle); return; }
        binding.packed=packed;
        char name[128]; snprintf(name,sizeof(name),LN_STATE_SLOT_PREFIX "%u",binding.slot);
        notify_post(name);
    }
    // One stable atom per layer: size, color-mode and open/close changes update
    // the shared geometry state instead of swapping CAFilter identities.
    if (GFApply(binding,binding.filterName,ready==LN_READY_PROBE_FALLBACK)) {

        GFCancelRetry(lifecycle);
        // Do not restore the outgoing native layer while UIKit may still be
        // cross-fading it. The bounded retirement above releases its IPC slot.
        if (isQuick) {
            I27LDNotifSyncQuickOverlays(material, layer, YES);
        } else {
            I27LDNotifApplyCircularCurve(layer, YES);
            I27LDNotifApplyCircularCurve(material.layer, YES);
            I27LDNotifApplyCircularCurve(view.layer, YES);
            I27LDNotifReconcileDimming(view, YES);
            I27LDNotifSyncLegibility(view, I27LDNotifForceWhiteText());
        }
        
                binding.lastLayerSize = size;
        binding.lastLayerCornerRadius = rawLayerRadius;
        binding.lastScreenScale = view.window.screen.scale;
        binding.lastDark = dark;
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

typedef struct GFHooks {
    __unsafe_unretained Class cls;
    IMP layout;
    IMP window;
    IMP traits;
    BOOL installed;
} GFHooks;
static GFHooks GFMaterialHooks;
static GFHooks GFNotifPlatter, GFNotifSummary, GFNotifAction, GFNotifCellAction, GFNotifToggle, GFNotifClearAll, GFNotifQuickAction;
static IMP I27LDOrigNotifHostingLayout, I27LDOrigNotifQuickSetSelected, I27LDOrigNotifListLayout, I27LDOrigQuickActionsDiameter;
static IMP I27LDOrigCellDimTransform, I27LDOrigDimmableTransform, I27LDOrigShortLookTransform, I27LDOrigVCViewDimTransform;
static IMP I27LDOrigCellSetTransform, I27LDOrigCellDidMoveToSuperview, I27LDOrigCellPrepareReuse;
static IMP I27LDOrigDimBgSetAlpha, I27LDOrigDimBgSetHidden, I27LDOrigDimOverlaySetAlpha, I27LDOrigDimOverlaySetHidden;

static BOOL I27LDNotifReadBool(id obj, const char *selName) {
    if (!obj || !selName) return NO;
    SEL sel = sel_registerName(selName);
    if (![obj respondsToSelector:sel]) return NO;
    return ((BOOL(*)(id, SEL))objc_msgSend)(obj, sel);
}
static BOOL gLNPrefsLoaded = NO;
static BOOL gLNEnabled = YES;
static BOOL gLNForceWhiteText = YES;
static int gLNStyleNotifyToken = -1;
static uint64_t gLNLastPublishedStyle = 0ULL;

static int LNReadIntPref(NSUserDefaults *defaults, NSString *key, int fallback) {
    id obj = [defaults objectForKey:key];
    if (!obj || ![obj respondsToSelector:@selector(intValue)]) return fallback;
    return [obj intValue];
}
static BOOL LNReadBoolPref(NSUserDefaults *defaults, NSString *key, BOOL fallback) {
    id obj = [defaults objectForKey:key];
    if (!obj || ![obj respondsToSelector:@selector(boolValue)]) return fallback;
    return [obj boolValue];
}
static void LNReloadPrefs(BOOL forceRepublish) {
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:@LN_PREFS_DOMAIN];
    [defaults synchronize];
    NSUserDefaults *suite = [[NSUserDefaults alloc] initWithSuiteName:@"com.ning.ios2627anims"];
    [suite synchronize];
    id suiteEnabled = [suite objectForKey:@"NotificationGlassEnabled"];
    if (suiteEnabled != nil) {
        gLNEnabled = [suiteEnabled boolValue];
    } else {
        gLNEnabled = LNReadBoolPref(defaults, @"Enabled", NO);
    }
    gLNForceWhiteText = LNReadBoolPref(defaults, @"ForceWhiteText", YES);
    BOOL milkyOn = LNReadBoolPref(defaults, @"MilkyEnabled", NO);
    int jellyPct = LNReadIntPref(defaults, @"JellyStrength", 60);
    int refractPct = LNReadIntPref(defaults, @"RefractionStrength", 60);
    int milkyPct = LNReadIntPref(defaults, @"MilkyOpacity", 45);
    int blurPct = LNReadIntPref(defaults, @"BlurStrength", 30);
    int rimPct = LNReadIntPref(defaults, @"RimDarkness", 60);
    int matMode = LNReadIntPref(suite, @"LGNotificationMaterialMode", 0); // 0 = Regular, 1 = Clear
    int appMode = LNReadIntPref(suite, @"LGNotificationAppearanceMode", 0); // 0 = Auto, 1 = Light, 2 = Dark
    bool isRegular = (matMode == 0);
    gLNPrefsLoaded = YES;
    uint64_t packed = LNPackStyleStateEx(jellyPct, milkyPct, blurPct, rimPct, refractPct,
                                         milkyOn ? true : false, isRegular, appMode);
    if (gLNStyleNotifyToken < 0) {
        notify_register_check(LN_STYLE_STATE_NOTIFY, &gLNStyleNotifyToken);
    }
    if (gLNStyleNotifyToken >= 0 && (forceRepublish || packed != gLNLastPublishedStyle)) {
        if (notify_set_state(gLNStyleNotifyToken, packed) == NOTIFY_STATUS_OK) {
            gLNLastPublishedStyle = packed;
            notify_post(LN_STYLE_STATE_NOTIFY);
        }
    }
}
static BOOL I27LDNotifEnabled(void) {
    if (!gLNPrefsLoaded) LNReloadPrefs(NO);
    return gLNEnabled;
}
static BOOL I27LDNotifForceWhiteText(void) {
    if (!gLNPrefsLoaded) LNReloadPrefs(NO);
    return gLNForceWhiteText;
}
static BOOL I27LDNotifIsClass(UIView *view, const char *name) {
    if (!view || !name) return NO;
    const char *cls = class_getName([view class]);
    return cls != NULL && strcmp(cls, name) == 0;
}
static UIView *I27LDNotifAncestor(UIView *view, const char *name) {
    for (UIView *node = view.superview; node != nil; node = node.superview) {
        if (I27LDNotifIsClass(node, name)) return node;
    }
    return nil;
}
static UIView *I27LDNotifReadView(UIView *view, const char *name) {
    if (!view || !name) return nil;
    SEL sel = sel_registerName(name);
    Method method = class_getInstanceMethod(object_getClass(view), sel);
    if (!method || method_getNumberOfArguments(method) != 2) return nil;
    char result[16] = {0};
    method_getReturnType(method, result, sizeof(result));
    if (result[0] != '@') return nil;
    id value = ((id (*)(id, SEL))objc_msgSend)(view, sel);
    return [value isKindOfClass:UIView.class] ? (UIView *)value : nil;
}
static UIView *I27LDNotifReadIvarView(UIView *view, const char *name) {
    if (!view || !name) return nil;
    Ivar ivar = class_getInstanceVariable(object_getClass(view), name);
    if (!ivar) return nil;
    const char *encoding = ivar_getTypeEncoding(ivar);
    if (!encoding || encoding[0] != '@') return nil;
    id value = object_getIvar(view, ivar);
    return [value isKindOfClass:UIView.class] ? (UIView *)value : nil;
}
static BOOL I27LDNotifHasForegroundGraphic(UIView *view) {
    for (UIView *child in view.subviews) {
        if ([child isKindOfClass:UILabel.class] || [child isKindOfClass:UIImageView.class] ||
            [child isKindOfClass:UIButton.class]) return YES;
        if (I27LDNotifHasForegroundGraphic(child)) return YES;
    }
    return NO;
}
static void I27LDNotifFindLiveActivity(UIView *root, BOOL *hasCustom, BOOL *hasActivity, unsigned depth) {
    if (!root || (*hasCustom && *hasActivity) || depth > 8) return;
    const char *cls = class_getName([root class]);
    if (cls) {
        if (strcmp(cls, "PLPlatterCustomContentView") == 0) *hasCustom = YES;
        else if (strcmp(cls, "CSActivityItemContentView") == 0) *hasActivity = YES;
    }
    if (*hasCustom && *hasActivity) return;
    for (UIView *child in root.subviews) {
        I27LDNotifFindLiveActivity(child, hasCustom, hasActivity, depth + 1);
        if (*hasCustom && *hasActivity) return;
    }
}
static BOOL I27LDIsNotifPlatter(UIView *view) {
    if (!view) return NO;
    Class cls = [view class];
    if (cls == GFNotifSummary.cls) {
        BOOL hasContaining = NO, hasList = NO;
        for (UIView *node = view.superview; node != nil; node = node.superview) {
            const char *name = class_getName([node class]);
            if (!name) continue;
            if (strcmp(name, "NCNotificationSummaryPlatterContainingView") == 0) hasContaining = YES;
            else if (strcmp(name, "NCNotificationListView") == 0) hasList = YES;
            if (hasContaining && hasList) return YES;
        }
        return NO;
    }
    if (cls != GFNotifPlatter.cls) return NO;
    BOOL hasCell = NO, hasShortLook = NO, hasHosting = NO, hasDimmable = NO;
    for (UIView *node = view.superview; node != nil; node = node.superview) {
        const char *name = class_getName([node class]);
        if (!name) continue;
        if (strcmp(name, "NCNotificationListCell") == 0) hasCell = YES;
        else if (strcmp(name, "NCNotificationShortLookView") == 0) hasShortLook = YES;
        else if (strcmp(name, "NCNotificationListSupplementaryHostingView") == 0) hasHosting = YES;
        else if (strcmp(name, "NCDimmableView") == 0) hasDimmable = YES;
    }
    if (hasCell && hasShortLook) return YES;
    if (hasCell && hasHosting) {
        BOOL hasCustom = NO, hasActivity = NO;
        I27LDNotifFindLiveActivity(view, &hasCustom, &hasActivity, 0);
        return hasCustom && hasActivity;
    }
    return !hasCell && !hasHosting && hasDimmable && hasShortLook;
}
static BOOL I27LDIsNotifBannerView(UIView *view) {
    if (!view || [view class] != GFNotifPlatter.cls) return NO;
    if (view.window) {
        const char *winName = class_getName([view.window class]);
        if (winName && strcmp(winName, "SBBannerWindow") == 0) return YES;
    }
    BOOL hasCell = NO, hasHosting = NO, hasDimmable = NO, hasShortLook = NO;
    for (UIView *node = view.superview; node != nil; node = node.superview) {
        const char *name = class_getName([node class]);
        if (!name) continue;
        if (strcmp(name, "SBSwitcherAppSuggestionBannerView") == 0) return NO;
        if (strcmp(name, "BNContentViewControllerView") == 0) return YES;
        if (strcmp(name, "NCNotificationListCell") == 0) hasCell = YES;
        else if (strcmp(name, "NCNotificationListSupplementaryHostingView") == 0) hasHosting = YES;
        else if (strcmp(name, "NCDimmableView") == 0) hasDimmable = YES;
        else if (strcmp(name, "NCNotificationShortLookView") == 0) hasShortLook = YES;
    }
    return !hasCell && !hasHosting && hasDimmable && hasShortLook;
}
static BOOL I27LDIsNotifActionControl(UIView *view) {
    if (!view) return NO;
    Class cls = [view class];
    if (cls == GFNotifAction.cls || (GFNotifCellAction.cls && cls == GFNotifCellAction.cls)) {
        UIView *buttons = I27LDNotifAncestor(view, "PLPlatterActionButtonsView");
        UIView *presenter = I27LDNotifAncestor(buttons, "PLActionButtonsPresentingView");
        if (I27LDNotifAncestor(presenter, "NCNotificationListCell") != nil) return YES;
        return I27LDNotifAncestor(view, "NCNotificationListCell") != nil;
    }
    if (cls == GFNotifClearAll.cls) {
        return [view.accessibilityIdentifier isEqualToString:@"clear-all-button"];
    }
    if (cls == GFNotifToggle.cls) {
        UIView *pair = I27LDNotifAncestor(view, "NCToggleControlPair");
        UIView *group = I27LDNotifAncestor(pair, "NCNotificationListCoalescingControlsView");
        if (I27LDNotifAncestor(group, "NCNotificationListView") != nil) return YES;
        UIView *section = I27LDNotifAncestor(view, "NCNotificationListSectionHeaderView");
        if (section) {
            UIView *clear = I27LDNotifReadView(section, "clearButton");
            if (!clear) clear = I27LDNotifReadIvarView(section, "_clearButton");
            UIView *collapse = I27LDNotifReadView(section, "collapseButton");
            if (!collapse) collapse = I27LDNotifReadIvarView(section, "_collapseButton");
            return clear == view || collapse == view;
        }
    }
    return NO;
}
static BOOL I27LDIsQuickActionView(UIView *view) {
    return view != nil && GFNotifQuickAction.cls != Nil && [view class] == GFNotifQuickAction.cls;
}
static BOOL I27LDIsNotifView(UIView *view) {
    if (!view) return NO;
    Class cls = [view class];
    if (cls == GFNotifQuickAction.cls) return YES;
    if (cls == GFNotifPlatter.cls || cls == GFNotifSummary.cls) return I27LDIsNotifPlatter(view);
    if (cls == GFNotifAction.cls || (GFNotifCellAction.cls && cls == GFNotifCellAction.cls) ||
        cls == GFNotifToggle.cls || cls == GFNotifClearAll.cls) return I27LDIsNotifActionControl(view);
    return NO;
}
static BOOL I27LDNotifIsCapsuleControl(UIView *view) {
    if (!view) return NO;
    Class cls = [view class];
    return cls == GFNotifToggle.cls || cls == GFNotifClearAll.cls || cls == GFNotifQuickAction.cls;
}
static void I27LDNotifSyncQuickOverlays(UIView *material, CALayer *backdropLayer, BOOL hide) {
    if (!material || ![material isKindOfClass:UIVisualEffectView.class]) return;
    for (UIView *sub in material.subviews) {
        BOOL isBackdropHost = NO;
        for (CALayer *l = backdropLayer; l != nil; l = l.superlayer) {
            if (l == sub.layer) { isBackdropHost = YES; break; }
        }
        if (isBackdropHost || I27LDNotifHasForegroundGraphic(sub)) continue;
        if (hide) {
            if (!sub.hidden) sub.hidden = YES;
            objc_setAssociatedObject(sub, &I27LDQuickHiddenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } else if (objc_getAssociatedObject(sub, &I27LDQuickHiddenKey)) {
            sub.hidden = NO;
            objc_setAssociatedObject(sub, &I27LDQuickHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
}
static UIView *I27LDNotifMaterial(UIView *view) {
    if (!view) return nil;
    Class matCls = GFMaterialClass();
    Class cls = [view class];
    if (cls == GFNotifQuickAction.cls) {
        UIView *ivarBg = I27LDNotifReadIvarView(view, "_backgroundEffectView");
        if (ivarBg && ([ivarBg isKindOfClass:UIVisualEffectView.class] || (matCls && [ivarBg isKindOfClass:matCls])) &&
            !I27LDNotifHasForegroundGraphic(ivarBg)) return ivarBg;
        UIView *match = nil;
        for (UIView *child in view.subviews) {
            NSArray<UIView *> *opts = (child.class == UIView.class) ? child.subviews : @[child];
            for (UIView *cand in opts) {
                if (([cand isKindOfClass:UIVisualEffectView.class] || (matCls && [cand isKindOfClass:matCls])) &&
                    !I27LDNotifHasForegroundGraphic(cand)) {
                    if (match) return nil;
                    match = cand;
                }
            }
        }
        return match;
    }
    if (!matCls) return nil;
    if (cls == GFNotifAction.cls || (GFNotifCellAction.cls && cls == GFNotifCellAction.cls)) {
        UIView *m = I27LDNotifReadView(view, "backgroundView");
        if (!m || ![m isKindOfClass:matCls] || m.superview != view) m = GFMaterial(view);
        if (!m || m.superview != view || I27LDNotifHasForegroundGraphic(m)) return nil;
        return m;
    }
    if (cls == GFNotifToggle.cls || cls == GFNotifClearAll.cls) {
        UIView *m = I27LDNotifReadView(view, "backgroundMaterialView");
        if (!m) m = I27LDNotifReadView(view, "_backgroundMaterialView");
        if (!m || ![m isKindOfClass:matCls] || m.superview != view) m = GFMaterial(view);
        if (!m || m.superview != view || I27LDNotifHasForegroundGraphic(m)) return nil;
        return m;
    }
    if (cls == GFNotifSummary.cls) {
        UIView *m = GFMaterial(view);
        return (m && !I27LDNotifHasForegroundGraphic(m)) ? m : nil;
    }
    if (cls == GFNotifPlatter.cls) {
        UIView *m = I27LDNotifReadView(view, "backgroundMaterialView");
        if (m && [m isKindOfClass:matCls] && m.superview == view && !I27LDNotifHasForegroundGraphic(m)) return m;
        m = GFMaterial(view);
        if (m && !I27LDNotifHasForegroundGraphic(m)) return m;
        // Bounded BFS fallback for iOS 17 ShortLook platters with a 1-2 level wrapper.
        UIView *__unsafe_unretained queue[48]; unsigned depths[48];
        unsigned head = 0, tail = 0;
        for (UIView *child in view.subviews) {
            if (tail >= 48) break;
            queue[tail] = child; depths[tail++] = 1;
        }
        UIView *found = nil;
        while (head < tail) {
            UIView *node = queue[head]; unsigned d = depths[head++];
            if ([node isKindOfClass:matCls]) {
                NSString *desc = nil;
                @try { desc = [node.layer description]; } @catch (__unused NSException *e) {}
                if (desc && [desc containsString:@"NCNotification"] && [desc containsString:@"platters"] &&
                    !I27LDNotifHasForegroundGraphic(node)) {
                    if (found) return nil;
                    found = node;
                }
                continue;
            }
            if (d >= 3) continue;
            for (UIView *sub in node.subviews) {
                if (tail >= 48) break;
                queue[tail] = sub; depths[tail++] = d + 1;
            }
        }
        return found;
    }
    return nil;
}
static BOOL I27LDNotifIsPureDimView(UIView *view) {
    if (!view) return NO;
    const char *name = class_getName([view class]);
    if (!name) return NO;
    if (strcmp(name, "NCNotificationListStackBackgroundDimmingView") != 0 &&
        strcmp(name, "NCNotificationListStackDimmingOverlayView") != 0) {
        return NO;
    }
    if (I27LDNotifHasForegroundGraphic(view)) return NO;
    return YES;
}
static void I27LDNotifSuppressDimNode(UIView *dimView, BOOL suppress) {
    if (!dimView || !I27LDNotifIsPureDimView(dimView)) return;
    BOOL currentlySuppressed = [objc_getAssociatedObject(dimView, &I27LDDimSuppressedKey) boolValue];
    if (suppress) {
        if (!currentlySuppressed) {
            objc_setAssociatedObject(dimView, &I27LDDimOrigAlphaKey, @(dimView.alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(dimView, &I27LDDimOrigHiddenKey, @(dimView.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(dimView, &I27LDDimSuppressedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        gI27LDOwnDimWrite = YES;
        @try {
            if (dimView.alpha > 0.001) dimView.alpha = 0.0;
            if (!dimView.hidden) dimView.hidden = YES;
        } @finally { gI27LDOwnDimWrite = NO; }
    } else if (currentlySuppressed) {
        NSNumber *origAlpha = objc_getAssociatedObject(dimView, &I27LDDimOrigAlphaKey);
        NSNumber *origHidden = objc_getAssociatedObject(dimView, &I27LDDimOrigHiddenKey);
        objc_setAssociatedObject(dimView, &I27LDDimSuppressedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(dimView, &I27LDDimOrigAlphaKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(dimView, &I27LDDimOrigHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        gI27LDOwnDimWrite = YES;
        @try {
            if (origAlpha) dimView.alpha = [origAlpha doubleValue];
            if (origHidden) dimView.hidden = [origHidden boolValue];
        } @finally { gI27LDOwnDimWrite = NO; }
    }
}
static void I27LDNotifReconcileDimming(UIView *platter, BOOL suppress) {
    if (!platter) return;
    if (I27LDIsNotifActionControl(platter) || I27LDIsQuickActionView(platter)) return;
    UIView *node = platter;
    for (unsigned depth = 0; depth < 6 && node != nil; ++depth) {
        if (I27LDNotifIsClass(node, "NCNotificationListView")) break;
        UIView *ov = I27LDNotifReadIvarView(node, "_stackDimmingOverlayView");
        if (ov) I27LDNotifSuppressDimNode(ov, suppress);
        UIView *sv = I27LDNotifReadView(node, "stackDimmingView");
        if (!sv) sv = I27LDNotifReadIvarView(node, "_stackDimmingView");
        if (sv) I27LDNotifSuppressDimNode(sv, suppress);
        UIView *bg = I27LDNotifReadView(node, "backgroundDimmingView");
        if (!bg) bg = I27LDNotifReadIvarView(node, "_backgroundDimmingView");
        if (bg) I27LDNotifSuppressDimNode(bg, suppress);
        for (UIView *sub in node.subviews) {
            if (I27LDNotifIsPureDimView(sub)) I27LDNotifSuppressDimNode(sub, suppress);
        }
        if (I27LDNotifIsClass(node, "NCNotificationListCell")) break;
        node = node.superview;
    }
}
static BOOL I27LDNotifIsSubdued(UIView *view) {
    return I27LDNotifIsGroupedRearCard(view);
}
static BOOL I27LDNotifIsGroupedRearCard(UIView *view) {
    if (!view || !view.window) return NO;
    if (I27LDIsNotifActionControl(view) || I27LDIsQuickActionView(view) || I27LDIsNotifBannerView(view)) return NO;
    BOOL hasRearSignal = NO;
    UIView *node = view;
    for (unsigned depth = 0; depth < 10 && node != nil; ++depth) {
        NSNumber *recordedScale = objc_getAssociatedObject(node, &I27LDStackScaleKey);
        if (recordedScale && [recordedScale doubleValue] < 0.992) hasRearSignal = YES;
        if (I27LDNotifReadBool(node, "isHiddenBelowStack")) hasRearSignal = YES;
        CGAffineTransform t = node.transform;
        if (MIN(hypot(t.a, t.b), hypot(t.c, t.d)) < 0.992) hasRearSignal = YES;
        if (node.alpha < 0.05) hasRearSignal = YES;
        UIView *parent = node.superview;
        if (!parent) break;
        if (I27LDNotifIsClass(parent, "NCNotificationListView")) {
            if (I27LDNotifReadBool(parent, "isGrouped") && hasRearSignal) return YES;
        }
        node = parent;
    }
    return NO;
}
static BOOL I27LDNotifIsCollapsingRearCard(UIView *view) {
    if (!view || !view.window) return NO;
    if (I27LDIsNotifActionControl(view) || I27LDIsQuickActionView(view) || I27LDIsNotifBannerView(view)) return NO;
    UIView *node = view;
    for (unsigned depth = 0; depth < 10 && node != nil; ++depth) {
        UIView *parent = node.superview;
        if (!parent) break;
        if (I27LDNotifIsClass(parent, "NCNotificationListView")) {
            return I27LDNotifReadBool(parent, "isGrouped") &&
                   I27LDNotifReadBool(parent, "isPerformingGroupingAnimation");
        }
        node = parent;
    }
    return NO;
}
static void I27LDNotifSyncCollapsingContent(UIView *view, BOOL hide) {
    if (!view || I27LDIsNotifActionControl(view) || I27LDIsQuickActionView(view)) return;
    if (!hide && !objc_getAssociatedObject(view, &I27LDCollapsingContentHiddenKey)) return;
    UIView *content = I27LDNotifReadView(view, "customContentView");
    if (!content) {
        if (!hide) objc_setAssociatedObject(view, &I27LDCollapsingContentHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (hide) {
        objc_setAssociatedObject(view, &I27LDCollapsingContentHiddenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (content.layer.opacity > 0.001f) {
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            content.layer.opacity = 0.0f;
            [CATransaction commit];
        }
    } else {
        objc_setAssociatedObject(view, &I27LDCollapsingContentHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (content.layer.opacity < 0.999f) {
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            content.layer.opacity = 1.0f;
            [CATransaction commit];
        }
    }
}
static void I27LDNotifApplyCircularCurve(CALayer *layer, BOOL apply) {
    if (!layer) return;
    if (apply) {
        if (layer.cornerRadius <= 0.5) return;
        if (![layer.cornerCurve isEqualToString:kCACornerCurveCircular]) {
            if (!objc_getAssociatedObject(layer, &I27LDOrigCornerCurveKey)) {
                objc_setAssociatedObject(layer, &I27LDOrigCornerCurveKey, layer.cornerCurve ?: kCACornerCurveContinuous, OBJC_ASSOCIATION_COPY_NONATOMIC);
            }
            layer.cornerCurve = kCACornerCurveCircular;
        }
    } else {
        NSString *orig = objc_getAssociatedObject(layer, &I27LDOrigCornerCurveKey);
        if (orig) {
            objc_setAssociatedObject(layer, &I27LDOrigCornerCurveKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
            layer.cornerCurve = orig;
        }
    }
}
static UIView *I27LDNotifFindPlatterInSubtree(UIView *root, unsigned depth) {
    if (!root || depth > 6) return nil;
    if (GFNotifPlatter.cls && [root isKindOfClass:GFNotifPlatter.cls] && I27LDIsNotifPlatter(root)) {
        return root;
    }
    for (UIView *sub in root.subviews) {
        UIView *hit = I27LDNotifFindPlatterInSubtree(sub, depth + 1);
        if (hit) return hit;
    }
    return nil;
}
static CGFloat I27LDNotifNodeScale(UIView *node) {
    if (!node) return 1.0;
    CGFloat s = 1.0;
    NSNumber *rec = objc_getAssociatedObject(node, &I27LDStackScaleKey);
    if (rec) s = MIN(s, [rec doubleValue]);
    CGAffineTransform t = node.transform;
    s = MIN(s, MIN(hypot(t.a, t.b), hypot(t.c, t.d)));
    return s;
}
struct I27LDOcclusionGeom {
    CGRect rear;
    CGRect front;
    CGFloat rad;
};
static void I27LDNotifClearOcclusionMask(UIView *material) {
    if (!material) return;
    objc_setAssociatedObject(material, &I27LDOcclusionGeomKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CAShapeLayer *mask = objc_getAssociatedObject(material, &I27LDOcclusionMaskKey);
    if (!mask) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (material.layer.mask == mask) material.layer.mask = nil;
    [CATransaction commit];
    objc_setAssociatedObject(material, &I27LDOcclusionMaskKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void I27LDNotifSyncOcclusionMask(UIView *view, UIView *material, BOOL notifSubdued) {
    if (!notifSubdued || !view || !material || !view.window || CGRectIsEmpty(material.bounds)) {
        I27LDNotifClearOcclusionMask(material);
        return;
    }
    if (I27LDIsNotifActionControl(view) || I27LDIsQuickActionView(view) || I27LDIsNotifBannerView(view)) {
        I27LDNotifClearOcclusionMask(material);
        return;
    }
    // Find enclosing grouped NCNotificationListView and our direct child cell inside it.
    UIView *listView = nil;
    UIView *rearCell = nil;
    CGFloat rearScale = 1.0;
    BOOL rearHidden = NO;
    UIView *node = view;
    for (unsigned depth = 0; depth < 10 && node != nil; ++depth) {
        rearScale = MIN(rearScale, I27LDNotifNodeScale(node));
        if (I27LDNotifReadBool(node, "isHiddenBelowStack")) rearHidden = YES;
        UIView *parent = node.superview;
        if (!parent) break;
        if (I27LDNotifIsClass(parent, "NCNotificationListView")) {
            if (I27LDNotifReadBool(parent, "isGrouped")) {
                listView = parent;
                rearCell = node;
                break;
            }
        }
        node = parent;
    }
    if (!listView || !rearCell || (rearScale >= 0.992 && !rearHidden)) {
        I27LDNotifClearOcclusionMask(material);
        return;
    }
    // Locate the single best-overlapping front card strictly in front of rearCell (larger scale or higher zPosition).
    const CGRect rearBounds = material.bounds;
    CGRect bestFrontRect = CGRectZero;
    CGFloat bestFrontRadius = 22.0;
    CGFloat bestOverlapArea = 0.0;
    for (UIView *sib in listView.subviews) {
        if (sib == rearCell || sib.hidden || sib.alpha < 0.05) continue;
        CGFloat sibScale = I27LDNotifNodeScale(sib);
        BOOL inFront = (sibScale > rearScale + 0.005) ||
                       (fabs(sibScale - rearScale) <= 0.005 && sib.layer.zPosition > rearCell.layer.zPosition + 0.01);
        if (!inFront) continue;
        UIView *sibPlatter = I27LDNotifFindPlatterInSubtree(sib, 0);
        if (!sibPlatter || sibPlatter == view) continue;
        UIView *sibMat = I27LDNotifMaterial(sibPlatter);
        if (!sibMat || CGRectIsEmpty(sibMat.bounds)) continue;
        CGRect fRect = [sibMat convertRect:sibMat.bounds toView:material];
        CGRect inter = CGRectIntersection(fRect, rearBounds);
        if (CGRectIsNull(inter) || inter.size.width < rearBounds.size.width * 0.5 || inter.size.height < rearBounds.size.height * 0.5) continue;
        CGFloat area = inter.size.width * inter.size.height;
        if (area > bestOverlapArea) {
            bestOverlapArea = area;
            bestFrontRect = fRect;
            CGFloat rad = sibMat.layer.cornerRadius;
            if (rad <= 0.5) rad = GFNativeRadius(sibPlatter, sibMat);
            if (rad <= 0.5) rad = MIN(23.5, MIN(fRect.size.width, fRect.size.height) * 0.28);
            bestFrontRadius = MIN(rad, MIN(fRect.size.width, fRect.size.height) * 0.5);
        }
    }
    if (bestOverlapArea <= 0.0) {
        I27LDNotifClearOcclusionMask(material);
        return;
    }
    CAShapeLayer *mask = objc_getAssociatedObject(material, &I27LDOcclusionMaskKey);
    NSValue *cachedVal = objc_getAssociatedObject(material, &I27LDOcclusionGeomKey);
    if (mask && material.layer.mask == mask && cachedVal) {
        I27LDOcclusionGeom prev{};
        [cachedVal getValue:&prev];
        if (fabs(prev.rear.size.width - rearBounds.size.width) < 0.5 &&
            fabs(prev.rear.size.height - rearBounds.size.height) < 0.5 &&
            fabs(prev.front.origin.x - bestFrontRect.origin.x) < 0.5 &&
            fabs(prev.front.origin.y - bestFrontRect.origin.y) < 0.5 &&
            fabs(prev.front.size.width - bestFrontRect.size.width) < 0.5 &&
            fabs(prev.front.size.height - bestFrontRect.size.height) < 0.5 &&
            fabs(prev.rad - bestFrontRadius) < 0.5) {
            return;
        }
    }
    // Exact geometric subtraction: rearBounds minus front card's rounded rect (EvenOdd single-hole mask).
    UIBezierPath *path = [UIBezierPath bezierPathWithRect:rearBounds];
    [path appendPath:[UIBezierPath bezierPathWithRoundedRect:bestFrontRect cornerRadius:bestFrontRadius]];
    if (!mask) {
        if (material.layer.mask != nil) return; // Never clobber an unrelated system mask.
        mask = [CAShapeLayer layer];
        mask.fillRule = kCAFillRuleEvenOdd;
        objc_setAssociatedObject(material, &I27LDOcclusionMaskKey, mask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    I27LDOcclusionGeom cur = { rearBounds, bestFrontRect, bestFrontRadius };
    objc_setAssociatedObject(material, &I27LDOcclusionGeomKey,
                             [NSValue valueWithBytes:&cur objCType:@encode(I27LDOcclusionGeom)],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    mask.frame = rearBounds;
    mask.path = path.CGPath;
    if (material.layer.mask != mask) material.layer.mask = mask;
    [CATransaction commit];
}
static NSHashTable<UIView *> *LNSharedGrounds(void) {
    static NSHashTable *grounds;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ grounds = [NSHashTable weakObjectsHashTable]; });
    return grounds;
}
static UIView *LNSharedListGroundView(UIView *view) {
    if (!view || !view.window) return nil;
    if (I27LDIsQuickActionView(view) || I27LDIsNotifBannerView(view)) return nil;
    UIView *outermost = nil;
    UIView *node = view;
    for (unsigned depth = 0; depth < 14 && node != nil; ++depth) {
        if (I27LDNotifIsClass(node, "NCNotificationListView")) {
            outermost = node;
        }
        node = node.superview;
    }
    return outermost;
}
static NSString *LNSharedGroupNameForList(UIView *listView) {
    if (!listView) return nil;
    return [NSString stringWithFormat:@"com.ning.liquidnotification.p%d.list.%p", getpid(), (__bridge void *)listView];
}
static NSString *LNSyncSharedUnderBackdrop(UIView *listView) {
    if (!listView || !listView.window || !I27LDNotifEnabled()) return nil;
    Class backdropCls = GFBackdropLayerClass();
    if (!backdropCls) return nil;
    CALayer *listLayer = listView.layer;
    if (!listLayer) return nil;

    NSString *groupName = LNSharedGroupNameForList(listView);
    CALayer *under = objc_getAssociatedObject(listView, &I27LDSharedUnderLayerKey);
    BOOL isNew = NO;
    if (!under || ![under isKindOfClass:backdropCls]) {
        under = [backdropCls layer];
        if (!under) return nil;
        objc_setAssociatedObject(listView, &I27LDSharedUnderLayerKey, under, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [LNSharedGrounds() addObject:listView];
        isNew = YES;
    }

    UIWindow *win = listView.window;
    CGRect visInList = [listView convertRect:win.bounds fromView:win];
    CGRect targetFrame = CGRectInset(visInList, -32.0, -96.0);
    if (!CGRectIsEmpty(listView.bounds)) {
        CGRect clamped = CGRectIntersection(targetFrame, CGRectInset(listView.bounds, -32.0, -96.0));
        if (!CGRectIsNull(clamped) && !CGRectIsEmpty(clamped)) targetFrame = clamped;
    }
    if (CGRectIsEmpty(targetFrame) || !isfinite(targetFrame.origin.x) || !isfinite(targetFrame.origin.y) ||
        !isfinite(targetFrame.size.width) || !isfinite(targetFrame.size.height)) {
        return nil;
    }

    CGRect oldFrame = under.frame;
    BOOL needFrame = isNew ||
        fabs(oldFrame.origin.x - targetFrame.origin.x) > 1.0 ||
        fabs(oldFrame.origin.y - targetFrame.origin.y) > 1.0 ||
        fabs(oldFrame.size.width - targetFrame.size.width) > 1.0 ||
        fabs(oldFrame.size.height - targetFrame.size.height) > 1.0;
    BOOL needMount = (under.superlayer != listLayer);

    if (isNew || needMount || needFrame) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        @try {
            if (isNew) {
                under.name = @"LNSharedUnder";
                under.zPosition = -10000.0;
                under.filters = nil;
                GFSetIfChanged(under, @"captureOnly", @YES);
                GFSetIfChanged(under, @"enabled", @YES);
                GFSetIfChanged(under, @"scale", @1);
                GFSetIfChanged(under, @"ignoresScreenClip", @NO);
                GFSetIfChanged(under, @"marginWidth", @0);
                GFSetIfChanged(under, @"zoom", @0);
                GFSetIfChanged(under, @"allowsInPlaceFiltering", @NO);
                GFSetIfChanged(under, @"reducesCaptureBitDepth", @NO);
                GFSetIfChanged(under, @"zoomEnabled", @NO);
                GFSetIfChanged(under, @"usesGlobalGroupNamespace", @NO);
                GFSetIfChanged(under, @"layerUsesCoreImageFilters", @NO);
                GFSetIfChanged(under, @"windowServerAware", @NO);
                GFSetIfChanged(under, @"groupName", groupName);
                GFSetIfChanged(under, @"groupNamespace", LN_GROUP_NAMESPACE);
            }
            if (needFrame) under.frame = targetFrame;
            if (needMount) [listLayer insertSublayer:under atIndex:0];
        } @catch (__unused NSException *exception) {}
        [CATransaction commit];
    }
    return groupName;
}
static void LNCleanupAllSharedUnderBackdrops(void) {
    NSArray<UIView *> *all = [LNSharedGrounds() allObjects];
    if (all.count == 0) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (UIView *listView in all) {
        CALayer *under = objc_getAssociatedObject(listView, &I27LDSharedUnderLayerKey);
        if (under) {
            [under removeFromSuperlayer];
            objc_setAssociatedObject(listView, &I27LDSharedUnderLayerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    [CATransaction commit];
    [LNSharedGrounds() removeAllObjects];
}
static UIView *I27LDNotifLegibilityRoot(UIView *view) {
    if (!view || I27LDIsQuickActionView(view) || I27LDIsNotifBannerView(view)) return nil;
    UIView *shortLook = I27LDNotifAncestor(view, "NCNotificationShortLookView");
    if (shortLook) return shortLook;
    UIView *hosting = I27LDNotifAncestor(view, "NCNotificationListSupplementaryHostingView");
    if (hosting) return hosting;
    UIView *adjunct = I27LDNotifAncestor(view, "CSAdjunctItemView");
    if (adjunct) return adjunct;
    return view;
}
static void I27LDNotifApplyTextShadow(UIView *root, BOOL apply, unsigned depth) {
    if (!root || depth > 8) return;
    Class matCls = GFMaterialClass();
    if (matCls && [root isKindOfClass:matCls]) return;
    if ([root isKindOfClass:UILabel.class]) {
        UILabel *label = (UILabel *)root;
        if (apply) {
            UIColor *bg = label.backgroundColor;
            if (!bg || CGColorGetAlpha(bg.CGColor) < 0.05) {
                if (!objc_getAssociatedObject(label, &I27LDTextShadowOrigOffsetKey)) {
                    objc_setAssociatedObject(label, &I27LDTextShadowOrigColorKey,
                                             label.shadowColor ?: (id)NSNull.null,
                                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    objc_setAssociatedObject(label, &I27LDTextShadowOrigOffsetKey,
                                             [NSValue valueWithCGSize:label.shadowOffset],
                                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                static UIColor *shadowCol = nil;
                static dispatch_once_t once;
                dispatch_once(&once, ^{ shadowCol = [UIColor colorWithWhite:0.0 alpha:0.45]; });
                if (label.shadowColor != shadowCol) label.shadowColor = shadowCol;
                if (fabs(label.shadowOffset.width) > 0.01 || fabs(label.shadowOffset.height - 0.75) > 0.01) {
                    label.shadowOffset = CGSizeMake(0.0, 0.75);
                }
            }
        } else {
            NSValue *origOff = objc_getAssociatedObject(label, &I27LDTextShadowOrigOffsetKey);
            if (origOff) {
                id origCol = objc_getAssociatedObject(label, &I27LDTextShadowOrigColorKey);
                objc_setAssociatedObject(label, &I27LDTextShadowOrigColorKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                objc_setAssociatedObject(label, &I27LDTextShadowOrigOffsetKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                label.shadowColor = [origCol isKindOfClass:UIColor.class] ? (UIColor *)origCol : nil;
                label.shadowOffset = [origOff CGSizeValue];
            }
        }
        return;
    }
    for (UIView *sub in root.subviews) {
        I27LDNotifApplyTextShadow(sub, apply, depth + 1);
    }
}
static void I27LDNotifSyncLegibility(UIView *view, BOOL apply) {
    UIView *root = I27LDNotifLegibilityRoot(view);
    if (!root) return;
    UIView *targets[2] = { root, (view != root) ? view : nil };
    if (apply) {
        for (int i = 0; i < 2; ++i) {
            UIView *t = targets[i];
            if (!t) continue;
            if (!objc_getAssociatedObject(t, &I27LDLegibilityOrigStyleKey)) {
                objc_setAssociatedObject(t, &I27LDLegibilityOrigStyleKey,
                                         @((NSInteger)t.overrideUserInterfaceStyle),
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            if (t.overrideUserInterfaceStyle != UIUserInterfaceStyleDark) {
                t.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
            }
        }
        I27LDNotifApplyTextShadow(root, YES, 0);
    } else {
        I27LDNotifApplyTextShadow(root, NO, 0);
        for (int i = 0; i < 2; ++i) {
            UIView *t = targets[i];
            if (!t) continue;
            NSNumber *orig = objc_getAssociatedObject(t, &I27LDLegibilityOrigStyleKey);
            if (orig) {
                objc_setAssociatedObject(t, &I27LDLegibilityOrigStyleKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                UIUserInterfaceStyle style = (UIUserInterfaceStyle)[orig integerValue];
                if (t.overrideUserInterfaceStyle != style) {
                    t.overrideUserInterfaceStyle = style;
                }
            }
        }
    }
}
static void I27LDNotifScanHosting(UIView *root, unsigned depth) {
    if (!root || depth > 3) return;
    if (GFNotifPlatter.cls && [root class] == GFNotifPlatter.cls) {
        GFFolderBinding *b = objc_getAssociatedObject(root, &GFBindingKey);
        if (!b.active && I27LDIsNotifPlatter(root)) GFRefresh(root);
        return;
    }
    for (UIView *child in root.subviews) I27LDNotifScanHosting(child, depth + 1);
}
static void I27LDNotifScanList(UIView *root, unsigned depth) {
    if (!root || depth > 8) return;
    if (GFNotifPlatter.cls && [root isKindOfClass:GFNotifPlatter.cls]) {
        if (I27LDIsNotifPlatter(root)) GFRefresh(root);
        return;
    }
    for (UIView *child in root.subviews) I27LDNotifScanList(child, depth + 1);
}
static void I27LDNotifNativeCallback(UIView *s, SEL c, IMP original, UITraitCollection *previous, BOOL trait) {
    GFFolderLifecycle *state = s ? objc_getAssociatedObject(s, &GFLifecycleKey) : nil;
    BOOL eligible = (state != nil) || (NSThread.isMainThread && I27LDNotifEnabled() && I27LDIsNotifView(s));
    if (eligible && !state && NSThread.isMainThread && I27LDNotifEnabled()) state = GFLifecycle(s);
    if (trait && eligible) {
        GFFolderBinding *ownerBinding = s ? objc_getAssociatedObject(s, &GFBindingKey) : nil;
        if (ownerBinding) ownerBinding.needsConfigSync = YES;
    }
    if (state) ++state.nativeDepth;
    @try {
        if (trait) ((void(*)(id,SEL,id))original)(s, c, previous);
        else ((void(*)(id,SEL))original)(s, c);
    } @finally { if (state) --state.nativeDepth; }
    if (eligible && s) GFRefresh(s);
}
static void I27LDNotifPlatterLayout(UIView *s, SEL c) { I27LDNotifNativeCallback(s, c, GFNotifPlatter.layout, nil, NO); }
static void I27LDNotifPlatterWindow(UIView *s, SEL c) { I27LDNotifNativeCallback(s, c, GFNotifPlatter.window, nil, NO); }
static void I27LDNotifPlatterTraits(UIView *s, SEL c, UITraitCollection *p) { I27LDNotifNativeCallback(s, c, GFNotifPlatter.traits, p, YES); }
static void I27LDNotifSummaryLayout(UIView *s, SEL c) { I27LDNotifNativeCallback(s, c, GFNotifSummary.layout, nil, NO); }
static void I27LDNotifSummaryWindow(UIView *s, SEL c) { I27LDNotifNativeCallback(s, c, GFNotifSummary.window, nil, NO); }
static void I27LDNotifSummaryTraits(UIView *s, SEL c, UITraitCollection *p) { I27LDNotifNativeCallback(s, c, GFNotifSummary.traits, p, YES); }
static void I27LDNotifActionLayout(UIView *s, SEL c) { I27LDNotifNativeCallback(s, c, GFNotifAction.layout, nil, NO); }
static void I27LDNotifActionWindow(UIView *s, SEL c) { I27LDNotifNativeCallback(s, c, GFNotifAction.window, nil, NO); }
static void I27LDNotifActionTraits(UIView *s, SEL c, UITraitCollection *p) { I27LDNotifNativeCallback(s, c, GFNotifAction.traits, p, YES); }
static void I27LDNotifCellActionLayout(UIView *s, SEL c) { I27LDNotifNativeCallback(s, c, GFNotifCellAction.layout, nil, NO); }
static void I27LDNotifCellActionWindow(UIView *s, SEL c) { I27LDNotifNativeCallback(s, c, GFNotifCellAction.window, nil, NO); }
static void I27LDNotifCellActionTraits(UIView *s, SEL c, UITraitCollection *p) { I27LDNotifNativeCallback(s, c, GFNotifCellAction.traits, p, YES); }
static void I27LDNotifToggleLayout(UIView *s, SEL c) { I27LDNotifNativeCallback(s, c, GFNotifToggle.layout, nil, NO); }
static void I27LDNotifToggleWindow(UIView *s, SEL c) { I27LDNotifNativeCallback(s, c, GFNotifToggle.window, nil, NO); }
static void I27LDNotifToggleTraits(UIView *s, SEL c, UITraitCollection *p) { I27LDNotifNativeCallback(s, c, GFNotifToggle.traits, p, YES); }
static void I27LDNotifClearAllLayout(UIView *s, SEL c) { I27LDNotifNativeCallback(s, c, GFNotifClearAll.layout, nil, NO); }
static void I27LDNotifClearAllWindow(UIView *s, SEL c) { I27LDNotifNativeCallback(s, c, GFNotifClearAll.window, nil, NO); }
static void I27LDNotifClearAllTraits(UIView *s, SEL c, UITraitCollection *p) { I27LDNotifNativeCallback(s, c, GFNotifClearAll.traits, p, YES); }
static void I27LDNotifQuickLayout(UIView *s, SEL c) { I27LDNotifNativeCallback(s, c, GFNotifQuickAction.layout, nil, NO); }
static void I27LDNotifQuickWindow(UIView *s, SEL c) { I27LDNotifNativeCallback(s, c, GFNotifQuickAction.window, nil, NO); }
static void I27LDNotifQuickTraits(UIView *s, SEL c, UITraitCollection *p) { I27LDNotifNativeCallback(s, c, GFNotifQuickAction.traits, p, YES); }
static void I27LDNotifQuickSetSelected(UIView *s, SEL c, BOOL selected) {
    ((void(*)(id,SEL,BOOL))I27LDOrigNotifQuickSetSelected)(s, c, selected);
    if (s && NSThread.isMainThread) GFRefresh(s);
}
static CGFloat I27LDQuickActionsDiameter(UIView *s, SEL c) {
    if (I27LDNotifEnabled()) return 58.0;
    return ((CGFloat(*)(id,SEL))I27LDOrigQuickActionsDiameter)(s, c);
}
static void I27LDNotifHostingLayout(UIView *s, SEL c) {
    ((void(*)(id,SEL))I27LDOrigNotifHostingLayout)(s, c);
    if (s && NSThread.isMainThread && I27LDNotifEnabled()) I27LDNotifScanHosting(s, 0);
}
static void I27LDNotifListLayout(UIView *s, SEL c) {
    ((void(*)(id,SEL))I27LDOrigNotifListLayout)(s, c);
    if (s && NSThread.isMainThread) {
        if (I27LDNotifEnabled()) {
            UIView *ground = LNSharedListGroundView(s);
            if (ground) LNSyncSharedUnderBackdrop(ground);
            I27LDNotifScanList(s, 0);
        } else {
            LNCleanupAllSharedUnderBackdrops();
        }
    }
}
static void I27LDNotifRecordStackTransform(UIView *s, CGAffineTransform t) {
    if (!s || !NSThread.isMainThread) return;
    CGFloat sx = hypot(t.a, t.b);
    CGFloat sy = hypot(t.c, t.d);
    CGFloat scale = MIN(sx, sy);
    NSNumber *prev = objc_getAssociatedObject(s, &I27LDStackScaleKey);
    BOOL wasRear = (prev != nil);
    BOOL isRear = (scale < 0.992);
    BOOL changed = (wasRear != isRear) || (isRear && fabs([prev doubleValue] - scale) >= 0.015);
    if (!changed) return;
    objc_setAssociatedObject(s, &I27LDStackScaleKey, isRear ? @(scale) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (I27LDNotifEnabled()) I27LDNotifScanList(s, 0);
}
static void I27LDNotifCellDimTransform(UIView *s, SEL c, CGAffineTransform t) {
    ((void(*)(id,SEL,CGAffineTransform))I27LDOrigCellDimTransform)(s, c, t);
    I27LDNotifRecordStackTransform(s, t);
}
static void I27LDNotifDimmableTransform(UIView *s, SEL c, CGAffineTransform t) {
    ((void(*)(id,SEL,CGAffineTransform))I27LDOrigDimmableTransform)(s, c, t);
    I27LDNotifRecordStackTransform(s, t);
}
static void I27LDNotifShortLookTransform(UIView *s, SEL c, CGAffineTransform t) {
    ((void(*)(id,SEL,CGAffineTransform))I27LDOrigShortLookTransform)(s, c, t);
    I27LDNotifRecordStackTransform(s, t);
}
static void I27LDNotifVCViewDimTransform(UIView *s, SEL c, CGAffineTransform t) {
    ((void(*)(id,SEL,CGAffineTransform))I27LDOrigVCViewDimTransform)(s, c, t);
    I27LDNotifRecordStackTransform(s, t);
}
static void I27LDNotifCellSetTransform(UIView *s, SEL c, CGAffineTransform t) {
    CGAffineTransform oldT = s ? s.transform : CGAffineTransformIdentity;
    ((void(*)(id,SEL,CGAffineTransform))I27LDOrigCellSetTransform)(s, c, t);
    if (!s || !NSThread.isMainThread || !I27LDNotifEnabled()) return;
    if (CGAffineTransformEqualToTransform(oldT, t)) return;
    I27LDNotifRecordStackTransform(s, t);
}
static void I27LDNotifCellDidMoveToSuperview(UIView *s, SEL c) {
    ((void(*)(id,SEL))I27LDOrigCellDidMoveToSuperview)(s, c);
    if (s && !s.superview && NSThread.isMainThread) I27LDNotifResetReuseSubtree(s, 0);
}
static void I27LDNotifResetReuseSubtree(UIView *root, unsigned depth) {
    if (!root || depth > 8) return;
    objc_setAssociatedObject(root, &I27LDStackScaleKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (I27LDNotifIsPureDimView(root)) I27LDNotifSuppressDimNode(root, NO);
    for (UIView *child in root.subviews) I27LDNotifResetReuseSubtree(child, depth + 1);
}
static void I27LDNotifCellPrepareReuse(UIView *s, SEL c) {
    if (s && NSThread.isMainThread) I27LDNotifResetReuseSubtree(s, 0);
    ((void(*)(id,SEL))I27LDOrigCellPrepareReuse)(s, c);
}
static void I27LDDimBgSetAlpha(UIView *s, SEL c, CGFloat alpha) {
    if (!gI27LDOwnDimWrite && s && [objc_getAssociatedObject(s, &I27LDDimSuppressedKey) boolValue]) {
        objc_setAssociatedObject(s, &I27LDDimOrigAlphaKey, @(alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        ((void(*)(id,SEL,CGFloat))I27LDOrigDimBgSetAlpha)(s, c, 0.0);
        return;
    }
    ((void(*)(id,SEL,CGFloat))I27LDOrigDimBgSetAlpha)(s, c, alpha);
}
static void I27LDDimBgSetHidden(UIView *s, SEL c, BOOL hidden) {
    if (!gI27LDOwnDimWrite && s && [objc_getAssociatedObject(s, &I27LDDimSuppressedKey) boolValue]) {
        objc_setAssociatedObject(s, &I27LDDimOrigHiddenKey, @(hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        ((void(*)(id,SEL,BOOL))I27LDOrigDimBgSetHidden)(s, c, YES);
        return;
    }
    ((void(*)(id,SEL,BOOL))I27LDOrigDimBgSetHidden)(s, c, hidden);
}
static void I27LDDimOverlaySetAlpha(UIView *s, SEL c, CGFloat alpha) {
    if (!gI27LDOwnDimWrite && s && [objc_getAssociatedObject(s, &I27LDDimSuppressedKey) boolValue]) {
        objc_setAssociatedObject(s, &I27LDDimOrigAlphaKey, @(alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        ((void(*)(id,SEL,CGFloat))I27LDOrigDimOverlaySetAlpha)(s, c, 0.0);
        return;
    }
    ((void(*)(id,SEL,CGFloat))I27LDOrigDimOverlaySetAlpha)(s, c, alpha);
}
static void I27LDDimOverlaySetHidden(UIView *s, SEL c, BOOL hidden) {
    if (!gI27LDOwnDimWrite && s && [objc_getAssociatedObject(s, &I27LDDimSuppressedKey) boolValue]) {
        objc_setAssociatedObject(s, &I27LDDimOrigHiddenKey, @(hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        ((void(*)(id,SEL,BOOL))I27LDOrigDimOverlaySetHidden)(s, c, YES);
        return;
    }
    ((void(*)(id,SEL,BOOL))I27LDOrigDimOverlaySetHidden)(s, c, hidden);
}

static void GFMaterialLayout(UIView *s, SEL c) { I27LDNotifNativeCallback(s, c, GFMaterialHooks.layout, nil, NO); }
static void GFMaterialWindow(UIView *s, SEL c) { I27LDNotifNativeCallback(s, c, GFMaterialHooks.window, nil, NO); }
static void GFMaterialTraits(UIView *s, SEL c, UITraitCollection *p) { I27LDNotifNativeCallback(s, c, GFMaterialHooks.traits, p, YES); }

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
    GFInstall(&GFMaterialHooks,@"MTMaterialView",(IMP)GFMaterialLayout,(IMP)GFMaterialWindow,(IMP)GFMaterialTraits);
    GFInstall(&GFNotifPlatter,@"PLPlatterView",(IMP)I27LDNotifPlatterLayout,(IMP)I27LDNotifPlatterWindow,(IMP)I27LDNotifPlatterTraits);
    GFInstall(&GFNotifSummary,@"NCNotificationSummaryPlatterView",(IMP)I27LDNotifSummaryLayout,(IMP)I27LDNotifSummaryWindow,(IMP)I27LDNotifSummaryTraits);
    GFInstall(&GFNotifAction,@"PLPlatterActionButton",(IMP)I27LDNotifActionLayout,(IMP)I27LDNotifActionWindow,(IMP)I27LDNotifActionTraits);
    GFInstall(&GFNotifCellAction,@"NCNotificationListCellActionButton",(IMP)I27LDNotifCellActionLayout,(IMP)I27LDNotifCellActionWindow,(IMP)I27LDNotifCellActionTraits);
    GFInstall(&GFNotifToggle,@"NCToggleControl",(IMP)I27LDNotifToggleLayout,(IMP)I27LDNotifToggleWindow,(IMP)I27LDNotifToggleTraits);
    GFInstall(&GFNotifClearAll,@"NCClickInteractionPresentedControl",(IMP)I27LDNotifClearAllLayout,(IMP)I27LDNotifClearAllWindow,(IMP)I27LDNotifClearAllTraits);
    GFInstall(&GFNotifQuickAction,@"CSQuickActionsButton",(IMP)I27LDNotifQuickLayout,(IMP)I27LDNotifQuickWindow,(IMP)I27LDNotifQuickTraits);
    GFInstallOptionalMethod(GFNotifQuickAction.cls,@"setSelected:",3,(IMP)I27LDNotifQuickSetSelected,&I27LDOrigNotifQuickSetSelected);
    if (!I27LDOrigQuickActionsDiameter) {
        Class qaViewCls = NSClassFromString(@"CSQuickActionsView");
        if (qaViewCls && [qaViewCls isSubclassOfClass:UIView.class]) {
            SEL dSel = NSSelectorFromString(@"_buttonDiameter");
            Method dMethod = class_getInstanceMethod(qaViewCls, dSel);
            if (dMethod && method_getNumberOfArguments(dMethod) == 2) {
                char retType[32] = {0};
                method_getReturnType(dMethod, retType, sizeof(retType));
                if (retType[0] == 'd') {
                    class_addMethod(qaViewCls, dSel, method_getImplementation(dMethod), method_getTypeEncoding(dMethod));
                    unsigned cnt = 0; Method *owned = class_copyMethodList(qaViewCls, &cnt); Method local = NULL;
                    for (unsigned j = 0; j < cnt; ++j) if (method_getName(owned[j]) == dSel) local = owned[j];
                    free(owned);
                    if (local) I27LDOrigQuickActionsDiameter = method_setImplementation(local, (IMP)I27LDQuickActionsDiameter);
                }
            }
        }
    }
    GFInstallOptionalVoid(NSClassFromString(@"NCNotificationListSupplementaryHostingView"),@"layoutSubviews",(IMP)I27LDNotifHostingLayout,&I27LDOrigNotifHostingLayout);
    GFInstallOptionalVoid(NSClassFromString(@"NCNotificationListView"),@"layoutSubviews",(IMP)I27LDNotifListLayout,&I27LDOrigNotifListLayout);
    Class cellCls = NSClassFromString(@"NCNotificationListCell");
    GFInstallOptionalMethod(cellCls,@"configureStackDimmingForTransform:",3,(IMP)I27LDNotifCellDimTransform,&I27LDOrigCellDimTransform);
    GFInstallOptionalMethod(cellCls,@"setTransform:",3,(IMP)I27LDNotifCellSetTransform,&I27LDOrigCellSetTransform);
    GFInstallOptionalVoid(cellCls,@"didMoveToSuperview",(IMP)I27LDNotifCellDidMoveToSuperview,&I27LDOrigCellDidMoveToSuperview);
    GFInstallOptionalVoid(cellCls,@"prepareForReuse",(IMP)I27LDNotifCellPrepareReuse,&I27LDOrigCellPrepareReuse);
    GFInstallOptionalMethod(NSClassFromString(@"NCDimmableView"),@"configureStackDimmingForTransform:",3,(IMP)I27LDNotifDimmableTransform,&I27LDOrigDimmableTransform);
    GFInstallOptionalMethod(NSClassFromString(@"NCNotificationShortLookView"),@"configureStackDimmingForTransform:",3,(IMP)I27LDNotifShortLookTransform,&I27LDOrigShortLookTransform);
    GFInstallOptionalMethod(NSClassFromString(@"NCNotificationViewControllerView"),@"configureStackDimmingForTransform:",3,(IMP)I27LDNotifVCViewDimTransform,&I27LDOrigVCViewDimTransform);
    Class dimBgCls = NSClassFromString(@"NCNotificationListStackBackgroundDimmingView");
    GFInstallOptionalMethod(dimBgCls,@"setAlpha:",3,(IMP)I27LDDimBgSetAlpha,&I27LDOrigDimBgSetAlpha);
    GFInstallOptionalMethod(dimBgCls,@"setHidden:",3,(IMP)I27LDDimBgSetHidden,&I27LDOrigDimBgSetHidden);
    Class dimOvCls = NSClassFromString(@"NCNotificationListStackDimmingOverlayView");
    GFInstallOptionalMethod(dimOvCls,@"setAlpha:",3,(IMP)I27LDDimOverlaySetAlpha,&I27LDOrigDimOverlaySetAlpha);
    GFInstallOptionalMethod(dimOvCls,@"setHidden:",3,(IMP)I27LDDimOverlaySetHidden,&I27LDOrigDimOverlaySetHidden);
}
static void GFScan(UIView *v, NSUInteger *budget) {
    if (!v || !*budget) return;
    --*budget;
    if (I27LDNotifEnabled()) {
        if (I27LDNotifIsClass(v, "CSQuickActionsView") &&
            !objc_getAssociatedObject(v, &I27LDQuickSizedKey)) {
            objc_setAssociatedObject(v, &I27LDQuickSizedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [v setNeedsLayout];
        }
        if (I27LDIsNotifView(v)) GFRefresh(v);
    }
    for (UIView *child in v.subviews) GFScan(child,budget);
}
static void I27LDFolderScanWindows(void) {
    NSUInteger budget=12000;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) GFScan(window,&budget);
    }
}
static void I27LDFolderQueueRefresh(BOOL reload) {
    static std::atomic<unsigned> requests{0};
    if (reload) LNReloadPrefs(YES);
    if (requests.fetch_or(1u, std::memory_order_acq_rel)) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        requests.exchange(0, std::memory_order_acq_rel);
        if (reload) {
            for (UIView *v in GFSeen().allObjects) {
                GFFolderBinding *b = objc_getAssociatedObject(v, &GFBindingKey);
                if (b) b.needsConfigSync = YES;
            }
        }
        GFTickAll();
        if (I27LDNotifEnabled()) I27LDFolderScanWindows();
    });
}
static void GFChanged(CFNotificationCenterRef c,void *o,CFStringRef n,const void *obj,CFDictionaryRef info) {
    (void)c;(void)o;(void)n;(void)obj;(void)info;
    I27LDFolderQueueRefresh(YES);
}
static void GFVisualLifecycleChanged(CFNotificationCenterRef c,void *o,CFStringRef n,const void *obj,CFDictionaryRef info) {
    (void)c;(void)o;(void)n;(void)obj;(void)info;
    I27LDFolderQueueRefresh(NO);
}
__attribute__((constructor)) static void LNNotificationInit(void) {
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        if ([NSThread isMainThread]) GFInstallAllHooks();
        dispatch_async(dispatch_get_main_queue(),^{
            GFInstallAllHooks();
            if (!GFMaterialHooks.installed || !GFNotifPlatter.installed) {
                __block id bundleObserver = nil;
                bundleObserver = [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
                    dispatch_async(dispatch_get_main_queue(),^{
                        GFInstallAllHooks();
                        if (GFMaterialHooks.installed && GFNotifPlatter.installed && bundleObserver) {
                            [NSNotificationCenter.defaultCenter removeObserver:bundleObserver];
                            bundleObserver = nil;
                        }
                    });
                }];
            }
            CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
            CFNotificationCenterAddObserver(center,NULL,GFChanged,CFSTR(LN_PREFS_CHANGED_NOTIFY),NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(center,NULL,GFChanged,CFSTR("com.ning.ios2627anims/changed"),NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(center,NULL,GFChanged,CFSTR(LN_BACKBOARD_READY_NOTIFY),NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(center,NULL,GFChanged,CFSTR(LN_BACKBOARD_SAFEMODE_NOTIFY),NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(center,NULL,GFVisualLifecycleChanged,CFSTR("com.apple.springboard.lockstate"),NULL,CFNotificationSuspensionBehaviorDeliverImmediately);
            [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
                I27LDFolderQueueRefresh(NO);
            }];
            LNReloadPrefs(YES);
            if (I27LDNotifEnabled()) I27LDFolderScanWindows();
        });
    });
}
