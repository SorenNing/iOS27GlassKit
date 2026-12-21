#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <math.h>
#import <string.h>

#import <notify.h>
#import "L3Settings.h"
static L3Config cfg;
static BOOL configLoaded;
static int stateToken = -1;
static void SettingsChanged(void);
static void EnsureConfig(void) {
    if (configLoaded) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        static int token;
        if (stateToken < 0) notify_register_check(L3_STATE,&stateToken);
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillEnterForegroundNotification
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { SettingsChanged(); }];
        notify_register_dispatch(L3_NOTIFY,&token,dispatch_get_main_queue(),^(int) { SettingsChanged(); });
    });
    cfg = L3Current(stateToken);
    configLoaded = YES;
}
static NSHashTable<UIView *> *liveLists;
extern "C" void L3ConfigurePlatter(void *,double,double);
extern "C" void *L3CreatePlatter(void);
static IMP radiusOrig, contentOrig, addedOrig, menuAddedOrig;
static id ReadObject(id receiver, const char *name);
static CGFloat Radius(CGRect b) {
    return CGRectIsEmpty(b) ? cfg.radius : MIN(cfg.radius, .5*MIN(b.size.width,b.size.height));
}
static CGFloat MenuRadius(UIView *v,SEL cmd) {
    EnsureConfig();
    if (!cfg.enabled || UIAccessibilityIsReduceTransparencyEnabled()) return ((CGFloat(*)(id,SEL))radiusOrig)(v,cmd);
    return Radius(v.bounds);
}
static UIView *Part(UIView *host, const char *name) {
    id obj = ReadObject(host,name);
    if (!obj && host) {
        char key[64] = "_";
        if (strlcpy(key+1,name,sizeof(key)-1) >= sizeof(key)-1) return nil;
        Ivar ivar = class_getInstanceVariable(object_getClass(host),key);
        if (ivar && ivar_getTypeEncoding(ivar) && *ivar_getTypeEncoding(ivar)=='@') obj = object_getIvar(host,ivar);
    }
    if (![obj isKindOfClass:UIView.class] || obj == host || ![obj isDescendantOfView:host]) return nil;
    return obj;
}
static Class listClass, menuClass, cellClass, cutoutClass;
static Class popoverClass, sfContentClass, sfControlClass, sfBgClass;
static Class sepClasses[4];
static IMP sepHiddenOrig[4], sepAlphaOrig[4], sepWindowOrig[4], sepApplyOrig[4];
static IMP cvLayoutOrig, cvAddedOrig, hairlineOrig;
static IMP sfAppearOrig, sfLayoutOrig, sfCtrlHighlightOrig, sfCtrlBgOrig, sfBgLayoutOrig, sfSepOrig, sfBgModeOrig, sfPopoverLayoutOrig;
static IMP listMetricsOrig, metricsInitOrig;
static char metricsSavedKey;
static NSHashTable<UIView *> *liveSeparators;
static NSInteger activeMenuCount = 0;
static char sfHostKey, sfPopoverKey;
static inline BOOL HasCls(id obj, const char *sub) {
    if (!obj) return NO;
    const char *n = class_getName(object_getClass(obj));
    return n && strstr(n, sub) != NULL;
}
static UIView *OwnerList(UIView *v);
static void ApplyMetricsHide(id metrics);
static BOOL IsSepClass(UIView *v);
static void ForceSepHidden(UIView *v);
// Called only on direct children of menu hosts. No glass/lifecycle prerequisite.
static NSHashTable<UIView *> *hiddenCutouts;
static BOOL HideCutout(UIView *child) {
    if (!cutoutClass || ![child isKindOfClass:cutoutClass]) return NO;
    EnsureConfig();
    if (cfg.enabled && !child.hidden) {
        child.hidden = YES;
        if (!hiddenCutouts) hiddenCutouts = [NSHashTable weakObjectsHashTable];
        [hiddenCutouts addObject:child];
    }
    return YES;
}
static char stateKey, pillKey, rowKey;
static IMP layoutOrig, windowOrig, gestureOrig, cellLayoutOrig, highlightOrig, selectedOrig, reuseOrig, onOrig, offOrig;

// Keep UI mutations local and reversible, including reusable cells.
@interface L3Original : NSObject
@property(nonatomic,strong) UIColor *color;
@property(nonatomic,strong) NSHashTable<CALayer *> *horizontal;
@property(nonatomic,copy) CALayerCornerCurve curve;
@property(nonatomic) BOOL cleared, rounded, clipped, hiddenByUs;
@property(nonatomic) CGFloat radius, applied;
@property(nonatomic) float shadow;
@property(nonatomic) CGFloat border;
@end
@implementation L3Original
@end
typedef NSMapTable<UIView *,L3Original *> L3Changes;
static L3Original *Save(L3Changes *map, UIView *v) {
    L3Original *o = [map objectForKey:v];
    if (!o) { o = [L3Original new]; [map setObject:o forKey:v]; }
    return o;
}
static void Clear(L3Changes *map, UIView *v) {
    UIColor *c = v.backgroundColor;
    if (!c || [c isEqual:UIColor.clearColor]) return;
    L3Original *o = Save(map,v);
    o.color = c; o.cleared = YES;
    v.backgroundColor = UIColor.clearColor;
}
static void Align(L3Changes *map, UIView *v, CGFloat radius, BOOL clip) {
    L3Original *o = Save(map,v);
    CALayer *l = v.layer;
    if (!o.rounded) {
        o.rounded = YES; o.clipped = v.clipsToBounds; o.radius = l.cornerRadius;
        o.curve = l.cornerCurve; o.shadow = l.shadowOpacity; o.border = l.borderWidth;
    }
    o.applied = radius;
    if (l.shadowOpacity) l.shadowOpacity = 0;
    if (l.borderWidth) l.borderWidth = 0;
    if (l.cornerRadius != radius) l.cornerRadius = radius;
    if (![l.cornerCurve isEqual:kCACornerCurveCircular]) l.cornerCurve = kCACornerCurveCircular;
    if (v.clipsToBounds != clip) v.clipsToBounds = clip;
}
static void Undo(L3Changes *map) {
    for (UIView *v in map.keyEnumerator.allObjects) {
        L3Original *o = [map objectForKey:v];
        for (CALayer *line in o.horizontal.allObjects) line.hidden = NO;
        if (o.hiddenByUs && v.hidden) v.hidden = NO;
        if (o.cleared && [v.backgroundColor isEqual:UIColor.clearColor]) v.backgroundColor = o.color;
        if (o.rounded) {
            CALayer *l = v.layer;
            v.clipsToBounds = o.clipped;
            if (!l.shadowOpacity) l.shadowOpacity = o.shadow;
            if (!l.borderWidth) l.borderWidth = o.border;
            if (l.cornerRadius == o.applied) l.cornerRadius = o.radius;
            if ([l.cornerCurve isEqual:kCACornerCurveCircular]) l.cornerCurve = o.curve;
        }
    }
    [map removeAllObjects];
}
// Some UIKit releases draw the hairline as a standalone layer.
static void Lines(UIView *v, L3Changes *changes, CGFloat width) {
    if (width < 40 || (!cfg.hideSeparators && !cfg.pill)) return;
    for (CALayer *line in v.layer.sublayers) {
        if (line.hidden || line.delegate || line.sublayers.count || line.mask ||
            line.bounds.size.width < width*.40) continue;
        CGFloat h = line.bounds.size.height;
        if (h <= 0 || h > 44) continue;
        BOOL hairline = h <= 1.5 && cfg.hideSeparators && (!line.contents || line.backgroundColor);
        BOOL groupBar = cfg.pill && h >= 12 && (v.backgroundColor || line.cornerRadius > 0 ||
            HasCls(v, "Background") || HasCls(v, "Decoration"));
        if (!hairline && !groupBar) continue;
        L3Original *o = Save(changes,v);
        if (!o.horizontal) o.horizontal = [NSHashTable weakObjectsHashTable];
        [o.horizontal addObject:line]; line.hidden = YES;
    }
}
static BOOL Stripe(UIView *v, CGFloat width) {
    CGFloat h = v.bounds.size.height;
    if (h <= 0 || h > 16 || v.bounds.size.width < width*.40) return NO;
    const char *cn = class_getName(object_getClass(v));
    BOOL divider = cn && (strstr(cn, "Separator") || strstr(cn, "Divider") || strstr(cn, "Hairline"));
    BOOL decoration = divider || [v isMemberOfClass:UIView.class] || [v isKindOfClass:UIVisualEffectView.class] ||
        ([v isKindOfClass:UICollectionReusableView.class] && ![v isKindOfClass:UICollectionViewCell.class]);
    if (!decoration || (!cfg.hideSeparators && h <= 1.5)) return NO;
    return !v.isAccessibilityElement && ![v isKindOfClass:UIControl.class];
}
static BOOL HasForeground(UIView *v, unsigned depth) {
    if (!depth || v.isAccessibilityElement || [v isKindOfClass:UIControl.class] || [v isKindOfClass:UILabel.class] ||
        [v isKindOfClass:UIImageView.class] || [v isKindOfClass:UIScrollView.class] || [v isKindOfClass:UICollectionViewCell.class]) return YES;
    for (UIView *child in v.subviews) if (HasForeground(child,depth-1)) return YES;
    return NO;
}
static void Suppress(UIView *v, L3Changes *changes) {
    if (!v.hidden) { Save(changes,v).hiddenByUs = YES; v.hidden = YES; }
}
static void RowDecorations(UIView *host, UICollectionViewCell *cell, L3Changes *changes, UIView *pill, unsigned depth) {
    if (!depth) return;
    Lines(host,changes,cell.bounds.size.width);
    for (UIView *v in host.subviews) {
        if (v == pill || [v isKindOfClass:UIControl.class] || [v isKindOfClass:UILabel.class] ||
            [v isKindOfClass:UIImageView.class] || [v isKindOfClass:UIScrollView.class]) continue;
        const char *cn = class_getName(object_getClass(v));
        BOOL content = v == cell.contentView || (cn && strstr(cn, "CellContentView"));
        BOOL paint = v == cell.selectedBackgroundView || v == cell.backgroundView || (cn && (strstr(cn, "Highlight") ||
            strstr(cn, "Selection") || strstr(cn, "Background"))) || [v isKindOfClass:UIVisualEffectView.class] ||
            ([v isMemberOfClass:UIView.class] && v.bounds.size.width >= cell.bounds.size.width*.8 && v.bounds.size.height >= cell.bounds.size.height*.7);
        if (!content && (Stripe(v,cell.bounds.size.width) || (cfg.pill && paint)) && !HasForeground(v,7)) {
            Suppress(v,changes); continue;
        }
        if (cfg.pill && (paint || content)) Clear(changes,v);
        RowDecorations(v,cell,changes,pill,depth-1);
    }
}

