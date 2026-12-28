// Cached UIKit private class pointers (_UIBarBackground, _UINavigationBarContentView, _UIButtonBarButton) are resolved once in GSMain.mm.
// System global glass (navigation bar + toolbar), welded model:
// 1. Each glass pill is owned by its button/title/stack itself: inserted once as the
//    button's bottom subview and retained by an associated object on that button.
// 2. Scanning only discovers new buttons for their first mount. A mounted pill is
//    never removed, rebuilt or hidden because a later scan cannot see its button,
//    and this code never writes the pill's alpha/hidden: visibility, transform and
//    position are inherited from the button through UIKit's own hierarchy, so
//    push/pop/interactive transitions carry button and glass together with no
//    CADisplayLink frame/alpha tracking and no coordinate-copying pills host.
// 3. Geometry comes only from the owner's bounds (see gsWeldedGlassFrameGS) and is
//    refreshed from the owner's own layout callbacks; autoresizing keeps the pill
//    glued between layouts. Corner radius is derived from the pill's own size.
// 4. The only removal path is the user turning the feature off (restoreNavGS).
//    If the system strips the pill from its owner, the owner's next layout puts
//    the very same instance back; it is never recreated.
// 5. Plan 1: Lock navigation bar & button tint/title/text color to adaptive UIColor.labelColor
//    (pure black in light mode, pure white in dark mode) at both layout and setter level
//    so UIKit system blue never flashes back.
// Note: GSUNavPillsHost and the content-box helpers below remain only for Safari's
// TabOverviewToolbar path (Safari.inc), which is intentionally unchanged.
@class GSUNavMaterial;
@class GSUNavState;
static void navGS(UIView *view);
static void toolbarGS(UIView *view);
static void releaseNavMaterialGS(GSUNavMaterial *material);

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
@property(nonatomic) BOOL ownerWasClipping;
@property(nonatomic,strong) NSHashTable<UIView *> *photoClips;
@property(nonatomic,strong) NSMapTable<UIView *,NSNumber *> *photoBackgrounds;
@property(nonatomic) BOOL toolbarVisible;
@property(nonatomic) BOOL toolbarHasLabel;
@property(nonatomic) CGRect toolbarBox;
@property(nonatomic) CGFloat toolbarAlpha;
@end
@implementation GSUNavButtonPlatter
@end

// Undo only our own decoration changes (unclipped ancestors, suppressed native
// backgrounds) when the feature is turned off.
static void gsResetPhotoLayoutGS(GSUNavButtonPlatter *entry){
    for(UIView *v in entry.photoClips)v.clipsToBounds=YES;
    entry.photoClips=nil;
    for(UIView *v in entry.photoBackgrounds){
        if(v.alpha==0)v.alpha=[entry.photoBackgrounds objectForKey:v].doubleValue;
    }
    entry.photoBackgrounds=nil;
}

static char navWeldKey;
@interface GSUNavState : NSObject
@property(nonatomic,weak) UIView *owner;
@property(nonatomic,weak) UIView *barBgHost;
@property(nonatomic,strong) GSUNavPillsHost *pillsHost;
@property(nonatomic,strong) NSMutableArray<GSUNavMaterial *> *materials;
@property(nonatomic,strong) NSMutableArray<GSUNavButtonPlatter *> *buttons;
@end

@implementation GSUNavState
- (void)dealloc {
    NSArray<GSUNavMaterial *> *mlist=[_materials copy];
    NSArray<GSUNavButtonPlatter *> *blist=[_buttons copy];
    UIView *bg=_barBgHost;
    UIView *ph=_pillsHost;
    void (^cleanup)(void)=^{
        for(GSUNavMaterial *m in mlist)releaseNavMaterialGS(m);
        for(GSUNavButtonPlatter *b in blist){
            gsResetPhotoLayoutGS(b);
            // Welded glass is owned by its button and outlives this bar's
            // registry; only non-welded (e.g. Safari host) pills are removed.
            if(b.pill && !(b.button && objc_getAssociatedObject(b.button,&navWeldKey)==b))
                [b.pill removeFromSuperview];
            if(!b.inBarHost && b.button)GSPlatterRemove(b.button);
        }
        if(ph)[ph removeFromSuperview];
        if(bg)GSPlatterRemove(bg);
    };
    if(NSThread.isMainThread)cleanup();
    else if(mlist.count || blist.count || bg || ph)dispatch_async(dispatch_get_main_queue(),cleanup);
}
@end

