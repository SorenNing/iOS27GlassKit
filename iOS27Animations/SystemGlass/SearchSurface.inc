// Search & App Library: suppress native solid/_UISearchBarSearchFieldBackgroundView
// or MTMaterialView field background (alpha=0, reversible) and replace in-place
// with a single capsule GlassPlatter. Never touches the 430x147 App Library feather bar.
@class GSUNativeSearchState;
static char fieldKey,gsLibraryKey,gsDockSource,gsSearchBreakerKey,gsSearchSuppressedKey;
static BOOL gSearchRestoringAlpha=NO;
static BOOL gsSearchKindGS(id obj,NSString *name);
static void GSField(UITextField *field);
static void gsSearchMarkSuppressedGS(UIView *v){
    if(!v)return;
    if(objc_getAssociatedObject(v,&gsSearchSuppressedKey)==nil){
        objc_setAssociatedObject(v,&gsSearchSuppressedKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        gGSSearchSuppressedCount++;
    }
}
static BOOL gsIsSearchSuppressedGS(UIView *v){
    if(!v || gSearchRestoringAlpha)return NO;
    if(gGSSearchSuppressedCount>0 && objc_getAssociatedObject(v,&gsSearchSuppressedKey)!=nil)return YES;
    if(gGSSearchOn && gGSSpotlightOn && (gGSIsSpringBoard || gGSIsSpotlight)){
        Class spuiCls=gsClsSPUIHeaderBlurGS();
        if(spuiCls && [v isKindOfClass:spuiCls])return YES;
    }
    return NO;
}
static void gsSearchReleaseViewGS(UIView *v,CGFloat originalAlpha){
    if(!v)return;
    if(objc_getAssociatedObject(v,&gsSearchSuppressedKey)!=nil){
        objc_setAssociatedObject(v,&gsSearchSuppressedKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if(gGSSearchSuppressedCount>0)gGSSearchSuppressedCount--;
    }
    BOOL prev=gSearchRestoringAlpha;gSearchRestoringAlpha=YES;
    if(v.alpha<0.01)[UIView performWithoutAnimation:^{v.alpha=originalAlpha;v.layer.opacity=(float)originalAlpha;}];
    gSearchRestoringAlpha=prev;
}
static BOOL gsSearchExpectsDarkGlassGS(UITextField *field){
    if(gGSIsSpotlight)return YES;
    UIColor *c=field.textColor ?: field.leftView.tintColor ?: field.tintColor;
    if(!c)return NO;
    UIColor *resolved=[c resolvedColorWithTraitCollection:field.traitCollection];
    CGFloat r=0,g=0,b=0,a=0;
    if([resolved getRed:&r green:&g blue:&b alpha:&a] && a>0.2)return (0.299*r+0.587*g+0.114*b)>0.65;
    CGFloat w=0;
    if([resolved getWhite:&w alpha:&a] && a>0.2)return w>0.65;
    return NO;
}
static BOOL gsSearchIsSpotlightContextGS(UITextField *field){
    if(gGSIsSpotlight)return YES;
    if(gGSIsSpringBoard){
        for(UIView *v=field;v;v=v.superview){
            Class vc=object_getClass(v);
            if(gsClassNameContainsGS(vc,"SPUI") || gsClassNameContainsGS(vc,"SearchUI") || gsClassNameContainsGS(vc,"Spotlight"))return YES;
        }
    }
    return NO;
}
// GS_SEARCH_GEOMETRY_BEGIN
static BOOL gsSearchFiniteGS(CGRect r){
    return isfinite(r.origin.x) && isfinite(r.origin.y) && isfinite(r.size.width) && isfinite(r.size.height) && r.size.width>0 && r.size.height>0;
}
static BOOL gsSearchFieldRectGS(CGRect r,CGRect field){
    if(!gsSearchFiniteGS(r) || !gsSearchFiniteGS(field))return NO;
    BOOL widthOk=fabs(r.size.width-field.size.width)<=6;
    BOOL heightOk=fabs(r.size.height-field.size.height)<=6 || (r.size.height>=18 && r.size.height<=field.size.height+6);
    BOOL centerOk=fabs(CGRectGetMidX(r)-CGRectGetMidX(field))<=8 && fabs(CGRectGetMidY(r)-CGRectGetMidY(field))<=12;
    return widthOk && heightOk && centerOk;
}
// GS_SEARCH_GEOMETRY_END
static BOOL gsSearchKindGS(id object,NSString *name){
    Class cls=NSClassFromString(name);return cls && [object isKindOfClass:cls];
}
static BOOL gsSearchNamedBackgroundGS(UIView *v){
    if(!v)return NO;
    static Class clss[8];
    static int clsCount=0;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        const char *names[8]={
            "_UISearchBarSearchFieldBackgroundView",
            "_UITextFieldRoundedRectBackgroundViewNeue",
            "_UITextFieldRoundedRectBackgroundView",
            "UISearchBarBackground",
            "_UISearchBarBackground",
            "TLKProminenceView",
            "SPUITextFieldBackgroundView",
            "SPUIHeaderBlurView"
        };
        for(int i=0;i<8;i++){
            Class c=objc_getClass(names[i]);
            if(c)clss[clsCount++]=c;
        }
    });
    for(int i=0;i<clsCount;i++){
        if([v isKindOfClass:clss[i]])return YES;
    }
    return NO;
}
static BOOL gsSearchHasInteractiveOrTextGS(UIView *v,NSInteger depth){
    if(!v || depth<0)return NO;
    if([v isKindOfClass:UIControl.class] || [v isKindOfClass:UILabel.class] || [v isKindOfClass:UITextView.class] || [v isKindOfClass:UITextField.class])return YES;
    for(UIView *c in v.subviews)if(gsSearchHasInteractiveOrTextGS(c,depth-1))return YES;
    return NO;
}
static BOOL gsSearchColorVisibleGS(UIColor *c){
    if(!c)return NO;
    CGFloat a=0;
    if([c getRed:nil green:nil blue:nil alpha:&a])return a>0.01;
    if([c getWhite:nil alpha:&a])return a>0.01;
    return CGColorGetAlpha(c.CGColor)>0.01;
}
static BOOL gsSearchPlainBgViewGS(UIView *v){
    if(!v || [v isKindOfClass:UIControl.class] || [v isKindOfClass:UILabel.class] || [v isKindOfClass:UITextView.class] || [v isKindOfClass:UIScrollView.class])return NO;
    if(gsSearchHasInteractiveOrTextGS(v,3))return NO;
    if([v isKindOfClass:UIImageView.class])return ((UIImageView *)v).image!=nil;
    if(gsSearchColorVisibleGS(v.backgroundColor))return YES;
    if(v.layer.backgroundColor && CGColorGetAlpha(v.layer.backgroundColor)>0.01)return YES;
    return NO;
}
static BOOL gsSearchOuterBarBgGS(UIView *v){
    if(!v)return NO;
    static Class c1,c2;static dispatch_once_t once;
    dispatch_once(&once,^{
        c1=objc_getClass("UISearchBarBackground");
        c2=objc_getClass("_UISearchBarBackground");
    });
    return (c1 && [v isKindOfClass:c1]) || (c2 && [v isKindOfClass:c2]);
}
@interface GSUSearchBgRecord : NSObject
@property(nonatomic) CGFloat originalAlpha;
@end
@implementation GSUSearchBgRecord
@end
@interface GSUNativeSearchState : NSObject
@property(nonatomic,weak) UITextField *field;
@property(nonatomic,weak) UIView *parent,*context;
@property(nonatomic,weak) UIWindow *window;
@property(nonatomic) CGRect lastBounds;
@property(nonatomic) BOOL savedClips,changedClips,changedBgColor;
@property(nonatomic,strong) UIColor *savedBgColor;
@property(nonatomic,strong) NSMapTable<UIView *,GSUSearchBgRecord *> *suppressed;
- (void)restore;
@end
@implementation GSUNativeSearchState
- (instancetype)init {if((self=[super init]))_suppressed=[NSMapTable weakToStrongObjectsMapTable];return self;}
- (void)restore {
    for(UIView *v in _suppressed.keyEnumerator.allObjects){
        GSUSearchBgRecord *r=[_suppressed objectForKey:v];
        gsSearchReleaseViewGS(v,r.originalAlpha);
    }
    [_suppressed removeAllObjects];
    if(_field){
        if(_changedClips){_field.clipsToBounds=_savedClips;_changedClips=NO;}
        if(_changedBgColor){_field.backgroundColor=_savedBgColor;_changedBgColor=NO;_savedBgColor=nil;}
        GSPlatterRemove(_field);
    }
}
- (void)dealloc {
    NSMapTable<UIView *,GSUSearchBgRecord *> *copy=[_suppressed copy];
    UITextField *f=_field;BOOL restoreClips=_changedClips,origClips=_savedClips;
    BOOL restoreBgC=_changedBgColor;
    UIColor *origBgC=_savedBgColor;
    void (^cleanup)(void)=^{
        for(UIView *v in copy.keyEnumerator.allObjects){
            GSUSearchBgRecord *r=[copy objectForKey:v];
            gsSearchReleaseViewGS(v,r.originalAlpha);
        }
        if(f){
            if(restoreClips)f.clipsToBounds=origClips;
            if(restoreBgC)f.backgroundColor=origBgC;
            GSPlatterRemove(f);
        }
    };
    if(NSThread.isMainThread)cleanup();
    else dispatch_async(dispatch_get_main_queue(),cleanup);
}
@end
static NSHashTable<UITextField *> *gsSearchFieldsGS(void){
    static NSHashTable<UITextField *> *fields;static dispatch_once_t once;
    dispatch_once(&once,^{fields=[NSHashTable weakObjectsHashTable];});
    return fields;
}
static void gsRestoreSearchFieldGS(UITextField *field){
    GSUNativeSearchState *state=objc_getAssociatedObject(field,&fieldKey);
    if(state){
        if(objc_getAssociatedObject(state.context,&gsLibraryKey)==state)
            objc_setAssociatedObject(state.context,&gsLibraryKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [state restore];
        objc_setAssociatedObject(field,&fieldKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }else if(field){
        GSPlatterRemove(field);
    }
}
static void gsTrackSearchFieldGS(UITextField *field){
    NSHashTable<UITextField *> *fields=gsSearchFieldsGS();
    if(field && ![fields containsObject:field])[fields addObject:field];
}
static BOOL gsSearchFieldLooseRectGS(CGRect r,CGRect field){
    if(!gsSearchFiniteGS(r) || !gsSearchFiniteGS(field))return NO;
    BOOL widthOk=fabs(r.size.width-field.size.width)<=20;
    BOOL heightOk=fabs(r.size.height-field.size.height)<=14 || (r.size.height>=18 && r.size.height<=field.size.height+14);
    BOOL centerOk=fabs(CGRectGetMidX(r)-CGRectGetMidX(field))<=14 && fabs(CGRectGetMidY(r)-CGRectGetMidY(field))<=14;
    return widthOk && heightOk && centerOk;
}
static void gsCollectSearchBgsGS(UIView *node,UITextField *field,BOOL library,NSInteger depth,NSInteger *budget,NSHashTable<UIView *> *matches,NSMutableArray<NSString *> *seen){
    if(!node || depth<0 || --*budget<0 || node==field || node==field.leftView || node==field.rightView || [field isDescendantOfView:node] || gsIsPlatterViewGS(node))return;
    CGRect inField=[node convertRect:node.bounds toView:field];
    BOOL same=library?gsSearchFieldRectGS(inField,field.bounds):gsSearchFieldLooseRectGS(inField,field.bounds);
    BOOL isTarget=NO;
    if(library){
        isTarget=same && [node isDescendantOfView:field] && ((gsClsMTMaterialGS() && [node isKindOfClass:gsClsMTMaterialGS()]) || [node isKindOfClass:UIVisualEffectView.class]);
    }else{
        isTarget=same && (gsSearchNamedBackgroundGS(node) || [node isKindOfClass:UIVisualEffectView.class] || (gsClsMTMaterialGS() && [node isKindOfClass:gsClsMTMaterialGS()]) || gsSearchPlainBgViewGS(node));
    }
    if(isTarget){
        [matches addObject:node];
        if(seen && seen.count<6)[seen addObject:[NSString stringWithFormat:@"%@(%.0fx%.0f)",NSStringFromClass(node.class),node.bounds.size.width,node.bounds.size.height]];
        return;
    }
    if([node isKindOfClass:UIControl.class] || [node isKindOfClass:UILabel.class] || [node isKindOfClass:UITextView.class])return;
    for(UIView *s in node.subviews){if(*budget<=0)break;gsCollectSearchBgsGS(s,field,library,depth-1,budget,matches,seen);}
}
static void gsSearchCollectOuterAncestorsGS(UIView *field,NSHashTable<UIView *> *matches,NSMutableArray<NSString *> *seen){
    UIView *cur=field.superview;
    for(NSInteger depth=0;depth<5 && cur;depth++,cur=cur.superview){
        if([cur isKindOfClass:UIWindow.class] || [cur isKindOfClass:UIScrollView.class])break;
        CGRect inField=[cur convertRect:cur.bounds toView:field];
        if(gsSearchFieldLooseRectGS(inField,field.bounds)){
            for(UIView *sub in cur.subviews){
                if(sub==field || [field isDescendantOfView:sub] || gsIsPlatterViewGS(sub))continue;
                CGRect subRect=[sub convertRect:sub.bounds toView:field];
                if(gsSearchFieldLooseRectGS(subRect,field.bounds)){
                    if([sub isKindOfClass:UIVisualEffectView.class] || (gsClsMTMaterialGS() && [sub isKindOfClass:gsClsMTMaterialGS()]) || gsSearchNamedBackgroundGS(sub) || gsSearchPlainBgViewGS(sub)){
                        [matches addObject:sub];
                        if(seen && seen.count<6)[seen addObject:[NSString stringWithFormat:@"anc:%@(%.0fx%.0f)",NSStringFromClass(sub.class),sub.bounds.size.width,sub.bounds.size.height]];
                    }
                }
            }
            if([cur isKindOfClass:UIVisualEffectView.class] || (gsClsMTMaterialGS() && [cur isKindOfClass:gsClsMTMaterialGS()]) || gsSearchNamedBackgroundGS(cur)){
                [matches addObject:cur];
            }else if(gsSearchColorVisibleGS(cur.backgroundColor) || (cur.layer.backgroundColor && CGColorGetAlpha(cur.layer.backgroundColor)>0.01)){
                cur.backgroundColor=UIColor.clearColor;
                cur.layer.backgroundColor=nil;
            }
        }
    }
}
static void gsCollectOuterSearchBarBgsGS(UIView *bar,UITextField *field,NSHashTable<UIView *> *matches){
    if(!bar || ![bar isKindOfClass:UISearchBar.class])return;
    for(UIView *child in bar.subviews){
        if(child==field || [field isDescendantOfView:child] || gsIsPlatterViewGS(child))continue;
        if(gsSearchOuterBarBgGS(child)){[matches addObject:child];continue;}
        for(UIView *sub in child.subviews){
            if(sub==field || [field isDescendantOfView:sub] || gsIsPlatterViewGS(sub))continue;
            if(gsSearchOuterBarBgGS(sub))[matches addObject:sub];
        }
    }
}
static UIView *gsLibraryHost(UIView *field){
    for(UIView *v=field;v;v=v.superview)
        if((gsClsSBHSearchBarGS() && [v isKindOfClass:gsClsSBHSearchBarGS()]) && [v.accessibilityIdentifier isEqual:@"dewey-search-bar"])return v;
    return nil;
}
static BOOL gsLibraryRootGS(UIView *bar){
    NSInteger budget=32;
    for(UIResponder *r=bar;r && budget-->0;r=r.nextResponder)if(gsSearchKindGS(r,@"SBHLibrarySearchController"))return YES;
    return NO;
}
static UITextField *gsLibraryField(UIView *v,NSInteger depth,NSInteger *budget){
    if(!v || depth<0 || --*budget<0)return nil;
    if([v isKindOfClass:UITextField.class] && (gsClsSBHSearchTextFieldGS() && [v isKindOfClass:gsClsSBHSearchTextFieldGS()]) && [v.accessibilityIdentifier isEqual:@"dewey-search-field"])return (UITextField *)v;
    for(UIView *s in v.subviews){UITextField *f=gsLibraryField(s,depth-1,budget);if(f)return f;}
    return nil;
}
static GSUNativeSearchState *gsApplySearchFieldGS(UITextField *field,UIView *context,BOOL library){
    GSUNativeSearchState *state=objc_getAssociatedObject(field,&fieldKey);
    if(state){
        // Never tear down and release native gray backgrounds on window/parent transitions;
        // update references in-place so the next pull-down never flashes the native fill.
        state.parent=field.superview;
        state.window=field.window;
        state.context=context;
    }
    BOOL spotlight=(gGSIsSpotlight || gGSIsSpringBoard);
    NSHashTable<UIView *> *matches=[NSHashTable weakObjectsHashTable];
    NSMutableArray<NSString *> *seen=GSDiagOn()?[NSMutableArray array]:nil;
    NSInteger budget=128;
    for(UIView *s in field.subviews){if(budget<=0)break;gsCollectSearchBgsGS(s,field,library,5,&budget,matches,seen);}
    if(!library && field.superview){
        NSInteger sibBudget=48;
        for(UIView *sib in field.superview.subviews){
            if(sibBudget<=0)break;
            if(sib==field || [field isDescendantOfView:sib] || gsIsPlatterViewGS(sib))continue;
            gsCollectSearchBgsGS(sib,field,NO,3,&sibBudget,matches,seen);
        }
        if(spotlight && field.superview.superview){
            NSInteger gpBudget=32;
            UIView *gp=field.superview.superview;
            for(UIView *uncle in gp.subviews){
                if(gpBudget<=0)break;
                if(uncle==field.superview || [field isDescendantOfView:uncle] || gsIsPlatterViewGS(uncle))continue;
                gsCollectSearchBgsGS(uncle,field,NO,2,&gpBudget,matches,seen);
            }
        }
    }
    if(!library && context)gsCollectOuterSearchBarBgsGS(context,field,matches);
    if(!library && spotlight)gsSearchCollectOuterAncestorsGS(field,matches,seen);
    BOOL needWrite=(state==nil) || !CGRectEqualToRect(state.lastBounds,field.bounds) || (objc_getAssociatedObject(field,&gsPlatterKey)==nil) || (!library && gsSearchColorVisibleGS(field.backgroundColor));
    if(!needWrite){
        for(UIView *v in matches)if(v.alpha>0.01){needWrite=YES;break;}
    }
    if(!needWrite && state.suppressed.count!=matches.count)needWrite=YES;
    if(!needWrite)return state;
    if(!gsCircuitCheckGS(field,&gsSearchBreakerKey,60,1.0,library?@"search-lib":@"search")){
        return state;
    }
    if(!state){
        state=[GSUNativeSearchState new];state.field=field;state.parent=field.superview;
        state.window=field.window;state.context=context;
        objc_setAssociatedObject(field,&fieldKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    for(UIView *v in state.suppressed.keyEnumerator.allObjects)if(![matches containsObject:v]){
        GSUSearchBgRecord *r=[state.suppressed objectForKey:v];
        gsSearchReleaseViewGS(v,r.originalAlpha);
        [state.suppressed removeObjectForKey:v];
    }
    for(UIView *v in matches){
        GSUSearchBgRecord *r=[state.suppressed objectForKey:v];
        if(!r){r=[GSUSearchBgRecord new];r.originalAlpha=v.alpha>0.01?v.alpha:1.0;[state.suppressed setObject:r forKey:v];}
        gsSearchMarkSuppressedGS(v);
        if(v.class!=UIView.class && ![v isKindOfClass:UIControl.class] && ![v isKindOfClass:UILabel.class]){
            hookSearchAlphaLockGS(v.class);
        }
        [v.layer removeAnimationForKey:@"opacity"];
        if(v.alpha>0.01 || v.layer.opacity>0.01f)[UIView performWithoutAnimation:^{v.alpha=0.0;v.layer.opacity=0.0f;}];
    }
    if(!library && field.clipsToBounds){
        if(!state.changedClips){state.savedClips=field.clipsToBounds;state.changedClips=YES;}
        field.clipsToBounds=NO;
    }
    if(!library && gsSearchColorVisibleGS(field.backgroundColor)){
        if(!state.changedBgColor){state.savedBgColor=field.backgroundColor;state.changedBgColor=YES;}
        field.backgroundColor=UIColor.clearColor;
    }
    CGFloat radius=MIN(field.bounds.size.height*0.5,24.0);
    BOOL forceDark=!library && (gsSearchIsSpotlightContextGS(field) || gsSearchExpectsDarkGlassGS(field));
    UIUserInterfaceStyle desired=forceDark?UIUserInterfaceStyleDark:UIUserInterfaceStyleUnspecified;
    if(forceDark || library){
        UIView *existing=objc_getAssociatedObject(field,&gsPlatterKey);
        if(!existing){
            existing=(__bridge_transfer UIView *)I27GSCreateNavBarPlatter();
            existing.userInteractionEnabled=NO;
            objc_setAssociatedObject(field,&gsPlatterKey,existing,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if(existing.overrideUserInterfaceStyle!=desired)existing.overrideUserInterfaceStyle=desired;
    }
    CGFloat transparency=25.0;
    UIView *glass=GSPlatterApply(field,field.bounds,radius,transparency,85.0,68.0,55.0);
    if(glass && glass.overrideUserInterfaceStyle!=desired){
        glass.overrideUserInterfaceStyle=desired;
        [glass setNeedsLayout];
        [glass layoutIfNeeded];
    }
    state.lastBounds=field.bounds;
    if(GSDiagOn()){
        GSLog(library?@"search-lib":@"search",@"platter-applied",
            [NSString stringWithFormat:@"fld=%@ bgs=%lu rect=%.0fx%.0f seen=[%@]",NSStringFromClass(field.class),(unsigned long)matches.count,field.bounds.size.width,field.bounds.size.height,[seen componentsJoinedByString:@","]]);
    }
    return state;
}
static void libraryGS(UIView *bar,UITextField *field){
    GSUNativeSearchState *old=objc_getAssociatedObject(bar,&gsLibraryKey);NSInteger budget=96;
    if(!field)field=gsLibraryField(bar,7,&budget);
    if(old && old.field!=field)gsRestoreSearchFieldGS(old.field);
    if(!GSOn(@"Search") || !GSOn(@"Library")){
        gsRestoreSearchFieldGS(field);gsRestoreSearchFieldGS(old.field);objc_setAssociatedObject(bar,&gsLibraryKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);return;
    }
    BOOL valid=bar && field && bar.window && field.window==bar.window && [field isDescendantOfView:bar] && gsLibraryHost(field)==bar &&
        (gsClsSBHSearchTextFieldGS() && [field isKindOfClass:gsClsSBHSearchTextFieldGS()]) && [field.accessibilityIdentifier isEqual:@"dewey-search-field"] && gsLibraryRootGS(bar);
    if(!valid){
        gsRestoreSearchFieldGS(field);gsRestoreSearchFieldGS(old.field);objc_setAssociatedObject(bar,&gsLibraryKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);return;
    }
    if(field.hidden || field.alpha<.02 || !gsSearchFiniteGS(field.bounds) || field.bounds.size.width<130 || field.bounds.size.height<24 || field.bounds.size.height>84)return;
    gsTrackSearchFieldGS(field);GSUNativeSearchState *state=gsApplySearchFieldGS(field,bar,YES);
    objc_setAssociatedObject(bar,&gsLibraryKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void gsSuppressSpotlightBlurViewGS(UIView *blurView){
    if(!blurView || !GSOn(@"Search") || !GSOn(@"Spotlight"))return;
    gsSearchMarkSuppressedGS(blurView);
    [blurView.layer removeAllAnimations];
    if([blurView isKindOfClass:UIVisualEffectView.class]){
        UIVisualEffectView *vev=(UIVisualEffectView *)blurView;
        if(vev.effect)[UIView performWithoutAnimation:^{vev.effect=nil;}];
    }
    if(blurView.alpha>0.01 || blurView.layer.opacity>0.01f){
        [UIView performWithoutAnimation:^{blurView.alpha=0.0;blurView.layer.opacity=0.0f;}];
    }
    UIView *parent=blurView.superview;
    if(!parent)return;
    for(UIView *sib in parent.subviews){
        if([sib isKindOfClass:UITextField.class]){
            GSField((UITextField *)sib);
            return;
        }
        for(UIView *sub in sib.subviews){
            if([sub isKindOfClass:UITextField.class]){
                GSField((UITextField *)sub);
                return;
            }
        }
    }
}
static void GSField(UITextField *field){
    if(![field isKindOfClass:UITextField.class])return;
    gsTrackSearchFieldGS(field);UIView *libraryBar=gsLibraryHost(field);
    if(libraryBar || (gsClsSBHSearchTextFieldGS() && [field isKindOfClass:gsClsSBHSearchTextFieldGS()])){libraryGS(libraryBar,field);return;}
    BOOL spotlight=(gGSIsSpotlight || gGSIsSpringBoard);
    if(!GSOn(@"Search") || (spotlight && !GSOn(@"Spotlight"))){gsRestoreSearchFieldGS(field);return;}
    // Never tear down GlassPlatter or release suppressed native gray backgrounds when the field
    // temporarily fades out (alpha<0.02), hides, or leaves window during Spotlight dismiss/present;
    // otherwise the next pull-down flashes the native gray background before re-applying.
    if(!gsSearchFiniteGS(field.bounds) || field.bounds.size.width<48 || field.bounds.size.height<16)return;
    gsApplySearchFieldGS(field,ancestorGS(field,UISearchBar.class),NO);
}