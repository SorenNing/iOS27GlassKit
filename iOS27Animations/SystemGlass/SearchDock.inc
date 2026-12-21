// Option B: Floating bottom GlassPlatter search capsule proxy.
// NEVER reparents or mutates constraints on the native UISearchBar — eliminating
// all top/side misalignment when UIKit reclaims or relays out the navigation bar.
// While inactive: native UISearchBar stays in place with alpha=0, proxy capsule floats at bottom.
// On tap: activates native UISearchController + focuses searchTextField; proxy hides while active
// and reappears automatically when search ends.
static char gsDockLink,gsDockBreakerKey;
static BOOL gsNear(CGFloat a,CGFloat b){return fabs(a-b)<.5;}
// GS_DOCK_GEOMETRY_BEGIN
static CGFloat gsDockInsetBaseGS(CGFloat current,CGFloat base,CGFloat added){
    if(fabs(current-(base+added))<.01)return base;
    return current>=added?current-added:current;
}
static BOOL gsDockTargetGS(CGRect root,CGRect safe,CGRect tab,CGRect keyboard,CGRect *target,CGFloat *reserve){
    safe=CGRectIntersection(root,safe);if(!gsSearchFiniteGS(safe))return NO;
    CGFloat left=CGRectGetMinX(safe)+16,right=CGRectGetMaxX(safe)-16;
    CGFloat boundary=CGRectGetMaxY(safe),gap=8;
    if(gsSearchFiniteGS(tab) && CGRectIntersectsRect(tab,root) && CGRectGetMinY(tab)>CGRectGetMidY(root)){
        boundary=MIN(boundary,CGRectGetMinY(tab));gap=10;
    }
    CGRect resting=CGRectMake(left,boundary-gap-52,right-left,52);
    CGRect overlap=CGRectIntersection(keyboard,root);
    if(gsSearchFiniteGS(overlap) && CGRectGetMaxX(overlap)>left && CGRectGetMinX(overlap)<right && CGRectGetMaxY(overlap)>CGRectGetMinY(resting) && CGRectGetMinY(overlap)<boundary){
        boundary=MIN(boundary,CGRectGetMinY(overlap));gap=8;
    }
    *target=CGRectMake(left,boundary-gap-52,right-left,52);*reserve=52+gap;
    return gsSearchFiniteGS(*target) && target->size.width>=160 && CGRectGetMinY(*target)>=CGRectGetMinY(safe)+4;
}
// GS_DOCK_GEOMETRY_END
@interface GSUDockHost : UIView
@property(nonatomic,weak) UINavigationController *navigation;
@property(nonatomic,weak) UIViewController *owner;
@property(nonatomic,weak) UINavigationItem *item;
@property(nonatomic,weak) UISearchController *controller;
@property(nonatomic,strong) UISearchController *heldController;
@property(nonatomic,weak) UISearchBar *bar;
@property(nonatomic,weak) UITableView *savedTable;
@property(nonatomic,strong) UIView *savedTableHeader;
@property(nonatomic,strong) UIImageView *iconView;
@property(nonatomic,strong) UILabel *placeholderLabel;
@property(nonatomic,strong) UIImageView *micView;
@property(nonatomic) BOOL adjusting,stopped,reserved,barSuppressed,detachedFromItem;
@property(nonatomic) CFTimeInterval activateGraceUntil;
@property(nonatomic,weak) UIViewController *insetOwner;
@property(nonatomic) CGFloat insetBase,insetAdded;
@property(nonatomic) CGRect keyboardFrame;
@property(nonatomic) BOOL keyboardKnown;
@property(nonatomic) CGRect lastLayoutBounds;
- (void)refresh;
- (void)place;
- (void)stop;
@end
@interface GSUDockLink : NSObject
@property(nonatomic,weak) GSUDockHost *host;
@property(nonatomic,weak) UIViewController *owner;
@property(nonatomic,weak) UISearchController *controller;
@end
@implementation GSUDockLink
@end
static GSUDockHost *dockHostGS(UISearchBar *bar){
    GSUDockLink *link=objc_getAssociatedObject(bar,&gsDockLink);return link.host;
}
static NSHashTable<GSUDockHost *> *gsAllDockHostsGS(void){
    static NSHashTable<GSUDockHost *> *hosts;static dispatch_once_t once;
    dispatch_once(&once,^{hosts=[NSHashTable weakObjectsHashTable];});
    return hosts;
}
static BOOL gsDeduplicateDockHostsOnWindowGS(GSUDockHost *current,UIWindow *w){
    if(!current || !w)return NO;
    NSHashTable<GSUDockHost *> *hosts=gsAllDockHostsGS();
    if(![hosts containsObject:current])[hosts addObject:current];
    UIView *curNavView=current.navigation.viewIfLoaded;
    for(GSUDockHost *other in hosts.allObjects){
        if(!other || other==current || other.stopped)continue;
        UIWindow *ow=other.navigation.viewIfLoaded.window ?: other.window;
        if(ow && ow!=w)continue;
        if(!ow || other.bar==current.bar || (current.controller && other.controller==current.controller)){
            [other stop];
            continue;
        }
        UIView *otherNavView=other.navigation.viewIfLoaded;
        if(curNavView && otherNavView && [otherNavView isDescendantOfView:curNavView] && other.alpha>0.01 && !other.hidden){
            return NO;
        }
        [other stop];
    }
    return YES;
}
static BOOL dockRejectedGS(__unused UISearchBar *bar){
    return NO;
}
static BOOL gsDockScrollViewEditingGS(UIView *v,NSInteger depth){
    if(!v || depth<=0 || v.hidden || v.alpha<0.02)return NO;
    if([v isKindOfClass:UITableView.class] && ((UITableView *)v).isEditing)return YES;
    if([v isKindOfClass:UICollectionView.class] && ((UICollectionView *)v).isEditing)return YES;
    for(UIView *c in v.subviews){
        if(gsDockScrollViewEditingGS(c,depth-1))return YES;
    }
    return NO;
}
static BOOL gsDockVCEditingGS(UIViewController *vc,NSInteger depth){
    if(!vc || depth<=0)return NO;
    if(vc.isEditing)return YES;
    for(UIViewController *child in vc.childViewControllers){
        if(child.isViewLoaded && child.view.window && gsDockVCEditingGS(child,depth-1))return YES;
    }
    return NO;
}
static void gsDockCollectToolbarsGS(UIView *v,UIWindow *w,UIView *root,NSInteger depth,CGRect *bottomRect,CGFloat *uncovered){
    if(!v || depth<=0 || v.hidden || v.alpha<=0.02)return;
    if([v isKindOfClass:UIToolbar.class]){
        if(v.window==w && v.bounds.size.width>=160.0 && v.bounds.size.height>=28.0){
            CGRect tr=[v convertRect:v.bounds toView:root];
            if(gsSearchFiniteGS(tr) && CGRectGetMinY(tr)>CGRectGetMidY(root.bounds) && CGRectIntersectsRect(tr,root.bounds)){
                if(CGRectIsEmpty(*bottomRect) || CGRectGetMinY(tr)<CGRectGetMinY(*bottomRect))*bottomRect=tr;
                *uncovered=MIN(*uncovered,CGRectGetMinY(tr));
            }
        }
        return;
    }
    if([v isKindOfClass:UIScrollView.class])return;
    for(UIView *c in v.subviews)gsDockCollectToolbarsGS(c,w,root,depth-1,bottomRect,uncovered);
}
@implementation GSUDockHost
- (instancetype)initWithFrame:(CGRect)frame {
    if((self=[super initWithFrame:frame])){
        self.backgroundColor=UIColor.clearColor;
        self.clipsToBounds=NO;
        self.accessibilityTraits=UIAccessibilityTraitSearchField;
        self.isAccessibilityElement=YES;

        UIImageSymbolConfiguration *symCfg=[UIImageSymbolConfiguration configurationWithPointSize:17.0 weight:UIImageSymbolWeightMedium];
        UIImage *mag=[UIImage systemImageNamed:@"magnifyingglass" withConfiguration:symCfg];
        _iconView=[[UIImageView alloc] initWithImage:mag];
        _iconView.tintColor=UIColor.secondaryLabelColor;
        _iconView.contentMode=UIViewContentModeCenter;
        _iconView.userInteractionEnabled=NO;
        [self addSubview:_iconView];

        _placeholderLabel=[[UILabel alloc] init];
        _placeholderLabel.font=[UIFont systemFontOfSize:17.0 weight:UIFontWeightRegular];
        _placeholderLabel.textColor=UIColor.secondaryLabelColor;
        _placeholderLabel.text=@"搜索";
        _placeholderLabel.userInteractionEnabled=NO;
        [self addSubview:_placeholderLabel];

        UIImage *mic=[UIImage systemImageNamed:@"mic.fill" withConfiguration:symCfg];
        _micView=[[UIImageView alloc] initWithImage:mic];
        _micView.tintColor=UIColor.secondaryLabelColor;
        _micView.contentMode=UIViewContentModeCenter;
        _micView.userInteractionEnabled=NO;
        [self addSubview:_micView];

        UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(activateSearchProxy)];
        [self addGestureRecognizer:tap];
    }
    return self;
}
- (void)dealloc {[NSNotificationCenter.defaultCenter removeObserver:self];}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b=self.bounds;
    if(!gsSearchFiniteGS(b) || b.size.width<80 || b.size.height<24)return;
    UIView *platter=GSPlatterApply(self,b,b.size.height*0.5,24.0,85.0,68.0,55.0);
    if(CGRectEqualToRect(_lastLayoutBounds,b) && platter && self.subviews.firstObject==platter)return;
    _lastLayoutBounds=b;
    CGFloat cy=b.size.height*0.5;
    CGRect iconF=CGRectMake(16.0,round(cy-12.0),24.0,24.0);
    CGRect micF=CGRectMake(b.size.width-40.0,round(cy-12.0),24.0,24.0);
    CGFloat labelX=CGRectGetMaxX(iconF)+8.0;
    CGFloat labelW=MAX(40.0,CGRectGetMinX(micF)-labelX-8.0);
    CGRect labelF=CGRectMake(labelX,round(cy-13.0),labelW,26.0);
    if(!CGRectEqualToRect(_iconView.frame,iconF))_iconView.frame=iconF;
    if(!CGRectEqualToRect(_micView.frame,micF))_micView.frame=micF;
    if(!CGRectEqualToRect(_placeholderLabel.frame,labelF))_placeholderLabel.frame=labelF;
    if(self.subviews.firstObject!=platter && platter)[self sendSubviewToBack:platter];
}
- (void)syncPlaceholder {
    UISearchBar *b=self.bar;
    NSString *ph=b.placeholder.length?b.placeholder:b.searchTextField.placeholder;
    if(!ph.length)ph=@"搜索";
    if(![_placeholderLabel.text isEqualToString:ph]){
        _placeholderLabel.text=ph;
        self.accessibilityLabel=ph;
    }
}
- (BOOL)isSearchActive {
    UISearchController *sc=self.controller;
    UISearchBar *b=self.bar;
    if(sc && sc.isBeingDismissed){self.activateGraceUntil=0;return NO;}
    if(self.activateGraceUntil>CACurrentMediaTime())return YES;
    if(sc && (sc.active || sc.isBeingPresented))return YES;
    if(b && (b.searchTextField.isFirstResponder || b.isFirstResponder))return YES;
    return NO;
}
- (void)restoreNativeBarVisibility {
    if(self.detachedFromItem){
        self.detachedFromItem=NO;
        UINavigationItem *it=self.item;
        UISearchController *held=self.heldController;
        if(it && held && it.searchController!=held){
            [UIView performWithoutAnimation:^{
                it.searchController=held;
                UINavigationBar *nb=self.navigation.navigationBar;
                [nb setNeedsLayout];
            }];
        }
    }
    if(self.savedTable && self.savedTableHeader){
        UITableView *tbl=self.savedTable;
        UIView *hdr=self.savedTableHeader;
        self.savedTable=nil;
        self.savedTableHeader=nil;
        if(tbl.tableHeaderView!=hdr){
            [UIView performWithoutAnimation:^{
                tbl.tableHeaderView=hdr;
                [tbl setNeedsLayout];
            }];
        }
    }
    UISearchBar *b=self.bar;
    if(b && self.barSuppressed){
        self.barSuppressed=NO;
        [UIView performWithoutAnimation:^{
            if(b.alpha<0.99)b.alpha=1.0;
            if(!b.userInteractionEnabled)b.userInteractionEnabled=YES;
        }];
    }
}
- (void)suppressNativeBarVisibility {
    UISearchBar *b=self.bar;
    if(!b)return;
    self.barSuppressed=YES;
    [UIView performWithoutAnimation:^{
        if(b.alpha>0.01)b.alpha=0.0;
        if(b.userInteractionEnabled)b.userInteractionEnabled=NO;
    }];
    UINavigationItem *it=self.item;
    UISearchController *sc=self.controller;
    if(it && sc && !self.detachedFromItem && it.searchController==sc){
        self.heldController=sc;
        self.detachedFromItem=YES;
        [UIView performWithoutAnimation:^{
            it.searchController=nil;
            UINavigationBar *nb=self.navigation.navigationBar;
            [nb setNeedsLayout];
        }];
    }else if(!sc && !self.savedTableHeader){
        UITableView *tbl=(UITableView *)ancestorGS(b,UITableView.class);
        if(tbl && tbl.tableHeaderView==b){
            self.savedTable=tbl;
            self.savedTableHeader=b;
            [UIView performWithoutAnimation:^{
                tbl.tableHeaderView=[[UIView alloc] initWithFrame:CGRectMake(0,0,0,0.01)];
                [tbl setNeedsLayout];
            }];
        }
    }
}
- (void)activateSearchProxy {
    if(self.stopped)return;
    UISearchController *sc=self.controller;
    UISearchBar *b=self.bar;
    if(!b)return;
    self.adjusting=YES;
    self.activateGraceUntil=CACurrentMediaTime()+1.2;
    [self restoreNativeBarVisibility];
    [self releaseInset];
    [UIView performWithoutAnimation:^{
        self.alpha=0.0;
        self.userInteractionEnabled=NO;
    }];
    self.adjusting=NO;
    if(sc && !sc.active)sc.active=YES;
    if(b.searchTextField && !b.searchTextField.isFirstResponder){
        [b.searchTextField becomeFirstResponder];
    }else if(!b.isFirstResponder){
        [b becomeFirstResponder];
    }
    __weak UISearchBar *weakBar=b;
    dispatch_async(dispatch_get_main_queue(),^{
        UISearchBar *sb=weakBar;
        if(!sb || !sb.window)return;
        if(sb.searchTextField && !sb.searchTextField.isFirstResponder){
            [sb.searchTextField becomeFirstResponder];
        }
    });
    if(GSDiagOn())GSLog(@"dock",@"proxy-activated",NSStringFromClass(b.class));
}
- (UIView *)hostRoot {
    return self.navigation.viewIfLoaded;
}
- (void)releaseInset {
    UIViewController *vc=self.insetOwner;
    if(self.reserved && vc){
        UIEdgeInsets insets=vc.additionalSafeAreaInsets;CGFloat base=gsDockInsetBaseGS(insets.bottom,self.insetBase,self.insetAdded);
        if(!gsNear(insets.bottom,base)){insets.bottom=base;vc.additionalSafeAreaInsets=insets;}
    }
    self.reserved=NO;self.insetOwner=nil;self.insetAdded=0;
}
- (void)reserveInset:(CGFloat)extra {
    UIViewController *vc=self.owner;
    if(self.insetOwner!=vc)[self releaseInset];
    if(!vc)return;
    UIEdgeInsets insets=vc.additionalSafeAreaInsets;
    CGFloat base=self.reserved?gsDockInsetBaseGS(insets.bottom,self.insetBase,self.insetAdded):insets.bottom;
    self.insetBase=base;self.insetAdded=extra;self.insetOwner=vc;self.reserved=YES;
    if(!gsNear(insets.bottom,base+extra)){insets.bottom=base+extra;vc.additionalSafeAreaInsets=insets;}
}
- (void)stop {
    if(self.stopped)return;self.stopped=YES;self.adjusting=YES;
    self.activateGraceUntil=0;
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self releaseInset];
    [self restoreNativeBarVisibility];
    self.heldController=nil;
    UISearchBar *b=self.bar;
    if(b){
        GSUDockLink *link=objc_getAssociatedObject(b,&gsDockLink);
        if(link && link.host==self)link.host=nil;
        objc_setAssociatedObject(b.searchTextField,&gsDockSource,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    GSPlatterRemove(self);
    [self removeFromSuperview];
    self.adjusting=NO;
}
- (void)refresh {
    if(self.stopped || self.adjusting)return;
    [self place];
}
- (void)editing:(NSNotification *)note {
    if([note.name isEqual:UITextFieldTextDidEndEditingNotification])self.activateGraceUntil=0;
    [self place];
}
- (void)keyboard:(NSNotification *)note {
    if(self.stopped)return;
    if([note.name isEqual:UIKeyboardDidHideNotification]){
        self.keyboardKnown=NO;self.keyboardFrame=CGRectZero;[self place];return;
    }
    NSValue *val=note.userInfo[UIKeyboardFrameEndUserInfoKey];
    if(val){self.keyboardFrame=val.CGRectValue;self.keyboardKnown=YES;[self place];}
}
- (void)place {
    if(self.stopped || self.adjusting)return;
    UISearchController *sc=self.controller;
    UISearchBar *b=self.bar;UIView *root=[self hostRoot];
    BOOL scMismatch=self.item && self.item.searchController!=sc && !(self.detachedFromItem && self.item.searchController==nil);
    if(!b || !root || !root.window || scMismatch){[self stop];return;}
    if(!gsCircuitCheckGS(self,&gsDockBreakerKey,120,1.0,@"dock"))return;
    self.adjusting=YES;
    [self syncPlaceholder];
    BOOL active=[self isSearchActive];
    if(active){
        [self restoreNativeBarVisibility];
        [self releaseInset];
        [UIView performWithoutAnimation:^{
            if(self.alpha>0.01)self.alpha=0.0;
            if(self.userInteractionEnabled)self.userInteractionEnabled=NO;
        }];
        GSField(b.searchTextField);
        self.adjusting=NO;
        return;
    }
    UIViewController *ownVC=self.owner;
    BOOL editing=gsDockVCEditingGS(ownVC,4) || self.navigation.isEditing || (ownVC.isViewLoaded && gsDockScrollViewEditingGS(ownVC.view,4));
    if(editing){
        [self suppressNativeBarVisibility];
        [self releaseInset];
        [UIView performWithoutAnimation:^{
            if(self.alpha>0.01)self.alpha=0.0;
            if(self.userInteractionEnabled)self.userInteractionEnabled=NO;
        }];
        self.adjusting=NO;
        return;
    }
    UIWindow *w=root.window;
    CGRect safe=[w convertRect:UIEdgeInsetsInsetRect(w.bounds,w.safeAreaInsets) toView:root];
    safe=CGRectIntersection(safe,root.bounds);
    CGFloat uncovered=CGRectGetMaxY(safe);
    CGRect tabRect=CGRectZero;
    UITabBar *tab=self.owner.tabBarController.tabBar;
    if(tab.window==w && !tab.hidden && tab.alpha>.02){
        CGRect tr=[tab convertRect:tab.bounds toView:root];
        if(CGRectGetMinY(tr)>CGRectGetMidY(root.bounds) && CGRectIntersectsRect(tr,root.bounds)){
            tabRect=tr;uncovered=MIN(uncovered,CGRectGetMinY(tr));
        }
    }
    UIToolbar *navTB=(self.navigation && !self.navigation.toolbarHidden)?self.navigation.toolbar:nil;
    if(navTB && navTB.window==w && !navTB.hidden && navTB.alpha>.02){
        CGRect tr=[navTB convertRect:navTB.bounds toView:root];
        if(gsSearchFiniteGS(tr) && CGRectGetMinY(tr)>CGRectGetMidY(root.bounds) && CGRectIntersectsRect(tr,root.bounds)){
            if(CGRectIsEmpty(tabRect) || CGRectGetMinY(tr)<CGRectGetMinY(tabRect))tabRect=tr;
            uncovered=MIN(uncovered,CGRectGetMinY(tr));
        }
    }
    gsDockCollectToolbarsGS(root,w,root,6,&tabRect,&uncovered);
    if(ownVC.isViewLoaded && ownVC.view!=root){
        gsDockCollectToolbarsGS(ownVC.view,w,root,5,&tabRect,&uncovered);
    }
    CGRect kbRect=CGRectZero;
    CGRect kb=root.keyboardLayoutGuide.layoutFrame;
    if(kb.size.height>80 && CGRectIntersectsRect(kb,root.bounds))kbRect=kb;
    if(self.keyboardKnown){
        CGRect k=[w convertRect:self.keyboardFrame fromCoordinateSpace:w.screen.coordinateSpace];
        k=[root convertRect:k fromView:w];
        CGRect overlap=CGRectIntersection(k,root.bounds);
        if(!CGRectIsNull(overlap) && overlap.size.width>safe.size.width*.6 && overlap.size.height>80){
            if(!gsSearchFiniteGS(kbRect) || CGRectGetMinY(k)<CGRectGetMinY(kbRect))kbRect=k;
        }
    }
    CGRect target=CGRectZero;CGFloat reserve=60;
    if(!gsDockTargetGS(root.bounds,safe,tabRect,kbRect,&target,&reserve)){
        [self restoreNativeBarVisibility];
        self.adjusting=NO;return;
    }
    if(!gsDeduplicateDockHostsOnWindowGS(self,w)){
        self.adjusting=NO;
        [self stop];
        return;
    }
    [self suppressNativeBarVisibility];
    [UIView performWithoutAnimation:^{
        if(self.superview!=root){[self removeFromSuperview];[root addSubview:self];}
        if(!CGRectEqualToRect(self.frame,target))self.frame=target;
        if(self.alpha<0.99)self.alpha=1.0;
        if(!self.userInteractionEnabled)self.userInteractionEnabled=YES;
        if(root.subviews.lastObject!=self)[root bringSubviewToFront:self];
    }];
    if(!objc_getAssociatedObject(b.searchTextField,&gsDockSource)){
        objc_setAssociatedObject(b.searchTextField,&gsDockSource,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGFloat extra=MAX(reserve,MIN(78,uncovered-CGRectGetMinY(target)));
    [self reserveInset:extra];
    if(GSDiagOn())GSLog(@"dock",@"proxy-placed",[NSString stringWithFormat:@"bar=%@ rect=%.0f,%.0f,%.0f,%.0f res=%.0f",NSStringFromClass(b.class),target.origin.x,target.origin.y,target.size.width,target.size.height,extra]);
    self.adjusting=NO;
}
@end