@interface L3MenuState : NSObject
@property(nonatomic,strong) UIView *glass;
@property(nonatomic) CGFloat appliedRadius, appliedTransparency;
@property(nonatomic,strong) NSHashTable<UIView *> *muted;
@property(nonatomic,strong) L3Changes *changes;
@property(nonatomic,weak) UIView *list, *litCell;
@property(nonatomic,weak) UIGestureRecognizer *tracker;
@property(nonatomic,strong) NSHashTable<UIGestureRecognizer *> *watched;
@property(nonatomic,strong) NSHashTable<UICollectionViewCell *> *rows;
- (void)track:(UIGestureRecognizer *)gesture;
@property(nonatomic,strong) UIView *light;
@property(nonatomic,strong) CAGradientLayer *spot;
@property(nonatomic,strong) NSHashTable<UIView *> *pills;
@property(nonatomic,weak) UIView *active;
@property(nonatomic) BOOL busy, dirty, counted;
@property(nonatomic) CGRect lastBounds;
@property(nonatomic) NSUInteger lastSubCount;
@property(nonatomic) uint64_t lastCfgWord;
@end
static void Observe(L3MenuState *s,UIView *v);
static void SyncCell(UICollectionViewCell *cell);
static void ResetRow(UICollectionViewCell *cell) {
    Undo(objc_getAssociatedObject(cell,&rowKey));
    objc_setAssociatedObject(cell,&rowKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static L3MenuState *State(UIView *list) {
    return objc_getAssociatedObject(list, &stateKey);
}
static UIView *Decoration(void) {
    UIView *v = [UIView new];
    v.userInteractionEnabled = NO;
    v.accessibilityElementsHidden = YES;
    v.alpha = 0;
    return v;
}
static void Fade(UIView *v, BOOL show, double inTime, double outTime) {
    CGFloat alpha = show ? 1 : 0;
    if (!v || v.alpha == alpha) return;
    [UIView animateWithDuration:UIAccessibilityIsReduceMotionEnabled() ? 0 : (show ? inTime : outTime)
                          delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{ v.alpha = alpha; } completion:nil];
}
// Walk only the active menu; never hide a branch containing real controls.
static void Collect(UIView *v, UIView *list, L3MenuState *s, UIView *bg, UIView *obscuring,
                    NSMutableSet<UIView *> *found, unsigned depth) {
    if (!depth || v == s.glass || v == s.light || [v isKindOfClass:listClass] ||
        [v isKindOfClass:UIControl.class] || [v isKindOfClass:UILabel.class] || [v isKindOfClass:UIImageView.class]) return;
    if ([v isKindOfClass:UICollectionViewCell.class]) {
        // Once registered, cell layout/highlight/selection hooks own its decoration.
        if ([v isKindOfClass:cellClass] && (!cellLayoutOrig || ![s.rows containsObject:(UICollectionViewCell *)v]))
            SyncCell((UICollectionViewCell *)v);
        return;
    }
    if (cfg.hideSeparators && IsSepClass(v)) { [found addObject:v]; ForceSepHidden(v); return; }
    if (Stripe(v,list.bounds.size.width) && !HasForeground(v,8)) { [found addObject:v]; return; }
    const char *cn = class_getName(object_getClass(v));
    BOOL named = v == bg || v == obscuring;
    BOOL effect = [v isKindOfClass:UIVisualEffectView.class] || (cn && (strcmp(cn, "_UIVisualEffectBackdropView") == 0 ||
        strstr(cn, "MaterialView") || strstr(cn, "BackgroundView")));
    CGRect r = [v convertRect:v.bounds toView:list];
    CGRect b = list.bounds;
    BOOL fills = fabs(r.origin.x-b.origin.x)<1 && fabs(r.origin.y-b.origin.y)<1 &&
        fabs(r.size.width-b.size.width)<1 && fabs(r.size.height-b.size.height)<1;
    if ((named || effect || fills) && !HasForeground(v,10)) { [found addObject:v]; return; }
    if (fills || named || [v isKindOfClass:UICollectionView.class]) {
        Clear(s.changes,v);
        if (fills) Align(s.changes,v,Radius(b),YES);
    }
    Lines(v,s.changes,b.size.width);
    if ([v isKindOfClass:UICollectionView.class]) Observe(s,v);
    for (UIView *child in v.subviews) Collect(child,list,s,bg,obscuring,found,depth-1);
}
static void Reconcile(L3MenuState *s, NSSet<UIView *> *found) {
    for (UIView *old in s.muted.allObjects) {
        if ([found containsObject:old]) continue;
        if (old.hidden) old.hidden = NO;
        [s.muted removeObject:old];
    }
    for (UIView *v in found) {
        if (v.hidden) continue;
        [s.muted addObject:v]; v.hidden = YES;
    }
}
static void Restore(L3MenuState *s) {
    Reconcile(s,nil);
    Undo(s.changes);
    [s.glass removeFromSuperview]; s.glass = nil;
}
static void Detach(UIView *list,L3MenuState *s) {
    if (!s) return;
    s.busy = YES;
    for (UIGestureRecognizer *g in s.watched.allObjects) [g removeTarget:s action:@selector(track:)];
    Restore(s);
    for (UICollectionViewCell *cell in s.rows.allObjects) {
        ResetRow(cell);
        objc_setAssociatedObject(cell,&pillKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (list.window) { [cell setNeedsLayout]; [cell.contentView setNeedsLayout]; }
    }
    [s.light removeFromSuperview]; s.light = nil; s.spot = nil;
    for (UIView *pill in s.pills.allObjects) {
        [pill.layer removeAllAnimations]; pill.alpha = 0; [pill removeFromSuperview];
    }
    if (s.counted) { s.counted = NO; if (activeMenuCount > 0) activeMenuCount--; }
    objc_setAssociatedObject(list,&stateKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void SettingsChanged(void) {
    L3Config before = cfg;
    configLoaded = NO;
    EnsureConfig();
    if (!liveLists.count && !hiddenCutouts.count && !liveSeparators.count) return;
    if ((before.enabled && !cfg.enabled) || (before.hideSeparators && !cfg.hideSeparators)) {
        for (UIView *v in liveSeparators.allObjects) { v.hidden = NO; v.alpha = 1; }
        liveSeparators = nil;
    }
    if (before.enabled && !cfg.enabled) {
        for (UIView *v in hiddenCutouts.allObjects) v.hidden = NO;
        hiddenCutouts = nil;
    }
    BOOL reset = before.enabled != cfg.enabled || before.hideSeparators != cfg.hideSeparators ||
                 before.glow != cfg.glow || before.pill != cfg.pill;
    if (!reset && (!cfg.enabled || (before.radius == cfg.radius && before.transparency == cfg.transparency))) return;
    for (UIView *list in liveLists.allObjects) {
        if (reset) Detach(list,State(list));
        [list setNeedsLayout];
        if (reset && cfg.enabled && cfg.hideSeparators) [list.superview setNeedsLayout];
    }
}
static void Refresh(UIView *list) {
    if (!NSThread.isMainThread) return;
    L3MenuState *s = State(list);
    if (s.busy) return;
    if (list.window) EnsureConfig();
    if (list.window && !s && ![liveLists containsObject:list]) {
        if (!liveLists) liveLists = [NSHashTable weakObjectsHashTable];
        [liveLists addObject:list];
    }
    if (!list.window || !cfg.enabled) {
        Detach(list,s);
        if (!list.window) [liveLists removeObject:list];
        return;
    }
    if (!s) {
        // Also handles a menu already open when the user turns the tweak on.
        for (UIView *v in list.subviews) HideCutout(v);
        if ([list.superview isKindOfClass:menuClass])
            for (UIView *v in list.superview.subviews) HideCutout(v);
        s = [L3MenuState new];
        s.list = list;
        s.changes = [NSMapTable weakToStrongObjectsMapTable];
        s.rows = [NSHashTable weakObjectsHashTable];
        s.muted = [NSHashTable weakObjectsHashTable];
        objc_setAssociatedObject(list,&stateKey,s,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    s.busy = YES;
    Observe(s,list);
    UIView *menu = list.superview;
    while (menu && ![menu isKindOfClass:menuClass]) {
        if (cfg.glow && HasCls(menu, "ContextMenu")) Observe(s,menu);
        menu = menu.superview;
    }
    if (menu) Observe(s,menu);
    CGRect b = list.bounds;
    if (s.light) {
        if (!CGRectEqualToRect(s.light.frame,b)) s.light.frame = b;
        if (s.light.layer.cornerRadius != Radius(b)) s.light.layer.cornerRadius = Radius(b);
    }
    BOOL reduced = UIAccessibilityIsReduceTransparencyEnabled();
    if (!reduced && b.size.width > 2 && b.size.height > 2 && b.size.width <= 1500 && b.size.height <= 2048 &&
        isfinite(b.origin.x) && isfinite(b.origin.y)) {
        BOOL fresh = !s.glass;
        if (fresh) s.glass = (__bridge_transfer UIView *)L3CreatePlatter();
        UIView *glass = s.glass;
        if (glass) {
            BOOL moved = glass.superview != list;
            if (moved) [list insertSubview:glass atIndex:0];
            else if (list.subviews.firstObject != glass) [list sendSubviewToBack:glass];
            BOOL resized = !CGRectEqualToRect(glass.frame,b);
            if (resized) glass.frame = b;
            BOOL configure = fresh || s.appliedRadius != Radius(b) || s.appliedTransparency != cfg.transparency;
            if (configure) {
                s.appliedRadius = Radius(b); s.appliedTransparency = cfg.transparency;
                L3ConfigurePlatter((__bridge void *)glass,Radius(b),cfg.transparency);
            }
            if (moved || resized || configure) [glass layoutIfNeeded];
            uint64_t cfgWord = L3Pack(cfg);
            NSUInteger subCount = list.subviews.count;
            BOOL needWalk = fresh || moved || resized || configure || s.dirty ||
                            !CGRectEqualToRect(s.lastBounds, b) || s.lastSubCount != subCount || s.lastCfgWord != cfgWord;
            if (needWalk) {
                s.dirty = NO;
                s.lastBounds = b;
                s.lastSubCount = subCount;
                s.lastCfgWord = cfgWord;
            Clear(s.changes,list);
            Align(s.changes,list,Radius(b),NO);
            UIView *bg = Part(list,"bgView"), *obscuring = Part(list,"obscuringMaterialView");
            NSMutableSet *found = [NSMutableSet set];
            if (menu) {
                for (UIView *v in menu.subviews) {
                    if (v == list || HideCutout(v) || [v isKindOfClass:listClass] || [list isDescendantOfView:v]) continue;
                    // Preserve system controls and any user-added views in the menu host.
                    if (v.bounds.size.width > b.size.width * 1.6 && v.bounds.size.height > b.size.height * 1.6) continue;
                    const char *cn = class_getName(object_getClass(v));
                    BOOL outerMat = [v isKindOfClass:UIVisualEffectView.class] || v == obscuring ||
                        (cn && (strstr(cn, "Material") || strstr(cn, "Background") || strstr(cn, "Backdrop") || strstr(cn, "Platter")));
                    if (!outerMat || HasForeground(v,10)) continue;
                    CGRect r = [v convertRect:v.bounds toView:list];
                    // Do not hide sibling overlays or input views belonging to another menu.
                    if (![v isDescendantOfView:menu.superview] || [v isKindOfClass:UIControl.class]) continue;
                    CGRect expanded = CGRectInset(r,-32,-32);
                    if (CGRectIntersectsRect(expanded,b)) [found addObject:v];
                }
            }
            if (cfg.hideSeparators) {
                SEL pmSel = sel_registerName("_platformMetrics");
                if ([list respondsToSelector:pmSel]) ApplyMetricsHide(((id(*)(id,SEL))objc_msgSend)(list, pmSel));
            }
            Lines(list,s.changes,b.size.width);
            for (UIView *v in list.subviews) {
                if (!HideCutout(v)) Collect(v,list,s,bg,obscuring,found,10);
            }
            Reconcile(s,found);
            }
        }
    } else if (reduced && s.glass) Restore(s);
    if (s.light && list.subviews.lastObject != s.light) [list bringSubviewToFront:s.light];
    s.busy = NO;
}
static void MenuAdded(UIView *menu, SEL cmd, UIView *child) {
    ((void(*)(id,SEL,id))menuAddedOrig)(menu,cmd,child);
    HideCutout(child);
}
static void Added(UIView *list,SEL cmd,UIView *child) {
    ((void(*)(id,SEL,id))addedOrig)(list,cmd,child);
    if (HideCutout(child)) return;
    L3MenuState *s = State(list);
    if (!s || s.busy || child == s.light || child == s.glass || !list.window) return;
    s.dirty = YES;
    // UIKit coalesces layout invalidations before display, without retaining menu state.
    [list setNeedsLayout];
}
static void Layout(UIView *v, SEL cmd) {
    ((void(*)(id,SEL))layoutOrig)(v,cmd); Refresh(v);
}
static void Window(UIView *v, SEL cmd) {
    ((void(*)(id,SEL))windowOrig)(v,cmd);
    if (v.window && configLoaded && !State(v)) {
        L3Config fresh = L3Current(stateToken);
        if (L3Pack(fresh) != L3Pack(cfg)) SettingsChanged();
    }
    Refresh(v);
}

static id ReadObject(id receiver, const char *name) {
    if (!receiver) return nil;
    SEL sel = sel_registerName(name);
    Method m = class_getInstanceMethod(object_getClass(receiver),sel);
    if (!m || method_getNumberOfArguments(m) != 2 || method_getTypeEncoding(m)[0] != '@') return nil;
    return ((id(*)(id,SEL))objc_msgSend)(receiver,sel);
}
static void Spot(L3MenuState *s, CGPoint p) {
    UIView *list = s.list;
    if (!cfg.glow || !list.window || !isfinite(p.x) || !isfinite(p.y) || !CGRectContainsPoint(CGRectInset(list.bounds,-20,-20),p)) {
        Fade(s.light,NO,.12,.28); return;
    }
    if (!s.light) {
        UIView *v = Decoration(); v.frame = list.bounds; v.clipsToBounds = YES;
        v.layer.cornerRadius = Radius(list.bounds); v.layer.cornerCurve = kCACornerCurveCircular;
        CAGradientLayer *spot = [CAGradientLayer layer];
        spot.type = kCAGradientLayerRadial;
        spot.actions = @{@"position":NSNull.null};
        spot.bounds = CGRectMake(0,0,230,230);
        spot.startPoint = CGPointMake(.5,.5); spot.endPoint = CGPointMake(1,1);
        spot.colors = @[(id)[UIColor colorWithWhite:1 alpha:.34].CGColor,
                        (id)[UIColor colorWithWhite:1 alpha:0].CGColor];
        [v.layer addSublayer:spot];
        s.light = v; s.spot = spot;
        [list addSubview:v];
    }
    CGPoint next = [list convertPoint:p toView:s.light];
    CGPoint cur = s.spot.position;
    if (fabs(cur.x - next.x) >= 0.5 || fabs(cur.y - next.y) >= 0.5) s.spot.position = next;
    Fade(s.light,YES,.12,.28);
}
@implementation L3MenuState
- (instancetype)init {
    self = [super init];
    if (self) { _counted = YES; _dirty = YES; activeMenuCount++; }
    return self;
}
- (void)dealloc {
    if (_counted) { _counted = NO; if (activeMenuCount > 0) activeMenuCount--; }
}
- (void)track:(UIGestureRecognizer *)g {
    UIView *list = self.list;
    if (!list || State(list) != self || !cfg.glow) return;
    if (g.state != UIGestureRecognizerStateBegan && g.state != UIGestureRecognizerStateChanged) {
        if (self.tracker == g) { self.tracker = nil; Fade(self.light,NO,.12,.28); }
        return;
    }
    if (list.hidden || list.alpha < .01 || !list.window) return;
    CGPoint p = [g locationInView:list];
    self.tracker = g;
    Spot(self,p);
}
@end
// Observe only recognizers already attached to the menu. Never compete for input.
static void Observe(L3MenuState *s, UIView *view) {
    if (!cfg.glow) return;
    for (UIGestureRecognizer *g in view.gestureRecognizers) {
        if ([s.watched containsObject:g]) continue;
        if (![g isKindOfClass:UIPanGestureRecognizer.class] && ![g isKindOfClass:UILongPressGestureRecognizer.class] &&
            !HasCls(g, "Selection")) continue;
        if (!s.watched) s.watched = [NSHashTable weakObjectsHashTable];
        [s.watched addObject:g];
        [g addTarget:s action:@selector(track:)];
    }
}
static void Gesture(UIView *menu, SEL cmd, UIGestureRecognizer *g) {
    ((void(*)(id,SEL,id))gestureOrig)(menu,cmd,g);
    if (!cfg.enabled || !cfg.glow || ![g isKindOfClass:UIGestureRecognizer.class]) return;
    UIView *list = Part(menu,"currentListView");
    if ([list isKindOfClass:listClass]) { [State(list) track:g]; return; }
    for (UIView *candidate in liveLists)
        if ([candidate isDescendantOfView:menu]) [State(candidate) track:g];
}
static void CellGlow(L3MenuState *s, UIView *cell, BOOL on) {
    if (!cfg.glow || !s || s.tracker) return;
    if (on) {
        s.litCell = cell;
        Spot(s,[cell convertPoint:CGPointMake(CGRectGetMidX(cell.bounds),CGRectGetMidY(cell.bounds)) toView:s.list]);
    } else if (cell == s.litCell) {
        s.litCell = nil; Fade(s.light,NO,.12,.28);
    }
}

static UIView *OwnerList(UIView *v) {
    for (UIView *cur = v; cur; cur = cur.superview) {
        if ([cur isKindOfClass:listClass]) return cur;
        if (objc_getAssociatedObject(cur, &sfHostKey)) return cur;
    }
    return nil;
}
static L3MenuState *Owner(UIView *cell) {
    for (UIView *v = cell.superview; v; v = v.superview) {
        if ([v isKindOfClass:listClass]) return State(v);
        if (objc_getAssociatedObject(v, &sfHostKey)) return State(v);
    }
    return nil;
}
static BOOL Visible(UIView *v) {
    return v && !v.hidden && v.alpha > .01 && !CGRectIsEmpty(v.bounds);
}
static UIImageView *FindImageCarrier(UIView *host, unsigned depth) {
    if (!host || !depth) return nil;
    if ([host isKindOfClass:UIImageView.class] && ((UIImageView *)host).image) return (UIImageView *)host;
    for (UIView *child in host.subviews) {
        UIImageView *found = FindImageCarrier(child, depth - 1);
        if (found) return found;
    }
    return nil;
}
static void ContentLayout(UIView *row,SEL cmd) {
    ((void(*)(id,SEL))contentOrig)(row,cmd);
    if (!cfg.enabled || !row.window || !Owner(row)) return;
    if (cfg.hideSeparators) {
        UIView *c = row.superview;
        while (c && ![c isKindOfClass:UICollectionViewCell.class]) c = c.superview;
        if ([c isKindOfClass:UICollectionViewCell.class]) {
            L3Changes *map = objc_getAssociatedObject(c,&rowKey);
            if (map) { Lines(c,map,c.bounds.size.width); Lines(row,map,row.bounds.size.width); }
        }
    }
    UIView *icon = Part(row,"iconView");
    if (!Visible(icon)) icon = Part(row,"iconImageView");
    UIView *title = Part(row,"labelStackView");
    if (!Visible(title)) title = Part(row,"titleLabel");
    if (!Visible(icon)) {
        UIView *secureSlot = Part(row,"securePasteButtonSlotView");
        icon = FindImageCarrier(secureSlot, 6);
    }
    if (!Visible(icon)) {
        UIView *candidate = Part(row,"trailingImageView");
        if (![candidate isKindOfClass:UIImageView.class] || !((UIImageView *)candidate).image ||
            candidate.bounds.size.width < 14 || candidate.bounds.size.width > 48 ||
            candidate.bounds.size.height < 14 || candidate.bounds.size.height > 48 ||
            Visible(Part(row,"accessoryButton"))) return;
        icon = candidate;
    }
    if (!Visible(title) || ([title isKindOfClass:UILabel.class] && (((UILabel *)title).attributedText.length &&
        [((UILabel *)title).attributedText attribute:NSAttachmentAttributeName atIndex:0 effectiveRange:NULL]))) return;
    if (!Visible(icon) || icon == title || [icon isDescendantOfView:title] ||
        [title isDescendantOfView:icon] || [icon isKindOfClass:UIControl.class] ||
        !CGAffineTransformIsIdentity(icon.transform) || !CGAffineTransformIsIdentity(title.transform)) return;
    if ([icon isKindOfClass:UIImageView.class] && !((UIImageView *)icon).image) return;
    CGRect b=row.bounds, i=[icon convertRect:icon.bounds toView:row], t=[title convertRect:title.bounds toView:row];
    if (i.size.width > 48 || i.size.height > 48 || CGRectIsEmpty(b)) return;
    CGFloat left=CGRectGetMinX(b)+16, right=CGRectGetMaxX(b)-16;
    const char *parts[]={"leadingImageView","decorationImageView","trailingView","accessoryButton","trailingImageView"};
    for (auto name : parts) {
        UIView *v=Part(row,name);
        if (!Visible(v) || v==icon || v==title || [v isDescendantOfView:icon] || [icon isDescendantOfView:v] || [v isDescendantOfView:title]) continue;
        if ([v isKindOfClass:UIImageView.class] && !((UIImageView *)v).image) continue;
        CGRect r=[v convertRect:v.bounds toView:row];
        if (CGRectGetMidX(r) < CGRectGetMidX(b)) left=MAX(left,CGRectGetMaxX(r)+6);
        else right=MIN(right,CGRectGetMinX(r)-6);
    }
    i.origin.x = left;
    t.origin.x = CGRectGetMaxX(i)+12;
    t.size.width = right-t.origin.x;
    if (t.size.width < 36 || !isfinite(t.size.width)) return;
    CGRect a=[row convertRect:i toView:icon.superview], d=[row convertRect:t toView:title.superview];
    if ((icon.superview.clipsToBounds && !CGRectContainsRect(icon.superview.bounds,a)) ||
        (title.superview.clipsToBounds && !CGRectContainsRect(title.superview.bounds,d))) return;
    if (!CGRectEqualToRect(icon.frame,a)) icon.frame=a;
    if (!CGRectEqualToRect(title.frame,d)) title.frame=d;
}
static void Pill(L3MenuState *s, UICollectionViewCell *cell, BOOL show) {
    if (!cell || !s) return;
    UIView *pill = objc_getAssociatedObject(cell,&pillKey);
    if (cell.window && s.list.window) {
        L3Changes *map = objc_getAssociatedObject(cell,&rowKey);
        if (!map) {
            [s.rows addObject:cell];
            map = [NSMapTable weakToStrongObjectsMapTable];
            objc_setAssociatedObject(cell,&rowKey,map,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (cfg.pill) Clear(map,cell);
        RowDecorations(cell,cell,map,pill,7);
        CellGlow(s,cell,show);
    }
    if (!cfg.pill || !cell.window || !show) {
        Fade(pill, NO, .08, .20); return;
    }
    UIView *host = cell.contentView;
    if (!host) return;
    if (host.bounds.size.width <= 12 || host.bounds.size.height <= 5) return;
    if (!pill) {
        pill = Decoration(); pill.backgroundColor = [UIColor.labelColor colorWithAlphaComponent:.14];
        objc_setAssociatedObject(cell,&pillKey,pill,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (pill.superview != host) {
        if (!s.pills) s.pills = [NSHashTable weakObjectsHashTable];
        [s.pills addObject:pill]; [host insertSubview:pill atIndex:0];
    }
    CGRect frame = CGRectInset(host.bounds,6,2.5);
    if (!CGRectEqualToRect(pill.frame,frame)) pill.frame = frame;
    CGFloat corner = MIN(frame.size.height,frame.size.width)*.5;
    if (pill.layer.cornerRadius != corner) pill.layer.cornerRadius = corner;
    Fade(pill, YES, .08, .20);
}
static void SyncCell(UICollectionViewCell *cell) {
    if (!cfg.enabled) return;
    L3MenuState *s = Owner(cell);
    if (s) Pill(s,cell,cell.highlighted || cell.selected || s.active == cell);
}
static void CellLayout(UICollectionViewCell *cell,SEL cmd) {
    ((void(*)(id,SEL))cellLayoutOrig)(cell,cmd); SyncCell(cell);
}
static void Highlight(UICollectionViewCell *cell,SEL cmd,BOOL value) {
    ((void(*)(id,SEL,BOOL))highlightOrig)(cell,cmd,value); SyncCell(cell);
}
static void SelectCell(UICollectionViewCell *cell,SEL cmd,BOOL value) {
    ((void(*)(id,SEL,BOOL))selectedOrig)(cell,cmd,value); SyncCell(cell);
}
static void Reuse(UICollectionViewCell *cell, SEL cmd) {
    L3MenuState *s = Owner(cell);
    if (s.active == cell) s.active = nil;
    CellGlow(s,cell,NO); ResetRow(cell);
    [s.rows removeObject:cell];
    ((void(*)(id,SEL))reuseOrig)(cell,cmd);
    UIView *pill = objc_getAssociatedObject(cell,&pillKey);
    [pill.layer removeAllAnimations]; [pill removeFromSuperview];
    objc_setAssociatedObject(cell,&pillKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void RowEvent(UIView *list, SEL cmd, NSIndexPath *path, BOOL on) {
    ((void(*)(id,SEL,id))(on ? onOrig : offOrig))(list,cmd,path);
    L3MenuState *s = State(list);
    if (!s || ![path isKindOfClass:NSIndexPath.class] || path.length != 2) return;
    UICollectionView *cv = ReadObject(list,"collectionView");
    if (![cv isKindOfClass:UICollectionView.class] || ![cv isDescendantOfView:list]) return;
    UICollectionViewCell *cell = [cv cellForItemAtIndexPath:path];
    if (![cell isKindOfClass:cellClass] || Owner(cell) != s) return;
    if (on) {
        if (s.active != cell) Pill(s,(UICollectionViewCell *)s.active, NO);
        s.active = cell;
    } else if (s.active == cell) s.active = nil;
    Pill(s,cell,on);
}
static void StartRow(UIView *v,SEL cmd,NSIndexPath *p) { RowEvent(v,cmd,p,YES); }
static void EndRow(UIView *v,SEL cmd,NSIndexPath *p) { RowEvent(v,cmd,p,NO); }


static int SepSlot(Class cls) {
    for (int i = 0; i < 4; i++) if (sepClasses[i] && cls == sepClasses[i]) return i;
    for (Class cur = cls; cur; cur = class_getSuperclass(cur))
        for (int i = 0; i < 4; i++) if (sepClasses[i] && cur == sepClasses[i]) return i;
    return -1;
}
static BOOL IsSepClass(UIView *v) {
    if (!v) return NO;
    for (int i = 0; i < 4; i++) if (sepClasses[i] && [v isKindOfClass:sepClasses[i]]) return YES;
    return NO;
}
static BOOL ShouldHideSep(UIView *v) {
    if (!v) return NO;
    EnsureConfig();
    if (!cfg.enabled || !cfg.hideSeparators) return NO;
    int slot = SepSlot(object_getClass(v));
    if (slot == 3 && activeMenuCount <= 0) return NO;
    UIView *host = OwnerList(v);
    if (slot >= 0 && slot <= 2) {
        if (v.superview && !host) return NO;
    } else {
        if (!host || !State(host)) return NO;
    }
    if (!liveSeparators) liveSeparators = [NSHashTable weakObjectsHashTable];
    [liveSeparators addObject:v];
    return YES;
}
static void ForceSepHidden(UIView *v) {
    if (!ShouldHideSep(v)) return;
    if (!v.hidden) v.hidden = YES;
    if (v.alpha != 0) v.alpha = 0;
    for (UIView *sub in v.subviews) {
        if (!sub.hidden) sub.hidden = YES;
        if (sub.alpha != 0) sub.alpha = 0;
    }
}
static void SepSetHidden(UIView *v, SEL cmd, BOOL hidden) {
    int slot = SepSlot(object_getClass(v));
    if (slot < 0 || !sepHiddenOrig[slot]) return;
    if (!hidden && ShouldHideSep(v)) hidden = YES;
    ((void(*)(id,SEL,BOOL))sepHiddenOrig[slot])(v, cmd, hidden);
}
static void SepSetAlpha(UIView *v, SEL cmd, CGFloat alpha) {
    int slot = SepSlot(object_getClass(v));
    if (slot < 0 || !sepAlphaOrig[slot]) return;
    if (alpha > 0 && ShouldHideSep(v)) alpha = 0;
    ((void(*)(id,SEL,CGFloat))sepAlphaOrig[slot])(v, cmd, alpha);
}
static void SepDidMove(UIView *v, SEL cmd) {
    int slot = SepSlot(object_getClass(v));
    if (slot >= 0 && sepWindowOrig[slot]) ((void(*)(id,SEL))sepWindowOrig[slot])(v, cmd);
    ForceSepHidden(v);
}
static void SepApply(UIView *v, SEL cmd, id attrs) {
    int slot = SepSlot(object_getClass(v));
    if (slot >= 0 && sepApplyOrig[slot]) ((void(*)(id,SEL,id))sepApplyOrig[slot])(v, cmd, attrs);
    ForceSepHidden(v);
}
static void ListHairline(UIView *list, SEL cmd) {
    if (hairlineOrig) ((void(*)(id,SEL))hairlineOrig)(list, cmd);
    if (!cfg.enabled || !cfg.hideSeparators) return;
    L3MenuState *s = State(list);
    if (!s) return;
    Lines(list, s.changes, list.bounds.size.width);
    for (UIView *sub in list.subviews) {
        if (IsSepClass(sub) || (Stripe(sub, list.bounds.size.width) && !HasForeground(sub, 6)))
            ForceSepHidden(sub);
    }
}
static void CVLayout(UICollectionView *cv, SEL cmd) {
    if (cvLayoutOrig) ((void(*)(id,SEL))cvLayoutOrig)(cv, cmd);
    if (activeMenuCount <= 0 || !cfg.enabled || !cfg.hideSeparators || !cv.window) return;
    UIView *host = OwnerList(cv);
    if (!host) return;
    L3MenuState *s = State(host);
    CGFloat w = host.bounds.size.width;
    if (s && !s.busy) Lines(cv, s.changes, w);
    for (UIView *sub in cv.subviews) {
        if ([sub isKindOfClass:UICollectionViewCell.class]) continue;
        if (IsSepClass(sub) || (Stripe(sub, w) && !HasForeground(sub, 6))) {
            if (s) Suppress(sub, s.changes);
            ForceSepHidden(sub);
        }
    }
}
static void CVAdded(UICollectionView *cv, SEL cmd, UIView *child) {
    if (cvAddedOrig) ((void(*)(id,SEL,id))cvAddedOrig)(cv, cmd, child);
    if (activeMenuCount <= 0 || !cfg.enabled || !cfg.hideSeparators || [child isKindOfClass:UICollectionViewCell.class]) return;
    UIView *host = OwnerList(cv);
    if (!host) return;
    L3MenuState *s = State(host);
    if (IsSepClass(child) || (Stripe(child, host.bounds.size.width) && !HasForeground(child, 6))) {
        if (s) Suppress(child, s.changes);
        ForceSepHidden(child);
    }
}

// Safari _SFSettingsAlertContentController / _UIPopoverView menu support
static void ClearSafariTree(UIView *v, UIView *root, L3MenuState *s, unsigned depth) {
    if (!depth || !v || v == s.glass || v == s.light) return;
    if ([v isKindOfClass:sfControlClass]) {
        if (cfg.hideSeparators && [v respondsToSelector:sel_registerName("setHidesSeparator:")])
            ((void(*)(id,SEL,BOOL))objc_msgSend)(v, sel_registerName("setHidesSeparator:"), YES);
        UIView *bg = Part(v, "backgroundView");
        if (bg) {
            if (cfg.hideSeparators || cfg.pill) Clear(s.changes, bg);
            if (cfg.hideSeparators) {
                Lines(bg, s.changes, root.bounds.size.width);
                for (UIView *sub in bg.subviews) {
                    if ((sub.bounds.size.height <= 12.0 || sub.bounds.size.width <= 2.5 || [sub isKindOfClass:UIVisualEffectView.class]) && !HasForeground(sub, 4))
                        Suppress(sub, s.changes);
                }
            }
        }
        for (UIView *sub in v.subviews) ClearSafariTree(sub, root, s, depth - 1);
        return;
    }
    if ([v isKindOfClass:UILabel.class] || [v isKindOfClass:UIImageView.class]) return;
    if (cfg.hideSeparators && !HasForeground(v, 4) &&
        ((v.bounds.size.height > 0 && v.bounds.size.height <= 12.0 && v.bounds.size.width >= root.bounds.size.width * 0.35) ||
         (v.bounds.size.width > 0 && v.bounds.size.width <= 2.5 && v.bounds.size.height >= 12.0))) {
        Suppress(v, s.changes);
        return;
    }
    if ([v isKindOfClass:UIScrollView.class] || [v isKindOfClass:UIStackView.class] ||
        v == root || HasCls(v, "Wrapper")) {
        Clear(s.changes, v);
        Lines(v, s.changes, root.bounds.size.width);
    }
    for (UIView *sub in v.subviews) ClearSafariTree(sub, root, s, depth - 1);
}
static void RefreshSafariMenu(UIViewController *vc) {
    if (!NSThread.isMainThread || !vc) return;
    UIView *root = vc.viewIfLoaded;
    if (!root) return;
    EnsureConfig();
    objc_setAssociatedObject(root, &sfHostKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    L3MenuState *s = State(root);
    if (s && s.busy) return;
    if (root.window && !s && (!liveLists || ![liveLists containsObject:root])) {
        if (!liveLists) liveLists = [NSHashTable weakObjectsHashTable];
        [liveLists addObject:root];
    }
    if (!root.window || !cfg.enabled) {
        if (s) {
            s.busy = YES;
            for (UIGestureRecognizer *g in s.watched.allObjects) [g removeTarget:s action:@selector(track:)];
            Undo(s.changes);
            for (UIView *old in s.muted.allObjects) if (old.hidden) old.hidden = NO;
            [s.muted removeAllObjects];
            [s.glass removeFromSuperview]; s.glass = nil;
            [s.light removeFromSuperview]; s.light = nil; s.spot = nil;
            for (UIView *pill in s.pills.allObjects) { [pill.layer removeAllAnimations]; pill.alpha = 0; [pill removeFromSuperview]; }
            if (s.counted) { s.counted = NO; if (activeMenuCount > 0) activeMenuCount--; }
            objc_setAssociatedObject(root, &stateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (!root.window && liveLists) [liveLists removeObject:root];
        return;
    }
    UIView *popover = root.superview;
    while (popover && ![popover isKindOfClass:popoverClass]) popover = popover.superview;
    UIView *glassHost = popover ?: root;
    if (popover) {
        NSHashTable *weakRef = [NSHashTable weakObjectsHashTable];
        [weakRef addObject:vc];
        objc_setAssociatedObject(popover, &sfPopoverKey, weakRef, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!s) {
        s = [L3MenuState new];
        s.list = root;
        s.changes = [NSMapTable weakToStrongObjectsMapTable];
        s.muted = [NSHashTable weakObjectsHashTable];
        objc_setAssociatedObject(root, &stateKey, s, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    s.busy = YES;
    Observe(s, root);
    if (popover) Observe(s, popover);
    CGRect b = root.bounds;
    if (popover) {
        UIView *cv = Part(popover, "contentView");
        if (cv && cv.bounds.size.width > 2 && cv.bounds.size.height > 2)
            b = [cv convertRect:cv.bounds toView:popover];
        else
            b = [root convertRect:root.bounds toView:popover];
    }
    if (s.light) {
        if (!CGRectEqualToRect(s.light.frame, root.bounds)) s.light.frame = root.bounds;
        if (s.light.layer.cornerRadius != Radius(root.bounds)) s.light.layer.cornerRadius = Radius(root.bounds);
    }
    BOOL reduced = UIAccessibilityIsReduceTransparencyEnabled();
    if (!reduced && b.size.width > 2 && b.size.height > 2 && b.size.width <= 1500 && b.size.height <= 2048 &&
        isfinite(b.origin.x) && isfinite(b.origin.y)) {
        BOOL fresh = !s.glass;
        if (fresh) s.glass = (__bridge_transfer UIView *)L3CreatePlatter();
        UIView *glass = s.glass;
        if (glass) {
            BOOL moved = glass.superview != glassHost;
            if (moved) [glassHost insertSubview:glass atIndex:0];
            else if (glassHost.subviews.firstObject != glass) [glassHost sendSubviewToBack:glass];
            BOOL resized = !CGRectEqualToRect(glass.frame, b);
            if (resized) glass.frame = b;
            CGFloat rad = Radius(b);
            BOOL configure = fresh || s.appliedRadius != rad || s.appliedTransparency != cfg.transparency;
            if (configure) {
                s.appliedRadius = rad; s.appliedTransparency = cfg.transparency;
                L3ConfigurePlatter((__bridge void *)glass, rad, cfg.transparency);
            }
            if (moved || resized || configure) [glass layoutIfNeeded];
            uint64_t cfgWord = L3Pack(cfg);
            NSUInteger subCount = root.subviews.count;
            BOOL needWalk = fresh || moved || resized || configure || s.dirty ||
                            !CGRectEqualToRect(s.lastBounds, b) || s.lastSubCount != subCount || s.lastCfgWord != cfgWord;
            if (needWalk) {
                s.dirty = NO;
                s.lastBounds = b;
                s.lastSubCount = subCount;
                s.lastCfgWord = cfgWord;
            Clear(s.changes, root);
            if (popover) {
                Clear(s.changes, popover);
                Align(s.changes, popover, rad, NO);
                for (UIView *mid = root; mid && mid != popover; mid = mid.superview) {
                    Clear(s.changes, mid);
                    Align(s.changes, mid, rad, YES);
                }
                NSMutableSet *found = [NSMutableSet set];
                UIView *pbg = Part(popover, "backgroundView");
                UIView *pshadow = Part(popover, "shadowView");
                if (pbg) [found addObject:pbg];
                if (pshadow) [found addObject:pshadow];
                for (UIView *sub in popover.subviews) {
                    if (sub == glass || [root isDescendantOfView:sub] || [sub isKindOfClass:UIControl.class]) continue;
                    const char *cn = class_getName(object_getClass(sub));
                    if ((cutoutClass && [sub isKindOfClass:cutoutClass]) || [sub isKindOfClass:UIVisualEffectView.class] ||
                        (cn && (strstr(cn, "Popover") || strstr(cn, "Chrome") || strstr(cn, "Background")))) {
                        if (!HasForeground(sub, 6)) [found addObject:sub];
                    }
                }
                for (UIView *old in s.muted.allObjects) {
                    if (![found containsObject:old]) { if (old.hidden) old.hidden = NO; [s.muted removeObject:old]; }
                }
                for (UIView *v in found) {
                    if (!v.hidden) { [s.muted addObject:v]; v.hidden = YES; }
                }
            } else {
                Align(s.changes, root, rad, NO);
            }
            ClearSafariTree(root, root, s, 8);
            }
        }
    }
    if (s.light && root.subviews.lastObject != s.light) [root bringSubviewToFront:s.light];
    s.busy = NO;
}
static void SFPopoverLayout(UIView *popover, SEL cmd) {
    if (sfPopoverLayoutOrig) ((void(*)(id,SEL))sfPopoverLayoutOrig)(popover, cmd);
    if (activeMenuCount <= 0) return;
    NSHashTable *weakRef = objc_getAssociatedObject(popover, &sfPopoverKey);
    UIViewController *vc = weakRef.anyObject;
    if (vc && [vc isKindOfClass:sfContentClass]) RefreshSafariMenu(vc);
}
static void SFAppear(UIViewController *vc, SEL cmd, BOOL animated) {
    if (sfAppearOrig) ((void(*)(id,SEL,BOOL))sfAppearOrig)(vc, cmd, animated);
    RefreshSafariMenu(vc);
}
static void SFLayout(UIViewController *vc, SEL cmd) {
    if (sfLayoutOrig) ((void(*)(id,SEL))sfLayoutOrig)(vc, cmd);
    RefreshSafariMenu(vc);
}
static void SFControlHighlight(UIControl *ctrl, SEL cmd, BOOL value) {
    if (sfCtrlHighlightOrig) ((void(*)(id,SEL,BOOL))sfCtrlHighlightOrig)(ctrl, cmd, value);
    if (!cfg.enabled) return;
    UIView *root = OwnerList(ctrl);
    L3MenuState *s = root ? State(root) : nil;
    if (!s || s.busy) return;
    if (cfg.pill) {
        UIView *pill = objc_getAssociatedObject(ctrl, &pillKey);
        if (!pill) {
            pill = Decoration();
            pill.backgroundColor = [UIColor.labelColor colorWithAlphaComponent:.14];
            objc_setAssociatedObject(ctrl, &pillKey, pill, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (pill.superview != ctrl) {
            if (!s.pills) s.pills = [NSHashTable weakObjectsHashTable];
            [s.pills addObject:pill];
            [ctrl insertSubview:pill atIndex:0];
        }
        CGRect f = CGRectInset(ctrl.bounds, 6, 2.5);
        if (!CGRectEqualToRect(pill.frame, f)) pill.frame = f;
        CGFloat corner = MIN(f.size.height, f.size.width) * .5;
        if (pill.layer.cornerRadius != corner) pill.layer.cornerRadius = corner;
        Fade(pill, value, .08, .20);
        UIView *bg = Part(ctrl, "backgroundView");
        if (bg) bg.hidden = YES;
    }
    if (cfg.glow && !s.tracker) {
        if (value) {
            s.litCell = ctrl;
            Spot(s, [ctrl convertPoint:CGPointMake(CGRectGetMidX(ctrl.bounds), CGRectGetMidY(ctrl.bounds)) toView:root]);
        } else if (ctrl == s.litCell) {
            s.litCell = nil;
            Fade(s.light, NO, .12, .28);
        }
    }
}
static void SuppressSFBg(UIView *bg) {
    if (!bg) return;
    for (UIView *sub in bg.subviews) {
        if ((sub.bounds.size.height <= 12.0 || sub.bounds.size.width <= 2.5 || [sub isKindOfClass:UIVisualEffectView.class]) && !HasForeground(sub, 4))
            sub.hidden = YES;
    }
}
static void SFControlUpdateBg(UIControl *ctrl, SEL cmd) {
    if (sfCtrlBgOrig) ((void(*)(id,SEL))sfCtrlBgOrig)(ctrl, cmd);
    if (!cfg.enabled || !cfg.hideSeparators) return;
    if (OwnerList(ctrl) && [ctrl respondsToSelector:sel_registerName("setHidesSeparator:")])
        ((void(*)(id,SEL,BOOL))objc_msgSend)(ctrl, sel_registerName("setHidesSeparator:"), YES);
    UIView *bg = Part(ctrl, "backgroundView");
    if (bg && OwnerList(ctrl)) SuppressSFBg(bg);
}
static void SFBgLayout(UIView *bg, SEL cmd) {
    if (sfBgLayoutOrig) ((void(*)(id,SEL))sfBgLayoutOrig)(bg, cmd);
    if (!cfg.enabled || !cfg.hideSeparators || !OwnerList(bg)) return;
    SuppressSFBg(bg);
}
static void SFBgSetMode(UIView *bg, SEL cmd, long long mode) {
    if (sfBgModeOrig) ((void(*)(id,SEL,long long))sfBgModeOrig)(bg, cmd, mode);
    if (!cfg.enabled || !cfg.hideSeparators || !OwnerList(bg)) return;
    SuppressSFBg(bg);
}
static void SFUpdateSeparators(UIViewController *vc, SEL cmd) {
    if (sfSepOrig) ((void(*)(id,SEL))sfSepOrig)(vc, cmd);
    if (!cfg.enabled || !cfg.hideSeparators) return;
    UIView *root = vc.viewIfLoaded;
    L3MenuState *s = root ? State(root) : nil;
    if (root && s && !s.busy) ClearSafariTree(root, root, s, 8);
}

static void ApplyMetricsHide(id metrics) {
    if (!metrics) return;
    EnsureConfig();
    NSMutableDictionary *saved = objc_getAssociatedObject(metrics, &metricsSavedKey);
    SEL selItemH = sel_registerName("itemSeparatorHeight");
    SEL selSetItemH = sel_registerName("setItemSeparatorHeight:");
    SEL selSecH = sel_registerName("sectionSeparatorHeight");
    SEL selSetSecH = sel_registerName("setSectionSeparatorHeight:");
    SEL selItemC = sel_registerName("itemSeparatorColor");
    SEL selSetItemC = sel_registerName("setItemSeparatorColor:");
    SEL selSecC = sel_registerName("sectionSeparatorColor");
    SEL selSetSecC = sel_registerName("setSectionSeparatorColor:");
    SEL selItemE = sel_registerName("itemSeparatorBackgroundEffect");
    SEL selSetItemE = sel_registerName("setItemSeparatorBackgroundEffect:");
    SEL selTitleS = sel_registerName("menuTitleAlwaysShowsSeparator");
    SEL selSetTitleS = sel_registerName("setMenuTitleAlwaysShowsSeparator:");

    if (cfg.enabled && cfg.hideSeparators) {
        if (saved && [saved[@"_on"] boolValue]) return;
        if (!saved) {
            saved = [NSMutableDictionary dictionary];
            if ([metrics respondsToSelector:selItemH])
                saved[@"itemH"] = @(((double(*)(id,SEL))objc_msgSend)(metrics, selItemH));
            if ([metrics respondsToSelector:selSecH])
                saved[@"secH"] = @(((double(*)(id,SEL))objc_msgSend)(metrics, selSecH));
            if ([metrics respondsToSelector:selItemC]) {
                id c = ((id(*)(id,SEL))objc_msgSend)(metrics, selItemC);
                saved[@"itemC"] = c ?: NSNull.null;
            }
            if ([metrics respondsToSelector:selSecC]) {
                id c = ((id(*)(id,SEL))objc_msgSend)(metrics, selSecC);
                saved[@"secC"] = c ?: NSNull.null;
            }
            if ([metrics respondsToSelector:selItemE]) {
                id e = ((id(*)(id,SEL))objc_msgSend)(metrics, selItemE);
                saved[@"itemE"] = e ?: NSNull.null;
            }
            if ([metrics respondsToSelector:selTitleS])
                saved[@"titleS"] = @(((BOOL(*)(id,SEL))objc_msgSend)(metrics, selTitleS));
            objc_setAssociatedObject(metrics, &metricsSavedKey, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if ([metrics respondsToSelector:selSetItemH])
            ((void(*)(id,SEL,double))objc_msgSend)(metrics, selSetItemH, 0.0);
        if ([metrics respondsToSelector:selSetSecH])
            ((void(*)(id,SEL,double))objc_msgSend)(metrics, selSetSecH, 0.0);
        if ([metrics respondsToSelector:selSetItemC])
            ((void(*)(id,SEL,id))objc_msgSend)(metrics, selSetItemC, UIColor.clearColor);
        if ([metrics respondsToSelector:selSetSecC])
            ((void(*)(id,SEL,id))objc_msgSend)(metrics, selSetSecC, UIColor.clearColor);
        if ([metrics respondsToSelector:selSetItemE])
            ((void(*)(id,SEL,id))objc_msgSend)(metrics, selSetItemE, nil);
        if ([metrics respondsToSelector:selSetTitleS])
            ((void(*)(id,SEL,BOOL))objc_msgSend)(metrics, selSetTitleS, NO);
        saved[@"_on"] = @YES;
    } else if (saved) {
        if (saved[@"itemH"] && [metrics respondsToSelector:selSetItemH])
            ((void(*)(id,SEL,double))objc_msgSend)(metrics, selSetItemH, [saved[@"itemH"] doubleValue]);
        if (saved[@"secH"] && [metrics respondsToSelector:selSetSecH])
            ((void(*)(id,SEL,double))objc_msgSend)(metrics, selSetSecH, [saved[@"secH"] doubleValue]);
        if (saved[@"itemC"] && [metrics respondsToSelector:selSetItemC]) {
            id c = saved[@"itemC"];
            ((void(*)(id,SEL,id))objc_msgSend)(metrics, selSetItemC, c == NSNull.null ? nil : c);
        }
        if (saved[@"secC"] && [metrics respondsToSelector:selSetSecC]) {
            id c = saved[@"secC"];
            ((void(*)(id,SEL,id))objc_msgSend)(metrics, selSetSecC, c == NSNull.null ? nil : c);
        }
        if (saved[@"itemE"] && [metrics respondsToSelector:selSetItemE]) {
            id e = saved[@"itemE"];
            ((void(*)(id,SEL,id))objc_msgSend)(metrics, selSetItemE, e == NSNull.null ? nil : e);
        }
        if (saved[@"titleS"] && [metrics respondsToSelector:selSetTitleS])
            ((void(*)(id,SEL,BOOL))objc_msgSend)(metrics, selSetTitleS, [saved[@"titleS"] boolValue]);
        objc_setAssociatedObject(metrics, &metricsSavedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
static id ListMetrics(UIView *list, SEL cmd) {
    id m = listMetricsOrig ? ((id(*)(id,SEL))listMetricsOrig)(list, cmd) : nil;
    ApplyMetricsHide(m);
    return m;
}
static id MetricsInit(id self, SEL cmd) {
    id m = metricsInitOrig ? ((id(*)(id,SEL))metricsInitOrig)(self, cmd) : self;
    ApplyMetricsHide(m);
    return m;
}

static void HookRaw(Class cls, SEL sel, IMP next, IMP *saved) {
    if (!cls || !sel || !next || !saved || *saved) return;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    IMP prev = method_getImplementation(m);
    if (!prev || prev == next) return;
    *saved = prev;
    class_replaceMethod(cls, sel, next, method_getTypeEncoding(m));
}

// Install only on the named menu classes, never on an inherited method's owner.
static bool Matches(Class cls, SEL sel, char argument) {
    Method m = cls ? class_getInstanceMethod(cls,sel) : nullptr;
    if (!m || method_getNumberOfArguments(m) != (argument ? 3u : 2u)) return false;
    char code[16] = {};
    method_getReturnType(m,code,sizeof(code));
    if (code[0] != 'v') return false;
    if (!argument) return true;
    method_getArgumentType(m,2,code,sizeof(code));
    return code[0] == argument;
}
static void Install(Class cls,SEL sel,char argument,IMP next,IMP *saved) {
    if (*saved || !Matches(cls,sel,argument)) return;
    Method m = class_getInstanceMethod(cls,sel);
    IMP previous = method_getImplementation(m);
    if (!previous || previous == next) return;
    *saved = previous;
    class_replaceMethod(cls,sel,next,method_getTypeEncoding(m));
}
static void Setup(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // Keep the state name registered across app exits. Seed it from the global domain only here.
        if ([NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"] &&
            notify_register_check(L3_STATE,&stateToken) == NOTIFY_STATUS_OK) {
            NSDictionary *values = L3Preferences();
            if (values) L3Publish(stateToken,L3ConfigFromValues(values));
        }
        listClass = NSClassFromString(@"_UIContextMenuListView");
        menuClass = NSClassFromString(@"_UIContextMenuView");
        cellClass = NSClassFromString(@"_UIContextMenuCell");
        cutoutClass = NSClassFromString(@"_UICutoutShadowView");
        if (![listClass isSubclassOfClass:UIView.class] || !Matches(listClass,@selector(layoutSubviews),0)
            || !Matches(listClass,@selector(didMoveToWindow),0)) return;
        Install(listClass,@selector(layoutSubviews),0,(IMP)Layout,&layoutOrig);
        Install(listClass,@selector(didMoveToWindow),0,(IMP)Window,&windowOrig);
        Install(listClass,@selector(didAddSubview:),'@',(IMP)Added,&addedOrig);
        SEL radius = sel_registerName("_clampedCornerRadius");
        Method method = class_getInstanceMethod(listClass,radius);
        if (method && method_getNumberOfArguments(method)==2 && method_getTypeEncoding(method)[0]==@encode(CGFloat)[0] && !radiusOrig) {
            radiusOrig = method_getImplementation(method);
            if (radiusOrig && radiusOrig != (IMP)MenuRadius)
                class_replaceMethod(listClass,radius,(IMP)MenuRadius,method_getTypeEncoding(method));
        }
        Class content = NSClassFromString(@"_UIContextMenuCellContentView");
        if ([content isSubclassOfClass:UIView.class])
            Install(content,@selector(layoutSubviews),0,(IMP)ContentLayout,&contentOrig);
        Class menu = menuClass;
        if ([menu isSubclassOfClass:UIView.class]) {
            Install(menu,@selector(didAddSubview:),'@',(IMP)MenuAdded,&menuAddedOrig);
            Install(menu,sel_registerName("_handleSelectionGesture:"),'@',(IMP)Gesture,&gestureOrig);
        }
        Class cell = cellClass;
        if (![cell isSubclassOfClass:UICollectionViewCell.class]) return;
        Install(cell,@selector(prepareForReuse),0,(IMP)Reuse,&reuseOrig);
        if (!reuseOrig) return;
        Install(cell,@selector(layoutSubviews),0,(IMP)CellLayout,&cellLayoutOrig);
        Install(cell,@selector(setHighlighted:),@encode(BOOL)[0],(IMP)Highlight,&highlightOrig);
        Install(cell,@selector(setSelected:),@encode(BOOL)[0],(IMP)SelectCell,&selectedOrig);
        SEL on = sel_registerName("highlightItemAtIndexPath:");
        SEL off = sel_registerName("unHighlightItemAtIndexPath:");
        if (Matches(listClass,on,'@') && Matches(listClass,off,'@')) {
            Install(listClass,on,'@',(IMP)StartRow,&onOrig);
            Install(listClass,off,'@',(IMP)EndRow,&offOrig);
        }
        HookRaw(listClass, sel_registerName("_updatePlatterHairline"), (IMP)ListHairline, &hairlineOrig);
        HookRaw(listClass, sel_registerName("_platformMetrics"), (IMP)ListMetrics, &listMetricsOrig);
        Class metricsClass = NSClassFromString(@"_UIContextMenuPlatformMetrics");
        if (metricsClass) HookRaw(metricsClass, @selector(init), (IMP)MetricsInit, &metricsInitOrig);
        const char *sepNames[4] = {
            "_UIContextMenuSeparatorView",
            "_UIContextMenuReusableSeparatorView",
            "_UIContextMenuGradientMaskSectionSeparatorView",
            "_UICollectionViewListSeparatorView"
        };
        for (int i = 0; i < 4; i++) {
            sepClasses[i] = NSClassFromString([NSString stringWithUTF8String:sepNames[i]]);
            if (![sepClasses[i] isSubclassOfClass:UIView.class]) { sepClasses[i] = nil; continue; }
            HookRaw(sepClasses[i], @selector(setHidden:), (IMP)SepSetHidden, &sepHiddenOrig[i]);
            HookRaw(sepClasses[i], @selector(setAlpha:), (IMP)SepSetAlpha, &sepAlphaOrig[i]);
            HookRaw(sepClasses[i], @selector(didMoveToWindow), (IMP)SepDidMove, &sepWindowOrig[i]);
            HookRaw(sepClasses[i], @selector(applyLayoutAttributes:), (IMP)SepApply, &sepApplyOrig[i]);
        }
        HookRaw(UICollectionView.class, @selector(layoutSubviews), (IMP)CVLayout, &cvLayoutOrig);
        HookRaw(UICollectionView.class, @selector(didAddSubview:), (IMP)CVAdded, &cvAddedOrig);
        popoverClass = NSClassFromString(@"_UIPopoverView");
        sfContentClass = NSClassFromString(@"_SFSettingsAlertContentController");
        sfControlClass = NSClassFromString(@"_SFSettingsAlertControl");
        sfBgClass = NSClassFromString(@"_SFSettingsAlertItemBackgroundView");
        if (popoverClass && sfContentClass && sfControlClass) {
            HookRaw(popoverClass, @selector(layoutSubviews), (IMP)SFPopoverLayout, &sfPopoverLayoutOrig);
            HookRaw(sfContentClass, @selector(viewWillAppear:), (IMP)SFAppear, &sfAppearOrig);
            HookRaw(sfContentClass, @selector(viewDidLayoutSubviews), (IMP)SFLayout, &sfLayoutOrig);
            HookRaw(sfControlClass, @selector(setHighlighted:), (IMP)SFControlHighlight, &sfCtrlHighlightOrig);
            HookRaw(sfContentClass, sel_registerName("_updateSeparators"), (IMP)SFUpdateSeparators, &sfSepOrig);
            HookRaw(sfControlClass, sel_registerName("_updateBackgroundView"), (IMP)SFControlUpdateBg, &sfCtrlBgOrig);
            if (sfBgClass) {
                HookRaw(sfBgClass, @selector(layoutSubviews), (IMP)SFBgLayout, &sfBgLayoutOrig);
                HookRaw(sfBgClass, sel_registerName("setMode:"), (IMP)SFBgSetMode, &sfBgModeOrig);
            }
        }
    });
}
__attribute__((constructor)) static void L3Initialize(void) {
    @autoreleasepool {
        NSBundle *bundle = NSBundle.mainBundle;
        if (![bundle.bundleIdentifier isEqualToString:@"com.apple.springboard"] &&
            ![bundle.bundlePath.pathExtension isEqualToString:@"app"]) return;
        dispatch_async(dispatch_get_main_queue(), ^{ Setup(); });
    }
}
