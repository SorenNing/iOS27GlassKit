// Cached UIKit private class pointers (_UIBarBackground, _UINavigationBarContentView, _UIButtonBarButton) are resolved once in GSMain.mm.
// Navigation bar (global across all apps — welded synchronously, zero delay, zero fallback):
// 1. Weld full-width GlassPlatter onto _UIBarBackground (with FlexibleWidth|FlexibleHeight).
// 2. Place all nav button GlassPlatter pills/circles inside a dedicated GSUNavPillsHost
//    inserted in UINavigationBar strictly BETWEEN _UIBarBackground and _UINavigationBarContentView,
//    so button text/icons are physically always above glass and can NEVER be covered.
// 3. During push/pop/interactive transitions, run a short-lived CADisplayLink (invalidated as
//    soon as the transition settles, 0 idle overhead) that tracks each button's live
//    presentationLayer geometry & foreground content opacity, and guards against large-title
//    morph spillover — eliminating both ghost empty pills on pop and misplaced pills on push.
// 4. Plan 1: Lock navigation bar & button tint/title/text color to adaptive UIColor.labelColor
//    (pure black in light mode, pure white in dark mode) at both layout and setter level
//    so UIKit system blue never flashes back.
@class GSUNavMaterial;
@class GSUNavState;
static void navGS(UIView *view);
static void toolbarGS(UIView *view);
static void gsEnforceNavPillsHostOrderGS(UINavigationBar *bar);
static void navTitleAlphaChangedGS(UIView *view);
static void navTransitionKickGS(UIView *view);
static void navTransitionKickIfActiveGS(UIView *view);
static void navButtonWillMoveGS(UIView *btn,UIView *newSuperview);
static void navButtonStateChangedGS(UIView *btn);
static void releaseNavMaterialGS(GSUNavMaterial *material);
static void syncNavTransitionFrameGS(GSUNavState *state);

@interface UIVisualEffectView (GSUBackgroundEffects)
@property(nonatomic,copy) NSArray<UIVisualEffect *> *backgroundEffects;
@end

@interface GSUNavMaterial : NSObject
@property(nonatomic,weak) UIView *owner;
@property(nonatomic,weak) UIView *host;
@property(nonatomic,weak) UIVisualEffectView *view;
@property(nonatomic,strong) UIVisualEffect *originalEffect;
@property(nonatomic,copy) NSArray<UIVisualEffect *> *originalBgEffects;
@property(nonatomic) BOOL usedBgEffects;
@property(nonatomic) BOOL active;
@end
@implementation GSUNavMaterial
@end

@interface GSUNavPillsHost : UIView
@end
@implementation GSUNavPillsHost
- (UIView *)hitTest:(__unused CGPoint)point withEvent:(__unused UIEvent *)event { return nil; }
@end

@interface GSUNavButtonPlatter : NSObject
@property(nonatomic,weak) UIView *button;
@property(nonatomic,strong) UIView *pill;
@property(nonatomic) BOOL tinted;
@property(nonatomic) BOOL inBarHost;
@property(nonatomic) CGFloat lastRadius;
@end
@implementation GSUNavButtonPlatter
@end

@interface GSUNavLinkProxy : NSObject
@property(nonatomic,weak) GSUNavState *state;
- (void)tick:(CADisplayLink *)link;
@end

@interface GSUNavState : NSObject
@property(nonatomic,weak) UIView *owner;
@property(nonatomic,weak) UIView *barBgHost;
@property(nonatomic,strong) GSUNavPillsHost *pillsHost;
@property(nonatomic,strong) NSMutableArray<GSUNavMaterial *> *materials;
@property(nonatomic,strong) NSMutableArray<GSUNavButtonPlatter *> *buttons;
@property(nonatomic,strong) CADisplayLink *displayLink;
@property(nonatomic) CFTimeInterval linkDeadline;
@property(nonatomic) CFTimeInterval linkHardDeadline;
@property(nonatomic) NSInteger calmFrames;
@property(nonatomic) BOOL toolbarSettleQueued;
@property(nonatomic) CGRect lastToolbarBounds;
@property(nonatomic) NSUInteger lastToolbarBtnCount;
- (void)stopDisplayLink;
@end

@implementation GSUNavLinkProxy
- (void)tick:(CADisplayLink *)link {
    GSUNavState *st=self.state;
    if(!st){[link invalidate];return;}
    syncNavTransitionFrameGS(st);
}
@end

@implementation GSUNavState
- (void)stopDisplayLink {
    if(_displayLink){
        [_displayLink invalidate];
        _displayLink=nil;
    }
    _linkDeadline=0;
    _linkHardDeadline=0;
    _calmFrames=0;
}
- (void)dealloc {
    CADisplayLink *dl=_displayLink;
    _displayLink=nil;
    NSArray<GSUNavMaterial *> *mlist=[_materials copy];
    NSArray<GSUNavButtonPlatter *> *blist=[_buttons copy];
    UIView *bg=_barBgHost;
    UIView *ph=_pillsHost;
    void (^cleanup)(void)=^{
        if(dl)[dl invalidate];
        for(GSUNavMaterial *m in mlist)releaseNavMaterialGS(m);
        for(GSUNavButtonPlatter *b in blist){
            if(b.pill)[b.pill removeFromSuperview];
            if(!b.inBarHost && b.button)GSPlatterRemove(b.button);
        }
        if(ph)[ph removeFromSuperview];
        if(bg)GSPlatterRemove(bg);
    };
    if(NSThread.isMainThread)cleanup();
    else if(dl || mlist.count || blist.count || bg || ph)dispatch_async(dispatch_get_main_queue(),cleanup);
}
@end

