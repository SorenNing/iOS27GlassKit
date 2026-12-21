// Safari (com.apple.mobilesafari) iOS 27 three-piece floating bottom bar & TabOverviewToolbar:
// 1. In normal portrait browsing mode inside SFCapsuleCollectionView:
//    - Hide _toolbarBackdropView, _bottomSeparator, and the 6-button BrowserToolbar (alpha = 0, userInteractionEnabled = NO).
//    - Place left (< Back) & right (Tabs, long-press menu for Forward/Share/Bookmarks/More) 44x44 circular GlassPlatter buttons.
//    - Resize & align active SFCapsuleView between them at the bottom row, suppress its native white backgroundView/shadowView, and apply GlassPlatter.
// 2. During keyboard focus, minimization, landscape, or Tab Overview:
//    - Hide the left/right circular buttons and let SFCapsuleView keep its native frame (still with GlassPlatter).
// 3. In TabOverviewToolbar:
//    - Hide _background & _toolbarSeparator, force adaptive UIColor.labelColor, and apply GlassPlatter pills to visible BarButtons.

static char safariStateKey,safariBreakerKey,safariAlphaLockKey,safariBtnImgKey;
static void gsSafariCapsuleLayoutGS(UIView *cv);
static void gsSafariTabOverviewToolbarGS(UIView *tb);