static char navStateKey,navMaterialKey,navBreakerKey;
static BOOL gNavRestoringColor=NO;
static BOOL gNavBypassVevHook=NO;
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
// Feature-off teardown: the ONLY path that removes welded glass.
static void restoreNavGS(UIView *owner){
    GSUNavState *state=objc_getAssociatedObject(owner,&navStateKey);
    if(!state)return;
    for(GSUNavMaterial *m in state.materials)releaseNavMaterialGS(m);
    [state.materials removeAllObjects];
    for(GSUNavButtonPlatter *b in state.buttons){
        gsResetPhotoLayoutGS(b);
        if(b.pill){[b.pill removeFromSuperview];b.pill=nil;}
        if(b.button){
            if(objc_getAssociatedObject(b.button,&navWeldKey)==b)
                objc_setAssociatedObject(b.button,&navWeldKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if(!b.inBarHost)GSPlatterRemove(b.button);
            if(b.ownerWasClipping)b.button.clipsToBounds=YES;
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
// The three helpers below measure foreground content in a host's coordinates.
// They are retained solely for Safari's TabOverviewToolbar path (Safari.inc);
// navigation-bar and toolbar glass no longer uses them.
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
        // Mixing a model layer and a presentation layer can yield screen-space
        // coordinates on the first frame of an interactive push/pop.
        CALayer *src=fromView.layer.presentationLayer;
        CALayer *dst=toView.layer.presentationLayer;
        if(src && dst){
            CGRect liveRect=CGRectEqualToRect(rect,fromView.bounds)?src.bounds:rect;
            CGRect r=[src convertRect:liveRect toLayer:dst];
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
            if(op>0.01 && navRectGS(r) && r.size.width>1 && r.size.height>1){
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
            if(op>0.01 && navRectGS(r) && r.size.width>1 && r.size.height>1){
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
    CGFloat h=44.0;
    CGFloat w;
    if(!hasLabel){
        w=h;
    }else{
        // Back-chevron glyphs can optically extend beyond their UIImageView
        // bounds. Reserve 18pt on each side (rather than 14pt) so the drawn
        // leading tip stays inside the same glass owner during idle/transition.
        w=MAX(h,ceil(contentBox.size.width+16.0));
    }
    CGFloat cx=CGRectGetMidX(contentBox);
    CGFloat cy=CGRectGetMidY(contentBox);
    CGFloat x=cx-w*0.5;
    CGFloat y=cy-h*0.5;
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
static UISegmentedControl *gsNavFindSegmentedGS(UIView *v,NSInteger depth){
    if(!v || depth<=0)return nil;
    if([v isKindOfClass:UISegmentedControl.class])return (UISegmentedControl *)v;
    for(UIView *c in v.subviews){
        UISegmentedControl *found=gsNavFindSegmentedGS(c,depth-1);
        if(found)return found;
    }
    return nil;
}
static void gsNavUnifySmallButtonFontGS(UIView *v,NSInteger depth,GSUNavButtonPlatter *entry){
    if(!v || depth<=0 || gsIsPlatterViewGS(v) || [v isKindOfClass:GSUNavPillsHost.class])return;
    if([v isKindOfClass:UILabel.class]){
        UILabel *l=(UILabel *)v;
        BOOL shortActionTitle=l.text.length>0 && l.text.length<=8 && l.numberOfLines==1;
        if(shortActionTitle && l.font && l.font.pointSize>=10.0 && l.font.pointSize<17.0){
            l.font=[l.font fontWithSize:17.0];
        }
        if(shortActionTitle && l.bounds.size.width>0){
            CGSize fit=[l sizeThatFits:CGSizeMake(CGFLOAT_MAX,CGFLOAT_MAX)];
            CGFloat wanted=ceil(fit.width)+2;
            // Expand the native label's own measuring box so UIKit's ellipsis does not
            // clip a 17pt title inside a compressed bar-button slot.
            if(wanted<=180.0 && (wanted>l.bounds.size.width+0.25 || ceil(fit.height)>l.bounds.size.height+0.25)){
                CGRect bounds=l.bounds;
                bounds.size.width=MAX(bounds.size.width,wanted);
                bounds.size.height=MAX(bounds.size.height,ceil(fit.height));
                [UIView performWithoutAnimation:^{l.bounds=bounds;}];
            }
            if(wanted<=l.bounds.size.width+0.25){
                for(UIView *v2=l;v2 && v2!=entry.button.superview;v2=v2.superview){
                    if(v2.clipsToBounds){
                        if(!entry.photoClips)entry.photoClips=[NSHashTable weakObjectsHashTable];
                        [entry.photoClips addObject:v2];v2.clipsToBounds=NO;
                    }
                }
            }
        }
        return;
    }
    for(UIView *c in v.subviews)gsNavUnifySmallButtonFontGS(c,depth-1,entry);
}
static void gsAttachButtonFlexGS(UIView *btn,UIView *pill){
    if(!btn || !pill)return;
    Class cls=NSClassFromString(@"LGButtonFlexBehavior");
    SEL sel=NSSelectorFromString(@"attachIfNeededTo:pill:");
    if(cls && [cls respondsToSelector:sel]){
        ((void(*)(id,SEL,id,id))objc_msgSend)(cls,sel,btn,pill);
    }
}
// Remove only decoration owned by a native button or by our legacy pass.
// The image (including its SF Symbol ring), child UIControls and gestures stay.
static void gsUnifyNavDecorationGS(UIView *v,GSUNavButtonPlatter *entry,NSInteger depth){
    if(!v || depth<=0 || gsIsPlatterViewGS(v))return;
    if(objc_getAssociatedObject(v,&gsPlatterKey))GSPlatterRemove(v);
    if([v isKindOfClass:gsClsSystemBgGS()]){
        if(v.alpha>0.01){
            if(!entry.photoBackgrounds)entry.photoBackgrounds=[NSMapTable weakToStrongObjectsMapTable];
            [entry.photoBackgrounds setObject:@(v.alpha) forKey:v];
            [UIView performWithoutAnimation:^{v.alpha=0;}];
        }
        return;
    }
    if([v isKindOfClass:UIImageView.class] || [v isKindOfClass:UILabel.class])return;
    for(UIView *child in v.subviews)gsUnifyNavDecorationGS(child,entry,depth-1);
}
// Structural content check for first-mount discovery. Unlike the old scan this
// ignores hidden/alpha: a button that is momentarily faded or hidden during a
// transition still gets its glass mounted exactly once, and the glass then
// inherits that same hidden/alpha state from the button itself.
static BOOL gsNavHasTextOrImageGS(UIView *v,NSInteger depth){
    if(!v || depth<=0 || gsIsPlatterViewGS(v))return NO;
    if([v isKindOfClass:UILabel.class]){
        UILabel *l=(UILabel *)v;
        if(l.text.length || l.attributedText.length)return YES;
    }
    if([v isKindOfClass:UIImageView.class]){
        UIImageView *iv=(UIImageView *)v;
        if(iv.image)return YES;
    }
    for(UIView *c in v.subviews){
        if(gsNavHasTextOrImageGS(c,depth-1))return YES;
    }
    return NO;
}
// Deterministic geometry from the owner's bounds only: the glass covers the
// bounds, expanded symmetrically to at least the 44pt circle/capsule height.
// No label/image measuring, no alpha or size thresholds, nothing per-frame.
static CGRect gsWeldedGlassFrameGS(CGRect bounds){
    CGFloat w=MAX(bounds.size.width,44.0);
    CGFloat h=MAX(bounds.size.height,44.0);
    if(w<h)w=h;
    return CGRectMake(CGRectGetMidX(bounds)-w*0.5,CGRectGetMidY(bounds)-h*0.5,w,h);
}
static GSUNavButtonPlatter *gsWeldedEntryGS(UIView *owner){
    if(!owner)return nil;
    GSUNavButtonPlatter *entry=objc_getAssociatedObject(owner,&navWeldKey);
    return [entry isKindOfClass:GSUNavButtonPlatter.class]?entry:nil;
}
// Idempotent native-background suppression inside a welded owner. Never touches
// our own glass: the platter view class is skipped by both helpers, and the
// welded pill is not stored under the legacy gsPlatterKey.
static void gsWeldSuppressNativeBgGS(UIView *owner,UIView *bar,GSUNavState *state,GSUNavButtonPlatter *entry){
    suppressNavVevGS(owner,bar,state,8);
    gsUnifyNavDecorationGS(owner,entry,8);
}
// Layout-time sync for an already welded owner. This is the only place the
// pill's frame is written, always derived from the owner's current bounds, and
// it re-inserts the same instance if the system stripped it. Alpha/hidden are
// never written. Frame writes are deliberately NOT wrapped in
// performWithoutAnimation: outside an animation they apply immediately, and
// inside a UIKit transition they animate with the owner's own bounds change.
static void gsWeldSyncLayoutGS(UIView *owner,UIView *bar,GSUNavState *state){
    GSUNavButtonPlatter *entry=gsWeldedEntryGS(owner);
    if(!entry || !entry.pill)return;
    if(!GSOn(@"Navigation")){
        // Feature turned off while this owner was detached from any managed
        // bar, so restoreNavGS never saw it. This is the feature-off removal
        // path, not a scan-driven retire.
        [entry.pill removeFromSuperview];
        entry.pill=nil;
        objc_setAssociatedObject(owner,&navWeldKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    UIView *pill=entry.pill;
    CGRect frame=gsWeldedGlassFrameGS(owner.bounds);
    CGFloat radius=MIN(frame.size.width,frame.size.height)*0.5;
    if(pill.superview!=owner){
        [UIView performWithoutAnimation:^{
            [pill removeFromSuperview];
            pill.frame=frame;
            [owner insertSubview:pill atIndex:0];
        }];
        entry.lastRadius=-1.0;
    }else{
        if(owner.subviews.firstObject!=pill)[owner sendSubviewToBack:pill];
        if(!CGRectEqualToRect(pill.frame,frame))pill.frame=frame;
    }
    if(fabs(entry.lastRadius-radius)>0.05){
        I27GSConfigurePlatter((__bridge void *)pill,radius,24.0,85.0,68.0,55.0);
        entry.lastRadius=radius;
    }
    if(owner.clipsToBounds && !CGRectContainsRect(owner.bounds,frame)){
        entry.ownerWasClipping=YES;
        owner.clipsToBounds=NO;
    }
    if(bar && state)gsWeldSuppressNativeBgGS(owner,bar,state,entry);
}
// First (and only) mount of glass onto an owner. The entry lives on the owner
// itself via associated object, so the glass survives bar scans, transitions
// and even moving to another bar; state.buttons is only a registry so the
// feature-off teardown can find it.
static GSUNavButtonPlatter *gsWeldMountGS(UIView *owner,UIView *bar,GSUNavState *state,BOOL tinted){
    GSUNavButtonPlatter *entry=gsWeldedEntryGS(owner);
    if(entry){
        if(tinted)entry.tinted=YES;
        if(state && ![state.buttons containsObject:entry])[state.buttons addObject:entry];
        gsWeldSyncLayoutGS(owner,bar,state);
        return entry;
    }
    // One-time legacy cleanup before welding: a platter from the old
    // host/photo paths must not stack under the welded one. This never runs
    // again for this owner.
    GSPlatterRemove(owner);
    entry=ensureNavButtonEntryGS(owner,state,tinted,YES);
    UIView *glass=(__bridge_transfer UIView *)I27GSCreateNavBarPlatter();
    glass.userInteractionEnabled=NO;
    glass.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight|
        UIViewAutoresizingFlexibleLeftMargin|UIViewAutoresizingFlexibleRightMargin|
        UIViewAutoresizingFlexibleTopMargin|UIViewAutoresizingFlexibleBottomMargin;
    if(!gGSPlatterCls)gGSPlatterCls=glass.class;
    entry.pill=glass;
    entry.lastRadius=-1.0;
    objc_setAssociatedObject(owner,&navWeldKey,entry,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    gsWeldSyncLayoutGS(owner,bar,state);
    return entry;
}
// Drop registry entries whose button has deallocated (its glass went with it).
// Live buttons are never pruned, however a scan sees them.
static void gsDropDeadEntriesGS(GSUNavState *state){
    NSMutableIndexSet *dead=[NSMutableIndexSet indexSet];
    [state.buttons enumerateObjectsUsingBlock:^(GSUNavButtonPlatter *b,NSUInteger idx,__unused BOOL *stop){
        if(!b.button)[dead addIndex:idx];
    }];
    if(dead.count)[state.buttons removeObjectsAtIndexes:dead];
}
// A right-side button stack with at least two structural button children gets
// one glass welded to the stack itself. The decision is structural (position +
// child count), made at discovery time, and never revisited for mounted glass.
static BOOL gsNavIsMergeableRightStackGS(UIView *view,UINavigationBar *bar){
    if(!view || !bar || ![view isKindOfClass:gsClsButtonBarStackGS()])return NO;
    CGRect inBar=[view convertRect:view.bounds toView:bar];
    if(!navRectGS(inBar))return NO;
    BOOL rtl=bar.effectiveUserInterfaceLayoutDirection==UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat edge=CGRectGetMidX(bar.bounds)+(rtl?-0.02:0.02)*bar.bounds.size.width;
    if(rtl?CGRectGetMidX(inBar)>edge:CGRectGetMidX(inBar)<edge)return NO;
    NSInteger count=0;
    for(UIView *sub in view.subviews){
        if(navRectGS(sub.bounds) && sub.bounds.size.width>=16.0 && gsNavHasTextOrImageGS(sub,5))count++;
    }
    return count>=2;
}
static UIView *gsNavMergedOwnerGS(UIView *button,UINavigationBar *bar){
    UIView *owner=nil;
    for(UIView *v=button;v && v!=bar;v=v.superview){
        if([v isKindOfClass:gsClsButtonBarStackGS()] && gsNavIsMergeableRightStackGS(v,bar))owner=v;
    }
    return owner;
}
static BOOL gsNavStackHasWeldedChildGS(UIView *stack,NSInteger depth){
    if(!stack || depth<=0)return NO;
    for(UIView *c in stack.subviews){
        if(gsWeldedEntryGS(c))return YES;
        if(gsNavStackHasWeldedChildGS(c,depth-1))return YES;
    }
    return NO;
}
static void applyNavButtonGS(UIView *btn,UINavigationBar *bar,GSUNavState *state){
    if(!btn || !bar)return;
    if(!gsWeldedEntryGS(btn)){
        UIView *stack=gsNavMergedOwnerGS(btn,bar);
        // If a sibling was already welded individually before this stack
        // became mergeable, keep individual glass instead of stacking a
        // second merged pill over it; mounted glass is never retired.
        if(stack && (gsWeldedEntryGS(stack) || !gsNavStackHasWeldedChildGS(stack,4)))btn=stack;
    }
    // Requirement 11: UISegmentedControl is owned exclusively by standalone LGSegmentedControl.
    if(!gsWeldedEntryGS(btn) && gsNavFindSegmentedGS(btn,8)!=nil)return;
    BOOL isPhotoOverlay=[btn isKindOfClass:gsClsPhotoOverlayBtnGS()];
    BOOL isTitleCtrl=[btn isKindOfClass:gsClsNavTitleControlGS()] || [btn isKindOfClass:gsClsNavTitleViewGS()];
    if(!isPhotoOverlay)gsNavApplyLabelColorGS(btn,6);
    GSUNavButtonPlatter *entry=gsWeldMountGS(btn,bar,state,!isPhotoOverlay);
    if(!isTitleCtrl){
        gsNavUnifySmallButtonFontGS(btn,6,entry);
        gsAttachButtonFlexGS(btn,entry.pill);
    }
}
// Discovery only: find buttons that have no glass yet and mount them once.
// Already-welded owners just get a layout sync; nothing is ever retired here.
static void scanNavButtonsGS(UIView *view,UINavigationBar *bar,GSUNavState *state,NSInteger depth){
    if(!view || depth<=0 || gsIsPlatterViewGS(view) || [view isKindOfClass:GSUNavPillsHost.class])return;
    if([view isKindOfClass:gsClsUIBarBackgroundGS()] || [view isKindOfClass:UISearchBar.class] ||
       [view isKindOfClass:UISegmentedControl.class])return;
    if(gsWeldedEntryGS(view)){
        gsWeldSyncLayoutGS(view,bar,state);
        return;
    }
    // Merge right-side adjacent button group (e.g. Photos "选择" + "•••") into ONE
    // unified liquid glass pill welded to the stack itself.
    if(gsNavIsMergeableRightStackGS(view,bar) && !gsNavStackHasWeldedChildGS(view,4)){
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
       view.bounds.size.width>=24.0 && view.bounds.size.width<=280.0 &&
       view.bounds.size.height>=16.0 && view.bounds.size.height<=64.0 &&
       gsNavHasTextOrImageGS(view,5)){
        matched=YES;
    }
    if(matched){
        applyNavButtonGS(view,bar,state);
        return;
    }
    for(UIView *child in view.subviews)scanNavButtonsGS(child,bar,state,depth-1);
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
static void renderNavGS(UINavigationBar *bar,UIView *trigger){
    if(!bar)return;
    if(!GSOn(@"Navigation")){restoreNavGS(bar);return;}
    if(!bar.window)return;
    // High ceiling for 120Hz scrolling across multiple subview layout callbacks while still guarding infinite loops.
    if(!gsCircuitCheckGS(bar,&navBreakerKey,2400,1.0,@"nav"))return;
    GSUNavState *state=ensureNavStateGS(bar);
    // Plan 1: Lock bar tintColor so UIKit never flashes system blue on buttons.
    if(!bar.tintColor || ![bar.tintColor isEqual:UIColor.labelColor])bar.tintColor=UIColor.labelColor;
    // Keep the full-width system navigation-bar background native.
    if(trigger && [trigger isKindOfClass:gsClsUIBarBackgroundGS()])return;
    if(trigger){
        if([trigger isKindOfClass:UISegmentedControl.class])return;
        if(gsWeldedEntryGS(trigger)){
            applyNavButtonGS(trigger,bar,state);
            return;
        }
        UIView *parentStack=gsNavMergedOwnerGS(trigger,bar);
        if(parentStack){
            applyNavButtonGS(parentStack,bar,state);
            return;
        }
        Class photoCls=gsClsPhotoOverlayBtnGS();
        if([trigger isKindOfClass:gsClsButtonBarButtonGS()] ||
           (photoCls && [trigger isKindOfClass:photoCls]) ||
           [trigger isKindOfClass:gsClsNavTitleControlGS()] ||
           [trigger isKindOfClass:gsClsNavTitleViewGS()]){
            applyNavButtonGS(trigger,bar,state);
            return;
        }
        if([trigger isKindOfClass:gsClsModernBarButtonGS()]){
            UIView *ownerBtn=ancestorGS(trigger,gsClsButtonBarButtonGS());
            if(ownerBtn){
                applyNavButtonGS(ownerBtn,bar,state);
                return;
            }
        }
    }
    for(UIView *branch in bar.subviews){
        if([branch isKindOfClass:gsClsNavBarContentGS()]){
            scanNavButtonsGS(branch,bar,state,6);
        }
    }
    gsDropDeadEntriesGS(state);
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
    if(gsWeldedEntryGS(view)){
        // Welded owner outside any bar (mid-move or detached): keep its glass
        // glued to its bounds, or clean it up if the feature was turned off.
        gsWeldSyncLayoutGS(view,nil,nil);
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
static BOOL gsToolbarButtonHasImageGS(UIView *v,NSInteger depth){
    if(!v || depth<=0 || gsIsPlatterViewGS(v))return NO;
    if([v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image)return YES;
    for(UIView *c in v.subviews)if(gsToolbarButtonHasImageGS(c,depth-1))return YES;
    return NO;
}
static BOOL gsIsInteractiveToolbarButtonGS(UIView *btn){
    if(!btn)return NO;
    if(gsToolbarButtonHasImageGS(btn,5))return YES;
    if(!btn.userInteractionEnabled)return NO;
    if([btn isKindOfClass:UIControl.class])return YES;
    for(UIView *c in btn.subviews){
        if([c isKindOfClass:UIControl.class] && c.userInteractionEnabled)return YES;
    }
    return NO;
}
static BOOL gsToolbarHasControlDescendantGS(UIView *v,NSInteger depth){
    if(!v || depth<=0 || gsIsPlatterViewGS(v))return NO;
    for(UIView *c in v.subviews){
        if([c isKindOfClass:UIControl.class] || [c isKindOfClass:gsClsButtonBarButtonGS()])return YES;
        if(gsToolbarHasControlDescendantGS(c,depth-1))return YES;
    }
    return NO;
}
static void applyToolbarButtonGS(UIView *btn,UIToolbar *tb,GSUNavState *state){
    if(!btn || !tb)return;
    if(!gsWeldedEntryGS(btn) && gsNavFindSegmentedGS(btn,8)!=nil)return;
    gsNavApplyLabelColorGS(btn,6);
    GSUNavButtonPlatter *entry=gsWeldMountGS(btn,tb,state,YES);
    gsNavUnifySmallButtonFontGS(btn,6,entry);
    gsAttachButtonFlexGS(btn,entry.pill);
}
// Discovery only, same contract as scanNavButtonsGS: mount once, never retire.
static void scanToolbarButtonsGS(UIView *view,UIToolbar *tb,GSUNavState *state,NSInteger depth){
    if(!view || depth<=0 || gsIsPlatterViewGS(view) || [view isKindOfClass:GSUNavPillsHost.class])return;
    if([view isKindOfClass:gsClsUIBarBackgroundGS()] || [view isKindOfClass:UISearchBar.class] ||
       [view isKindOfClass:UISegmentedControl.class] || [view isKindOfClass:UISlider.class] ||
       [view isKindOfClass:UISwitch.class] || [view isKindOfClass:UITextField.class] ||
       [view isKindOfClass:UIPageControl.class])return;
    if(gsWeldedEntryGS(view)){
        gsWeldSyncLayoutGS(view,tb,state);
        return;
    }
    if([view isKindOfClass:gsClsButtonBarButtonGS()]){
        if(gsIsInteractiveToolbarButtonGS(view) ||
           (view.bounds.size.width>=28.0 && view.bounds.size.width<=260.0 && gsNavHasTextOrImageGS(view,4))){
            applyToolbarButtonGS(view,tb,state);
        }
        return;
    }
    if([view isKindOfClass:UIControl.class]){
        if(gsIsInteractiveToolbarButtonGS(view)){
            applyToolbarButtonGS(view,tb,state);
            return;
        }
    }
    if([view.superview isKindOfClass:gsClsButtonBarStackGS()] &&
       ![view isKindOfClass:gsClsButtonBarStackGS()]){
        if(!gsToolbarHasControlDescendantGS(view,5) &&
           ((view.userInteractionEnabled && gsToolbarButtonHasImageGS(view,5)) ||
            (view.bounds.size.width>=28.0 && view.bounds.size.width<=240.0 && gsNavHasTextOrImageGS(view,4)))){
            applyToolbarButtonGS(view,tb,state);
            return;
        }
    }
    if([view isKindOfClass:UILabel.class] &&
       !gsToolbarHasControlDescendantGS(view,2) &&
       view.bounds.size.width>=28.0 && view.bounds.size.width<=260.0 &&
       view.bounds.size.height>=14.0 && view.bounds.size.height<=48.0 &&
       gsNavHasTextOrImageGS(view,2)){
        applyToolbarButtonGS(view,tb,state);
        return;
    }
    for(UIView *child in view.subviews)scanToolbarButtonsGS(child,tb,state,depth-1);
}
static void gsRetireButtonPillGS(GSUNavButtonPlatter *b){
    gsResetPhotoLayoutGS(b);
    [b.pill removeFromSuperview];
    b.pill=nil;
    b.lastRadius=-1;
}
// Retained only for Safari's TabOverviewToolbar path (Safari.inc), unchanged.
// Navigation-bar and toolbar glass no longer prunes mounted pills.
static void pruneStaleToolbarPillsGS(UIToolbar *tb,GSUNavState *state){
    NSMutableIndexSet *dead=[NSMutableIndexSet indexSet];
    [state.buttons enumerateObjectsUsingBlock:^(GSUNavButtonPlatter *b,NSUInteger idx,__unused BOOL *stop){
        if(!b.inBarHost)return;
        UIView *btn=b.button;
        if(!btn || !btn.window || ![btn isDescendantOfView:tb] || !b.toolbarVisible){
            gsRetireButtonPillGS(b);
            [dead addIndex:idx];
        }
    }];
    if(dead.count)[state.buttons removeObjectsAtIndexes:dead];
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
    for(UIView *branch in tb.subviews){
        if([branch isKindOfClass:gsClsToolbarContentGS()])scanToolbarButtonsGS(branch,tb,state,7);
    }
    gsDropDeadEntriesGS(state);
}