static char navStateKey,navMaterialKey,navBreakerKey,navOrderBreakerKey,navTitleBreakerKey;
static BOOL gNavRestoringColor=NO;
static BOOL gNavBypassVevHook=NO;
static BOOL gNavEnforcingHostOrder=NO;
static NSHashTable<UIView *> *navManagedGS(void){
    static NSHashTable<UIView *> *owners;static dispatch_once_t once;
    dispatch_once(&once,^{owners=[NSHashTable weakObjectsHashTable];});
    return owners;
}
static void navSettingsChangedGS(void){
    for(UIView *owner in navManagedGS().allObjects){
        if([owner isKindOfClass:UIToolbar.class])toolbarGS(owner);
        else navGS(owner);
    }
}
static BOOL navRectGS(CGRect r){
    return !CGRectIsNull(r) && !CGRectIsInfinite(r) && !CGRectIsEmpty(r) &&
        isfinite(r.origin.x) && isfinite(r.origin.y) && isfinite(r.size.width) && isfinite(r.size.height);
}
static UINavigationController *navControllerForBarGS(UINavigationBar *bar){
    NSInteger budget=12;
    for(UIResponder *r=bar;r && budget-->0;r=r.nextResponder){
        if([r isKindOfClass:UINavigationController.class])return (UINavigationController *)r;
        if([r isKindOfClass:UIWindow.class])break;
    }
    return nil;
}
static BOOL navBarInTransitionGS(UINavigationBar *bar){
    if(!bar)return NO;
    UINavigationController *nc=navControllerForBarGS(bar);
    if(nc && nc.transitionCoordinator)return YES;
    if(bar.layer.animationKeys.count>0)return YES;
    Class cvCls=gsClsNavBarContentGS();
    if(cvCls){
        for(UIView *sub in bar.subviews){
            if([sub isKindOfClass:cvCls]){
                if(sub.layer.animationKeys.count>0)return YES;
                for(UIView *c in sub.subviews){
                    if(c.layer.animationKeys.count>0)return YES;
                    for(UIView *gc in c.subviews){
                        if(gc.layer.animationKeys.count>0)return YES;
                    }
                }
            }
        }
    }
    return NO;
}
static BOOL gsIsNavButtonScopeGS(UIView *v){
    if(!v || gNavRestoringColor || !gGSNavOn || gsIsPlatterViewGS(v))return NO;
    Class photoCls=gsClsPhotoOverlayBtnGS();
    Class bbbCls=gsClsButtonBarButtonGS();
    Class stackCls=gsClsButtonBarStackGS();
    Class modCls=gsClsModernBarButtonGS();
    Class tabOvCls=gsClsTabOverviewToolbarGS();
    BOOL inBtn=NO;
    BOOL disabledCtrl=NO;
    UIView *cur=v;
    for(NSInteger i=0;i<10 && cur;i++,cur=cur.superview){
        if([cur isKindOfClass:UITableViewCell.class] || [cur isKindOfClass:UICollectionViewCell.class] ||
           [cur isKindOfClass:UIScrollView.class])return NO;
        if(photoCls && [cur isKindOfClass:photoCls])return NO;
        if([cur isKindOfClass:UISearchBar.class] || [cur isKindOfClass:UISegmentedControl.class] ||
           [cur isKindOfClass:UISlider.class] || [cur isKindOfClass:UISwitch.class])return NO;
        if([cur isKindOfClass:UIControl.class]){
            if(!((UIControl *)cur).enabled)disabledCtrl=YES;
            inBtn=YES;
        }else if((bbbCls && [cur isKindOfClass:bbbCls]) ||
                 (stackCls && [cur isKindOfClass:stackCls]) ||
                 (modCls && [cur isKindOfClass:modCls])){
            inBtn=YES;
        }
        if([cur isKindOfClass:UINavigationBar.class]){
            if(disabledCtrl && [v isKindOfClass:UILabel.class])return NO;
            return inBtn || (cur==v);
        }
        if([cur isKindOfClass:UIToolbar.class] || (tabOvCls && [cur isKindOfClass:tabOvCls])){
            UIWindow *w=cur.window;
            if(w){
                Class wc=object_getClass(w);
                if(gsClassNameContainsGS(wc,"Keyboard") || gsClassNameContainsGS(wc,"TextEffects"))return NO;
            }
            if(disabledCtrl && [v isKindOfClass:UILabel.class])return NO;
            return inBtn || (cur==v);
        }
    }
    return NO;
}
static BOOL navArrayHasBlurGS(NSArray<UIVisualEffect *> *arr){
    for(UIVisualEffect *e in arr)if([e isKindOfClass:UIBlurEffect.class])return YES;
    return NO;
}
static void releaseNavMaterialGS(GSUNavMaterial *m){
    UIVisualEffectView *v=m.view;
    if(v){
        BOOL prev=gNavBypassVevHook;gNavBypassVevHook=YES;
        [UIView performWithoutAnimation:^{
            if(m.usedBgEffects && [v respondsToSelector:@selector(setBackgroundEffects:)]){
                if(!v.backgroundEffects.count && m.originalBgEffects.count)v.backgroundEffects=m.originalBgEffects;
            }else if(!v.effect && m.originalEffect){
                v.effect=m.originalEffect;
            }
        }];
        gNavBypassVevHook=prev;
        if(objc_getAssociatedObject(v,&navMaterialKey)==m)
            objc_setAssociatedObject(v,&navMaterialKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if(m.host)GSPlatterRemove(m.host);
    m.view=nil;m.owner=nil;m.host=nil;m.originalEffect=nil;m.originalBgEffects=nil;m.active=NO;
}
static void gsNavRestoreLabelColorGS(UIView *v,NSInteger depth){
    if(!v || depth<=0 || gsIsPlatterViewGS(v))return;
    BOOL prev=gNavRestoringColor;gNavRestoringColor=YES;
    if(v.tintColor && [v.tintColor isEqual:UIColor.labelColor])v.tintColor=nil;
    if([v isKindOfClass:UIButton.class]){
        UIButton *b=(UIButton *)v;
        if([[b titleColorForState:UIControlStateNormal] isEqual:UIColor.labelColor])[b setTitleColor:nil forState:UIControlStateNormal];
        if([[b titleColorForState:UIControlStateHighlighted] isEqual:UIColor.labelColor])[b setTitleColor:nil forState:UIControlStateHighlighted];
    }else if([v isKindOfClass:UILabel.class]){
        UILabel *l=(UILabel *)v;
        if([l.textColor isEqual:UIColor.labelColor])l.textColor=nil;
    }
    gNavRestoringColor=prev;
    for(UIView *c in v.subviews)gsNavRestoreLabelColorGS(c,depth-1);
}
static void restoreNavGS(UIView *owner){
    GSUNavState *state=objc_getAssociatedObject(owner,&navStateKey);
    if(!state)return;
    [state stopDisplayLink];
    for(GSUNavMaterial *m in state.materials)releaseNavMaterialGS(m);
    [state.materials removeAllObjects];
    for(GSUNavButtonPlatter *b in state.buttons){
        if(b.pill){[b.pill removeFromSuperview];b.pill=nil;}
        if(b.button){
            if(!b.inBarHost)GSPlatterRemove(b.button);
            if(b.tinted)gsNavRestoreLabelColorGS(b.button,6);
        }
    }
    [state.buttons removeAllObjects];
    if(state.pillsHost){[state.pillsHost removeFromSuperview];state.pillsHost=nil;}
    if(state.barBgHost){GSPlatterRemove(state.barBgHost);state.barBgHost=nil;}
    if([owner isKindOfClass:UIToolbar.class]){
        for(UIView *sub in owner.subviews){
            if([sub isKindOfClass:gsClsUIBarBackgroundGS()] && sub.alpha<0.99){
                [UIView performWithoutAnimation:^{sub.alpha=1.0;}];
            }
        }
    }
    if([owner isKindOfClass:UINavigationBar.class]){
        Class pbCls=NSClassFromString(@"LGProgressiveBlurView");
        SEL rmSel=NSSelectorFromString(@"removeFromBarBackground:");
        for(UIView *sub in owner.subviews){
            if(sub.layer.zPosition==1.0)sub.layer.zPosition=0.0;
            if([sub isKindOfClass:gsClsUIBarBackgroundGS()] && pbCls && [pbCls respondsToSelector:rmSel]){
                ((void(*)(id,SEL,id))objc_msgSend)(pbCls,rmSel,sub);
            }
        }
    }
    if([owner isKindOfClass:UINavigationBar.class] || [owner isKindOfClass:UIToolbar.class])gsNavRestoreLabelColorGS(owner,1);
    objc_setAssociatedObject(owner,&navStateKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static GSUNavState *ensureNavStateGS(UIView *owner){
    GSUNavState *state=objc_getAssociatedObject(owner,&navStateKey);
    if(!state){
        state=[GSUNavState new];
        state.owner=owner;
        state.materials=[NSMutableArray array];
        state.buttons=[NSMutableArray array];
        objc_setAssociatedObject(owner,&navStateKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}
static void startNavDisplayLinkGS(UINavigationBar *bar,GSUNavState *state,CFTimeInterval duration){
    if(!bar || !state || !bar.window)return;
    CFTimeInterval now=CACurrentMediaTime();
    CFTimeInterval until=now+duration;
    if(until>state.linkDeadline)state.linkDeadline=until;
    CFTimeInterval hardCap=now+MAX(duration+0.65,1.2);
    if(hardCap>state.linkHardDeadline)state.linkHardDeadline=hardCap;
    state.calmFrames=0;
    if(!state.displayLink){
        GSUNavLinkProxy *proxy=[GSUNavLinkProxy new];
        proxy.state=state;
        CADisplayLink *dl=[CADisplayLink displayLinkWithTarget:proxy selector:@selector(tick:)];
        [dl addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
        state.displayLink=dl;
    }
}
// Strictly keep GSUNavPillsHost below EVERY foreground subview of UINavigationBar
// (_UINavigationBarContentView, _UINavigationBarLargeTitleView, clipping wrappers, etc.)
// and above _UIBarBackground so button/title glass can NEVER cover labels or icons.
static void gsEnforceNavPillsHostOrderGS(UINavigationBar *bar){
    if(!bar || gNavEnforcingHostOrder || !gGSNavOn)return;
    GSUNavState *state=objc_getAssociatedObject(bar,&navStateKey);
    GSUNavPillsHost *host=state.pillsHost;
    if(!host || host.superview!=bar)return;
    NSArray<UIView *> *subs=bar.subviews;
    Class bgCls=gsClsUIBarBackgroundGS();
    NSUInteger hIdx=NSNotFound,bgIdx=NSNotFound,firstFgIdx=NSNotFound;
    UIView *barBg=nil,*firstFg=nil;
    for(NSUInteger idx=0;idx<subs.count;idx++){
        UIView *s=subs[idx];
        if(s==host){
            hIdx=idx;
        }else if(bgCls && [s isKindOfClass:bgCls]){
            if(!barBg){barBg=s;bgIdx=idx;}
        }else if(!firstFg){
            firstFg=s;firstFgIdx=idx;
        }
    }
    if(hIdx==NSNotFound)return;
    // Always keep foreground subviews strictly above GSUNavPillsHost in CoreAnimation
    // via zPosition (zero layout/subview churn, immune to UIKit _enforceLayoutOrdering).
    if(host.layer.zPosition!=0.0)host.layer.zPosition=0.0;
    for(UIView *s in subs){
        if(s==host)continue;
        if(bgCls && [s isKindOfClass:bgCls])continue;
        if(s.layer.zPosition<1.0)s.layer.zPosition=1.0;
    }
    BOOL needBelowFg=(firstFg && hIdx>firstFgIdx);
    BOOL needAboveBg=(!needBelowFg && barBg && hIdx<bgIdx && (firstFgIdx==NSNotFound || bgIdx<firstFgIdx));
    if(!needBelowFg && !needAboveBg)return;
    if(!gsCircuitCheckGS(bar,&navOrderBreakerKey,60,1.0,@"nav-order"))return;
    gNavEnforcingHostOrder=YES;
    [UIView performWithoutAnimation:^{
        if(needBelowFg)[bar insertSubview:host belowSubview:firstFg];
        else if(needAboveBg)[bar insertSubview:host aboveSubview:barBg];
    }];
    gNavEnforcingHostOrder=NO;
}
// Ensure GSUNavPillsHost lives in UINavigationBar strictly behind all foreground content
// and above _UIBarBackground so button glass NEVER obscures labels or icons.
static GSUNavPillsHost *ensureNavPillsHostGS(UINavigationBar *bar,GSUNavState *state){
    if(!bar || !state)return nil;
    GSUNavPillsHost *host=state.pillsHost;
    if(!host){
        host=[[GSUNavPillsHost alloc] initWithFrame:bar.bounds];
        host.backgroundColor=UIColor.clearColor;
        host.userInteractionEnabled=NO;
        host.clipsToBounds=NO;
        host.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        state.pillsHost=host;
    }
    Class bgCls=gsClsUIBarBackgroundGS();
    UIView *barBg=nil,*firstFg=nil;
    for(UIView *sub in bar.subviews){
        if(sub==host)continue;
        if(!barBg && bgCls && [sub isKindOfClass:bgCls])barBg=sub;
        else if(!firstFg)firstFg=sub;
    }
    gNavEnforcingHostOrder=YES;
    [UIView performWithoutAnimation:^{
        if(!CGRectEqualToRect(host.frame,bar.bounds))host.frame=bar.bounds;
        if(host.superview!=bar){
            [host removeFromSuperview];
            if(firstFg)[bar insertSubview:host belowSubview:firstFg];
            else if(barBg)[bar insertSubview:host aboveSubview:barBg];
            else [bar insertSubview:host atIndex:0];
        }
    }];
    gNavEnforcingHostOrder=NO;
    gsEnforceNavPillsHostOrderGS(bar);
    return host;
}
static UINavigationBar *navBarForBgVevGS(UIView *vev){
    if(!vev || gNavBypassVevHook || !gGSNavOn)return nil;
    BOOL foundBg=NO;
    UIView *p=vev;
    for(NSInteger i=0;i<6 && p;i++,p=p.superview){
        if(gsIsPlatterViewGS(p) || [p isKindOfClass:GSUNavPillsHost.class])return nil;
        if([p isKindOfClass:UITableViewCell.class] || [p isKindOfClass:UICollectionViewCell.class] ||
           [p isKindOfClass:UIScrollView.class])return nil;
        if([p isKindOfClass:gsClsUIBarBackgroundGS()])foundBg=YES;
        if(foundBg && [p isKindOfClass:UINavigationBar.class]){
            return (UINavigationBar *)p;
        }
    }
    return nil;
}
static void gsSyncBarBgVevPlatterGS(UIVisualEffectView *vev,GSUNavMaterial *m){
    if(!vev || !m)return;
    UIView *target=vev.contentView ?: vev;
    // Requirement 5: NEVER attach a full-width rectangular glass platter to _UIBarBackground.
    GSPlatterRemove(target);
    GSPlatterRemove(vev);
    UIView *barBg=ancestorGS(vev,gsClsUIBarBackgroundGS());
    if(barBg){
        // Hide 1px native bottom hairline shadow inside _UIBarBackground
        for(UIView *sub in barBg.subviews){
            if([sub isKindOfClass:UIImageView.class] && sub.bounds.size.height<=2.0 && sub.alpha>0.01){
                [UIView performWithoutAnimation:^{sub.alpha=0.0;}];
            }
        }
        Class pbCls=NSClassFromString(@"LGProgressiveBlurView");
        SEL syncSel=NSSelectorFromString(@"syncOnBarBackground:");
        if(pbCls && [pbCls respondsToSelector:syncSel]){
            ((void(*)(id,SEL,id))objc_msgSend)(pbCls,syncSel,barBg);
        }
    }
}
static BOOL gsInterceptNavBgEffectsGS(UIVisualEffectView *vev,NSArray<UIVisualEffect *> *effects){
    UINavigationBar *bar=navBarForBgVevGS(vev);
    if(!bar)return NO;
    NSHashTable<UIView *> *owners=navManagedGS();
    if(![owners containsObject:bar])[owners addObject:bar];
    GSUNavState *state=ensureNavStateGS(bar);
    BOOL hasBlur=navArrayHasBlurGS(effects);
    GSUNavMaterial *m=objc_getAssociatedObject(vev,&navMaterialKey);
    if(hasBlur){
        if(!m){
            m=[GSUNavMaterial new];
            m.owner=bar;m.view=vev;m.host=vev;
            objc_setAssociatedObject(vev,&navMaterialKey,m,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [state.materials addObject:m];
        }
        m.usedBgEffects=YES;
        m.originalBgEffects=effects;
        m.active=YES;
        gsSyncBarBgVevPlatterGS(vev,m);
        return YES;
    }
    if(m){
        m.active=NO;
        gsSyncBarBgVevPlatterGS(vev,m);
    }
    return NO;
}
static BOOL gsInterceptNavEffectGS(UIVisualEffectView *vev,UIVisualEffect *effect){
    UINavigationBar *bar=navBarForBgVevGS(vev);
    if(!bar)return NO;
    NSHashTable<UIView *> *owners=navManagedGS();
    if(![owners containsObject:bar])[owners addObject:bar];
    GSUNavState *state=ensureNavStateGS(bar);
    BOOL hasBlur=[effect isKindOfClass:UIBlurEffect.class];
    GSUNavMaterial *m=objc_getAssociatedObject(vev,&navMaterialKey);
    if(hasBlur){
        if(!m){
            m=[GSUNavMaterial new];
            m.owner=bar;m.view=vev;m.host=vev;
            objc_setAssociatedObject(vev,&navMaterialKey,m,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [state.materials addObject:m];
        }
        m.usedBgEffects=NO;
        m.originalEffect=effect;
        m.active=YES;
        gsSyncBarBgVevPlatterGS(vev,m);
        return YES;
    }
    if(m && !m.usedBgEffects){
        m.active=NO;
        gsSyncBarBgVevPlatterGS(vev,m);
    }
    return NO;
}
static void applyBarBgVevsGS(UIView *root,UINavigationBar *bar,GSUNavState *state,NSInteger depth){
    if(!root || depth<=0 || gsIsPlatterViewGS(root) || [root isKindOfClass:GSUNavPillsHost.class])return;
    if([root isKindOfClass:UIVisualEffectView.class]){
        UIVisualEffectView *vev=(UIVisualEffectView *)root;
        BOOL hasDirectBlur=[vev.effect isKindOfClass:UIBlurEffect.class];
        BOOL supportsBg=[vev respondsToSelector:@selector(backgroundEffects)] && [vev respondsToSelector:@selector(setBackgroundEffects:)];
        NSArray<UIVisualEffect *> *bgArr=supportsBg?vev.backgroundEffects:nil;
        BOOL hasBgBlur=navArrayHasBlurGS(bgArr);
        GSUNavMaterial *m=objc_getAssociatedObject(vev,&navMaterialKey);
        if(hasDirectBlur || hasBgBlur){
            if(!m){
                m=[GSUNavMaterial new];
                m.owner=bar;m.view=vev;m.host=vev;
                objc_setAssociatedObject(vev,&navMaterialKey,m,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [state.materials addObject:m];
            }
            if(hasBgBlur){m.usedBgEffects=YES;m.originalBgEffects=bgArr;}
            else{m.usedBgEffects=NO;m.originalEffect=vev.effect;}
            m.active=YES;
            BOOL prev=gNavBypassVevHook;gNavBypassVevHook=YES;
            [UIView performWithoutAnimation:^{
                if(m.usedBgEffects && supportsBg && vev.backgroundEffects.count)vev.backgroundEffects=@[];
                if(vev.effect)vev.effect=nil;
            }];
            gNavBypassVevHook=prev;
            gsSyncBarBgVevPlatterGS(vev,m);
        }else if(m){
            gsSyncBarBgVevPlatterGS(vev,m);
        }
        return;
    }
    for(UIView *c in root.subviews)applyBarBgVevsGS(c,bar,state,depth-1);
}
// Suppress native blur inside a view so GlassPlatter never stacks double blur.
static void suppressNavVevGS(UIView *root,UIView *owner,GSUNavState *state,NSInteger depth){
    if(!root || depth<=0 || gsIsPlatterViewGS(root) || [root isKindOfClass:GSUNavPillsHost.class])return;
    if([root isKindOfClass:UIVisualEffectView.class]){
        UIVisualEffectView *vev=(UIVisualEffectView *)root;
        BOOL hasDirectBlur=[vev.effect isKindOfClass:UIBlurEffect.class];
        BOOL supportsBg=[vev respondsToSelector:@selector(backgroundEffects)] && [vev respondsToSelector:@selector(setBackgroundEffects:)];
        NSArray<UIVisualEffect *> *bgArr=supportsBg?vev.backgroundEffects:nil;
        BOOL hasBgBlur=navArrayHasBlurGS(bgArr);
        if(hasDirectBlur || hasBgBlur){
            GSUNavMaterial *m=objc_getAssociatedObject(vev,&navMaterialKey);
            if(!m){
                m=[GSUNavMaterial new];
                m.owner=owner;m.view=vev;m.host=nil;
                objc_setAssociatedObject(vev,&navMaterialKey,m,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [state.materials addObject:m];
            }
            if(hasBgBlur){m.usedBgEffects=YES;if(!m.originalBgEffects)m.originalBgEffects=bgArr;}
            else if(hasDirectBlur){m.usedBgEffects=NO;if(!m.originalEffect)m.originalEffect=vev.effect;}
            BOOL prev=gNavBypassVevHook;gNavBypassVevHook=YES;
            [UIView performWithoutAnimation:^{
                if(m.usedBgEffects && [vev respondsToSelector:@selector(setBackgroundEffects:)]){
                    if(vev.backgroundEffects.count)vev.backgroundEffects=@[];
                }
                if(vev.effect)vev.effect=nil;
            }];
            gNavBypassVevHook=prev;
        }
        return;
    }
    for(UIView *c in root.subviews)suppressNavVevGS(c,owner,state,depth-1);
}
// Plan 1: Adaptive black/white (labelColor) for navigation & toolbar buttons (text + icons).
static void gsNavApplyLabelColorGS(UIView *v,NSInteger depth){
    if(!v || depth<=0 || gsIsPlatterViewGS(v) || [v isKindOfClass:GSUNavPillsHost.class])return;
    UIColor *fg=UIColor.labelColor;
    BOOL isDisabledCtrl=([v isKindOfClass:UIControl.class] && !((UIControl *)v).enabled);
    if(!v.tintColor || ![v.tintColor isEqual:fg])v.tintColor=fg;
    if([v isKindOfClass:UIButton.class]){
        UIButton *b=(UIButton *)v;
        if(![[b titleColorForState:UIControlStateNormal] isEqual:fg])[b setTitleColor:fg forState:UIControlStateNormal];
        if(![[b titleColorForState:UIControlStateHighlighted] isEqual:fg])[b setTitleColor:fg forState:UIControlStateHighlighted];
        if(![[b titleColorForState:UIControlStateSelected] isEqual:fg])[b setTitleColor:fg forState:UIControlStateSelected];
    }else if([v isKindOfClass:UILabel.class]){
        if(!isDisabledCtrl){
            UILabel *l=(UILabel *)v;
            if(!l.textColor || ![l.textColor isEqual:fg])l.textColor=fg;
        }
    }else if([v isKindOfClass:UIImageView.class]){
        UIImageView *iv=(UIImageView *)v;
        if(!iv.tintColor || ![iv.tintColor isEqual:fg])iv.tintColor=fg;
    }
    if(isDisabledCtrl)return;
    for(UIView *c in v.subviews)gsNavApplyLabelColorGS(c,depth-1);
}
static CGFloat gsNavChainOpacityGS(UIView *leaf,UIView *stopAt,BOOL usePresentation){
    CGFloat op=1.0;
    for(UIView *p=leaf;p && p!=stopAt;p=p.superview){
        if(p.hidden)return 0.0;
        CALayer *ly=usePresentation?(p.layer.presentationLayer ?: p.layer):p.layer;
        if(ly.hidden)return 0.0;
        op*=ly.opacity;
        if(op<0.01)return 0.0;
    }
    return op;
}
static CGRect gsNavConvertRectGS(UIView *fromView,CGRect rect,UIView *toView,BOOL usePresentation){
    if(usePresentation){
        CALayer *src=fromView.layer.presentationLayer ?: fromView.layer;
        CALayer *dst=toView.layer.presentationLayer ?: toView.layer;
        if(src && dst){
            CGRect r=[src convertRect:rect toLayer:dst];
            if(navRectGS(r))return r;
        }
    }
    return [fromView convertRect:rect toView:toView];
}
// Compute tight foreground content rect & live maximum content opacity directly in pillsHost space.
// Track labelBox and imageBox separately so interactive swipe-back split (chevron pinned left while
// back-title slides right) can be detected without stretching a ghost glass pill across top-left.
static void gsNavContentInHostGS(UIView *v,UIView *bar,UIView *pillsHost,NSInteger depth,BOOL usePresentation,CGRect *box,CGRect *labelBox,CGRect *imageBox,BOOL *hasLabel,BOOL *hasNativeBg,CGFloat *maxContentAlpha,CGFloat *maxLabelAlpha,CGFloat *maxImageAlpha,BOOL *anyAnim){
    if(!v || depth<=0 || v.hidden || gsIsPlatterViewGS(v) || [v isKindOfClass:GSUNavPillsHost.class])return;
    if(v.layer.animationKeys.count>0)*anyAnim=YES;
    if([v isKindOfClass:gsClsSystemBgGS()] || [v isKindOfClass:UIVisualEffectView.class]){
        *hasNativeBg=YES;return;
    }
    if([v isKindOfClass:UILabel.class]){
        UILabel *l=(UILabel *)v;
        if(l.text.length || l.attributedText.length){
            CGFloat op=gsNavChainOpacityGS(l,bar,usePresentation);
            if(op>*maxContentAlpha)*maxContentAlpha=op;
            if(maxLabelAlpha && op>*maxLabelAlpha)*maxLabelAlpha=op;
            CGRect r=gsNavConvertRectGS(l,l.bounds,pillsHost,usePresentation);
            if(navRectGS(r) && r.size.width>1 && r.size.height>1){
                *box=CGRectIsEmpty(*box)?r:CGRectUnion(*box,r);
                if(labelBox)*labelBox=CGRectIsEmpty(*labelBox)?r:CGRectUnion(*labelBox,r);
                *hasLabel=YES;
            }
        }
        return;
    }
    if([v isKindOfClass:UIImageView.class]){
        UIImageView *iv=(UIImageView *)v;
        if(iv.image && !gsClassNameEqualsGS(object_getClass(iv),"UISegment")){
            CGFloat op=gsNavChainOpacityGS(iv,bar,usePresentation);
            if(op>*maxContentAlpha)*maxContentAlpha=op;
            if(maxImageAlpha && op>*maxImageAlpha)*maxImageAlpha=op;
            CGRect r=gsNavConvertRectGS(iv,iv.bounds,pillsHost,usePresentation);
            if(navRectGS(r) && r.size.width>1 && r.size.height>1){
                *box=CGRectIsEmpty(*box)?r:CGRectUnion(*box,r);
                if(imageBox)*imageBox=CGRectIsEmpty(*imageBox)?r:CGRectUnion(*imageBox,r);
            }
        }
        if(!v.subviews.count)return;
    }
    for(UIView *c in v.subviews)gsNavContentInHostGS(c,bar,pillsHost,depth-1,usePresentation,box,labelBox,imageBox,hasLabel,hasNativeBg,maxContentAlpha,maxLabelAlpha,maxImageAlpha,anyAnim);
}
static CGRect gsNavButtonPlatterRectGS(CGRect contentBox,CGRect barBoundsInTarget,BOOL hasLabel){
    if(!navRectGS(contentBox))return CGRectZero;
    // Requirement 4: Uniformly enlarge all circular and pill capsules to lush iOS 26/27 44pt height.
    CGFloat minH=44.0;
    CGFloat h=MAX(minH,MIN(46.0,ceil(contentBox.size.height+14.0)));
    CGFloat w;
    if(!hasLabel && contentBox.size.width<=contentBox.size.height+14.0){
        w=h;
    }else{
        w=MAX(h,ceil(contentBox.size.width+28.0));
    }
    CGFloat cx=CGRectGetMidX(contentBox);
    CGFloat cy=CGRectGetMidY(contentBox);
    CGFloat x=round(cx-w*0.5);
    CGFloat y=round(cy-h*0.5);
    if(navRectGS(barBoundsInTarget)){
        CGFloat minX=CGRectGetMinX(barBoundsInTarget)+3.0;
        CGFloat maxX=CGRectGetMaxX(barBoundsInTarget)-3.0;
        if(w>(maxX-minX))w=MAX(h,maxX-minX);
        if(x<minX)x=minX;
        if(x+w>maxX)x=maxX-w;
    }
    return CGRectMake(x,y,w,h);
}
static GSUNavButtonPlatter *ensureNavButtonEntryGS(UIView *btn,GSUNavState *state,BOOL tinted,BOOL inBarHost){
    for(GSUNavButtonPlatter *b in state.buttons){
        if(b.button==btn){
            if(tinted)b.tinted=YES;
            b.inBarHost=inBarHost;
            return b;
        }
    }
    GSUNavButtonPlatter *b=[GSUNavButtonPlatter new];
    b.button=btn;b.tinted=tinted;b.inBarHost=inBarHost;
    [state.buttons addObject:b];
    return b;
}
static void pruneStaleNavPillsGS(UINavigationBar *bar,GSUNavState *state){
    NSMutableIndexSet *dead=[NSMutableIndexSet indexSet];
    [state.buttons enumerateObjectsUsingBlock:^(GSUNavButtonPlatter *b,NSUInteger idx,__unused BOOL *stop){
        if(!b.inBarHost)return;
        UIView *btn=b.button;
        if(!btn || !btn.window || ![btn isDescendantOfView:bar]){
            if(b.pill){[b.pill removeFromSuperview];b.pill=nil;}
            [dead addIndex:idx];
        }else if(btn.hidden || btn.alpha<0.01){
            if(b.pill && b.pill.alpha>0.0)[UIView performWithoutAnimation:^{b.pill.alpha=0.0;}];
        }
    }];
    if(dead.count)[state.buttons removeObjectsAtIndexes:dead];
}
static UISegmentedControl *gsNavFindSegmentedGS(UIView *v,NSInteger depth){
    if(!v || depth<=0)return nil;
    if([v isKindOfClass:UISegmentedControl.class])return (UISegmentedControl *)v;
    for(UIView *c in v.subviews){
        UISegmentedControl *found=gsNavFindSegmentedGS(c,depth-1);
        if(found)return found;
    }
    return nil;
}
static UIColor *gsNavSegCapsuleColorGS(void){
    static UIColor *col=nil;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        col=[UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc){
            if(tc.userInterfaceStyle==UIUserInterfaceStyleDark){
                return [UIColor colorWithWhite:1.0 alpha:0.22];
            }
            return [UIColor colorWithWhite:0.0 alpha:0.13];
        }];
    });
    return col;
}
static CGSize gsNavSegOuterSizeGS(UISegmentedControl *seg){
    if(!seg || !navRectGS(seg.bounds))return CGSizeZero;
    return CGSizeMake(ceil(seg.bounds.size.width+16.0),MAX(40.0,ceil(seg.bounds.size.height+8.0)));
}
static void gsNavStyleSegThumbViewGS(UIView *ind,UISegmentedControl *seg,CGSize outerSize,BOOL isPrimary){
    if(![ind isKindOfClass:UIView.class])return;
    static const NSInteger kSegThumbTag=7391401;
    [UIView performWithoutAnimation:^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        if([ind isKindOfClass:UIImageView.class]){
            UIImageView *iv=(UIImageView *)ind;
            if(iv.image)iv.image=nil;
            if(iv.layer.contents)iv.layer.contents=nil;
        }
        ind.backgroundColor=UIColor.clearColor;
        ind.layer.backgroundColor=UIColor.clearColor.CGColor;
        ind.layer.shadowOpacity=0.0;
        ind.layer.shadowRadius=0.0;
        ind.layer.borderWidth=0.0;
        if(!isPrimary){
            UIView *old=[ind viewWithTag:kSegThumbTag];
            if(old)[old removeFromSuperview];
            if(ind.alpha>0.01)ind.alpha=0.0;
            [CATransaction commit];
            return;
        }
        ind.clipsToBounds=NO;
        if(ind.alpha<0.99)ind.alpha=1.0;
        for(UIView *sub in ind.subviews){
            if(sub.tag==kSegThumbTag)continue;
            Class sc=object_getClass(sub);
            if([sub isKindOfClass:UIImageView.class] || gsClassNameContainsGS(sc,"Shadow") || gsClassNameContainsGS(sc,"Backdrop")){
                if(sub.alpha>0.01)sub.alpha=0.0;
            }
        }
        UIView *cap=[ind viewWithTag:kSegThumbTag];
        if(!cap){
            cap=[[UIView alloc] initWithFrame:ind.bounds];
            cap.tag=kSegThumbTag;
            cap.userInteractionEnabled=NO;
            [ind insertSubview:cap atIndex:0];
        }else if(ind.subviews.firstObject!=cap){
            [ind sendSubviewToBack:cap];
        }
        // Build an exact concentric pill inset uniformly from the outer GlassPlatter capsule
        // (ignores UIKit's inflated 9-slice shadow padding on _selectionIndicatorView.bounds).
        if(seg && navRectGS(seg.bounds) && seg.bounds.size.width>=40.0 && seg.bounds.size.height>=20.0 &&
           outerSize.width>=40.0 && outerSize.height>=28.0 && seg.numberOfSegments>0){
            CGFloat sw=seg.bounds.size.width;
            CGFloat sh=seg.bounds.size.height;
            CGFloat inset=4.0;
            CGFloat capH=MAX(22.0,outerSize.height-2.0*inset);
            CGFloat trackW=MAX(capH,outerSize.width-2.0*inset);
            CGFloat extraHalf=(trackW-sw)*0.5;
            CGPoint indCenterInSeg=(ind.superview==seg)?ind.center:
                (ind.superview?[ind.superview convertPoint:ind.center toView:seg]:CGPointMake(sw*0.5,sh*0.5));
            NSUInteger n=seg.numberOfSegments;
            CGFloat segSlotW=sw/(CGFloat)n;
            if(seg.apportionsSegmentWidthsByContent){
                CGFloat bestDist=1e9;
                for(UIView *sub in seg.subviews){
                    if(gsClassNameEqualsGS(object_getClass(sub),"UISegment") && navRectGS(sub.frame) && sub.frame.size.width>=16.0){
                        CGFloat d=fabs(CGRectGetMidX(sub.frame)-indCenterInSeg.x);
                        if(d<bestDist){bestDist=d;segSlotW=sub.frame.size.width;}
                    }
                }
            }
            CGFloat capW=MAX(capH,segSlotW*(trackW/sw));
            if(capW>trackW)capW=trackW;
            CGFloat normPos=MAX(-1.0,MIN(1.0,(indCenterInSeg.x/sw-0.5)*2.0));
            CGFloat dx=(n>1)?(normPos*extraHalf):0.0;
            CGFloat dy=sh*0.5-indCenterInSeg.y;
            CGRect cf=CGRectMake(round(CGRectGetMidX(ind.bounds)+dx-capW*0.5),
                                 round(CGRectGetMidY(ind.bounds)+dy-capH*0.5),
                                 round(capW),
                                 round(capH));
            if(!CGRectEqualToRect(cap.frame,cf))cap.frame=cf;
            CGFloat r=MIN(cf.size.width,cf.size.height)*0.5;
            if(fabs(cap.layer.cornerRadius-r)>0.25)cap.layer.cornerRadius=r;
            cap.layer.cornerCurve=kCACornerCurveCircular;
            cap.layer.masksToBounds=YES;
            cap.backgroundColor=gsNavSegCapsuleColorGS();
            if(cap.alpha<0.99)cap.alpha=1.0;
        }else if(cap.alpha>0.01){
            cap.alpha=0.0;
        }
        [CATransaction commit];
    }];
}
static void gsNavClearSegmentedBgGS(UISegmentedControl *seg,CGSize outerSize){
    if(!seg)return;
    UIView *lgSeg=[seg viewWithTag:7391499];
    if(lgSeg && !lgSeg.hidden && lgSeg.alpha>0.01)return;
    if(outerSize.width<40.0 || outerSize.height<28.0)outerSize=gsNavSegOuterSizeGS(seg);
    if(seg.clipsToBounds)seg.clipsToBounds=NO;
    UIView *sv=seg.superview;
    if(sv && sv.clipsToBounds){
        Class svc=object_getClass(sv);
        if(gsClassNameContainsGS(svc,"Adaptor") || gsClassNameContainsGS(svc,"TitleControl")){
            sv.clipsToBounds=NO;
        }
    }
    if(seg.backgroundColor!=UIColor.clearColor)seg.backgroundColor=UIColor.clearColor;
    if(seg.layer.backgroundColor && CGColorGetAlpha(seg.layer.backgroundColor)>0.001){
        seg.layer.backgroundColor=UIColor.clearColor.CGColor;
    }
    static Ivar bdIv,selIndIv,selImgIv,hlIndIv,hlImgIv;
    static Ivar segBgIv,segIndIv,segImgIv;
    static dispatch_once_t ivOnce;
    dispatch_once(&ivOnce,^{
        Class sc=UISegmentedControl.class;
        bdIv=class_getInstanceVariable(sc,"_backdropView");
        selIndIv=class_getInstanceVariable(sc,"_selectionIndicatorView");
        selImgIv=class_getInstanceVariable(sc,"_selectionImageView");
        hlIndIv=class_getInstanceVariable(sc,"_highlightIndicatorView");
        hlImgIv=class_getInstanceVariable(sc,"_highlightImageView");
        Class uiseg=NSClassFromString(@"UISegment");
        if(uiseg){
            segBgIv=class_getInstanceVariable(uiseg,"_backgroundView");
            segIndIv=class_getInstanceVariable(uiseg,"_selectionIndicatorView");
            segImgIv=class_getInstanceVariable(uiseg,"_selectionImageView");
        }
    });
    if(bdIv){
        UIView *bd=object_getIvar(seg,bdIv);
        if([bd isKindOfClass:UIView.class] && bd.alpha>0.01)bd.alpha=0.0;
    }
    UIView *selInd=selIndIv?object_getIvar(seg,selIndIv):nil;
    UIView *selImg=selImgIv?object_getIvar(seg,selImgIv):nil;
    UIView *hlInd=hlIndIv?object_getIvar(seg,hlIndIv):nil;
    UIView *hlImg=hlImgIv?object_getIvar(seg,hlImgIv):nil;
    UIView *primary=nil;
    UIView *priCands[2]={selInd,selImg};
    for(int i=0;i<2;i++){
        UIView *cand=priCands[i];
        if([cand isKindOfClass:UIView.class] && cand.superview && navRectGS(cand.bounds) && cand.bounds.size.width>=16.0 && cand.bounds.size.height>=14.0){
            primary=cand;break;
        }
    }
    if(!primary)primary=([selInd isKindOfClass:UIView.class]?selInd:([selImg isKindOfClass:UIView.class]?selImg:nil));
    if(primary)gsNavStyleSegThumbViewGS(primary,seg,outerSize,YES);
    UIView *allInds[4]={selInd,selImg,hlInd,hlImg};
    for(int i=0;i<4;i++){
        UIView *ind=allInds[i];
        if([ind isKindOfClass:UIView.class] && ind!=primary){
            gsNavStyleSegThumbViewGS(ind,seg,outerSize,NO);
        }
    }
    for(UIView *sub in seg.subviews){
        if(sub==selInd || sub==selImg || sub==hlInd || sub==hlImg)continue;
        Class subCls=object_getClass(sub);
        if(gsClassNameEqualsGS(subCls,"UISegment")){
            if(segBgIv){
                UIView *sbg=object_getIvar(sub,segBgIv);
                if([sbg isKindOfClass:UIView.class] && sbg.alpha>0.01)sbg.alpha=0.0;
            }
            if(!primary){
                UIView *sInd=segIndIv?object_getIvar(sub,segIndIv):nil;
                UIView *sImg=segImgIv?object_getIvar(sub,segImgIv):nil;
                UIView *sPri=([sInd isKindOfClass:UIView.class]?sInd:([sImg isKindOfClass:UIView.class]?sImg:nil));
                if(sPri)gsNavStyleSegThumbViewGS(sPri,seg,outerSize,YES);
                if([sImg isKindOfClass:UIView.class] && sImg!=sPri)gsNavStyleSegThumbViewGS(sImg,seg,outerSize,NO);
            }
        }else if(([sub isKindOfClass:UIImageView.class] || [sub isKindOfClass:UIVisualEffectView.class] || gsClassNameContainsGS(subCls,"Backdrop")) &&
                 sub.bounds.size.width>=seg.bounds.size.width*0.45){
            if(sub.alpha>0.01)sub.alpha=0.0;
        }
    }
}
static void gsNavUnifySmallButtonFontGS(UIView *v,NSInteger depth){
    if(!v || depth<=0 || gsIsPlatterViewGS(v) || [v isKindOfClass:GSUNavPillsHost.class])return;
    if([v isKindOfClass:UILabel.class]){
        UILabel *l=(UILabel *)v;
        if(l.text.length && l.text.length<=8 && l.font && l.font.pointSize>=10.0 && l.font.pointSize<16.2){
            // Requirement 2: Normalize undersized nav bar button labels (e.g. Photos "选择") to standard 17pt
            UIFont *target=[UIFont systemFontOfSize:17.0 weight:UIFontWeightRegular];
            if(target && fabs(l.font.pointSize-17.0)>0.5)l.font=target;
        }
        return;
    }
    for(UIView *c in v.subviews)gsNavUnifySmallButtonFontGS(c,depth-1);
}
static void gsAttachButtonFlexGS(UIView *btn,UIView *pill){
    if(!btn || !pill)return;
    Class cls=NSClassFromString(@"LGButtonFlexBehavior");
    SEL sel=NSSelectorFromString(@"attachIfNeededTo:pill:");
    if(cls && [cls respondsToSelector:sel]){
        ((void(*)(id,SEL,id,id))objc_msgSend)(cls,sel,btn,pill);
    }
}
static BOOL updateNavButtonPillLiveGS(GSUNavButtonPlatter *entry,UINavigationBar *bar,GSUNavPillsHost *pillsHost,GSUNavState *state,BOOL usePresentation){
    UIView *btn=entry.button;
    if(!btn || !btn.window || ![btn isDescendantOfView:bar]){
        if(entry.pill){[entry.pill removeFromSuperview];entry.pill=nil;}
        return NO;
    }
    // Requirement 11: UISegmentedControl is owned exclusively by standalone LGSegmentedControl.
    if(gsNavFindSegmentedGS(btn,8)!=nil){
        if(entry.pill){[entry.pill removeFromSuperview];entry.pill=nil;}
        return NO;
    }
    BOOL anyAnim=(btn.layer.animationKeys.count>0);
    // Check live chain opacity from button up to navigation bar.
    CGFloat btnChainAlpha=gsNavChainOpacityGS(btn,bar,usePresentation);
    if(btnChainAlpha<0.02 || !navRectGS(btn.bounds) || btn.bounds.size.width<8 || btn.bounds.size.height<8){
        if(entry.pill && entry.pill.alpha>0.0)[UIView performWithoutAnimation:^{entry.pill.alpha=0.0;}];
        return anyAnim;
    }
    // Locate owning _UINavigationBarContentView to guard against large-title morph spillover.
    UIView *contentView=ancestorGS(btn,gsClsNavBarContentGS());
    CGRect cvRect=CGRectZero;
    if(contentView){
        if(contentView.layer.animationKeys.count>0)anyAnim=YES;
        cvRect=gsNavConvertRectGS(contentView,contentView.bounds,pillsHost,usePresentation);
    }
    CGRect frameInHost=CGRectZero;
    CGRect boxInHost=CGRectZero,labelBox=CGRectZero,imageBox=CGRectZero;
    BOOL hasLabel=NO,hasNativeBg=NO;
    CGFloat maxContentAlpha=0.0,maxLabelAlpha=0.0,maxImageAlpha=0.0;
    CGFloat effAlpha=btnChainAlpha;
    BOOL isTitleCtrl=[btn isKindOfClass:gsClsNavTitleControlGS()] || [btn isKindOfClass:gsClsNavTitleViewGS()];
    BOOL isMergedRightGroup=[btn isKindOfClass:gsClsButtonBarStackGS()];

    gsNavContentInHostGS(btn,bar,pillsHost,6,usePresentation,&boxInHost,&labelBox,&imageBox,&hasLabel,&hasNativeBg,&maxContentAlpha,&maxLabelAlpha,&maxImageAlpha,&anyAnim);
    if(isMergedRightGroup){
        gsNavUnifySmallButtonFontGS(btn,6);
        suppressNavVevGS(btn,bar,state,6);
        // Hide native small gray pill backgrounds inside merged right button group (e.g. Photos "选择" + "•••")
        for(UIView *sub in btn.subviews){
            for(UIView *c in sub.subviews){
                if([c isKindOfClass:gsClsSystemBgGS()] && c.alpha>0.01){
                    [UIView performWithoutAnimation:^{c.alpha=0.0;}];
                }
            }
        }
    }else if(!isTitleCtrl){
        gsNavUnifySmallButtonFontGS(btn,5);
    }
    // Requirement 1: Weld glass 1:1 to button/arrow/title — NEVER kill pill during swipe-back!
    // Follow live chain alpha linearly (no splitGap cut, no 0.25 floor, no t*t drop-off).
    effAlpha=MIN(btnChainAlpha,MAX(maxContentAlpha,0.0));
    if(!usePresentation && [btn isKindOfClass:gsClsNavTitleControlGS()]){
        SEL caSel=NSSelectorFromString(@"contentAlpha");
        if([btn respondsToSelector:caSel]){
            CGFloat ca=((double(*)(id,SEL))objc_msgSend)(btn,caSel);
            if(ca<effAlpha)effAlpha=ca;
        }
    }
    if(effAlpha<0.02){
        if(entry.pill && entry.pill.alpha>0.0)[UIView performWithoutAnimation:^{entry.pill.alpha=0.0;}];
        return anyAnim;
    }
    if(hasNativeBg && !isMergedRightGroup){
        suppressNavVevGS(btn,bar,state,6);
        UIView *sysBg=nil;
        for(UIView *c in btn.subviews){
            if([c isKindOfClass:gsClsSystemBgGS()]){sysBg=c;break;}
        }
        if(sysBg && navRectGS(sysBg.bounds) && sysBg.bounds.size.width>=16 && sysBg.bounds.size.height>=16){
            GSPlatterRemove(sysBg);
            // Hide native gray background so our unified 44pt liquid glass capsule shines cleanly
            if(sysBg.alpha>0.01)[UIView performWithoutAnimation:^{sysBg.alpha=0.0;}];
        }
    }
    if(CGRectIsEmpty(frameInHost)){
        if(CGRectIsEmpty(boxInHost)){
            if(entry.pill && entry.pill.alpha>0.0)[UIView performWithoutAnimation:^{entry.pill.alpha=0.0;}];
            return anyAnim;
        }
        frameInHost=gsNavButtonPlatterRectGS(boxInHost,pillsHost.bounds,hasLabel || isMergedRightGroup);
        // Requirement 1b: Guarantee '<' back chevron left tip is ALWAYS fully enclosed with symmetrical left padding!
        if(!CGRectIsEmpty(imageBox)){
            CGFloat desiredLeft=floor(CGRectGetMinX(imageBox)-12.0);
            if(desiredLeft<2.0)desiredLeft=2.0;
            if(frameInHost.origin.x>desiredLeft){
                CGFloat delta=frameInHost.origin.x-desiredLeft;
                frameInHost.origin.x=desiredLeft;
                frameInHost.size.width+=delta;
            }
        }
        if(!CGRectIsEmpty(labelBox)){
            CGFloat desiredRight=ceil(CGRectGetMaxX(labelBox)+14.0);
            CGFloat maxR=navRectGS(pillsHost.bounds)?(CGRectGetMaxX(pillsHost.bounds)-2.0):desiredRight;
            if(desiredRight>maxR)desiredRight=maxR;
            if(CGRectGetMaxX(frameInHost)<desiredRight){
                frameInHost.size.width=desiredRight-frameInHost.origin.x;
            }
        }
    }
    if(!navRectGS(frameInHost) || frameInHost.size.width<16 || frameInHost.size.height<16){
        if(entry.pill && entry.pill.alpha>0.0)[UIView performWithoutAnimation:^{entry.pill.alpha=0.0;}];
        return anyAnim;
    }
    // Guard against large-title morph spillover: if the pill center drops into the large-title
    // area below _UINavigationBarContentView during push/pop, keep it hidden until in the bar row.
    if(navRectGS(cvRect)){
        CGFloat midY=CGRectGetMidY(frameInHost);
        if(midY>CGRectGetMaxY(cvRect)+8.0 || midY<CGRectGetMinY(cvRect)-8.0){
            if(entry.pill && entry.pill.alpha>0.0)[UIView performWithoutAnimation:^{entry.pill.alpha=0.0;}];
            return anyAnim;
        }
    }
    CGFloat radius=MIN(frameInHost.size.width,frameInHost.size.height)*0.5;
    BOOL pillCreated=NO;
    if(!entry.pill){
        UIView *glass=(__bridge_transfer UIView *)I27GSCreateNavBarPlatter();
        glass.userInteractionEnabled=NO;
        if(!gGSPlatterCls)gGSPlatterCls=glass.class;
        entry.pill=glass;
        entry.lastRadius=-1.0;
        pillCreated=YES;
    }
    UIView *pill=entry.pill;
    BOOL needReparent=(pill.superview!=pillsHost);
    BOOL needFrame=!CGRectEqualToRect(pill.frame,frameInHost);
    BOOL needAlpha=fabs(pill.alpha-effAlpha)>0.01;
    BOOL needRad=fabs(entry.lastRadius-radius)>0.05;
    if(pillCreated || needReparent || needFrame || needAlpha || needRad){
        [UIView performWithoutAnimation:^{
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            if(needReparent){
                [pill removeFromSuperview];
                [pillsHost addSubview:pill];
            }
            if(needFrame)pill.frame=frameInHost;
            if(needAlpha)pill.alpha=effAlpha;
            if(pillCreated || needRad){
                I27GSConfigurePlatter((__bridge void *)pill,radius,24.0,85.0,68.0,55.0);
                entry.lastRadius=radius;
            }
            [CATransaction commit];
        }];
    }
    if(!isTitleCtrl)gsAttachButtonFlexGS(btn,pill);
    return anyAnim;
}
static void applyNavButtonGS(UIView *btn,UINavigationBar *bar,GSUNavState *state){
    if(!btn || !bar)return;
    // Requirement 11: Skip UISegmentedControl (owned by standalone LGSegmentedControl)
    if(gsNavFindSegmentedGS(btn,8)!=nil)return;
    BOOL isPhotoOverlay=[btn isKindOfClass:gsClsPhotoOverlayBtnGS()];
    if(!isPhotoOverlay)gsNavApplyLabelColorGS(btn,6);
    GSUNavPillsHost *pillsHost=ensureNavPillsHostGS(bar,state);
    if(!pillsHost)return;
    GSUNavButtonPlatter *entry=ensureNavButtonEntryGS(btn,state,!isPhotoOverlay,YES);
    // Remove any legacy in-button platter if ever attached.
    GSPlatterRemove(btn);
    BOOL inTrans=navBarInTransitionGS(bar);
    BOOL anyAnim=updateNavButtonPillLiveGS(entry,bar,pillsHost,state,inTrans);
    if(inTrans || anyAnim)startNavDisplayLinkGS(bar,state,0.55);
}
static BOOL gsNavHasVisibleTextOrImageGS(UIView *v,NSInteger depth){
    if(!v || depth<=0 || v.hidden || v.alpha<0.02)return NO;
    if([v isKindOfClass:UILabel.class]){
        UILabel *l=(UILabel *)v;
        if(l.text.length || l.attributedText.length)return YES;
    }
    if([v isKindOfClass:UIImageView.class]){
        UIImageView *iv=(UIImageView *)v;
        if(iv.image)return YES;
    }
    for(UIView *c in v.subviews){
        if(gsNavHasVisibleTextOrImageGS(c,depth-1))return YES;
    }
    return NO;
}
static BOOL gsNavHasTrackedButtonGS(UIView *btn,GSUNavState *state){
    for(GSUNavButtonPlatter *b in state.buttons){
        if(b.button==btn && b.inBarHost)return YES;
    }
    return NO;
}
static BOOL gsNavIsMergeableRightStackGS(UIView *view,UINavigationBar *bar){
    if(!view || !bar || ![view isKindOfClass:gsClsButtonBarStackGS()])return NO;
    CGRect inBar=[view convertRect:view.bounds toView:bar];
    if(!navRectGS(inBar) || CGRectGetMidX(inBar)<bar.bounds.size.width*0.52)return NO;
    NSInteger visCount=0;
    for(UIView *sub in view.subviews){
        if(!sub.hidden && sub.alpha>0.05 && navRectGS(sub.bounds) && sub.bounds.size.width>=16.0 && gsNavHasVisibleTextOrImageGS(sub,5)){
            visCount++;
        }
    }
    return visCount>=2;
}
static void scanNavButtonsGS(UIView *view,UINavigationBar *bar,GSUNavState *state,NSInteger depth,BOOL discoverOnly){
    if(!view || depth<=0 || view.hidden || gsIsPlatterViewGS(view) || [view isKindOfClass:GSUNavPillsHost.class])return;
    if([view isKindOfClass:gsClsUIBarBackgroundGS()] || [view isKindOfClass:UISearchBar.class] ||
       [view isKindOfClass:UISegmentedControl.class])return;
    // Requirement 2: Merge right-side adjacent button group (e.g. Photos "选择" + "•••") into ONE unified liquid glass pill
    if(gsNavIsMergeableRightStackGS(view,bar)){
        if(discoverOnly && gsNavHasTrackedButtonGS(view,state))return;
        applyNavButtonGS(view,bar,state);
        return;
    }
    Class photoCls=gsClsPhotoOverlayBtnGS();
    BOOL matched=NO;
    if([view isKindOfClass:gsClsButtonBarButtonGS()] ||
       (photoCls && [view isKindOfClass:photoCls]) ||
       [view isKindOfClass:gsClsNavTitleControlGS()] ||
       [view isKindOfClass:gsClsNavTitleViewGS()]){
        matched=YES;
    }else if([view isKindOfClass:UIButton.class] && [view.superview isKindOfClass:gsClsButtonBarStackGS()]){
        matched=YES;
    }else if([view.superview isKindOfClass:gsClsNavBarContentGS()] &&
       ![view isKindOfClass:gsClsButtonBarStackGS()] &&
       ![view isKindOfClass:gsClsNavLargeTitleGS()] &&
       ![view isKindOfClass:UIControl.class] &&
       view.bounds.size.width>=24.0 && view.bounds.size.width<=280.0 &&
       view.bounds.size.height>=16.0 && view.bounds.size.height<=64.0 &&
       gsNavHasVisibleTextOrImageGS(view,5)){
        matched=YES;
    }
    if(matched){
        if(discoverOnly && gsNavHasTrackedButtonGS(view,state))return;
        applyNavButtonGS(view,bar,state);
        return;
    }
    for(UIView *child in view.subviews)scanNavButtonsGS(child,bar,state,depth-1,discoverOnly);
}
static void syncNavTransitionFrameGS(GSUNavState *state){
    UINavigationBar *bar=(UINavigationBar *)state.owner;
    if(!bar || ![bar isKindOfClass:UINavigationBar.class] || !bar.window || !gGSNavOn){
        [state stopDisplayLink];
        return;
    }
    GSUNavPillsHost *pillsHost=ensureNavPillsHostGS(bar,state);
    if(!pillsHost){[state stopDisplayLink];return;}
    // Discover any newly inserted buttons inside _UINavigationBarContentView during transition
    // without double-updating already tracked buttons.
    Class cvCls=gsClsNavBarContentGS();
    for(UIView *branch in bar.subviews){
        if(cvCls && [branch isKindOfClass:cvCls]){
            scanNavButtonsGS(branch,bar,state,6,YES);
        }
    }
    __block BOOL anyAnim=navBarInTransitionGS(bar);
    NSMutableIndexSet *dead=[NSMutableIndexSet indexSet];
    [state.buttons enumerateObjectsUsingBlock:^(GSUNavButtonPlatter *b,NSUInteger idx,__unused BOOL *stop){
        if(!b.inBarHost)return;
        UIView *btn=b.button;
        if(!btn || !btn.window || ![btn isDescendantOfView:bar]){
            if(b.pill){[b.pill removeFromSuperview];b.pill=nil;}
            [dead addIndex:idx];
            return;
        }
        if(updateNavButtonPillLiveGS(b,bar,pillsHost,state,YES))anyAnim=YES;
    }];
    if(dead.count)[state.buttons removeObjectsAtIndexes:dead];
    UINavigationController *nc=navControllerForBarGS(bar);
    BOOL interactiveTrans=(nc && nc.transitionCoordinator!=nil);
    CFTimeInterval now=CACurrentMediaTime();
    BOOL timedOut=(!interactiveTrans && state.linkHardDeadline>0 && now>=state.linkHardDeadline);
    if(timedOut || (!anyAnim && now>=state.linkDeadline)){
        if(timedOut || ++state.calmFrames>=3){
            // One final model-layer settle pass so frames are exact after animation ends.
            ensureNavPillsHostGS(bar,state);
            for(GSUNavButtonPlatter *b in state.buttons){
                if(b.inBarHost && b.button)updateNavButtonPillLiveGS(b,bar,pillsHost,state,NO);
            }
            [state stopDisplayLink];
        }
    }else{
        state.calmFrames=0;
    }
}
static void navTransitionKickGS(UIView *view){
    if(!view || !GSOn(@"Navigation"))return;
    UINavigationBar *bar=(UINavigationBar *)ancestorGS(view,UINavigationBar.class);
    if(!bar || !bar.window)return;
    GSUNavState *state=ensureNavStateGS(bar);
    ensureNavPillsHostGS(bar,state);
    startNavDisplayLinkGS(bar,state,0.55);
}
static void navTransitionKickIfActiveGS(UIView *view){
    if(!view || !GSOn(@"Navigation"))return;
    UINavigationBar *bar=(UINavigationBar *)ancestorGS(view,UINavigationBar.class);
    if(!bar || !bar.window)return;
    if(!navBarInTransitionGS(bar))return;
    GSUNavState *state=ensureNavStateGS(bar);
    ensureNavPillsHostGS(bar,state);
    startNavDisplayLinkGS(bar,state,0.55);
}
static void navButtonWillMoveGS(UIView *btn,UIView *newSuperview){
    if(!btn || newSuperview)return;
    UINavigationBar *bar=(UINavigationBar *)ancestorGS(btn,UINavigationBar.class);
    if(!bar)return;
    GSUNavState *state=objc_getAssociatedObject(bar,&navStateKey);
    if(!state)return;
    NSMutableIndexSet *dead=[NSMutableIndexSet indexSet];
    [state.buttons enumerateObjectsUsingBlock:^(GSUNavButtonPlatter *b,NSUInteger idx,__unused BOOL *stop){
        if(b.button==btn){
            if(b.pill){[b.pill removeFromSuperview];b.pill=nil;}
            [dead addIndex:idx];
        }
    }];
    if(dead.count)[state.buttons removeObjectsAtIndexes:dead];
    if(bar.window && GSOn(@"Navigation") && navBarInTransitionGS(bar))startNavDisplayLinkGS(bar,state,0.45);
}
static void navButtonStateChangedGS(UIView *btn){
    if(!btn || !GSOn(@"Navigation"))return;
    UINavigationBar *bar=(UINavigationBar *)ancestorGS(btn,UINavigationBar.class);
    if(bar && bar.window){
        GSUNavState *state=objc_getAssociatedObject(bar,&navStateKey);
        if(!state || !state.pillsHost)return;
        for(GSUNavButtonPlatter *b in state.buttons){
            if(b.button==btn && b.inBarHost){
                BOOL anyAnim=updateNavButtonPillLiveGS(b,bar,state.pillsHost,state,navBarInTransitionGS(bar));
                if(anyAnim || navBarInTransitionGS(bar))startNavDisplayLinkGS(bar,state,0.45);
                return;
            }
        }
        return;
    }
    UIToolbar *tb=(UIToolbar *)ancestorGS(btn,UIToolbar.class);
    if(tb && tb.window)toolbarGS(tb);
}
static void renderPhotoNavGS(UIView *button){
    Class photoCls=gsClsPhotoOverlayBtnGS();if(!photoCls || ![button isKindOfClass:photoCls])return;
    if(!GSOn(@"Navigation")){restoreNavGS(button);return;}
    if(!button.window || !navRectGS(button.bounds))return;
    if(!gsCircuitCheckGS(button,&navBreakerKey,180,1.0,@"nav-photo"))return;
    GSUNavState *state=ensureNavStateGS(button);
    suppressNavVevGS(button,button,state,6);
    UIView *sysBg=nil;
    for(UIView *c in button.subviews){
        if([c isKindOfClass:gsClsSystemBgGS()]){sysBg=c;break;}
    }
    UIView *host=sysBg ?: button;
    if(navRectGS(host.bounds) && host.bounds.size.width>=16 && host.bounds.size.height>=16){
        CGFloat r=MIN(host.bounds.size.width,host.bounds.size.height)*0.5;
        if(host.clipsToBounds)host.clipsToBounds=NO;
        if(!objc_getAssociatedObject(host,&gsPlatterKey)){
            UIView *glass=(__bridge_transfer UIView *)I27GSCreateNavBarPlatter();
            glass.userInteractionEnabled=NO;
            objc_setAssociatedObject(host,&gsPlatterKey,glass,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        GSPlatterApply(host,host.bounds,r,24.0,85.0,68.0,55.0);
        ensureNavButtonEntryGS(host,state,NO,NO);
    }
}
static void navTitleAlphaChangedGS(UIView *view){
    if(!view || !gGSNavOn)return;
    UINavigationBar *bar=[view isKindOfClass:UINavigationBar.class]?(UINavigationBar *)view:(UINavigationBar *)ancestorGS(view,UINavigationBar.class);
    if(!bar || !bar.window)return;
    if(!gsCircuitCheckGS(bar,&navTitleBreakerKey,360,1.0,@"nav-title"))return;
    gsEnforceNavPillsHostOrderGS(bar);
    GSUNavState *state=objc_getAssociatedObject(bar,&navStateKey);
    if(!state || !state.pillsHost){
        navGS(bar);
        return;
    }
    Class tcCls=gsClsNavTitleControlGS();
    Class tvCls=gsClsNavTitleViewGS();
    BOOL inTrans=navBarInTransitionGS(bar);
    BOOL anyAnim=inTrans;
    BOOL matchedTitle=NO;
    for(GSUNavButtonPlatter *b in state.buttons){
        if(!b.inBarHost || !b.button)continue;
        UIView *btn=b.button;
        if((tcCls && [btn isKindOfClass:tcCls]) || (tvCls && [btn isKindOfClass:tvCls]) || btn==view){
            matchedTitle=YES;
            if(updateNavButtonPillLiveGS(b,bar,state.pillsHost,state,inTrans))anyAnim=YES;
        }
    }
    if(!matchedTitle){
        Class cvCls=gsClsNavBarContentGS();
        for(UIView *branch in bar.subviews){
            if(cvCls && [branch isKindOfClass:cvCls]){
                scanNavButtonsGS(branch,bar,state,6,YES);
            }
        }
        inTrans=navBarInTransitionGS(bar);
        for(GSUNavButtonPlatter *b in state.buttons){
            if(!b.inBarHost || !b.button)continue;
            UIView *btn=b.button;
            if((tcCls && [btn isKindOfClass:tcCls]) || (tvCls && [btn isKindOfClass:tvCls]) || btn==view){
                if(updateNavButtonPillLiveGS(b,bar,state.pillsHost,state,inTrans))anyAnim=YES;
            }
        }
    }
    if(anyAnim)startNavDisplayLinkGS(bar,state,0.35);
}
static void renderNavGS(UINavigationBar *bar,UIView *trigger){
    if(!bar)return;
    if(!GSOn(@"Navigation")){restoreNavGS(bar);return;}
    if(!bar.window)return;
    gsEnforceNavPillsHostOrderGS(bar);
    // High ceiling for 120Hz scrolling across multiple subview layout callbacks while still guarding infinite loops.
    if(!gsCircuitCheckGS(bar,&navBreakerKey,2400,1.0,@"nav"))return;
    GSUNavState *state=ensureNavStateGS(bar);
    // Plan 1: Lock bar tintColor so UIKit never flashes system blue on buttons.
    if(!bar.tintColor || ![bar.tintColor isEqual:UIColor.labelColor])bar.tintColor=UIColor.labelColor;
    ensureNavPillsHostGS(bar,state);
    // Directly replace native blur inside _UIBarBackground's UIVisualEffectView so our
    // GlassPlatter inherits native alpha/hidden/frame 100% automatically.
    if(trigger && [trigger isKindOfClass:gsClsUIBarBackgroundGS()]){
        applyBarBgVevsGS(trigger,bar,state,5);
        Class pbCls=NSClassFromString(@"LGProgressiveBlurView");
        SEL syncSel=NSSelectorFromString(@"syncOnBarBackground:");
        if(pbCls && [pbCls respondsToSelector:syncSel]){
            ((void(*)(id,SEL,id))objc_msgSend)(pbCls,syncSel,trigger);
        }
        ensureNavPillsHostGS(bar,state);
        return;
    }
    if(trigger){
        if([trigger isKindOfClass:UISegmentedControl.class])return;
        UIView *parentStack=ancestorGS(trigger,gsClsButtonBarStackGS());
        if(parentStack && gsNavIsMergeableRightStackGS(parentStack,bar)){
            applyNavButtonGS(parentStack,bar,state);
            pruneStaleNavPillsGS(bar,state);
            return;
        }
        Class photoCls=gsClsPhotoOverlayBtnGS();
        if([trigger isKindOfClass:gsClsButtonBarButtonGS()] ||
           (photoCls && [trigger isKindOfClass:photoCls]) ||
           [trigger isKindOfClass:gsClsNavTitleControlGS()] ||
           [trigger isKindOfClass:gsClsNavTitleViewGS()]){
            applyNavButtonGS(trigger,bar,state);
            pruneStaleNavPillsGS(bar,state);
            return;
        }
        if([trigger isKindOfClass:gsClsModernBarButtonGS()]){
            UIView *ownerBtn=ancestorGS(trigger,gsClsButtonBarButtonGS());
            if(ownerBtn){
                applyNavButtonGS(ownerBtn,bar,state);
                pruneStaleNavPillsGS(bar,state);
                return;
            }
        }
    }
    for(UIView *branch in bar.subviews){
        if([branch isKindOfClass:gsClsUIBarBackgroundGS()]){
            applyBarBgVevsGS(branch,bar,state,5);
            Class pbCls=NSClassFromString(@"LGProgressiveBlurView");
            SEL syncSel=NSSelectorFromString(@"syncOnBarBackground:");
            if(pbCls && [pbCls respondsToSelector:syncSel]){
                ((void(*)(id,SEL,id))objc_msgSend)(pbCls,syncSel,branch);
            }
        }else if([branch isKindOfClass:gsClsNavBarContentGS()]){
            scanNavButtonsGS(branch,bar,state,6,NO);
        }
    }
    ensureNavPillsHostGS(bar,state);
    pruneStaleNavPillsGS(bar,state);
    if(navBarInTransitionGS(bar))startNavDisplayLinkGS(bar,state,0.55);
}
static void navGS(UIView *view){
    if(!view)return;
    UINavigationBar *bar=(UINavigationBar *)ancestorGS(view,UINavigationBar.class);
    if(bar){
        NSHashTable<UIView *> *owners=navManagedGS();
        if(![owners containsObject:bar])[owners addObject:bar];
        renderNavGS(bar,view==bar?nil:view);
        return;
    }
    UIToolbar *tb=(UIToolbar *)ancestorGS(view,UIToolbar.class);
    if(tb){
        toolbarGS(tb);
        return;
    }
    UIView *photo=ancestorGS(view,gsClsPhotoOverlayBtnGS());
    if(photo){
        NSHashTable<UIView *> *owners=navManagedGS();
        if(![owners containsObject:photo])[owners addObject:photo];
        renderPhotoNavGS(photo);
    }
}
static BOOL gsIsEligibleToolbarGS(UIToolbar *tb){
    if(!tb || !tb.window || tb.hidden || tb.alpha<0.02)return NO;
    Class wc=object_getClass(tb.window);
    if(gsClassNameContainsGS(wc,"Keyboard") || gsClassNameContainsGS(wc,"TextEffects"))return NO;
    if(!navRectGS(tb.bounds) || tb.bounds.size.width<180.0 || tb.bounds.size.height<32.0)return NO;
    CGRect inWin=[tb convertRect:tb.bounds toView:tb.window];
    if(!navRectGS(inWin) || CGRectGetMidY(inWin)<CGRectGetMidY(tb.window.bounds))return NO;
    return YES;
}
static GSUNavPillsHost *ensureToolbarPillsHostGS(UIToolbar *tb,GSUNavState *state){
    if(!tb || !state)return nil;
    GSUNavPillsHost *host=state.pillsHost;
    if(!host){
        host=[[GSUNavPillsHost alloc] initWithFrame:tb.bounds];
        host.backgroundColor=UIColor.clearColor;
        host.userInteractionEnabled=NO;
        host.clipsToBounds=NO;
        host.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        state.pillsHost=host;
    }
    UIView *barBg=nil,*contentView=nil;
    for(UIView *sub in tb.subviews){
        if(!barBg && [sub isKindOfClass:gsClsUIBarBackgroundGS()])barBg=sub;
        if(!contentView && [sub isKindOfClass:gsClsToolbarContentGS()])contentView=sub;
    }
    [UIView performWithoutAnimation:^{
        if(!CGRectEqualToRect(host.frame,tb.bounds))host.frame=tb.bounds;
        if(host.superview!=tb){
            [host removeFromSuperview];
            if(contentView)[tb insertSubview:host belowSubview:contentView];
            else if(barBg)[tb insertSubview:host aboveSubview:barBg];
            else [tb insertSubview:host atIndex:0];
        }else{
            NSUInteger hIdx=[tb.subviews indexOfObjectIdenticalTo:host];
            NSUInteger bgIdx=barBg?[tb.subviews indexOfObjectIdenticalTo:barBg]:NSNotFound;
            NSUInteger cvIdx=contentView?[tb.subviews indexOfObjectIdenticalTo:contentView]:NSNotFound;
            if(cvIdx!=NSNotFound && hIdx>cvIdx){
                [tb insertSubview:host belowSubview:contentView];
            }else if(bgIdx!=NSNotFound && hIdx<bgIdx){
                [tb insertSubview:host aboveSubview:barBg];
            }
        }
    }];
    return host;
}
static BOOL gsToolbarButtonEnabledGS(UIView *btn,NSInteger depth){
    if(!btn || depth<=0)return YES;
    if([btn isKindOfClass:UIControl.class] && !((UIControl *)btn).enabled)return NO;
    for(UIView *c in btn.subviews){
        if([c isKindOfClass:UIControl.class] && !((UIControl *)c).enabled)return NO;
    }
    return YES;
}
static BOOL gsToolbarButtonHasImageGS(UIView *v,NSInteger depth){
    if(!v || depth<=0 || v.hidden || gsIsPlatterViewGS(v))return NO;
    if([v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image)return YES;
    for(UIView *c in v.subviews)if(gsToolbarButtonHasImageGS(c,depth-1))return YES;
    return NO;
}
static BOOL gsIsInteractiveToolbarButtonGS(UIView *btn){
    if(!btn || btn.hidden || btn.alpha<0.02)return NO;
    if(gsToolbarButtonHasImageGS(btn,5))return YES;
    if(!btn.userInteractionEnabled)return NO;
    if([btn isKindOfClass:UIControl.class])return YES;
    for(UIView *c in btn.subviews){
        if([c isKindOfClass:UIControl.class] && c.userInteractionEnabled)return YES;
    }
    return NO;
}
static BOOL gsToolbarHasControlDescendantGS(UIView *v,NSInteger depth){
    if(!v || depth<=0 || v.hidden || gsIsPlatterViewGS(v))return NO;
    for(UIView *c in v.subviews){
        if([c isKindOfClass:UIControl.class] || [c isKindOfClass:gsClsButtonBarButtonGS()])return YES;
        if(gsToolbarHasControlDescendantGS(c,depth-1))return YES;
    }
    return NO;
}
static void updateToolbarButtonPillGS(GSUNavButtonPlatter *entry,UIToolbar *tb,GSUNavPillsHost *pillsHost,GSUNavState *state){
    UIView *btn=entry.button;
    if(!btn || !btn.window || ![btn isDescendantOfView:tb]){
        if(entry.pill){[entry.pill removeFromSuperview];entry.pill=nil;}
        return;
    }
    gsNavApplyLabelColorGS(btn,6);
    CGFloat btnChainAlpha=gsNavChainOpacityGS(btn,tb,NO);
    if(btnChainAlpha<0.02 || !navRectGS(btn.bounds) || btn.bounds.size.width<8 || btn.bounds.size.height<8){
        if(entry.pill && entry.pill.alpha>0.0)[UIView performWithoutAnimation:^{entry.pill.alpha=0.0;}];
        return;
    }
    CGRect boxInHost=CGRectZero;BOOL hasLabel=NO,hasNativeBg=NO,anyAnim=NO;CGFloat maxContentAlpha=0.0;
    gsNavContentInHostGS(btn,tb,pillsHost,6,NO,&boxInHost,NULL,NULL,&hasLabel,&hasNativeBg,&maxContentAlpha,NULL,NULL,&anyAnim);
    BOOL enabled=gsToolbarButtonEnabledGS(btn,4);
    CGFloat effAlpha=enabled?MIN(btnChainAlpha,maxContentAlpha):btnChainAlpha;
    if(effAlpha<0.04 || maxContentAlpha<0.02 || CGRectIsEmpty(boxInHost)){
        if(entry.pill && entry.pill.alpha>0.0)[UIView performWithoutAnimation:^{entry.pill.alpha=0.0;}];
        return;
    }
    if(hasNativeBg)suppressNavVevGS(btn,tb,state,6);
    CGRect frameInHost=gsNavButtonPlatterRectGS(boxInHost,pillsHost.bounds,hasLabel);
    CGRect btnInHost=[btn convertRect:btn.bounds toView:pillsHost];
    if(navRectGS(btnInHost) && btnInHost.size.width>=28.0){
        CGFloat pad=hasLabel?20.0:8.0;
        CGFloat maxW=MAX(36.0,btnInHost.size.width+pad);
        if(frameInHost.size.width>maxW){
            CGFloat cx=CGRectGetMidX(frameInHost);
            frameInHost.size.width=maxW;
            frameInHost.origin.x=round(cx-maxW*0.5);
            CGFloat minX=CGRectGetMinX(pillsHost.bounds)+6.0;
            CGFloat maxX=CGRectGetMaxX(pillsHost.bounds)-6.0;
            if(frameInHost.origin.x<minX)frameInHost.origin.x=minX;
            if(CGRectGetMaxX(frameInHost)>maxX)frameInHost.origin.x=maxX-frameInHost.size.width;
        }
    }
    if(!navRectGS(frameInHost) || frameInHost.size.width<16 || frameInHost.size.height<16){
        if(entry.pill && entry.pill.alpha>0.0)[UIView performWithoutAnimation:^{entry.pill.alpha=0.0;}];
        return;
    }
    CGFloat radius=MIN(frameInHost.size.width,frameInHost.size.height)*0.5;
    BOOL pillCreated=NO;
    if(!entry.pill){
        UIView *glass=(__bridge_transfer UIView *)I27GSCreateNavBarPlatter();
        glass.userInteractionEnabled=NO;
        if(!gGSPlatterCls)gGSPlatterCls=glass.class;
        entry.pill=glass;
        entry.lastRadius=-1.0;
        pillCreated=YES;
    }
    UIView *pill=entry.pill;
    BOOL needReparent=(pill.superview!=pillsHost);
    BOOL needFrame=!CGRectEqualToRect(pill.frame,frameInHost);
    BOOL needAlpha=fabs(pill.alpha-effAlpha)>0.01;
    BOOL needRad=fabs(entry.lastRadius-radius)>0.05;
    if(pillCreated || needReparent || needFrame || needAlpha || needRad){
        [UIView performWithoutAnimation:^{
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            if(needReparent){
                [pill removeFromSuperview];
                [pillsHost addSubview:pill];
            }
            if(needFrame)pill.frame=frameInHost;
            if(needAlpha)pill.alpha=effAlpha;
            if(pillCreated || needRad){
                I27GSConfigurePlatter((__bridge void *)pill,radius,24.0,85.0,68.0,55.0);
                entry.lastRadius=radius;
            }
            [CATransaction commit];
        }];
    }
    gsAttachButtonFlexGS(btn,pill);
}
static void scanToolbarButtonsGS(UIView *view,UIToolbar *tb,GSUNavPillsHost *pillsHost,GSUNavState *state,NSInteger depth){
    if(!view || depth<=0 || view.hidden || gsIsPlatterViewGS(view) || [view isKindOfClass:GSUNavPillsHost.class])return;
    if([view isKindOfClass:gsClsUIBarBackgroundGS()] || [view isKindOfClass:UISearchBar.class] ||
       [view isKindOfClass:UISegmentedControl.class] || [view isKindOfClass:UISlider.class] ||
       [view isKindOfClass:UISwitch.class] || [view isKindOfClass:UITextField.class] ||
       [view isKindOfClass:UIPageControl.class])return;
    if([view isKindOfClass:gsClsButtonBarButtonGS()]){
        if(gsIsInteractiveToolbarButtonGS(view) ||
           (view.bounds.size.width>=28.0 && view.bounds.size.width<=260.0 && gsNavHasVisibleTextOrImageGS(view,4))){
            GSUNavButtonPlatter *entry=ensureNavButtonEntryGS(view,state,YES,YES);
            GSPlatterRemove(view);
            updateToolbarButtonPillGS(entry,tb,pillsHost,state);
        }
        return;
    }
    if([view isKindOfClass:UIControl.class]){
        if(gsIsInteractiveToolbarButtonGS(view)){
            GSUNavButtonPlatter *entry=ensureNavButtonEntryGS(view,state,YES,YES);
            GSPlatterRemove(view);
            updateToolbarButtonPillGS(entry,tb,pillsHost,state);
            return;
        }
    }
    if([view.superview isKindOfClass:gsClsButtonBarStackGS()] &&
       ![view isKindOfClass:gsClsButtonBarStackGS()]){
        if(!gsToolbarHasControlDescendantGS(view,5) &&
           ((view.userInteractionEnabled && gsToolbarButtonHasImageGS(view,5)) ||
            (view.bounds.size.width>=28.0 && view.bounds.size.width<=240.0 && gsNavHasVisibleTextOrImageGS(view,4)))){
            GSUNavButtonPlatter *entry=ensureNavButtonEntryGS(view,state,YES,YES);
            GSPlatterRemove(view);
            updateToolbarButtonPillGS(entry,tb,pillsHost,state);
            return;
        }
    }
    if([view isKindOfClass:UILabel.class] &&
       !gsToolbarHasControlDescendantGS(view,2) &&
       view.bounds.size.width>=28.0 && view.bounds.size.width<=260.0 &&
       view.bounds.size.height>=14.0 && view.bounds.size.height<=48.0 &&
       gsNavHasVisibleTextOrImageGS(view,2)){
        GSUNavButtonPlatter *entry=ensureNavButtonEntryGS(view,state,YES,YES);
        GSPlatterRemove(view);
        updateToolbarButtonPillGS(entry,tb,pillsHost,state);
        return;
    }
    for(UIView *child in view.subviews)scanToolbarButtonsGS(child,tb,pillsHost,state,depth-1);
}
static void pruneStaleToolbarPillsGS(UIToolbar *tb,GSUNavState *state){
    NSMutableIndexSet *dead=[NSMutableIndexSet indexSet];
    [state.buttons enumerateObjectsUsingBlock:^(GSUNavButtonPlatter *b,NSUInteger idx,__unused BOOL *stop){
        if(!b.inBarHost)return;
        UIView *btn=b.button;
        if(!btn || !btn.window || ![btn isDescendantOfView:tb]){
            if(b.pill){[b.pill removeFromSuperview];b.pill=nil;}
            [dead addIndex:idx];
        }else if(btn.hidden || btn.alpha<0.01){
            if(b.pill && b.pill.alpha>0.0)[UIView performWithoutAnimation:^{b.pill.alpha=0.0;}];
        }
    }];
    if(dead.count)[state.buttons removeObjectsAtIndexes:dead];
}
static BOOL gsToolbarButtonHasVisibleTextGS(UIView *v,NSInteger depth){
    if(!v || depth<=0 || v.hidden || v.alpha<0.02 || gsIsPlatterViewGS(v))return NO;
    if([v isKindOfClass:UILabel.class]){
        UILabel *l=(UILabel *)v;
        if(l.text.length || l.attributedText.length)return YES;
    }
    for(UIView *c in v.subviews){
        if(gsToolbarButtonHasVisibleTextGS(c,depth-1))return YES;
    }
    return NO;
}
static void gsMergePureIconToolbarMiddleGS(UIToolbar *tb,GSUNavPillsHost *pillsHost,GSUNavState *state){
    (void)tb;
    static const NSInteger kMergedMidTag=7392819;
    UIView *existingMid=[pillsHost viewWithTag:kMergedMidTag];
    NSMutableArray<GSUNavButtonPlatter *> *visible=[NSMutableArray array];
    BOOL anyHasText=NO;
    for(GSUNavButtonPlatter *b in state.buttons){
        if(!b.inBarHost || !b.button || !b.pill)continue;
        if(b.button.hidden || b.button.alpha<0.02 || !navRectGS(b.pill.frame))continue;
        if(gsToolbarButtonHasVisibleTextGS(b.button,5))anyHasText=YES;
        [visible addObject:b];
    }
    // Requirement 3:
    // - ONLY merge middle icons when toolbar has 4 or 5 PURE-ICON items (e.g. Photos [Share, Heart, Info, Trash]).
    // - NEVER merge when ANY item has text (e.g. Photos multi-select [Share, "已选择 3 项", Trash, More]).
    if(anyHasText || visible.count<4 || visible.count>5){
        if(existingMid)[existingMid removeFromSuperview];
        return;
    }
    [visible sortUsingComparator:^NSComparisonResult(GSUNavButtonPlatter *a,GSUNavButtonPlatter *b){
        CGFloat ax=CGRectGetMidX(a.pill.frame),bx=CGRectGetMidX(b.pill.frame);
        if(ax<bx)return NSOrderedAscending;
        if(ax>bx)return NSOrderedDescending;
        return NSOrderedSame;
    }];
    CGRect midUnion=CGRectZero;
    for(NSUInteger i=1;i+1<visible.count;i++){
        GSUNavButtonPlatter *entry=visible[i];
        midUnion=CGRectIsEmpty(midUnion)?entry.pill.frame:CGRectUnion(midUnion,entry.pill.frame);
        if(entry.pill.alpha>0.0){
            [UIView performWithoutAnimation:^{entry.pill.alpha=0.0;}];
        }
    }
    if(CGRectIsEmpty(midUnion)){
        if(existingMid)[existingMid removeFromSuperview];
        return;
    }
    CGFloat h=MAX(44.0,midUnion.size.height);
    CGRect mergedFrame=CGRectMake(round(midUnion.origin.x-4.0),
                                  round(CGRectGetMidY(midUnion)-h*0.5),
                                  round(midUnion.size.width+8.0),
                                  h);
    UIView *midPill=existingMid;
    BOOL created=NO;
    if(!midPill){
        midPill=(__bridge_transfer UIView *)I27GSCreateNavBarPlatter();
        midPill.tag=kMergedMidTag;
        midPill.userInteractionEnabled=NO;
        [pillsHost addSubview:midPill];
        created=YES;
    }
    CGFloat rad=h*0.5;
    [UIView performWithoutAnimation:^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        if(!CGRectEqualToRect(midPill.frame,mergedFrame))midPill.frame=mergedFrame;
        if(midPill.alpha<0.99)midPill.alpha=1.0;
        if(created)I27GSConfigurePlatter((__bridge void *)midPill,rad,24.0,85.0,68.0,55.0);
        [CATransaction commit];
    }];
}
static void toolbarGS(UIView *view){
    if(!view)return;
    UIToolbar *tb=(UIToolbar *)ancestorGS(view,UIToolbar.class);
    if(!tb)return;
    if(!GSOn(@"Navigation")){restoreNavGS(tb);return;}
    if(!gsIsEligibleToolbarGS(tb))return;
    if(!gsCircuitCheckGS(tb,&navBreakerKey,240,1.0,@"toolbar"))return;
    NSHashTable<UIView *> *owners=navManagedGS();
    if(![owners containsObject:tb])[owners addObject:tb];
    GSUNavState *state=ensureNavStateGS(tb);
    // Adaptive black/white tint for toolbar buttons to match navigation bar.
    if(!tb.tintColor || ![tb.tintColor isEqual:UIColor.labelColor])tb.tintColor=UIColor.labelColor;
    // Plan A: floating independent glass buttons — hide full-width native toolbar background bar.
    for(UIView *sub in tb.subviews){
        if([sub isKindOfClass:gsClsUIBarBackgroundGS()] && sub.alpha>0.01){
            [UIView performWithoutAnimation:^{sub.alpha=0.0;}];
        }
    }
    GSUNavPillsHost *pillsHost=ensureToolbarPillsHostGS(tb,state);
    if(!pillsHost)return;
    for(UIView *branch in tb.subviews){
        if([branch isKindOfClass:gsClsToolbarContentGS()]){
            scanToolbarButtonsGS(branch,tb,pillsHost,state,7);
        }
    }
    pruneStaleToolbarPillsGS(tb,state);
    gsMergePureIconToolbarMiddleGS(tb,pillsHost,state);
    BOOL tbGeomChanged=!CGRectEqualToRect(state.lastToolbarBounds,tb.bounds) || state.lastToolbarBtnCount!=state.buttons.count;
    state.lastToolbarBounds=tb.bounds;
    state.lastToolbarBtnCount=state.buttons.count;
    if(tbGeomChanged && !state.toolbarSettleQueued){
        state.toolbarSettleQueued=YES;
        __weak UIToolbar *weakTB=tb;
        __weak GSUNavState *weakState=state;
        dispatch_async(dispatch_get_main_queue(),^{
            GSUNavState *st=weakState;
            UIToolbar *t=weakTB;
            if(st)st.toolbarSettleQueued=NO;
            if(!t || !t.window || !GSOn(@"Navigation"))return;
            if(!gsIsEligibleToolbarGS(t))return;
            GSUNavPillsHost *ph=ensureToolbarPillsHostGS(t,st);
            if(!ph)return;
            for(UIView *br in t.subviews){
                if([br isKindOfClass:gsClsToolbarContentGS()]){
                    scanToolbarButtonsGS(br,t,ph,st,7);
                }
            }
            pruneStaleToolbarPillsGS(t,st);
            gsMergePureIconToolbarMiddleGS(t,ph,st);
        });
    }
}
