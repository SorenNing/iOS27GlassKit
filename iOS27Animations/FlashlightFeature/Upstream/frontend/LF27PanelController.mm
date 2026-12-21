#import "LF27PanelController.h"
#import "LF27PackageController.h"
#import "LF27NativeAnimator.h"
#import "LF27Math.hpp"
#import <UIKit/UIGestureRecognizerSubclass.h>
#import <objc/message.h>
// Same zero-delay state transition as native 0x22a72a4ac, without any 27-only class.
@interface LF27ZeroDelayPan : UIPanGestureRecognizer @end
@implementation LF27ZeroDelayPan
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesBegan:touches withEvent:event];
    if(self.state==UIGestureRecognizerStatePossible)self.state=UIGestureRecognizerStateBegan;
}
- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)preventedGestureRecognizer {
    (void)preventedGestureRecognizer;
    return YES;
}
- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)preventingGestureRecognizer {
    (void)preventingGestureRecognizer;
    return NO;
}
@end
@interface LF27PanelView : UIView
@property(nonatomic,weak) UIView *package;
@property(nonatomic,weak) LF27PanelController *controller;
@end
@implementation LF27PanelView
- (CGSize)sizeThatFits:(CGSize)size {return CGSizeMake(LF27::preferredWidth,LF27::preferredHeight);}
- (CGSize)intrinsicContentSize {return [self sizeThatFits:CGSizeZero];}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if(self.window)[self.controller ensureInteractionReady];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.package.bounds=CGRectMake(0,0,716.0/3,1000.0/3);
    self.package.center=CGPointMake(CGRectGetMidX(self.bounds),CGRectGetMidY(self.bounds)+3);
}
@end
@interface LF27PanelController () <UIGestureRecognizerDelegate>
- (BOOL)toggle;
- (BOOL)accessibilityAdjustWidth:(BOOL)widthAxis increment:(BOOL)increment;
- (BOOL)accessibilityToggle:(UIAccessibilityCustomAction *)action;
- (void)updateAccessibility;
- (void)cancelInteraction;
@end
// Two virtual axes of the same native panel. No views/sliders/overlays are added.
@interface LF27AxisAccessibilityElement : UIAccessibilityElement
@property(nonatomic,weak) LF27PanelController *owner;
@property(nonatomic) BOOL widthAxis;
@end
@implementation LF27AxisAccessibilityElement
- (void)accessibilityIncrement {[self.owner accessibilityAdjustWidth:self.widthAxis increment:YES];}
- (void)accessibilityDecrement {[self.owner accessibilityAdjustWidth:self.widthAxis increment:NO];}
- (BOOL)accessibilityActivate {return [self.owner toggle];}
@end
@implementation LF27PanelController {
    LF27PackageController *_package;
    LF27NativeAnimator *_animator;
    LF27ZeroDelayPan *_pan;
    LF27AxisAccessibilityElement *_intensityAccessibility,*_widthAccessibility;
    LF27::Settings _settings;
    LF27::Point _model,_saved,_unconstrained;
    CGPoint _touchOrigin,_directLastPoint,_directVelocity;
    CFTimeInterval _touchTime,_directLastTime;
    CFTimeInterval _lastSizeUpdateTime;
    CGFloat _cachedDisplayScale;
    double _direction;
    BOOL _expanded,_available,_active,_directActive,_touching,_presentedTouching,_suppressPresentation,_compatible,_emitting,_hasUnitPreferredSize;
    NSError *_failureReason;
    CGRect _apertureFrame;BOOL _shadowVisible;
    NSTimer *_dismissTimer;
}
- (instancetype)initWithResourceBundle:(NSBundle *)bundle {
    if(!(self=[super initWithNibName:nil bundle:nil]))return nil;
    _expanded=YES;_available=YES;_direction=1;_saved={1,1};_model={1,0};_unconstrained=_model;
    if(!NSThread.isMainThread){[self reject:@"Initialize the panel on main thread"];return self;}
    _package=[[LF27PackageController alloc] initWithResourceBundle:bundle];
    _animator=[[LF27NativeAnimator alloc] initWithWidth:_model.width intensity:_model.intensity];
    _compatible=_package.isCompatibleWithRuntime&&_animator.isReady;
    if(!_package.isReady||!_animator.isReady){
        _failureReason=_package.failureReason?:_animator.failureReason;
        if(!_failureReason)[self reject:@"Native package/animator refused activation"];
        return self;
    }
    __weak LF27PanelController *weakSelf=self;
    _animator.failureOccurred=^(NSError *error){
        [weakSelf reject:error.localizedDescription?:@"Native presentation callback failed"];
    };
    _animator.presentationChanged=^(double width,double intensity){
        LF27PanelController *strong=weakSelf;
        if(!strong || !strong->_available || !strong->_expanded || strong->_suppressPresentation)return;
        if(![strong->_package applyIntensity:intensity width:width expanded:strong->_expanded touching:strong->_touching animated:NO])
            [strong reject:strong->_package.failureReason.localizedDescription?:@"CA package presentation rejected"];
    };
    [self loadViewIfNeeded];
    [self presentModelAnimated:NO tracking:NO];
    self.preferredContentSize=CGSizeMake(LF27::preferredWidth,LF27::preferredHeight);
    return self;
}
- (BOOL)isCompatibleWithRuntime {return _compatible;}
- (BOOL)isReady {return _compatible&&_package.isReady&&_animator.isReady&&_available&&!_failureReason;}
- (BOOL)readiness {return self.isReady;}
- (BOOL)isExpanded {return _expanded;}
- (BOOL)isInteracting {return _active||_touching||_directActive;}
- (BOOL)available {return _available;}
- (BOOL)panEnabled {return _pan.enabled;}
- (BOOL)isPanActive {return _active;}
- (NSInteger)panState {return (NSInteger)_pan.state;}
- (NSError *)failureReason {
    if(_failureReason)return _failureReason;
    if(!_available)return [NSError errorWithDomain:@"LF27Frontend" code:2 userInfo:@{NSLocalizedDescriptionKey:@"Flashlight is unavailable; panel refuses interaction"}];
    return _package.failureReason?:_animator.failureReason;
}
- (void)reject:(NSString *)reason {
    if(!_failureReason)_failureReason=[NSError errorWithDomain:@"LF27Frontend" code:1 userInfo:@{NSLocalizedDescriptionKey:reason}];
    _active=NO;_directActive=NO;_touching=NO;_pan.enabled=NO;[_dismissTimer invalidate];_dismissTimer=nil;
    if(self.isViewLoaded){self.view.hidden=YES;self.view.userInteractionEnabled=NO;self.view.accessibilityElementsHidden=YES;}
}
- (void)loadView {
    LF27PanelView *view=[[LF27PanelView alloc] initWithFrame:CGRectMake(0,0,LF27::preferredWidth,LF27::preferredHeight)];
    view.controller=self;
    view.backgroundColor=UIColor.blackColor;view.opaque=YES;view.clipsToBounds=YES;self.view=view;
    if(!self.isReady){view.hidden=YES;view.userInteractionEnabled=NO;return;}
    _package.packageView.clipsToBounds=YES;
    view.package=_package.packageView;[view addSubview:_package.packageView];
    _pan=[[LF27ZeroDelayPan alloc] initWithTarget:self action:@selector(pan:)];
    _pan.minimumNumberOfTouches=1;_pan.maximumNumberOfTouches=1;
    _pan.cancelsTouchesInView=YES;_pan.delaysTouchesBegan=NO;_pan.delaysTouchesEnded=NO;
    SEL hystSel=sel_registerName("_setHysteresis:");
    if([_pan respondsToSelector:hystSel]) ((void(*)(id,SEL,double))objc_msgSend)(_pan,hystSel,0.0);
    SEL horizSel=sel_registerName("_setCanPanHorizontally:");
    if([_pan respondsToSelector:horizSel]) ((void(*)(id,SEL,BOOL))objc_msgSend)(_pan,horizSel,YES);
    _pan.delegate=self;[view addGestureRecognizer:_pan];
    view.isAccessibilityElement=NO;view.accessibilityLabel=NSLocalizedString(@"Flashlight",nil);
    _package.packageView.accessibilityElementsHidden=YES;
    _intensityAccessibility=[[LF27AxisAccessibilityElement alloc] initWithAccessibilityContainer:view];
    _widthAccessibility=[[LF27AxisAccessibilityElement alloc] initWithAccessibilityContainer:view];
    _intensityAccessibility.owner=self;_widthAccessibility.owner=self;_widthAccessibility.widthAxis=YES;
    _intensityAccessibility.accessibilityLabel=NSLocalizedString(@"Flashlight intensity",nil);
    _widthAccessibility.accessibilityLabel=NSLocalizedString(@"Flashlight width",nil);
    _intensityAccessibility.accessibilityTraits=UIAccessibilityTraitAdjustable;
    _widthAccessibility.accessibilityTraits=UIAccessibilityTraitAdjustable;
    UIAccessibilityCustomAction *toggle=[[UIAccessibilityCustomAction alloc] initWithName:NSLocalizedString(@"Toggle flashlight",nil) target:self selector:@selector(accessibilityToggle:)];
    _intensityAccessibility.accessibilityCustomActions=@[toggle];
    _widthAccessibility.accessibilityCustomActions=@[toggle];
    view.accessibilityElements=@[_intensityAccessibility,_widthAccessibility];
    [self updateAccessibility];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if(UIAccessibilityIsVoiceOverRunning())[self updateAccessibility];
    if(self.isReady && _shadowVisible && ![_package layoutSensorShadowInLayer:self.view.layer apertureFrame:_apertureFrame visible:YES])
        [self reject:_package.failureReason.localizedDescription?:@"Sensor shadow refused"];
}
- (void)cancelInteraction {
    // Disable only after clearing flags: UIKit may synchronously send Cancelled.
    _active=NO;_directActive=NO;_touching=NO;_pan.enabled=NO;_unconstrained=_model;
}
- (void)ensureInteractionReady {
    if(!NSThread.isMainThread||!self.isReady)return;
    if(_expanded){
        if(self.isViewLoaded){
            if(!self.view.userInteractionEnabled)self.view.userInteractionEnabled=YES;
            if(_pan && _pan.view!=self.view)[self.view addGestureRecognizer:_pan];
        }
        if(_pan){
            if(!_pan.enabled)_pan.enabled=YES;
            if(!_active && !_touching && !_directActive && _pan.state!=UIGestureRecognizerStatePossible){
                _pan.enabled=NO;
                _pan.enabled=YES;
            }
        }
    }
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self ensureInteractionReady];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    // Reparenting between rank-1 and rank-0 Dynamic Island containers can trigger viewWillDisappear:
    // while _expanded stays YES; cancel any active touch without permanently stranding _pan.enabled=NO.
    [_dismissTimer invalidate];_dismissTimer=nil;
    [self cancelInteraction];
    if(_expanded && self.isReady)_pan.enabled=YES;
    [self presentModelAnimated:NO tracking:NO];
}
- (void)invalidate {
    [_dismissTimer invalidate];
    _dismissTimer = nil;
    [self cancelInteraction];
    self.delegate = nil;
    [_animator invalidate];
}
- (void)dealloc {[self invalidate];}
- (void)updateIntensity:(double)intensity width:(double)width on:(BOOL)on available:(BOOL)available {
    if(!NSThread.isMainThread)return;
    if(!std::isfinite(intensity)||!std::isfinite(width)){[self reject:@"Non-finite external flashlight state"];return;}
    _available=available;
    if(!available){
        [self cancelInteraction];[_dismissTimer invalidate];_dismissTimer=nil;
        if(self.isViewLoaded){self.view.hidden=YES;self.view.userInteractionEnabled=NO;self.view.accessibilityElementsHidden=YES;}
        return;
    }
    if(!self.isReady)return;
    self.view.hidden=NO;self.view.userInteractionEnabled=YES;_pan.enabled=_expanded;
    if(_active||_directActive||_touching||_emitting)return; // Neither touch nor synchronous hardware echoes may replace the model.
    double hw=LF27::clamp(intensity,_settings.minimumHWIntensity,1);
    double ui=_settings.minimumIntensity+(hw-_settings.minimumHWIntensity)*(1-_settings.minimumIntensity)/(1-_settings.minimumHWIntensity);
    _model={LF27::clamp(width),on?ui:0};_unconstrained=_model;
    if(on)_saved=_model;
    [self presentModelAnimated:YES tracking:NO];
    [self updatePreferredSize:_model];[self scheduleDismissIfOff];
}
- (void)setExpanded:(BOOL)expanded {
    if(!NSThread.isMainThread || !self.isReady)return;
    BOOL changed=(_expanded!=expanded);
    _expanded=expanded;[self cancelInteraction];_pan.enabled=expanded;_presentedTouching=NO;
    [_dismissTimer invalidate];_dismissTimer=nil;
    if(!changed)return;
    // Sync animator vector silently before running the animated CA expand/collapse transition
    // so synchronous vector presentation callbacks cannot clobber the CA state animation.
    _suppressPresentation=YES;
    BOOL syncOK=[_animator setWidth:_model.width intensity:_model.intensity tracking:NO animated:NO];
    _suppressPresentation=NO;
    if(!syncOK){
        [self reject:_animator.failureReason.localizedDescription?:@"Native animator sync rejected"];return;
    }
    if(![_package applyIntensity:_model.intensity width:_model.width expanded:expanded touching:NO animated:YES]) {
        [self reject:_package.failureReason.localizedDescription?:@"CA expand/collapse rejected"];return;
    }
    if(UIAccessibilityIsVoiceOverRunning())[self updateAccessibility];
    [self updatePreferredSize:_model];
}
- (void)setSensorShadowApertureFrame:(CGRect)frame visible:(BOOL)visible {
    if(!NSThread.isMainThread||!self.isReady)return;
    _apertureFrame=frame;_shadowVisible=visible;
    if(![_package layoutSensorShadowInLayer:self.view.layer apertureFrame:frame visible:visible])
        [self reject:_package.failureReason.localizedDescription?:@"Sensor portal ABI rejected"];
}
- (void)presentModelAnimated:(BOOL)animated tracking:(BOOL)tracking {
    if(!self.isReady)return;
    LF27::Point visual=tracking?LF27::rubber(_unconstrained,_settings.gestureClampFactor):_model;
    if(![_animator setWidth:visual.width intensity:visual.intensity tracking:tracking animated:animated]){
        [self reject:_animator.failureReason.localizedDescription?:@"Native animation rejected"];return;
    }
    BOOL touchingChanged=(_touching!=_presentedTouching);
    _presentedTouching=_touching;
    // When animated, UIViewVectorAnimatableProperty's presentation callback drives applyIntensity: at 120Hz;
    // push synchronously only on non-animated snaps or touch-down/touch-up state transitions.
    if(!animated || touchingChanged){
        double w=0,i=0;
        if(![_animator getPresentationWidth:&w intensity:&i] ||
           ![_package applyIntensity:i width:w expanded:_expanded touching:_touching animated:NO]){
            [self reject:self.failureReason.localizedDescription?:@"Native presentation rejected"];return;
        }
    }
    if(UIAccessibilityIsVoiceOverRunning())[self updateAccessibility];
}
- (void)updateAccessibility {
    if(!self.isViewLoaded)return;
    // Both elements describe the same existing two-dimensional control, not
    // fabricated sub-controls with guessed on-screen frames.
    _intensityAccessibility.accessibilityFrameInContainerSpace=self.view.bounds;
    _widthAccessibility.accessibilityFrameInContainerSpace=self.view.bounds;
    _intensityAccessibility.accessibilityValue=[NSString stringWithFormat:@"%.0f%%",100*LF27::hardwareIntensity(_model.intensity,_settings)];
    _widthAccessibility.accessibilityValue=[NSString stringWithFormat:@"%.0f%%",100*_model.width];
    self.view.accessibilityElementsHidden=!self.isReady||!_expanded;
}
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    _cachedDisplayScale=0.0;
    _hasUnitPreferredSize=NO;
}
- (void)updatePreferredSize:(LF27::Point)point {
    if(!self.isReady)return;
    // Fast path: inside unit [0, 1] range, stretched() is identically preferredWidth x preferredHeight.
    BOOL inBounds=(point.width>=0.0 && point.width<=1.0 && point.intensity>=0.0 && point.intensity<=1.0);
    if(inBounds && _hasUnitPreferredSize)return;
    CGFloat scale=_cachedDisplayScale;
    if(scale<=0.0){
        scale=self.traitCollection.displayScale?:UIScreen.mainScreen.scale;
        if(scale<=0.0)scale=1.0;
        _cachedDisplayScale=scale;
    }
    CGSize prev=self.preferredContentSize;
    if(inBounds){
        CGSize base=CGSizeMake(round(LF27::preferredWidth*scale)/scale,round(LF27::preferredHeight*scale)/scale);
        if(fabs(base.width-prev.width)>=0.5 || fabs(base.height-prev.height)>=0.5){
            self.preferredContentSize=base;
            _lastSizeUpdateTime=CACurrentMediaTime();
        }
        _hasUnitPreferredSize=YES;
        return;
    }
    _hasUnitPreferredSize=NO;
    CFTimeInterval now=CACurrentMediaTime();
    BOOL dragActive=_active||_directActive;
    if(dragActive && (now-_lastSizeUpdateTime)<0.050)return;
    LF27::Size s=LF27::stretched(point,_settings);
    CGSize next=CGSizeMake(round(s.width*scale)/scale,round(s.height*scale)/scale);
    CGFloat threshold=dragActive?2.5:0.5;
    // Avoid firing KVO and SpringBoard SystemAperture relayouts at 120Hz when size is unchanged.
    if(fabs(next.width-prev.width)>=threshold || fabs(next.height-prev.height)>=threshold){
        self.preferredContentSize=next;
        _lastSizeUpdateTime=now;
    }
}
- (void)emitModelWithPreviousPower:(BOOL)previous {
    if(!self.isReady||_emitting)return;
    BOOL on=_model.intensity>=_settings.minimumIntensity;
    if(on)_saved=_model;
    const double intensity=LF27::hardwareIntensity(_model.intensity,_settings),width=_model.width;
    id<LF27PanelControllerDelegate> delegate=self.delegate;
    _emitting=YES;
    @try {
        if(on!=previous)[delegate panelRequestedPower:on];
        if(self.isReady)[delegate panelRequestedIntensity:intensity width:width];
    } @finally {_emitting=NO;}
}
- (BOOL)toggle {
    if(!NSThread.isMainThread||!self.isReady||!_expanded||_active||_directActive||_touching||_emitting)return NO;
    BOOL wasOn=_model.intensity>=_settings.minimumIntensity;
    if(wasOn){_saved=_model;_model.intensity=0;}else _model=_saved;
    _unconstrained=_model;_touching=NO;
    [self presentModelAnimated:YES tracking:NO];[self emitModelWithPreviousPower:wasOn];
    [self updatePreferredSize:_model];[self scheduleDismissIfOff];return self.isReady;
}
- (BOOL)accessibilityToggle:(UIAccessibilityCustomAction *)action {
    return [self toggle];
}
- (BOOL)accessibilityAdjustWidth:(BOOL)widthAxis increment:(BOOL)increment {
    if(!NSThread.isMainThread||!self.isReady||!_expanded||_active||_directActive||_touching||_emitting)return NO;
    // Same clamp -> untracked native animation -> delegate route as recovered
    // _accessibilitySetTorchState: (0x22a72c370), with no new rendered UI.
    BOOL wasOn=_model.intensity>=_settings.minimumIntensity;
    _model=LF27::adjustedForAccessibility(_model,widthAxis,increment);_unconstrained=_model;
    [self presentModelAnimated:YES tracking:NO];[self emitModelWithPreviousPower:wasOn];
    [self updatePreferredSize:_model];[self scheduleDismissIfOff];return self.isReady;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    (void)touch;
    if(!self.isReady||!_expanded||_directActive||_emitting||recognizer!=_pan)return NO;
    [_dismissTimer invalidate];_dismissTimer=nil;
    id<LF27PanelControllerDelegate> delegate=self.delegate;
    if([delegate respondsToSelector:@selector(panelWillBeginInteraction)])
        [delegate panelWillBeginInteraction];
    _touching=YES;[self presentModelAnimated:YES tracking:YES];return self.isReady;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)a shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)b {
    (void)a; (void)b;
    // Never run simultaneously with SpringBoard's swipe-up collapse pan or long-press gesture.
    return NO;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)a shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)b {
    if(a!=_pan || !_expanded || !b || b==_pan)return NO;
    return YES;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)a shouldRequireFailureOfGestureRecognizer:(UIGestureRecognizer *)b {
    (void)b;
    if(a==_pan && _expanded)return NO;
    return NO;
}
- (void)pan:(UIPanGestureRecognizer *)pan {
    if(!NSThread.isMainThread||!self.isReady||!_expanded||pan!=_pan)return;
    UIGestureRecognizerState state=pan.state;
    if(state==UIGestureRecognizerStateBegan){
        id<LF27PanelControllerDelegate> delegate=self.delegate;
        if([delegate respondsToSelector:@selector(panelWillBeginInteraction)])
            [delegate panelWillBeginInteraction];
        _active=YES;_touching=YES;_touchOrigin=[pan locationInView:self.view];
        if(!std::isfinite(_touchOrigin.x)||!std::isfinite(_touchOrigin.y)){[self reject:@"Invalid touch origin"];return;}
        _direction=_touchOrigin.x>CGRectGetMidX(self.view.bounds)?1:-1;
        _touchTime=CACurrentMediaTime();_unconstrained=_model;
        [_dismissTimer invalidate];_dismissTimer=nil;
    }
    if(state==UIGestureRecognizerStateBegan||state==UIGestureRecognizerStateChanged){
        if(!_active)return; // Ignore stale Changed after cancellation/reset.
        CGPoint delta=[pan translationInView:self.view];
        if(!std::isfinite(delta.x)||!std::isfinite(delta.y)){[self reject:@"Invalid pan translation"];return;}
        _unconstrained=LF27::drag(_unconstrained,delta.x,delta.y,_direction,_settings);
        [pan setTranslation:CGPointZero inView:self.view];
        BOOL wasOn=_model.intensity>=_settings.minimumIntensity;_model=LF27::unit(_unconstrained);
        [self presentModelAnimated:YES tracking:YES];[self updatePreferredSize:_unconstrained];
        [self emitModelWithPreviousPower:wasOn];return;
    }
    if(state!=UIGestureRecognizerStateEnded&&state!=UIGestureRecognizerStateCancelled&&state!=UIGestureRecognizerStateFailed)return;
    if(!_active){
        if(_touching){_touching=NO;[self presentModelAnimated:NO tracking:NO];[self scheduleDismissIfOff];}
        return;
    }
    _active=NO;_touching=NO;
    CGPoint end=[pan locationInView:self.view];
    if(!std::isfinite(end.x)||!std::isfinite(end.y)){[self reject:@"Invalid pan end location"];return;}
    if(state==UIGestureRecognizerStateEnded && CACurrentMediaTime()-_touchTime<_settings.tapTimeThreshold &&
       hypot(end.x-_touchOrigin.x,end.y-_touchOrigin.y)<_settings.tapMoveThreshold){[self toggle];return;}
    BOOL wasOn=_model.intensity>=_settings.minimumIntensity;
    if(state==UIGestureRecognizerStateEnded){
        CGPoint v=[pan velocityInView:self.view];
        if(!std::isfinite(v.x)||!std::isfinite(v.y)){[self reject:@"Invalid pan release velocity"];return;}
        _model=LF27::released(_unconstrained,v.x,v.y,_direction,_settings);
    } else if(_model.intensity<_settings.minimumIntensity)_model.intensity=0;
    _unconstrained=_model;
    [self presentModelAnimated:state==UIGestureRecognizerStateEnded tracking:NO];
    [self updatePreferredSize:_model];[self emitModelWithPreviousPower:wasOn];[self scheduleDismissIfOff];
}
- (void)handleDirectTouchPhase:(UITouchPhase)phase locationInView:(CGPoint)location timestamp:(CFTimeInterval)timestamp {
    if(!NSThread.isMainThread||!self.isReady||!_expanded)return;
    if(!std::isfinite(location.x)||!std::isfinite(location.y))return;
    CFTimeInterval now=(std::isfinite(timestamp)&&timestamp>0)?timestamp:CACurrentMediaTime();
    if(phase==UITouchPhaseBegan){
        [_dismissTimer invalidate];_dismissTimer=nil;
        id<LF27PanelControllerDelegate> delegate=self.delegate;
        if([delegate respondsToSelector:@selector(panelWillBeginInteraction)])
            [delegate panelWillBeginInteraction];
        _directActive=YES;_touching=YES;
        _touchOrigin=location;_directLastPoint=location;_directVelocity=CGPointZero;
        _direction=_touchOrigin.x>CGRectGetMidX(self.view.bounds)?1:-1;
        _touchTime=now;_directLastTime=now;_unconstrained=_model;
        [self presentModelAnimated:YES tracking:YES];
        return;
    }
    if(phase==UITouchPhaseMoved||phase==UITouchPhaseStationary){
        if(!_directActive)return;
        CGFloat dx=location.x-_directLastPoint.x,dy=location.y-_directLastPoint.y;
        CFTimeInterval dt=now-_directLastTime;
        if(dt>0.001 && dt<0.25){
            CGFloat vx=dx/(CGFloat)dt,vy=dy/(CGFloat)dt;
            _directVelocity=CGPointMake(_directVelocity.x*0.35+vx*0.65,_directVelocity.y*0.35+vy*0.65);
        }
        _directLastPoint=location;_directLastTime=now;
        if(fabs(dx)<1e-6 && fabs(dy)<1e-6)return;
        _unconstrained=LF27::drag(_unconstrained,dx,dy,_direction,_settings);
        BOOL wasOn=_model.intensity>=_settings.minimumIntensity;_model=LF27::unit(_unconstrained);
        [self presentModelAnimated:YES tracking:YES];[self updatePreferredSize:_unconstrained];
        [self emitModelWithPreviousPower:wasOn];
        return;
    }
    if(phase!=UITouchPhaseEnded&&phase!=UITouchPhaseCancelled)return;
    if(!_directActive){
        if(_touching){_touching=NO;[self presentModelAnimated:NO tracking:NO];[self scheduleDismissIfOff];}
        return;
    }
    _directActive=NO;_touching=NO;
    if(phase==UITouchPhaseEnded && (now-_touchTime)<_settings.tapTimeThreshold &&
       hypot(location.x-_touchOrigin.x,location.y-_touchOrigin.y)<_settings.tapMoveThreshold){[self toggle];return;}
    BOOL wasOn=_model.intensity>=_settings.minimumIntensity;
    if(phase==UITouchPhaseEnded){
        _model=LF27::released(_unconstrained,_directVelocity.x,_directVelocity.y,_direction,_settings);
    } else if(_model.intensity<_settings.minimumIntensity)_model.intensity=0;
    _unconstrained=_model;
    [self presentModelAnimated:phase==UITouchPhaseEnded tracking:NO];
    [self updatePreferredSize:_model];[self emitModelWithPreviousPower:wasOn];[self scheduleDismissIfOff];
}
- (void)scheduleDismissIfOff {
    [_dismissTimer invalidate];_dismissTimer=nil;
    if(!self.isReady||!_expanded||_active||_directActive||_touching||_model.intensity>=_settings.minimumIntensity)return;
    __weak LF27PanelController *weakSelf=self;
    _dismissTimer=[NSTimer timerWithTimeInterval:_settings.autoDismissalDelay repeats:NO block:^(__unused NSTimer *timer){
        LF27PanelController *strong=weakSelf;
        if(strong && strong.isReady && strong->_expanded && !strong->_active && !strong->_directActive && !strong->_touching && strong->_model.intensity<strong->_settings.minimumIntensity)
            [strong setExpanded:NO];
    }];
    [NSRunLoop.mainRunLoop addTimer:_dismissTimer forMode:NSRunLoopCommonModes];
}
@end