static BOOL gsSafariIsAlphaLockedGS(UIView *v){
    return v && [objc_getAssociatedObject(v,&safariAlphaLockKey) boolValue];
}
static void gsSafariLockAlphaGS(UIView *v,BOOL lock){
    if(!v)return;
    BOOL wasLocked=gsSafariIsAlphaLockedGS(v);
    if(!lock && !wasLocked)return;
    if(lock && wasLocked){
        if(v.layer.animationKeys.count>0)[v.layer removeAnimationForKey:@"opacity"];
        if(v.alpha>0.01)v.alpha=0.0;
        if(v.layer.opacity>0.01f)v.layer.opacity=0.0f;
        return;
    }
    objc_setAssociatedObject(v,&safariAlphaLockKey,lock?@YES:nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if(lock){
        Class cls=[v class];
        static char safariAlphaHooksKey;
        if(!objc_getAssociatedObject(cls,&safariAlphaHooksKey)){
            objc_setAssociatedObject(cls,&safariAlphaHooksKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            SEL sel=@selector(setAlpha:);
            Method m=class_getInstanceMethod(cls,sel);
            if(m){
                IMP orig=method_getImplementation(m);
                IMP next=imp_implementationWithBlock(^(UIView *selfV,CGFloat alpha){
                    CGFloat out=(alpha>0.001 && gsSafariIsAlphaLockedGS(selfV))?0.0:alpha;
                    ((void(*)(id,SEL,CGFloat))orig)(selfV,sel,out);
                });
                class_replaceMethod(cls,sel,next,method_getTypeEncoding(m));
            }
        }
        if(v.layer.animationKeys.count>0)[v.layer removeAnimationForKey:@"opacity"];
        if(v.alpha>0.01)v.alpha=0.0;
        if(v.layer.opacity>0.01f)v.layer.opacity=0.0f;
    }else if(wasLocked){
        if(v.alpha<0.99)v.alpha=1.0;
        if(v.layer.opacity<0.99f)v.layer.opacity=1.0f;
    }
}

static id gsSafariIvarGS(id obj,const char *name){
    if(!obj || !name)return nil;
    Ivar iv=class_getInstanceVariable([obj class],name);
    if(!iv)return nil;
    return object_getIvar(obj,iv);
}
static NSHashTable<UIView *> *safariManagedGS(void){
    static NSHashTable<UIView *> *owners;static dispatch_once_t once;
    dispatch_once(&once,^{owners=[NSHashTable weakObjectsHashTable];});
    return owners;
}

@interface GSSafariBarHost : UIView
@end
@implementation GSSafariBarHost
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if(self.hidden || !self.userInteractionEnabled || self.alpha<=0.01)return nil;
    for(UIView *sub in [self.subviews reverseObjectEnumerator]){
        if(sub.hidden || !sub.userInteractionEnabled || sub.alpha<=0.01)continue;
        CGPoint sp=[self convertPoint:point toView:sub];
        UIView *hit=[sub hitTest:sp withEvent:event];
        if(hit)return hit;
    }
    return nil;
}
@end

@interface GSSafariCapsuleState : NSObject
@property(nonatomic,weak) UIView *collectionView;
@property(nonatomic,strong) GSSafariBarHost *barHost;
@property(nonatomic,strong) UIButton *leftButton;
@property(nonatomic,strong) UIButton *forwardButton;
@property(nonatomic,strong) UIButton *rightButton;
@property(nonatomic,strong) NSMutableArray<UIButton *> *extraButtons;
@property(nonatomic,weak) UIView *leftSource;
@property(nonatomic,weak) UIView *forwardSource;
@property(nonatomic,weak) UIView *rightSource;
@property(nonatomic,weak) UIBarButtonItem *leftItem;
@property(nonatomic,weak) UIBarButtonItem *forwardItem;
@property(nonatomic,weak) UIBarButtonItem *rightItem;
@property(nonatomic,copy) NSArray<UIBarButtonItem *> *extraItems;
@property(nonatomic,copy) NSArray<UIView *> *extraSources;
@property(nonatomic,copy) NSString *menuSignature;
@property(nonatomic) BOOL adjusting;
@end

@implementation GSSafariCapsuleState
- (void)dealloc {
    GSSafariBarHost *bh=_barHost;
    _barHost=nil;
    void (^cleanup)(void)=^{
        if(bh)[bh removeFromSuperview];
    };
    if(NSThread.isMainThread)cleanup();
    else if(bh)dispatch_async(dispatch_get_main_queue(),cleanup);
}
@end

static void gsSafariSettingsChangedGS(void){
    for(UIView *v in safariManagedGS().allObjects){
        if([v isKindOfClass:gsClsTabOverviewToolbarGS()])gsSafariTabOverviewToolbarGS(v);
        else gsSafariCapsuleLayoutGS(v);
    }
}
static UIControl *gsSafariFindControlGS(UIView *v,NSInteger depth){
    if(!v || depth<=0)return nil;
    if([v isKindOfClass:UIControl.class] && ((UIControl *)v).allTargets.count>0)return (UIControl *)v;
    for(UIView *c in v.subviews){
        UIControl *found=gsSafariFindControlGS(c,depth-1);
        if(found)return found;
    }
    return nil;
}
static UIView *gsSafariSelectedCapsuleViewGS(UIView *cv){
    if(!cv || ![cv respondsToSelector:@selector(selectedItemIndex)] || ![cv respondsToSelector:@selector(viewForItemAtIndex:)])return nil;
    unsigned long long count=[cv respondsToSelector:@selector(numberOfItems)]?((unsigned long long(*)(id,SEL))objc_msgSend)(cv,@selector(numberOfItems)):0;
    long long idx=((long long(*)(id,SEL))objc_msgSend)(cv,@selector(selectedItemIndex));
    if(idx<0 || (unsigned long long)idx>=count || idx>=1024)return nil;
    return ((UIView *(*)(id,SEL,long long))objc_msgSend)(cv,@selector(viewForItemAtIndex:),idx);
}
static UIView *gsSafariHitTestGS(UIView *cv,CGPoint point,UIEvent *event){
    if(!cv || !GSOn(@"Navigation"))return nil;
    GSSafariCapsuleState *state=objc_getAssociatedObject(cv,&safariStateKey);
    if(!state || !state.barHost || !state.barHost.window || state.barHost.hidden || state.barHost.alpha<=0.1)return nil;
    CGPoint p=[cv convertPoint:point toView:state.barHost];
    UIView *hit=[state.barHost hitTest:p withEvent:event];
    if(hit)return hit;
    UIView *cap=gsSafariSelectedCapsuleViewGS(cv);
    if(cap && cap.window && !cap.hidden && cap.alpha>0.1){
        CGPoint cp=[cv convertPoint:point toView:cap];
        UIView *capHit=[cap hitTest:cp withEvent:event];
        if(capHit)return capHit;
    }
    return nil;
}
static BOOL gsSafariPointInsideGS(UIView *cv,CGPoint point,UIEvent *event){
    if(!cv || !GSOn(@"Navigation"))return NO;
    GSSafariCapsuleState *state=objc_getAssociatedObject(cv,&safariStateKey);
    if(!state || !state.barHost || !state.barHost.window || state.barHost.hidden || state.barHost.alpha<=0.1)return NO;
    CGPoint p=[cv convertPoint:point toView:state.barHost];
    if([state.barHost hitTest:p withEvent:event]!=nil)return YES;
    UIView *cap=gsSafariSelectedCapsuleViewGS(cv);
    if(cap && cap.window && !cap.hidden && cap.alpha>0.1 && CGRectContainsPoint(cap.frame,point))return YES;
    return NO;
}
static BOOL gsSafariIsTabGroupSwitcherGS(UIView *cv){
    if(!cv)return NO;
    Class cvCls=gsClsCapsuleCollectionViewGS();
    UIView *p=cv.superview;
    for(int i=0;i<6 && p;i++,p=p.superview){
        if(gsClassNameContainsGS(object_getClass(p),"TabGroupSwitcher"))return YES;
        if(cvCls && [p isKindOfClass:cvCls]){
            UIView *alt=gsSafariIvarGS(p,"_alternateToolbarContentView");
            if(alt && (cv==alt || [cv isDescendantOfView:alt]))return YES;
        }
    }
    if([cv respondsToSelector:@selector(dataSource)]){
        id ds=((id(*)(id,SEL))objc_msgSend)(cv,@selector(dataSource));
        if(ds && gsClassNameContainsGS(object_getClass(ds),"TabGroupSwitcher"))return YES;
    }
    if([cv respondsToSelector:@selector(delegate)]){
        id dl=((id(*)(id,SEL))objc_msgSend)(cv,@selector(delegate));
        if(dl && gsClassNameContainsGS(object_getClass(dl),"TabGroupSwitcher"))return YES;
    }
    return NO;
}
static CGRect gsSafariSelectedCapsuleFrameGS(UIView *cv,CGRect origFrame){
    if(!cv || !GSOn(@"Navigation"))return origFrame;
    if(gsSafariIsTabGroupSwitcherGS(cv))return origFrame;
    GSSafariCapsuleState *state=objc_getAssociatedObject(cv,&safariStateKey);
    if(!state || !state.barHost || !state.barHost.window || state.barHost.hidden || state.barHost.alpha<=0.1)return origFrame;
    BOOL showingAlt=[cv respondsToSelector:@selector(isShowingAlternateToolbarContent)]?((BOOL(*)(id,SEL))objc_msgSend)(cv,@selector(isShowingAlternateToolbarContent)):NO;
    BOOL itemsHidden=[cv respondsToSelector:@selector(itemsAreHidden)]?((BOOL(*)(id,SEL))objc_msgSend)(cv,@selector(itemsAreHidden)):NO;
    BOOL isMin=[cv respondsToSelector:@selector(selectedItemIsMinimized)]?((BOOL(*)(id,SEL))objc_msgSend)(cv,@selector(selectedItemIsMinimized)):NO;
    BOOL isTop=[cv respondsToSelector:@selector(_layoutStyleIsTop)]?((BOOL(*)(id,SEL))objc_msgSend)(cv,@selector(_layoutStyleIsTop)):NO;
    double kbH=[cv respondsToSelector:@selector(_keyboardHeight)]?((double(*)(id,SEL))objc_msgSend)(cv,@selector(_keyboardHeight)):0.0;
    long long selState=[cv respondsToSelector:@selector(selectedItemState)]?((long long(*)(id,SEL))objc_msgSend)(cv,@selector(selectedItemState)):0;
    UIView *tbView=[cv respondsToSelector:@selector(toolbar)]?((UIView *(*)(id,SEL))objc_msgSend)(cv,@selector(toolbar)):nil;
    BOOL isTabOverviewTb=(tbView && [tbView isKindOfClass:gsClsTabOverviewToolbarGS()]);
    if(showingAlt || itemsHidden || isMin || isTop || isTabOverviewTb || kbH>10.0 || selState==2)return origFrame;
    UIView *cap=gsSafariSelectedCapsuleViewGS(cv);
    if(cap && cap.window && !cap.hidden && cap.alpha>0.1 && CGAffineTransformIsIdentity(cap.transform) && navRectGS(cap.frame))return cap.frame;
    return origFrame;
}
static UIView *gsSafariHitTestCapsuleFrameGS(UIView *cv,CGPoint point){
    if(!cv || !GSOn(@"Navigation"))return nil;
    GSSafariCapsuleState *state=objc_getAssociatedObject(cv,&safariStateKey);
    if(!state || !state.barHost || !state.barHost.window || state.barHost.hidden || state.barHost.alpha<=0.1)return nil;
    UIView *cap=gsSafariSelectedCapsuleViewGS(cv);
    if(cap && cap.window && !cap.hidden && cap.alpha>0.1 && CGRectContainsPoint(cap.frame,point))return cap;
    return nil;
}
static BOOL gsSafariShouldIgnoreTouchGS(UIView *cv,UITouch *touch){
    if(!cv || !touch || !GSOn(@"Navigation"))return NO;
    GSSafariCapsuleState *state=objc_getAssociatedObject(cv,&safariStateKey);
    if(!state || !state.barHost || state.barHost.alpha<0.1)return NO;
    return touch.view && [touch.view isDescendantOfView:state.barHost];
}
static BOOL gsSafariIsCustomBarActiveGS(UIView *cv){
    if(!cv || !cv.window || !GSOn(@"Navigation"))return NO;
    if(gsSafariIsTabGroupSwitcherGS(cv))return NO;
    GSSafariCapsuleState *state=objc_getAssociatedObject(cv,&safariStateKey);
    if(state && state.barHost && state.barHost.window && !state.barHost.hidden && state.barHost.alpha>0.1)return YES;
    BOOL isTop=[cv respondsToSelector:@selector(_layoutStyleIsTop)]?((BOOL(*)(id,SEL))objc_msgSend)(cv,@selector(_layoutStyleIsTop)):NO;
    BOOL isPortraitPhone=(cv.bounds.size.width>=300.0 && cv.bounds.size.width<520.0 &&
                          cv.window.bounds.size.height>cv.window.bounds.size.width);
    return (isPortraitPhone && !isTop);
}
static UITargetedPreview *gsSafariFixPreviewGS(UITargetedPreview *preview){
    if(!GSOn(@"Navigation") || ![preview isKindOfClass:UITargetedPreview.class])return preview;
    UIView *pv=preview.view;
    if(!pv || !navRectGS(pv.bounds) || pv.bounds.size.height<20.0)return preview;
    CGFloat r=MIN(22.0,MIN(pv.bounds.size.width,pv.bounds.size.height)*0.5);
    UIPreviewParameters *params=preview.parameters;
    if(params){
        params.backgroundColor=UIColor.clearColor;
        UIBezierPath *path=[UIBezierPath bezierPathWithRoundedRect:pv.bounds cornerRadius:r];
        params.visiblePath=path;
        params.shadowPath=path;
    }
    return preview;
}
static void gsSafariTriggerActionGS(UIView *srcView,UIBarButtonItem *item){
    UIControl *ctrl=gsSafariFindControlGS(srcView,4);
    if(ctrl){
        [ctrl sendActionsForControlEvents:UIControlEventTouchUpInside];
        return;
    }
    if(item){
        if(item.target && item.action){
            [UIApplication.sharedApplication sendAction:item.action to:item.target from:(id)item forEvent:nil];
            return;
        }
        if([item respondsToSelector:@selector(primaryAction)] && item.primaryAction){
            UIAction *pa=item.primaryAction;
            if([pa respondsToSelector:@selector(performWithSender:target:)]){
                ((void(*)(id,SEL,id,id))objc_msgSend)(pa,@selector(performWithSender:target:),srcView ?: (id)item,nil);
            }
            return;
        }
    }
}
static BOOL gsSafariViewEnabledGS(UIView *v,UIBarButtonItem *item){
    if(item && !item.enabled)return NO;
    if([v isKindOfClass:UIControl.class] && !((UIControl *)v).enabled)return NO;
    for(UIView *c in v.subviews){
        if([c isKindOfClass:UIControl.class] && !((UIControl *)c).enabled)return NO;
    }
    return YES;
}
static void gsSafariCollectToolbarButtonsGS(UIToolbar *tb,NSMutableArray<UIView *> *outBtns){
    if(!tb || ![tb isKindOfClass:UIToolbar.class])return;
    UIView *content=nil;
    for(UIView *s in tb.subviews){
        if([s isKindOfClass:gsClsToolbarContentGS()]){content=s;break;}
    }
    if(!content)return;
    NSMutableArray<UIView *> *raw=[NSMutableArray array];
    for(UIView *s in content.subviews){
        if([s isKindOfClass:gsClsButtonBarStackGS()]){
            for(UIView *c in s.subviews){
                if(!c.hidden && c.bounds.size.width>=12 && c.bounds.size.height>=12)[raw addObject:c];
            }
        }else if(([s isKindOfClass:gsClsButtonBarButtonGS()] || [s isKindOfClass:UIControl.class]) &&
                 !s.hidden && s.bounds.size.width>=12 && s.bounds.size.height>=12){
            [raw addObject:s];
        }
    }
    [raw sortUsingComparator:^NSComparisonResult(UIView *a,UIView *b){
        CGFloat ax=[a convertRect:a.bounds toView:tb].origin.x;
        CGFloat bx=[b convertRect:b.bounds toView:tb].origin.x;
        if(ax<bx)return NSOrderedAscending;
        if(ax>bx)return NSOrderedDescending;
        return NSOrderedSame;
    }];
    [outBtns addObjectsFromArray:raw];
}
static void gsSafariCollectToolbarItemsGS(UIToolbar *tb,NSMutableArray<UIBarButtonItem *> *outItems){
    if(!tb || ![tb isKindOfClass:UIToolbar.class])return;
    NSArray<UIBarButtonItem *> *items=[tb respondsToSelector:@selector(items)]?tb.items:nil;
    if(!items.count && [tb respondsToSelector:@selector(replacementToolbar)]){
        UIToolbar *rep=((UIToolbar *(*)(id,SEL))objc_msgSend)(tb,@selector(replacementToolbar));
        if(rep && [rep respondsToSelector:@selector(items)])items=rep.items;
    }
    for(UIBarButtonItem *it in items){
        if([it respondsToSelector:@selector(isSystemItem)] && ((BOOL(*)(id,SEL))objc_msgSend)(it,@selector(isSystemItem))){
            if([it respondsToSelector:@selector(systemItem)]){
                NSInteger sys=((NSInteger(*)(id,SEL))objc_msgSend)(it,@selector(systemItem));
                if(sys==UIBarButtonSystemItemFlexibleSpace || sys==UIBarButtonSystemItemFixedSpace)continue;
            }
        }
        if(it.title.length || it.image || it.customView || it.target || it.primaryAction || it.menu){
            [outItems addObject:it];
        }
    }
}
static UIImage *gsSafariFindImageInViewGS(UIView *v,NSInteger depth){
    if(!v || depth<=0)return nil;
    if([v isKindOfClass:UIImageView.class]){
        UIImage *img=((UIImageView *)v).image;
        if(img)return img;
    }
    if([v isKindOfClass:UIButton.class]){
        UIButton *b=(UIButton *)v;
        UIImage *img=b.currentImage ?: [b imageForState:UIControlStateNormal];
        if(img)return img;
    }
    for(UIView *c in v.subviews){
        UIImage *img=gsSafariFindImageInViewGS(c,depth-1);
        if(img)return img;
    }
    return nil;
}
static UIImage *gsSafariExtractExtraImageGS(UIView *src,UIBarButtonItem *item,NSUInteger idx){
    UIImage *raw=item.image ?: gsSafariFindImageInViewGS(src,4);
    if(raw){
        if([raw respondsToSelector:@selector(isSymbolImage)] && raw.isSymbolImage){
            UIImageSymbolConfiguration *cfg=[UIImageSymbolConfiguration configurationWithPointSize:18.0 weight:UIImageSymbolWeightMedium];
            UIImage *sized=[raw imageByApplyingSymbolConfiguration:cfg];
            if(sized)raw=sized;
        }
        return [raw imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }
    NSArray<NSString *> *fallbacks=@[@"square.and.arrow.up",@"book",@"ellipsis",@"arrow.down.circle"];
    NSString *sym=(idx<fallbacks.count)?fallbacks[idx]:@"ellipsis";
    UIImageSymbolConfiguration *cfg=[UIImageSymbolConfiguration configurationWithPointSize:18.0 weight:UIImageSymbolWeightMedium];
    return [[UIImage systemImageNamed:sym withConfiguration:cfg] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}
static UIButton *gsSafariMakeCircleButtonGS(NSString *symbolName,void (^onTap)(void)){
    UIButton *btn=[UIButton buttonWithType:UIButtonTypeCustom];
    btn.clipsToBounds=NO;
    btn.tintColor=UIColor.labelColor;
    if(symbolName.length){
        UIImageSymbolConfiguration *cfg=[UIImageSymbolConfiguration configurationWithPointSize:17.0 weight:UIImageSymbolWeightMedium];
        UIImage *img=[[UIImage systemImageNamed:symbolName withConfiguration:cfg] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        [btn setImage:img forState:UIControlStateNormal];
    }
    [btn addAction:[UIAction actionWithHandler:^(__unused UIAction *action){
        if(onTap)onTap();
    }] forControlEvents:UIControlEventTouchUpInside];
    return btn;
}
static void gsSafariUpdateCircleButtonGS(UIButton *btn,BOOL visible,BOOL enabled,CGRect frame){
    if(!btn)return;
    if(!visible){
        BOOL hasPlatter=(objc_getAssociatedObject(btn,&gsPlatterKey)!=nil);
        if(!btn.userInteractionEnabled && btn.alpha<0.01 && !hasPlatter)return;
        [UIView performWithoutAnimation:^{
            if(btn.userInteractionEnabled)btn.userInteractionEnabled=NO;
            if(btn.alpha>0.01)btn.alpha=0.0;
            if(btn.enabled)btn.enabled=NO;
            if(hasPlatter)GSPlatterRemove(btn);
        }];
        return;
    }
    static UIColor *disabledTint;static dispatch_once_t once;
    dispatch_once(&once,^{disabledTint=[UIColor.labelColor colorWithAlphaComponent:0.5];});
    UIColor *targetTint=enabled?UIColor.labelColor:disabledTint;
    BOOL validFrame=navRectGS(frame);
    [UIView performWithoutAnimation:^{
        if(!btn.userInteractionEnabled)btn.userInteractionEnabled=YES;
        if(btn.alpha<0.99)btn.alpha=1.0;
        if(btn.enabled!=enabled)btn.enabled=enabled;
        if(btn.tintColor!=targetTint && ![btn.tintColor isEqual:targetTint])btn.tintColor=targetTint;
        if(btn.imageView && btn.imageView.alpha<0.99)btn.imageView.alpha=1.0;
        if(validFrame){
            if(!CGRectEqualToRect(btn.frame,frame))btn.frame=frame;
            CGFloat r=MIN(btn.bounds.size.width,btn.bounds.size.height)*0.5;
            GSPlatterApply(btn,btn.bounds,r,24.0,85.0,68.0,55.0);
            if(btn.imageView && btn.subviews.lastObject!=btn.imageView)[btn bringSubviewToFront:btn.imageView];
        }else{
            GSPlatterRemove(btn);
        }
    }];
}
static void gsSafariHideExtraButtonsGS(GSSafariCapsuleState *state){
    if(!state || !state.extraButtons.count)return;
    for(UIButton *b in state.extraButtons){
        gsSafariUpdateCircleButtonGS(b,NO,NO,CGRectZero);
    }
}
static void gsSafariStyleCapsuleViewGS(UIView *capsuleView,BOOL active){
    if(!capsuleView)return;
    UIView *bgView=[capsuleView respondsToSelector:@selector(backgroundView)]?((UIView *(*)(id,SEL))objc_msgSend)(capsuleView,@selector(backgroundView)):nil;
    UIView *shView=[capsuleView respondsToSelector:@selector(shadowView)]?((UIView *(*)(id,SEL))objc_msgSend)(capsuleView,@selector(shadowView)):nil;
    UIView *contentCont=[capsuleView respondsToSelector:@selector(contentContainer)]?((UIView *(*)(id,SEL))objc_msgSend)(capsuleView,@selector(contentContainer)):nil;
    [UIView performWithoutAnimation:^{
        if(active){
            gsSafariLockAlphaGS(bgView,YES);
            gsSafariLockAlphaGS(shView,YES);
            if(navRectGS(capsuleView.bounds) && capsuleView.bounds.size.width>=40 && capsuleView.bounds.size.height>=24){
                CGFloat r=MIN(22.0,capsuleView.bounds.size.height*0.5);
                if(fabs(capsuleView.layer.cornerRadius-r)>0.05){
                    if([capsuleView respondsToSelector:@selector(setBackgroundCornerRadius:)]){
                        ((void(*)(id,SEL,double))objc_msgSend)(capsuleView,@selector(setBackgroundCornerRadius:),r);
                    }
                    capsuleView.layer.cornerRadius=r;
                }
                if(capsuleView.layer.cornerCurve!=kCACornerCurveContinuous)capsuleView.layer.cornerCurve=kCACornerCurveContinuous;
                if(capsuleView.layer.shadowOpacity!=0.0f)capsuleView.layer.shadowOpacity=0.0f;
                if(capsuleView.clipsToBounds)capsuleView.clipsToBounds=NO;
                GSPlatterApply(capsuleView,capsuleView.bounds,r,24.0,85.0,68.0,55.0);
                if(contentCont && contentCont.superview==capsuleView && capsuleView.subviews.lastObject!=contentCont)[capsuleView bringSubviewToFront:contentCont];
            }
        }else{
            gsSafariLockAlphaGS(bgView,NO);
            gsSafariLockAlphaGS(shView,NO);
            if(capsuleView.layer.cornerRadius!=0.0)capsuleView.layer.cornerRadius=0.0;
            GSPlatterRemove(capsuleView);
        }
    }];
}
static void gsSafariHideSideCapsuleGS(UIView *c,BOOL hide){
    if(!c)return;
    UIView *bgView=[c respondsToSelector:@selector(backgroundView)]?((UIView *(*)(id,SEL))objc_msgSend)(c,@selector(backgroundView)):nil;
    UIView *shView=[c respondsToSelector:@selector(shadowView)]?((UIView *(*)(id,SEL))objc_msgSend)(c,@selector(shadowView)):nil;
    UIView *contentCont=[c respondsToSelector:@selector(contentContainer)]?((UIView *(*)(id,SEL))objc_msgSend)(c,@selector(contentContainer)):nil;
    UIView *contentView=[c respondsToSelector:@selector(contentView)]?((UIView *(*)(id,SEL))objc_msgSend)(c,@selector(contentView)):nil;
    if(hide){
        GSPlatterRemove(c);
        gsSafariLockAlphaGS(bgView,YES);
        gsSafariLockAlphaGS(shView,YES);
        gsSafariLockAlphaGS(contentCont,YES);
        gsSafariLockAlphaGS(contentView,YES);
        for(UIView *sub in c.subviews){
            if(!gsIsPlatterViewGS(sub))gsSafariLockAlphaGS(sub,YES);
        }
        gsSafariLockAlphaGS(c,YES);
        c.userInteractionEnabled=NO;
    }else{
        gsSafariLockAlphaGS(c,NO);
        gsSafariLockAlphaGS(contentCont,NO);
        gsSafariLockAlphaGS(contentView,NO);
        for(UIView *sub in c.subviews){
            if(sub!=bgView && sub!=shView && !gsIsPlatterViewGS(sub) && gsSafariIsAlphaLockedGS(sub)){
                gsSafariLockAlphaGS(sub,NO);
            }
        }
        c.userInteractionEnabled=YES;
    }
}
static void gsSafariCollectCapsulesGS(UIView *v,UIView *rootCV,Class targetCls,Class cvCls,UIView *skip1,UIView *skip2,NSInteger depth,NSMutableArray<UIView *> *out){
    if(!v || !targetCls || depth<=0 || v==skip1 || v==skip2)return;
    for(UIView *sub in v.subviews){
        if(sub==skip1 || sub==skip2)continue;
        if(cvCls && sub!=rootCV && [sub isKindOfClass:cvCls])continue;
        if(gsClassNameContainsGS(object_getClass(sub),"TabGroupSwitcher"))continue;
        if([sub isKindOfClass:targetCls]){
            if(![out containsObject:sub])[out addObject:sub];
        }else if(depth>1){
            gsSafariCollectCapsulesGS(sub,rootCV,targetCls,cvCls,skip1,skip2,depth-1,out);
        }
    }
}
static UIView *gsSafariFindNestedCVGS(UIView *v,Class cvCls,NSInteger depth){
    if(!v || !cvCls || depth<=0)return nil;
    if([v isKindOfClass:cvCls])return v;
    for(UIView *sub in v.subviews){
        UIView *found=gsSafariFindNestedCVGS(sub,cvCls,depth-1);
        if(found)return found;
    }
    return nil;
}
static void gsSafariStripGeomAnimsGS(UIView *v){
    if(!v)return;
    CALayer *ly=v.layer;
    [ly removeAnimationForKey:@"position"];
    [ly removeAnimationForKey:@"bounds"];
    [ly removeAnimationForKey:@"bounds.origin"];
    [ly removeAnimationForKey:@"bounds.size"];
}
static void gsSafariSyncSideCapsulesGS(UIView *cv,GSSafariCapsuleState *state,UIView *selectedCap,BOOL hideOthers,BOOL styleSelected){
    if(!cv)return;
    Class capCls=gsClsCapsuleViewGS();
    Class cvCls=gsClsCapsuleCollectionViewGS();
    Class actCls=gsClsCapsuleActionViewGS();
    UIView *altView=gsSafariIvarGS(cv,"_alternateToolbarContentView");
    UIView *skip1=state?state.barHost:nil;
    NSMutableArray<UIView *> *caps=[NSMutableArray array];
    if(selectedCap)[caps addObject:selectedCap];
    if(capCls)gsSafariCollectCapsulesGS(cv,cv,capCls,cvCls,skip1,altView,4,caps);
    if([cv respondsToSelector:@selector(items)]){
        NSArray *itemObjs=((NSArray *(*)(id,SEL))objc_msgSend)(cv,@selector(items));
        if([itemObjs isKindOfClass:NSArray.class]){
            for(id itemObj in itemObjs){
                if([itemObj respondsToSelector:@selector(capsuleView)]){
                    UIView *itemCap=((UIView *(*)(id,SEL))objc_msgSend)(itemObj,@selector(capsuleView));
                    if(itemCap && ![caps containsObject:itemCap])[caps addObject:itemCap];
                }
            }
        }
    }
    if([cv respondsToSelector:@selector(viewForItemAtIndex:)]){
        unsigned long long cnt=[cv respondsToSelector:@selector(numberOfItems)]?((unsigned long long(*)(id,SEL))objc_msgSend)(cv,@selector(numberOfItems)):0;
        NSIndexSet *loaded=[cv respondsToSelector:@selector(indexesOfLoadedViews)]?((NSIndexSet *(*)(id,SEL))objc_msgSend)(cv,@selector(indexesOfLoadedViews)):nil;
        if(!loaded && [cv respondsToSelector:@selector(indexesOfVisibleItems)]){
            loaded=((NSIndexSet *(*)(id,SEL))objc_msgSend)(cv,@selector(indexesOfVisibleItems));
        }
        if([loaded isKindOfClass:NSIndexSet.class] && cnt>0){
            __block NSUInteger seen=0;
            [loaded enumerateIndexesUsingBlock:^(NSUInteger idx,BOOL *stop){
                if(seen>=64 || idx>=cnt){*stop=YES;return;}
                seen++;
                UIView *itemCap=((UIView *(*)(id,SEL,long long))objc_msgSend)(cv,@selector(viewForItemAtIndex:),(long long)idx);
                if(itemCap && ![caps containsObject:itemCap])[caps addObject:itemCap];
            }];
        }
    }
    [UIView performWithoutAnimation:^{
        for(UIView *c in caps){
            if(hideOthers && c!=selectedCap){
                gsSafariHideSideCapsuleGS(c,YES);
            }else{
                gsSafariHideSideCapsuleGS(c,NO);
                if(styleSelected)gsSafariStyleCapsuleViewGS(c,YES);
            }
        }
        if(actCls){
            NSMutableArray<UIView *> *acts=[NSMutableArray array];
            gsSafariCollectCapsulesGS(cv,cv,actCls,cvCls,skip1,altView,4,acts);
            for(UIView *a in acts){
                gsSafariLockAlphaGS(a,hideOthers);
                a.userInteractionEnabled=!hideOthers;
            }
        }
    }];
}
static void gsSafariRestoreCapsuleGS(UIView *cv,GSSafariCapsuleState *state){
    UIView *backdrop=gsSafariIvarGS(cv,"_toolbarBackdropView");
    UIView *sep=gsSafariIvarGS(cv,"_bottomSeparator");
    UIView *altView=gsSafariIvarGS(cv,"_alternateToolbarContentView");
    UIView *tb=[cv respondsToSelector:@selector(toolbar)]?((UIView *(*)(id,SEL))objc_msgSend)(cv,@selector(toolbar)):nil;
    [UIView performWithoutAnimation:^{
        gsSafariLockAlphaGS(backdrop,NO);
        gsSafariLockAlphaGS(sep,NO);
        if(tb){gsSafariLockAlphaGS(tb,NO);tb.userInteractionEnabled=YES;}
        for(UIView *sub in cv.subviews){
            if([sub isKindOfClass:UIToolbar.class] && gsSafariIsAlphaLockedGS(sub)){
                gsSafariLockAlphaGS(sub,NO);
                sub.userInteractionEnabled=YES;
            }
        }
        if(state.barHost)state.barHost.alpha=0.0;
    }];
    gsSafariUpdateCircleButtonGS(state.leftButton,NO,NO,CGRectZero);
    gsSafariUpdateCircleButtonGS(state.forwardButton,NO,NO,CGRectZero);
    gsSafariUpdateCircleButtonGS(state.rightButton,NO,NO,CGRectZero);
    gsSafariHideExtraButtonsGS(state);
    gsSafariSyncSideCapsulesGS(cv,state,nil,NO,NO);
    Class capCls=gsClsCapsuleViewGS();
    Class cvCls=gsClsCapsuleCollectionViewGS();
    NSMutableArray<UIView *> *caps=[NSMutableArray array];
    UIView *cap=gsSafariSelectedCapsuleViewGS(cv);
    if(cap)[caps addObject:cap];
    if(capCls)gsSafariCollectCapsulesGS(cv,cv,capCls,cvCls,state?state.barHost:nil,altView,3,caps);
    for(UIView *c in caps)gsSafariStyleCapsuleViewGS(c,NO);
}
static void gsSafariRebuildMenusGS(GSSafariCapsuleState *state){
    if(state.rightButton && state.rightButton.menu!=state.rightItem.menu){
        state.rightButton.menu=state.rightItem.menu;
        state.rightButton.showsMenuAsPrimaryAction=NO;
    }
    if(state.leftButton && state.leftButton.menu!=state.leftItem.menu){
        state.leftButton.menu=state.leftItem.menu;
        state.leftButton.showsMenuAsPrimaryAction=NO;
    }
    if(state.forwardButton && state.forwardButton.menu!=state.forwardItem.menu){
        state.forwardButton.menu=state.forwardItem.menu;
        state.forwardButton.showsMenuAsPrimaryAction=NO;
    }
}
static void gsSafariCapsuleLayoutGS(UIView *cv){
    if(!cv || !cv.window)return;
    GSSafariCapsuleState *state=objc_getAssociatedObject(cv,&safariStateKey);
    if(state && state.adjusting)return;
    if(!GSOn(@"Navigation")){
        if(state)gsSafariRestoreCapsuleGS(cv,state);
        return;
    }
    if(!gsCircuitCheckGS(cv,&safariBreakerKey,240,1.0,@"safari-capsule"))return;
    NSHashTable<UIView *> *owners=safariManagedGS();
    if(![owners containsObject:cv])[owners addObject:cv];
    if(!state){
        state=[GSSafariCapsuleState new];
        state.collectionView=cv;
        objc_setAssociatedObject(cv,&safariStateKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIView *backdrop=gsSafariIvarGS(cv,"_toolbarBackdropView");
    UIView *sep=gsSafariIvarGS(cv,"_bottomSeparator");
    UIView *tbView=[cv respondsToSelector:@selector(toolbar)]?((UIView *(*)(id,SEL))objc_msgSend)(cv,@selector(toolbar)):nil;
    BOOL isUIToolbar=(tbView && [tbView isKindOfClass:UIToolbar.class]);
    BOOL isTabOverviewTb=(tbView && [tbView isKindOfClass:gsClsTabOverviewToolbarGS()]);
    UIToolbar *tb=isUIToolbar?(UIToolbar *)tbView:nil;
    if(isTabOverviewTb)gsSafariTabOverviewToolbarGS(tbView);
    BOOL showingAlt=[cv respondsToSelector:@selector(isShowingAlternateToolbarContent)]?((BOOL(*)(id,SEL))objc_msgSend)(cv,@selector(isShowingAlternateToolbarContent)):NO;
    BOOL itemsHidden=[cv respondsToSelector:@selector(itemsAreHidden)]?((BOOL(*)(id,SEL))objc_msgSend)(cv,@selector(itemsAreHidden)):NO;
    BOOL isMin=[cv respondsToSelector:@selector(selectedItemIsMinimized)]?((BOOL(*)(id,SEL))objc_msgSend)(cv,@selector(selectedItemIsMinimized)):NO;
    BOOL isTop=[cv respondsToSelector:@selector(_layoutStyleIsTop)]?((BOOL(*)(id,SEL))objc_msgSend)(cv,@selector(_layoutStyleIsTop)):NO;
    double kbH=[cv respondsToSelector:@selector(_keyboardHeight)]?((double(*)(id,SEL))objc_msgSend)(cv,@selector(_keyboardHeight)):0.0;
    long long selState=[cv respondsToSelector:@selector(selectedItemState)]?((long long(*)(id,SEL))objc_msgSend)(cv,@selector(selectedItemState)):0;
    UIView *cap=gsSafariSelectedCapsuleViewGS(cv);
    BOOL focused=(kbH>10.0 || selState==2);
    if(!focused && cap){
        UIView *navBar=[cap respondsToSelector:@selector(contentView)]?((UIView *(*)(id,SEL))objc_msgSend)(cap,@selector(contentView)):nil;
        UITextField *tf=[navBar respondsToSelector:@selector(textField)]?((UITextField *(*)(id,SEL))objc_msgSend)(navBar,@selector(textField)):nil;
        if(tf && tf.isFirstResponder)focused=YES;
    }
    BOOL isTabGroupSwitcher=gsSafariIsTabGroupSwitcherGS(cv);
    BOOL isPortraitPhone=(cv.bounds.size.width>=300.0 && cv.bounds.size.width<520.0 &&
                          cv.window.bounds.size.height>cv.window.bounds.size.width);
    BOOL threePiece=(!isTabGroupSwitcher && isPortraitPhone && !isTop && !showingAlt && !itemsHidden && !isMin && !focused && cap!=nil && isUIToolbar && !isTabOverviewTb && cv.bounds.size.height>=70.0);

    // Always remove native white bottom backdrop when in portrait bottom Safari bar or TabOverview.
    [UIView performWithoutAnimation:^{
        gsSafariLockAlphaGS(backdrop,YES);
        gsSafariLockAlphaGS(sep,YES);
        if(!isTabGroupSwitcher && isPortraitPhone && !isTop){
            for(UIView *sub in cv.subviews){
                if([sub isKindOfClass:UIToolbar.class] && ![sub isKindOfClass:gsClsTabOverviewToolbarGS()]){
                    gsSafariLockAlphaGS(sub,YES);
                    sub.userInteractionEnabled=NO;
                }
            }
        }
    }];

    if(!threePiece){
        // In portrait bottom-bar mode, BrowserToolbar is owned by our custom glass bar and MUST stay
        // alpha-locked at 0 during Tab Overview / alternate toolbar / keyboard / minimized transitions
        // so native Safari toolbar buttons never flash over TabOverviewToolbar.
        BOOL keepTbHidden=(isTabOverviewTb || isMin || showingAlt || itemsHidden || focused || (!isTabGroupSwitcher && isPortraitPhone && !isTop && isUIToolbar));
        [UIView performWithoutAnimation:^{
            if(tb){
                if(keepTbHidden){
                    gsSafariLockAlphaGS(tb,YES);
                    tb.userInteractionEnabled=NO;
                }else{
                    gsSafariLockAlphaGS(tb,NO);
                    tb.userInteractionEnabled=YES;
                }
            }
            if(state.barHost)state.barHost.alpha=0.0;
            // When leaving browsing mode into Tab Overview, recenter active capsule if it still carries
            // our right-shifted threePiece origin so it never slides past the right screen edge.
            if(!isTabGroupSwitcher && isPortraitPhone && !isTop && cap && (showingAlt || isTabOverviewTb || itemsHidden)){
                CGFloat W=cv.bounds.size.width;
                if(W>100.0 && (CGRectGetMaxX(cap.frame)>W-4.0 || (cap.bounds.size.width>W*0.7 && fabs(cap.center.x-W*0.5)>6.0))){
                    gsSafariStripGeomAnimsGS(cap);
                    cap.center=CGPointMake(W*0.5,cap.center.y);
                }
            }
        }];
        if(tb && !keepTbHidden)toolbarGS(tb);
        gsSafariUpdateCircleButtonGS(state.leftButton,NO,NO,CGRectZero);
        gsSafariUpdateCircleButtonGS(state.forwardButton,NO,NO,CGRectZero);
        gsSafariUpdateCircleButtonGS(state.rightButton,NO,NO,CGRectZero);
        gsSafariHideExtraButtonsGS(state);
        // Never hide adjacent capsules in TabGroupSwitcherView (Private / N Tabs switcher in Tab Overview);
        // only keep adjacent browsing peek/trailing capsules hidden in portrait bottom-bar browsing mode.
        BOOL hideSideInNonThree=(!isTabGroupSwitcher && isPortraitPhone && !isTop);
        gsSafariSyncSideCapsulesGS(cv,state,cap,hideSideInNonThree,YES);
        // Immediately style any nested TabGroupSwitcher SFCapsuleCollectionView inside _alternateToolbarContentView
        // so Private / N Tabs pills appear on frame 0 with zero delay.
        if(!isTabGroupSwitcher && (showingAlt || isTabOverviewTb)){
            UIView *altView=gsSafariIvarGS(cv,"_alternateToolbarContentView");
            UIView *innerCV=gsSafariFindNestedCVGS(altView,gsClsCapsuleCollectionViewGS(),4);
            if(innerCV && innerCV!=cv)gsSafariCapsuleLayoutGS(innerCV);
        }
        return;
    }

    // Collect BrowserToolbar buttons & items before hiding BrowserToolbar.
    NSMutableArray<UIView *> *btns=[NSMutableArray array];
    NSMutableArray<UIBarButtonItem *> *items=[NSMutableArray array];
    gsSafariCollectToolbarButtonsGS(tb,btns);
    gsSafariCollectToolbarItemsGS(tb,items);
    if(btns.count>=3){
        state.leftSource=btns[0];
        state.forwardSource=btns[1];
        state.rightSource=btns.lastObject;
        state.extraSources=(btns.count>3)?[btns subarrayWithRange:NSMakeRange(2,btns.count-3)]:@[];
    }else if(btns.count==2){
        state.leftSource=btns.firstObject;
        state.forwardSource=nil;
        state.rightSource=btns.lastObject;
        state.extraSources=@[];
    }
    if(items.count>=3){
        state.leftItem=items[0];
        state.forwardItem=items[1];
        state.rightItem=items.lastObject;
        state.extraItems=(items.count>3)?[items subarrayWithRange:NSMakeRange(2,items.count-3)]:@[];
    }else if(items.count==2){
        state.leftItem=items.firstObject;
        state.forwardItem=nil;
        state.rightItem=items.lastObject;
        state.extraItems=@[];
    }

    [UIView performWithoutAnimation:^{
        if(tb){gsSafariLockAlphaGS(tb,YES);tb.userInteractionEnabled=NO;}
        if(cv.clipsToBounds)cv.clipsToBounds=NO;
    }];

    if(!state.barHost){
        GSSafariBarHost *bh=[[GSSafariBarHost alloc] initWithFrame:cv.bounds];
        bh.backgroundColor=UIColor.clearColor;
        bh.clipsToBounds=NO;
        bh.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        state.barHost=bh;
    }
    if(state.barHost.superview!=cv)[cv addSubview:state.barHost];
    else if(cv.subviews.lastObject!=state.barHost)[cv bringSubviewToFront:state.barHost];
    if(!CGRectEqualToRect(state.barHost.frame,cv.bounds))state.barHost.frame=cv.bounds;
    if(state.barHost.alpha<0.99)state.barHost.alpha=1.0;

    if(!state.leftButton){
        __weak GSSafariCapsuleState *weakSt=state;
        state.leftButton=gsSafariMakeCircleButtonGS(@"chevron.backward",^{
            GSSafariCapsuleState *st=weakSt;if(!st)return;
            gsSafariTriggerActionGS(st.leftSource,st.leftItem);
        });
        [state.barHost addSubview:state.leftButton];
    }
    if(!state.forwardButton){
        __weak GSSafariCapsuleState *weakSt=state;
        state.forwardButton=gsSafariMakeCircleButtonGS(@"chevron.forward",^{
            GSSafariCapsuleState *st=weakSt;if(!st)return;
            gsSafariTriggerActionGS(st.forwardSource,st.forwardItem);
        });
        [state.barHost addSubview:state.forwardButton];
    }
    if(!state.rightButton){
        __weak GSSafariCapsuleState *weakSt=state;
        state.rightButton=gsSafariMakeCircleButtonGS(@"square.on.square",^{
            GSSafariCapsuleState *st=weakSt;if(!st)return;
            gsSafariTriggerActionGS(st.rightSource,st.rightItem);
        });
        [state.barHost addSubview:state.rightButton];
    }

    // Two-row layout per user request:
    // - Upper row: Back (<) + Forward (>) + shortened URL Capsule + Tabs
    // - Lower row: enlarged remaining BrowserToolbar buttons (Share / Downloads / More)
    BOOL hasForward=(state.forwardSource!=nil || state.forwardItem!=nil);
    NSUInteger extraCount=MAX(state.extraSources.count,state.extraItems.count);
    if(extraCount>6)extraCount=6;
    CGFloat W=cv.bounds.size.width;
    CGFloat H=cv.bounds.size.height;
    CGFloat safeB=cv.safeAreaInsets.bottom;
    CGFloat btnSize=44.0;
    CGFloat sideM=(W<390.0)?10.0:14.0;
    CGFloat pairGap=(W<390.0)?6.0:8.0;
    CGFloat gap=(W<390.0)?6.0:8.0;
    CGFloat subSize=44.0;
    CGFloat subRowY=0.0;
    CGFloat topRowY=MAX(4.0,H-safeB-btnSize-8.0);
    if(extraCount>0){
        CGFloat bottomPad=(safeB>=20.0)?MAX(14.0,safeB-20.0):8.0;
        subRowY=H-bottomPad-subSize;
        topRowY=subRowY-10.0-btnSize;
    }
    CGRect leftF=CGRectMake(sideM,topRowY,btnSize,btnSize);
    CGRect rightF=CGRectMake(W-sideM-btnSize,topRowY,btnSize,btnSize);
    CGRect fwdF=CGRectMake(sideM+btnSize+pairGap,topRowY,btnSize,btnSize);
    CGFloat capX=hasForward?(CGRectGetMaxX(fwdF)+gap):(CGRectGetMaxX(leftF)+gap);
    CGFloat capW=MAX(120.0,CGRectGetMinX(rightF)-gap-capX);
    CGRect capF=CGRectMake(capX,topRowY,capW,btnSize);

    BOOL leftEn=gsSafariViewEnabledGS(state.leftSource,state.leftItem);
    BOOL fwdEn=hasForward?gsSafariViewEnabledGS(state.forwardSource,state.forwardItem):NO;
    BOOL rightEn=gsSafariViewEnabledGS(state.rightSource,state.rightItem);
    gsSafariUpdateCircleButtonGS(state.leftButton,YES,leftEn,leftF);
    gsSafariUpdateCircleButtonGS(state.forwardButton,hasForward,fwdEn,fwdF);
    gsSafariUpdateCircleButtonGS(state.rightButton,YES,rightEn,rightF);

    if(!state.extraButtons)state.extraButtons=[NSMutableArray array];
    while(state.extraButtons.count<extraCount){
        NSUInteger idx=state.extraButtons.count;
        __weak GSSafariCapsuleState *weakSt=state;
        UIButton *eb=gsSafariMakeCircleButtonGS(nil,^{
            GSSafariCapsuleState *st=weakSt;if(!st)return;
            UIView *src=(idx<st.extraSources.count)?st.extraSources[idx]:nil;
            UIBarButtonItem *it=(idx<st.extraItems.count)?st.extraItems[idx]:nil;
            gsSafariTriggerActionGS(src,it);
        });
        [state.barHost addSubview:eb];
        [state.extraButtons addObject:eb];
    }
    for(NSUInteger i=0;i<state.extraButtons.count;i++){
        UIButton *eb=state.extraButtons[i];
        if(i>=extraCount){
            gsSafariUpdateCircleButtonGS(eb,NO,NO,CGRectZero);
            continue;
        }
        UIView *src=(i<state.extraSources.count)?state.extraSources[i]:nil;
        UIBarButtonItem *it=(i<state.extraItems.count)?state.extraItems[i]:nil;
        UIImage *rawKey=it.image ?: gsSafariFindImageInViewGS(src,4);
        id prevKey=objc_getAssociatedObject(eb,&safariBtnImgKey);
        if(![eb imageForState:UIControlStateNormal] || (rawKey && rawKey!=prevKey)){
            UIImage *img=gsSafariExtractExtraImageGS(src,it,i);
            if(img)[eb setImage:img forState:UIControlStateNormal];
            objc_setAssociatedObject(eb,&safariBtnImgKey,rawKey ?: (id)NSNull.null,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if(eb.menu!=it.menu){
            eb.menu=it.menu;
            eb.showsMenuAsPrimaryAction=NO;
        }
        CGFloat cx;
        if(extraCount==1){
            cx=W*0.5;
        }else if(extraCount==2){
            cx=(i==0)?(W*0.32):(W*0.68);
        }else{
            CGFloat minCx=(extraCount==3)?MAX(sideM+subSize*0.5+24.0,W*0.18):(sideM+subSize*0.5+10.0);
            CGFloat maxCx=W-minCx;
            if(maxCx<=minCx){minCx=sideM+subSize*0.5;maxCx=W-minCx;}
            cx=minCx+(maxCx-minCx)*((CGFloat)i/(CGFloat)(extraCount-1));
        }
        CGRect ef=CGRectMake(round(cx-subSize*0.5),round(subRowY),subSize,subSize);
        BOOL en=gsSafariViewEnabledGS(src,it);
        gsSafariUpdateCircleButtonGS(eb,YES,en,ef);
    }
    gsSafariRebuildMenusGS(state);

    state.adjusting=YES;
    [UIView performWithoutAnimation:^{
        gsSafariStripGeomAnimsGS(cap);
        if(CGAffineTransformIsIdentity(cap.transform)){
            CGRect cur=cap.frame;
            if(fabs(cur.origin.x-capF.origin.x)>0.5 || fabs(cur.origin.y-capF.origin.y)>0.5 ||
               fabs(cur.size.width-capF.size.width)>0.5 || fabs(cur.size.height-capF.size.height)>0.5){
                cap.frame=capF;
                [cap setNeedsLayout];
            }
        }else{
            CGRect nb=CGRectMake(0.0,0.0,capF.size.width,capF.size.height);
            CGPoint nc=CGPointMake(CGRectGetMidX(capF),CGRectGetMidY(capF));
            if(fabs(cap.bounds.size.width-nb.size.width)>0.5 || fabs(cap.bounds.size.height-nb.size.height)>0.5){
                cap.bounds=nb;
                [cap setNeedsLayout];
            }
            if(fabs(cap.center.x-nc.x)>0.5 || fabs(cap.center.y-nc.y)>0.5){
                cap.center=nc;
            }
        }
    }];
    state.adjusting=NO;
    // Only show & style the active capsule; lock all adjacent peek & trailing capsules transparent and non-interactive.
    gsSafariSyncSideCapsulesGS(cv,state,cap,YES,YES);
}
static void gsSafariTabOverviewToolbarGS(UIView *tb){
    if(!tb || !tb.window)return;
    UIView *bg=gsSafariIvarGS(tb,"_background");
    UIView *sep=gsSafariIvarGS(tb,"_toolbarSeparator");
    UIView *container=gsSafariIvarGS(tb,"_contentContainer");
    if(!GSOn(@"Navigation")){
        [UIView performWithoutAnimation:^{
            gsSafariLockAlphaGS(bg,NO);
            gsSafariLockAlphaGS(sep,NO);
        }];
        restoreNavGS(tb);
        return;
    }
    if(!gsCircuitCheckGS(tb,&safariBreakerKey,240,1.0,@"safari-tab-tb"))return;
    NSHashTable<UIView *> *owners=safariManagedGS();
    if(![owners containsObject:tb])[owners addObject:tb];
    GSUNavState *state=ensureNavStateGS(tb);
    if(!tb.tintColor || ![tb.tintColor isEqual:UIColor.labelColor])tb.tintColor=UIColor.labelColor;
    [UIView performWithoutAnimation:^{
        gsSafariLockAlphaGS(bg,YES);
        gsSafariLockAlphaGS(sep,YES);
    }];
    gsNavApplyLabelColorGS(tb,6);
    GSUNavPillsHost *pillsHost=state.pillsHost;
    if(!pillsHost){
        pillsHost=[[GSUNavPillsHost alloc] initWithFrame:tb.bounds];
        pillsHost.backgroundColor=UIColor.clearColor;
        pillsHost.userInteractionEnabled=NO;
        pillsHost.clipsToBounds=NO;
        pillsHost.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        state.pillsHost=pillsHost;
    }
    [UIView performWithoutAnimation:^{
        if(!CGRectEqualToRect(pillsHost.frame,tb.bounds))pillsHost.frame=tb.bounds;
        if(pillsHost.superview!=tb){
            [pillsHost removeFromSuperview];
            if(container)[tb insertSubview:pillsHost belowSubview:container];
            else [tb insertSubview:pillsHost atIndex:0];
        }else if(container){
            NSUInteger pIdx=[tb.subviews indexOfObjectIdenticalTo:pillsHost];
            NSUInteger cIdx=[tb.subviews indexOfObjectIdenticalTo:container];
            if(cIdx!=NSNotFound && pIdx>cIdx)[tb insertSubview:pillsHost belowSubview:container];
        }
    }];
    const char *btnNames[]={"_addTabButton","_doneButton","_sidebarButton","_tabGroupButton","_cancelSearchButton"};
    for(size_t i=0;i<5;i++){
        UIView *btn=gsSafariIvarGS(tb,btnNames[i]);
        if(!btn || !btn.window || ![btn isDescendantOfView:tb] || btn.hidden || btn.alpha<0.02 || !navRectGS(btn.bounds)){
            for(GSUNavButtonPlatter *b in state.buttons){
                if(b.button==btn && b.pill){[UIView performWithoutAnimation:^{b.pill.alpha=0.0;}];}
            }
            continue;
        }
        GSUNavButtonPlatter *entry=ensureNavButtonEntryGS(btn,state,YES,YES);
        CGRect boxInHost=CGRectZero;BOOL hasLabel=NO,hasNativeBg=NO,anyAnim=NO;CGFloat maxContentAlpha=0.0;
        gsNavContentInHostGS(btn,tb,pillsHost,6,NO,&boxInHost,NULL,NULL,&hasLabel,&hasNativeBg,&maxContentAlpha,NULL,NULL,&anyAnim);
        if(CGRectIsEmpty(boxInHost) || maxContentAlpha<0.02){
            if(entry.pill && entry.pill.alpha>0.0)[UIView performWithoutAnimation:^{entry.pill.alpha=0.0;}];
            continue;
        }
        CGRect frameInHost=gsNavButtonPlatterRectGS(boxInHost,pillsHost.bounds,hasLabel);
        if(!navRectGS(frameInHost) || frameInHost.size.width<16 || frameInHost.size.height<16)continue;
        CGFloat maxRight=CGRectGetMaxX(pillsHost.bounds)-6.0;
        if(frameInHost.origin.x<6.0){
            CGFloat diff=6.0-frameInHost.origin.x;
            frameInHost.origin.x=6.0;
            frameInHost.size.width=MAX(24.0,frameInHost.size.width-diff);
        }
        if(CGRectGetMaxX(frameInHost)>maxRight){
            frameInHost.size.width=MAX(24.0,maxRight-frameInHost.origin.x);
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
        CGFloat targetAlpha=MAX(0.0,MIN(1.0,btn.alpha));
        BOOL needReparent=(pill.superview!=pillsHost);
        BOOL needFrame=!CGRectEqualToRect(pill.frame,frameInHost);
        BOOL needAlpha=fabs(pill.alpha-targetAlpha)>0.01;
        BOOL needRad=fabs(entry.lastRadius-radius)>0.05;
        if(pillCreated || needReparent || needFrame || needAlpha || needRad){
            [UIView performWithoutAnimation:^{
                [CATransaction begin];
                [CATransaction setDisableActions:YES];
                if(needReparent){[pill removeFromSuperview];[pillsHost addSubview:pill];}
                if(needFrame)pill.frame=frameInHost;
                if(needAlpha)pill.alpha=targetAlpha;
                if(pillCreated || needRad){
                    I27GSConfigurePlatter((__bridge void *)pill,radius,24.0,85.0,68.0,55.0);
                    entry.lastRadius=radius;
                }
                [CATransaction commit];
            }];
        }
    }
    pruneStaleToolbarPillsGS((UIToolbar *)tb,state);
}
