#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <stdlib.h>
#import <string.h>
#import <unistd.h>
#import <math.h>
#import <dlfcn.h>
#import <os/log.h>
#import "LiquidAlertRuntime.h"
#import "LiquidAlertGlassView.h"
#import "LALocationGlassMath.h"
#import "LAButtonGeometry.h"

// Layout translated from bilalgursen/liquid-glass GlassDialog (MIT).
typedef void (^LAActionHandler)(UIAlertAction *);
static char kPane, kNativeStyle, kNativeParts, kPresentation, kAction;
static IMP gDidLoad, gWillAppear, gDidAppear, gWillDisappear, gDidDisappear, gDidLayout;
static IMP gContentSizeChanged, gTraitsChanged, gAddAction, gAddField, gSetTitle, gSetMessage, gSetPreferred;
static IMP gActionFactory, gSetEnabled, gSetAttributedTitle, gSetAttributedMessage;
static IMP gSetPrivateAttributedTitle, gSetPrivateAttributedMessage;
static BOOL gDesktop;

static id LAReadObject(id object, const char *method);
static UIView *LAFindUniqueView(UIView *root, Class cls);

@class LAButton;
@interface LAActionState : NSObject
@property(nonatomic,copy) LAActionHandler handler;
@property(nonatomic,weak) LAButton *button;
@end
@implementation LAActionState
@end

static LAActionState *LAStateForAction(UIAlertAction *action) {
    return action ? objc_getAssociatedObject(action,&kAction) : nil;
}

// Private UIKit bridge: call only when the runtime signature agrees.
static SEL LANativeActionSelector(UIAlertController *alert) {
    SEL selector=sel_registerName("_dismissAnimated:triggeringAction:");
    if (![alert respondsToSelector:selector]) return NULL;
    NSMethodSignature *signature=[alert methodSignatureForSelector:selector];
    if (signature.numberOfArguments!=4 || strcmp(signature.methodReturnType,"v")) return NULL;
    const char *animated=[signature getArgumentTypeAtIndex:2];
    const char *action=[signature getArgumentTypeAtIndex:3];
    return (animated[0]=='B' || animated[0]=='c') && action[0]=='@' ? selector : NULL;
}

@interface LAButton : UIButton
@property(nonatomic,weak) UIAlertAction *nativeAction;
@property(nonatomic) BOOL acceptsUpdates;
- (void)syncEnabled:(BOOL)enabled;
@end
@implementation LAButton
- (void)syncEnabled:(BOOL)enabled { self.enabled=enabled; self.alpha=enabled ? 1 : 0.4; }
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [UIView animateWithDuration:0.15 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        self.transform = highlighted && !UIAccessibilityIsReduceMotionEnabled() ? CGAffineTransformMakeScale(0.97,0.97) : CGAffineTransformIdentity;
    } completion:nil];
}
@end

// Read the existing UIKit action labels. Never infer action identity from index
// or color: a visual mapping is accepted only when each title is unique.
static NSString *LAActionLabelTitle(UILabel *label) {
    return label.attributedText.string ?: label.text;
}

static NSDictionary<NSString *,UILabel *> *LAActionLabelsInSequence(UIView *sequence) {
    if (!sequence) return @{};
    NSMutableArray<UIView *> *pending=[NSMutableArray arrayWithObject:sequence];
    NSMutableDictionary<NSString *,UILabel *> *labels=[NSMutableDictionary new];
    NSMutableSet<NSString *> *ambiguous=[NSMutableSet new];
    for (NSUInteger i=0;i<pending.count;i++) {
        UIView *view=pending[i];
        if (view.hidden || view.alpha<=0.01) continue;
        if ([view isKindOfClass:UILabel.class]) {
            UILabel *label=(UILabel *)view;
            NSString *title=LAActionLabelTitle(label);
            if (!title.length || [ambiguous containsObject:title]) continue;
            if (labels[title]) {
                [labels removeObjectForKey:title];
                [ambiguous addObject:title];
            } else labels[title]=label;
            continue;
        }
        if (pending.count+view.subviews.count>192) return @{};
        [pending addObjectsFromArray:view.subviews];
    }
    return labels;
}

static NSDictionary<NSString *,UILabel *> *LANativeActionLabels(UIView *root) {
    return LAActionLabelsInSequence(LAFindUniqueView(root,objc_getClass("_UIInterfaceActionRepresentationsSequenceView")));
}

static NSArray<UIAlertAction *> *LASystemActionOrder(NSArray<UIAlertAction *> *actions,
    NSDictionary<NSString *,UILabel *> *labels, UIView *root, BOOL rtl) {
    if (actions.count<2) return actions;
    NSMutableDictionary<NSString *,NSValue *> *positions=[NSMutableDictionary new];
    CGFloat minY=CGFLOAT_MAX, maxY=-CGFLOAT_MAX;
    for (UIAlertAction *action in actions) {
        UILabel *label=labels[action.title];
        if (!label || positions[action.title] || CGRectIsEmpty(label.bounds)) return actions;
        CGPoint point=[label convertPoint:CGPointMake(CGRectGetMidX(label.bounds),CGRectGetMidY(label.bounds)) toView:root];
        if (!isfinite(point.x) || !isfinite(point.y)) return actions;
        positions[action.title]=[NSValue valueWithCGPoint:point];
        minY=MIN(minY,point.y); maxY=MAX(maxY,point.y);
    }
    BOOL horizontal=maxY-minY<5;
    CGFloat prior=0;
    NSArray<UIAlertAction *> *ordered=[actions sortedArrayUsingComparator:^NSComparisonResult(UIAlertAction *a,UIAlertAction *b) {
        CGPoint pa=[positions[a.title] CGPointValue], pb=[positions[b.title] CGPointValue];
        CGFloat av=horizontal ? (rtl ? -pa.x : pa.x) : pa.y;
        CGFloat bv=horizontal ? (rtl ? -pb.x : pb.x) : pb.y;
        return av<bv ? NSOrderedAscending : (av>bv ? NSOrderedDescending : NSOrderedSame);
    }];
    for (NSUInteger i=0;i<ordered.count;i++) {
        CGPoint point=[positions[ordered[i].title] CGPointValue];
        CGFloat axis=horizontal ? (rtl ? -point.x : point.x) : point.y;
        if (i && axis-prior<5) return actions;
        prior=axis;
    }
    return ordered;
}

static UIColor *LASystemActionTextColor(UIAlertAction *action, UILabel *native, UIView *root, BOOL desktopDelete) {
    if (desktopDelete || action.style==UIAlertActionStyleDestructive) return UIColor.systemRedColor;
    id color=LAReadObject(action,"_titleTextColor");
    if (![color isKindOfClass:UIColor.class]) color=LAReadObject(action,"titleTextColor");
    if ([color isKindOfClass:UIColor.class]) return color;
    NSAttributedString *title=native.attributedText;
    color=title.length ? [title attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL] : nil;
    if ([color isKindOfClass:UIColor.class]) return color;
    if (native.textColor) return native.textColor;
    return root.tintColor ?: UIColor.systemBlueColor;
}

static NSAttributedString *LAAttributedContent(UIAlertController *alert, BOOL heading) {
    // UIKit's private accessors used by apps with native rich alerts come first.
    id content=LAReadObject(alert,heading ? "_attributedTitle" : "_attributedMessage");
    if (![content isKindOfClass:NSAttributedString.class] || ![content length])
        content=LAReadObject(alert,heading ? "attributedTitle" : "attributedMessage");
    return [content isKindOfClass:NSAttributedString.class] ? content : nil;
}

// Copy only simple, bounded title images. Never mutate UIKit's original attachment.
static NSAttributedString *LARoundTitleImages(NSAttributedString *title) {
    NSMutableAttributedString *result=[title mutableCopy];
    [title enumerateAttribute:NSAttachmentAttributeName inRange:NSMakeRange(0,title.length)
                      options:0 usingBlock:^(id value, NSRange range, BOOL *stop) {
        (void)stop;
        if (object_getClass(value)!=NSTextAttachment.class) return;
        NSTextAttachment *original=value;
        UIImage *image=original.image;
        CGSize size=image.size;
        if (!image || image.images.count || image.CGImage==NULL || !isfinite(size.width) || !isfinite(size.height) ||
            size.width<1 || size.height<1 || size.width>160 || size.height>160) return;
        UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat defaultFormat];
        format.opaque=NO;
        format.scale=MIN(3,MAX(1,image.scale));
        UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
        UIImage *rounded=[renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
            CGRect rect=(CGRect){CGPointZero,size};
            [[UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:MIN(size.width,size.height)*0.2237] addClip];
            [image drawInRect:rect];
        }];
        if (!rounded) return;
        NSTextAttachment *copy=[NSTextAttachment new];
        copy.image=rounded;
        copy.bounds=original.bounds;
        [result addAttribute:NSAttachmentAttributeName value:copy range:range];
    }];
    return result;
}

static NSAttributedString *LAStyledAlertText(NSAttributedString *rich, NSString *plain, BOOL heading, UIColor *ink) {
    NSMutableParagraphStyle *paragraph=[NSMutableParagraphStyle new];
    paragraph.lineBreakMode=NSLineBreakByWordWrapping;
    paragraph.alignment=NSTextAlignmentCenter;
    if (!rich.length) paragraph.minimumLineHeight=paragraph.maximumLineHeight=heading ? 22 : 20;
    NSDictionary *defaults=@{NSFontAttributeName:[UIFont systemFontOfSize:heading ? 17 : 15
                                                        weight:heading ? UIFontWeightSemibold : UIFontWeightRegular],
        NSForegroundColorAttributeName:[ink colorWithAlphaComponent:heading ? 1 : 0.70],NSParagraphStyleAttributeName:paragraph};
    if (!rich.length) return [[NSAttributedString alloc] initWithString:plain ?: @"" attributes:defaults];
    NSAttributedString *source=heading ? LARoundTitleImages(rich) : rich;
    NSMutableAttributedString *styled=[source mutableCopy];
    [source enumerateAttributesInRange:NSMakeRange(0,source.length) options:0
                            usingBlock:^(NSDictionary *attributes, NSRange range, BOOL *stop) {
        (void)stop;
        for (NSAttributedStringKey key in defaults) {
            if (!attributes[key]) [styled addAttribute:key value:defaults[key] range:range];
        }
        // Rich messages may bring an explicit left alignment. Copy the style
        // so spacing, indents, attachments and other attributes stay intact.
        NSParagraphStyle *original=attributes[NSParagraphStyleAttributeName];
        if (!heading && [original isKindOfClass:NSParagraphStyle.class]) {
            NSMutableParagraphStyle *centered=[original mutableCopy];
            centered.alignment=NSTextAlignmentCenter;
            if (centered.lineBreakMode!=NSLineBreakByCharWrapping) centered.lineBreakMode=NSLineBreakByWordWrapping;
            [styled addAttribute:NSParagraphStyleAttributeName value:centered range:range];
        }
    }];
    return styled;
}

static NSString *LAHomeActionKey(NSString *title) {
    static NSCharacterSet *ignored;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        NSMutableCharacterSet *set=[NSCharacterSet.whitespaceAndNewlineCharacterSet mutableCopy];
        // Drop invisible formatting that differs across iOS localizations.
        [set addCharactersInString:@"\u061c\u200b\u200c\u200d\u200e\u200f\u202a\u202b\u202c\u202d\u202e\u2060\u2066\u2067\u2068\u2069\ufeff"];
        ignored=[set copy];
    });
    return [[[title componentsSeparatedByCharactersInSet:ignored] componentsJoinedByString:@""] lowercaseString];
}

// Exact three-action Home Screen removal menu only. UIKit can present either
// alert style. Never change action identity, style, enablement, or handlers.
static NSArray<UIAlertAction *> *LAHomeRemovalOrder(UIAlertController *alert, NSArray<UIAlertAction *> *actions) {
    if (!gDesktop || actions.count!=3 || alert.textFields.count) return nil;
    NSArray<NSArray<NSString *> *> *titles=@[
        @[@"从主屏幕移除",@"删除app",@"取消"], @[@"從主畫面移除",@"刪除app",@"取消"],
        @[@"removefromhomescreen",@"deleteapp",@"cancel"]
    ];
    for (NSArray<NSString *> *roles in titles) {
        UIAlertAction *remove=nil, *delete=nil, *cancel=nil;
        for (UIAlertAction *action in actions) {
            NSString *key=LAHomeActionKey(action.title);
            if ([key isEqualToString:roles[0]]) remove=action;
            else if ([key isEqualToString:roles[1]]) delete=action;
            else if ([key isEqualToString:roles[2]]) cancel=action;
        }
        if (remove && delete && cancel) return @[remove,delete,cancel];
    }
    return nil;
}

// Keep the original UITextField, delegate, targets and text. Save the original
// hierarchy/constraints so cancel or reuse cannot leave a field detached.
@interface LAFieldPlacement : NSObject
@property(nonatomic,strong) UITextField *field;
@property(nonatomic,strong) UIView *parent;
@property(nonatomic) NSUInteger index;
@property(nonatomic) CGRect frame;
@property(nonatomic) BOOL translatesMask;
@property(nonatomic) BOOL arranged;
@property(nonatomic) NSUInteger arrangedIndex;
@property(nonatomic,strong) NSLayoutConstraint *glassHeight;
@property(nonatomic,strong) UIView *capsule;
@property(nonatomic,strong) LAGlassPlatterChrome *chrome;
@property(nonatomic,copy) NSArray<NSLayoutConstraint *> *constraints;
@end
@implementation LAFieldPlacement
@end

static NSArray<LAFieldPlacement *> *LAInputPlacements(UIAlertController *alert, UIView *root, NSSet<UITextField *> *placed) {
    NSMutableArray *out=[NSMutableArray new];
    for (UITextField *field in [alert.textFields copy]) {
        if ([placed containsObject:field]) continue;
        UIView *parent=field.superview;
        if (parent && ![field isDescendantOfView:root]) return nil;
        LAFieldPlacement *saved=[LAFieldPlacement new];
        saved.field=field; saved.parent=parent;
        saved.index=parent ? [parent.subviews indexOfObjectIdenticalTo:field] : NSNotFound;
        if ([parent isKindOfClass:UIStackView.class]) {
            saved.arrangedIndex=[((UIStackView *)parent).arrangedSubviews indexOfObjectIdenticalTo:field];
            saved.arranged=saved.arrangedIndex!=NSNotFound;
        }
        saved.frame=field.frame; saved.translatesMask=field.translatesAutoresizingMaskIntoConstraints;
        NSMutableArray *active=[NSMutableArray new];
        for (UIView *owner=field;owner;owner=owner.superview) {
            for (NSLayoutConstraint *c in owner.constraints) {
                // UIStackView regenerates its own arranged-subview constraints.
                if (saved.arranged && [c.identifier hasPrefix:@"UISV-"]) continue;
                if (c.isActive && (c.firstItem==field || c.secondItem==field)) [active addObject:c];
            }
            if (owner==root) break;
        }
        saved.constraints=active;
        [out addObject:saved];
    }
    return out;
}

@interface LAPane : UIView
@property(nonatomic,weak) UIAlertController *alert;
@property(nonatomic,strong) UIView *card;
@property(nonatomic,strong) UIScrollView *scroll;
@property(nonatomic,strong) LiquidAlertGlassView *glass;
@property(nonatomic,strong) UILabel *heading;
@property(nonatomic,strong) UILabel *body;
@property(nonatomic,strong) UIStackView *fieldStack;
@property(nonatomic,copy) NSArray<LAButton *> *buttons;
@property(nonatomic) LAConfig config;
@property(nonatomic,weak) UIView *nativeRoot;
@property(nonatomic,copy) NSArray<NSLayoutConstraint *> *hostConstraints;
@property(nonatomic) BOOL rootHidden;
@property(nonatomic) CGFloat rootAlpha;
@property(nonatomic) BOOL suppressed;
@property(nonatomic) BOOL actionSheet;
@property(nonatomic) BOOL homeRemovalOrder;
@property(nonatomic) BOOL closing;
@property(nonatomic,copy) NSArray<LAFieldPlacement *> *inputs;
@property(nonatomic) CGRect keyboardScreenFrame;
- (instancetype)initWithAlert:(UIAlertController *)alert config:(LAConfig)config frame:(CGRect)frame;
- (void)rebuildContent;
- (void)setClosing:(BOOL)closing;
- (BOOL)dispatchCancel;
- (void)fieldDidEndOnExit:(UITextField *)field;
- (void)mountInputs:(NSArray<LAFieldPlacement *> *)inputs;
- (void)restoreInputs;
- (void)choose:(LAButton *)button;
@end

static const CGFloat LACardWidth = 328.0;

// Identical to the existing Home Screen removal buttons, without a blur view.
static UIColor *LAButtonCapsuleFill(BOOL dark) {
    return [UIColor colorWithWhite:dark ? 1 : 23.0/255 alpha:0.10];
}

// Compositor-side from the first frame; independent of UIKit's animated flag.
// A native carrier may already have an opacity transition, so never replace it.
static void LAPlayAlertEntrance(CALayer *layer, BOOL native) {
    BOOL reduced=UIAccessibilityIsReduceMotionEnabled();
    if (!native) {
        CABasicAnimation *fade=[CABasicAnimation animationWithKeyPath:@"opacity"];
        fade.fromValue=@0; fade.toValue=@1; fade.duration=reduced ? .16 : .21;
        fade.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        fade.fillMode=kCAFillModeBackwards;
        if (@available(iOS 15.0, *)) fade.preferredFrameRateRange=CAFrameRateRangeMake(80,120,120);
        [layer addAnimation:fade forKey:@"la.entry.fade"];
    }
    if (reduced) return;
    CASpringAnimation *motion=[CASpringAnimation animationWithKeyPath:@"transform.scale"];
    motion.additive=YES;
    motion.fromValue=@(-0.10);
    motion.toValue=@0.0;
    motion.mass=1.0;
    motion.stiffness=360.0;
    motion.damping=20.0;
    motion.initialVelocity=1.0;
    motion.duration=motion.settlingDuration;
    motion.fillMode=kCAFillModeBackwards;
    if (@available(iOS 15.0, *)) motion.preferredFrameRateRange=CAFrameRateRangeMake(80,120,120);
    [layer addAnimation:motion forKey:@"la.entry.motion"];
}

@implementation LAPane
- (instancetype)initWithAlert:(UIAlertController *)alert config:(LAConfig)config frame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _alert=alert;
    _keyboardScreenFrame=CGRectNull;
    _config=config;
    self.overrideUserInterfaceStyle=alert.traitCollection.userInterfaceStyle;
    self.accessibilityViewIsModal=YES;
    _actionSheet=alert.preferredStyle==UIAlertControllerStyleActionSheet;
    _card=[UIView new];
    [self addSubview:_card];
    _scroll=[UIScrollView new];
    _scroll.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
    _scroll.showsVerticalScrollIndicator=NO;
    [_card addSubview:_scroll];
    _heading=[UILabel new];
    _heading.accessibilityTraits=UIAccessibilityTraitHeader;
    _body=[UILabel new];
    _body.textAlignment=NSTextAlignmentCenter;
    _body.lineBreakMode=NSLineBreakByWordWrapping;
    [_scroll addSubview:_heading];
    [_scroll addSubview:_body];
    _fieldStack=[[UIStackView alloc] initWithFrame:CGRectZero];
    _fieldStack.axis=UILayoutConstraintAxisVertical;
    _fieldStack.spacing=8;
    [_scroll addSubview:_fieldStack];
    if (_actionSheet) {
        UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(outsideTapped:)];
        [self addGestureRecognizer:tap];
        tap.cancelsTouchesInView=NO;
    }
    [self rebuildContent];
    return self;
}

- (void)rebuildContent {
    UIAlertController *alert=self.alert;
    self.overrideUserInterfaceStyle=alert.traitCollection.userInterfaceStyle;
    BOOL dark=alert.traitCollection.userInterfaceStyle==UIUserInterfaceStyleDark;
    UIColor *ink=dark ? UIColor.whiteColor : [UIColor colorWithWhite:23.0/255 alpha:1];
    for (LAButton *button in self.buttons) {
        LAActionState *state=LAStateForAction(button.nativeAction);
        if (state.button==button) state.button=nil;
        [button removeFromSuperview];
    }
    self.heading.numberOfLines=self.body.numberOfLines=0;
    self.heading.attributedText=LAStyledAlertText(LAAttributedContent(alert,YES),alert.title,YES,ink);
    self.body.attributedText=LAStyledAlertText(LAAttributedContent(alert,NO),alert.message,NO,ink);
    self.heading.hidden=!self.heading.attributedText.length;
    self.body.hidden=!self.body.attributedText.length;
    UIView *root=alert.viewIfLoaded;
    NSArray<UIAlertAction *> *actions=alert.actions;
    NSDictionary<NSString *,UILabel *> *labels=LANativeActionLabels(root);
    NSMutableSet<NSString *> *titles=[NSMutableSet new], *duplicates=[NSMutableSet new];
    for (UIAlertAction *action in actions) {
        if ([titles containsObject:action.title]) [duplicates addObject:action.title];
        [titles addObject:action.title];
    }
    NSArray<UIAlertAction *> *homeRemoval=LAHomeRemovalOrder(alert,actions);
    self.homeRemovalOrder=homeRemoval!=nil;
    UIAlertAction *desktopDelete=homeRemoval ? homeRemoval[1] : nil;
    NSArray<UIAlertAction *> *ordered=homeRemoval ?: LASystemActionOrder(actions,labels,root,
        root.effectiveUserInterfaceLayoutDirection==UIUserInterfaceLayoutDirectionRightToLeft);
    NSMutableArray *buttons=[NSMutableArray new];
    for (UIAlertAction *action in ordered) {
        LAButton *button=[LAButton buttonWithType:UIButtonTypeCustom];
        button.nativeAction=action;
        button.acceptsUpdates=!self.closing;
        [button syncEnabled:action.enabled && button.acceptsUpdates];
        LAStateForAction(action).button=button;
        button.titleLabel.font=[UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        button.titleLabel.lineBreakMode=NSLineBreakByTruncatingTail;
        [button setTitle:action.title forState:UIControlStateNormal];
        button.backgroundColor=LAButtonCapsuleFill(dark);
        UILabel *native=[duplicates containsObject:action.title] ? nil : labels[action.title];
        [button setTitleColor:LASystemActionTextColor(action,native,root,action==desktopDelete) forState:UIControlStateNormal];
        button.layer.cornerRadius=LAButtonHeight/2;
        button.clipsToBounds=YES;
        [button addTarget:self action:@selector(choose:) forControlEvents:UIControlEventTouchUpInside];
        [buttons addObject:button];
        [_scroll addSubview:button];
    }
    self.buttons=buttons;
    [self setNeedsLayout];
}

- (void)mountInputs:(NSArray<LAFieldPlacement *> *)inputs {
    if (!inputs.count) return;
    if (!self.inputs.count) {
        NSNotificationCenter *nc=NSNotificationCenter.defaultCenter;
        [nc addObserver:self selector:@selector(keyboardGeometryChanged:) name:UIKeyboardWillChangeFrameNotification object:nil];
        [nc addObserver:self selector:@selector(keyboardGeometryChanged:) name:UIKeyboardWillHideNotification object:nil];
    }
    self.inputs=self.inputs ? [self.inputs arrayByAddingObjectsFromArray:inputs] : inputs;
    for (LAFieldPlacement *saved in inputs) {
        UITextField *field=saved.field;
        [NSLayoutConstraint deactivateConstraints:saved.constraints];
        if (saved.arranged) [((UIStackView *)saved.parent) removeArrangedSubview:field];
        saved.capsule=[UIView new];
        saved.capsule.userInteractionEnabled=NO;
        saved.capsule.accessibilityElementsHidden=YES;
        saved.capsule.layer.cornerCurve=kCACornerCurveContinuous;
        saved.chrome=[LAGlassPlatterChrome new];
        [self.scroll insertSubview:saved.capsule belowSubview:self.fieldStack];
        field.translatesAutoresizingMaskIntoConstraints=NO;
        [self.fieldStack addArrangedSubview:field];
        [field addTarget:self action:@selector(fieldDidEndOnExit:) forControlEvents:UIControlEventEditingDidEndOnExit];
        saved.glassHeight=[field.heightAnchor constraintEqualToConstant:MAX(40,field.intrinsicContentSize.height)];
        saved.glassHeight.priority=UILayoutPriorityRequired-1;
        saved.glassHeight.active=YES;
    }
}

- (void)restoreInputs {
    if (!self.inputs.count) return;
    [NSNotificationCenter.defaultCenter removeObserver:self];
    // Move all fields back before restoring constraints between fields.
    NSArray *ordered=[self.inputs sortedArrayUsingComparator:^NSComparisonResult(LAFieldPlacement *a,LAFieldPlacement *b) {
        NSUInteger ai=a.arranged ? a.arrangedIndex : a.index;
        NSUInteger bi=b.arranged ? b.arrangedIndex : b.index;
        if (ai<bi) return NSOrderedAscending;
        return ai>bi ? NSOrderedDescending : NSOrderedSame;
    }];
    for (LAFieldPlacement *saved in ordered) {
        UITextField *field=saved.field;
        [field removeTarget:self action:@selector(fieldDidEndOnExit:) forControlEvents:UIControlEventEditingDidEndOnExit];
        [saved.chrome detach];
        [saved.capsule removeFromSuperview];
        saved.glassHeight.active=NO;
        if (field.superview!=self.fieldStack) continue;
        [self.fieldStack removeArrangedSubview:field];
        [field removeFromSuperview];
        if (saved.arranged) {
            UIStackView *parent=(UIStackView *)saved.parent;
            [parent insertArrangedSubview:field atIndex:MIN(saved.arrangedIndex,parent.arrangedSubviews.count)];
        } else if (saved.parent) {
            [saved.parent insertSubview:field atIndex:MIN(saved.index,saved.parent.subviews.count)];
        }
        field.translatesAutoresizingMaskIntoConstraints=saved.translatesMask;
        field.frame=saved.frame;
    }
    for (LAFieldPlacement *saved in ordered) {
        if (saved.field.superview!=saved.parent) continue;
        BOOL attached=[saved.field isDescendantOfView:self.nativeRoot];
        for (NSLayoutConstraint *constraint in saved.constraints) {
            id a=constraint.firstItem, b=constraint.secondItem;
            UIView *first=[a isKindOfClass:UILayoutGuide.class] ? [(UILayoutGuide *)a owningView] : a;
            UIView *second=[b isKindOfClass:UILayoutGuide.class] ? [(UILayoutGuide *)b owningView] : b;
            if ((!second && first==saved.field) || (attached && [first isDescendantOfView:self.nativeRoot] &&
                (!second || [second isDescendantOfView:self.nativeRoot]))) constraint.active=YES;
        }
    }
    self.inputs=nil;
}

- (void)keyboardGeometryChanged:(NSNotification *)note {
    self.keyboardScreenFrame=[note.name isEqualToString:UIKeyboardWillHideNotification] ? CGRectNull :
        [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (self.closing) return;
    CGRect safe=UIEdgeInsetsInsetRect(self.bounds,self.safeAreaInsets);
    if (self.inputs.count && self.window) {
        CGRect keyboard=CGRectNull;
        if (!CGRectIsNull(self.keyboardScreenFrame)) {
            CGRect inWindow=[self.window convertRect:self.keyboardScreenFrame fromCoordinateSpace:self.window.screen.coordinateSpace];
            keyboard=[self convertRect:inWindow fromView:self.window];
        } else {
            keyboard=self.keyboardLayoutGuide.layoutFrame;
            // Docked keyboard only; when hidden the guide tracks the safe-area strip.
            if (CGRectGetHeight(keyboard)<=self.safeAreaInsets.bottom+1) keyboard=CGRectNull;
        }
        CGRect overlap=CGRectIntersection(keyboard,safe);
        if (!CGRectIsNull(overlap) && !CGRectIsEmpty(overlap) && CGRectGetWidth(overlap)>=safe.size.width*0.65 &&
            CGRectGetMinY(overlap)-CGRectGetMinY(safe)>=100) safe.size.height=CGRectGetMinY(overlap)-CGRectGetMinY(safe);
    }
    CGSize size=safe.size;
    CGFloat w=MIN(LACardWidth,MAX(1,size.width-32));
    CGFloat bodyWidth=MAX(1,w-44), buttonWidth=MAX(1,LAButtonStackWidth(w));
    CGFloat y=23;
    for (UILabel *label in @[self.heading,self.body]) {
        if (!label.attributedText.length) continue;
        if (label==self.body && self.heading.attributedText.length) y+=6;
        CGFloat lineHeight=label==self.heading ? 22 : 20;
        CGFloat h=MAX(lineHeight,ceil([label sizeThatFits:CGSizeMake(bodyWidth,CGFLOAT_MAX)].height));
        label.frame=CGRectMake(22,y,bodyWidth,h);
        y+=h;
    }
    if (self.inputs.count) {
        CGFloat inputHeight=0;
        for (LAFieldPlacement *saved in self.inputs) {
            if (!saved.field.hidden) inputHeight+=MAX(40,saved.field.intrinsicContentSize.height)+8;
        }
        if (inputHeight>0) {
            y+=14;
            inputHeight-=8;
            self.fieldStack.frame=CGRectMake(22,y,bodyWidth,inputHeight);
            y+=inputHeight;
        } else self.fieldStack.frame=CGRectZero;
    }
    NSUInteger count=self.buttons.count;
    if (count) {
        if (y>23) y+=26;
        CGFloat available=buttonWidth-LAButtonSpacing;
        CGFloat leading=available*0.5;
        BOOL horizontal=count==2 && !self.actionSheet && available>0;
        if (horizontal) {
            CGFloat a=ceil([self.buttons[0] sizeThatFits:CGSizeMake(CGFLOAT_MAX,LAButtonHeight)].width)+40;
            CGFloat b=ceil([self.buttons[1] sizeThatFits:CGSizeMake(CGFLOAT_MAX,LAButtonHeight)].width)+40;
            if (a+b>available) horizontal=NO;
            else leading=MIN(MAX(leading,a), available-b);
        }
        BOOL rtl=self.effectiveUserInterfaceLayoutDirection==UIUserInterfaceLayoutDirectionRightToLeft;
        for (NSUInteger i=0;i<count;i++) {
            CGFloat x=LAButtonSideInset, width=buttonWidth, row=y;
            if (horizontal) {
                x+=i==0 ? 0 : leading+LAButtonSpacing;
                width=i==0 ? leading : available-leading;
                if (rtl) x=w-x-width;
            } else row+=i*(LAButtonHeight+LAButtonSpacing);
            self.buttons[i].frame=CGRectMake(x,row,width,LAButtonHeight);
        }
        y+=LAButtonHeight+(horizontal ? 0 : (count-1)*(LAButtonHeight+LAButtonSpacing));
    }
    y+=14;
    CGFloat h=MIN(y,MAX(1,size.height-32));
    CGFloat top=CGRectGetMidY(safe)-h/2;
    CGRect cardBounds=CGRectMake(0,0,w,h);
    CGPoint cardCenter=CGPointMake(round(CGRectGetMidX(safe)-w/2)+w*0.5,round(top)+h*0.5);
    if (!CGRectEqualToRect(self.card.bounds,cardBounds)) self.card.bounds=cardBounds;
    if (!CGPointEqualToPoint(self.card.center,cardCenter)) self.card.center=cardCenter;
    if (!CGRectEqualToRect(self.glass.frame,cardBounds)) self.glass.frame=cardBounds;
    if (!CGRectEqualToRect(self.scroll.frame,cardBounds)) self.scroll.frame=cardBounds;
    self.scroll.contentSize=CGSizeMake(w,y);
    self.scroll.scrollEnabled=y>h;
    if (self.scroll.layer.cornerRadius!=self.config.cornerRadius) self.scroll.layer.cornerRadius=self.config.cornerRadius;
    self.scroll.clipsToBounds=YES;
    if (self.inputs.count) {
        [self.fieldStack layoutIfNeeded];
        BOOL dark=self.traitCollection.userInterfaceStyle==UIUserInterfaceStyleDark;
        for (LAFieldPlacement *saved in self.inputs) {
            UITextField *field=saved.field;
            saved.capsule.hidden=field.hidden || field.superview!=self.fieldStack || CGRectIsEmpty(field.bounds);
            if (saved.capsule.hidden) continue;
            // A little breathing room beside the original field; leave its
            // editing rect, delegate, accessories and keyboard untouched.
            saved.capsule.frame=CGRectInset([field convertRect:field.bounds toView:self.scroll],-10,0);
            CGRect body=saved.capsule.bounds;
            CGFloat radius=MIN(body.size.width,body.size.height)/2;
            saved.capsule.layer.cornerRadius=radius;
            saved.capsule.backgroundColor=[(dark ? UIColor.whiteColor : UIColor.blackColor) colorWithAlphaComponent:dark ? 0.13 : 0.09];
            [saved.chrome applyToView:saved.capsule body:body radius:radius dark:dark config:self.config];
        }
    }
}

- (void)setClosing:(BOOL)closing {
    _closing=closing;
    self.userInteractionEnabled=!closing;
    for (LAButton *button in self.buttons) {
        button.acceptsUpdates=!closing;
    }
}

- (void)choose:(LAButton *)button {
    UIAlertController *alert=self.alert;
    if (self.closing || !button.enabled || !self.window || alert.isBeingDismissed) return;
    UIAlertAction *action=button.nativeAction;
    LAActionState *state=LAStateForAction(action);
    if (!state || !action.enabled || [alert.actions indexOfObjectIdenticalTo:action]==NSNotFound) return;
    if (!alert.presentingViewController && !alert.presentationController.presentingViewController) return;
    SEL selector=LANativeActionSelector(alert);
    self.closing=YES;
    [self endEditing:YES];
    if (selector) {
        ((void(*)(id,SEL,BOOL,UIAlertAction *))objc_msgSend)(alert,selector,YES,action);
    } else {
        LAActionHandler handler=[state.handler copy];
        [alert dismissViewControllerAnimated:YES completion:^{ if (handler) handler(action); }];
    }
}

- (void)fieldDidEndOnExit:(UITextField *)field {
    if (self.closing || !self.window || field.superview!=self.fieldStack || field.markedTextRange) return;
    UIAlertController *alert=self.alert;
    UIAlertAction *action=alert.preferredAction;
    if (!action || action.style==UIAlertActionStyleCancel) {
        action=nil;
        for (UIAlertAction *candidate in alert.actions.reverseObjectEnumerator) {
            if (candidate.style!=UIAlertActionStyleCancel) { action=candidate; break; }
        }
    }
    if (!action) for (UIAlertAction *candidate in alert.actions) {
        if (candidate.style!=UIAlertActionStyleCancel && candidate.enabled) { action=candidate; break; }
    }
    LAButton *button=LAStateForAction(action).button;
    if (button.enabled) [button sendActionsForControlEvents:UIControlEventTouchUpInside];
}

- (BOOL)dispatchCancel {
    for (LAButton *button in self.buttons) {
        if (button.enabled && button.nativeAction.style==UIAlertActionStyleCancel) {
            [button sendActionsForControlEvents:UIControlEventTouchUpInside];
            return YES;
        }
    }
    return NO;
}

- (void)outsideTapped:(UITapGestureRecognizer *)tap {
    if (self.closing || CGRectContainsPoint(self.card.frame,[tap locationInView:self])) return;
    if ([self dispatchCancel]) return;
    UIAlertController *alert=self.alert;
    if (!self.window || alert.isBeingDismissed ||
        (!alert.presentingViewController && !alert.presentationController.presentingViewController)) return;
    self.closing=YES;
    [self endEditing:YES];
    [alert dismissViewControllerAnimated:YES completion:nil];
}

- (BOOL)accessibilityPerformEscape { return [self dispatchCancel]; }
@end

@interface LANativeCardStyle : NSObject
@property(nonatomic,weak) UIVisualEffectView *surface;
@property(nonatomic,strong) UIVisualEffect *originalEffect;
@property(nonatomic,strong) UIVisualEffect *appliedEffect;
@property(nonatomic) BOOL dark;
@property(nonatomic) CGFloat radius;
@property(nonatomic) CGFloat appliedRadius;
@property(nonatomic,strong) LAGlassPlatterChrome *chrome;
@property(nonatomic) BOOL busy;
@end
@implementation LANativeCardStyle
@end

static UIVisualEffectView *LAFindNativeCard(UIView *root) {
    UIWindow *window=root.window;
    if (!window || root==window || root.hidden || root.alpha<=0.01 || CGRectIsEmpty(root.bounds)) return nil;
    NSMutableArray<UIView *> *queue=[NSMutableArray arrayWithObject:root];
    UIVisualEffectView *candidate=nil;
    for (NSUInteger i=0;i<queue.count;i++) {
        UIView *view=queue[i];
        if (view.hidden || view.alpha<=0.01) continue;
        if ([view isKindOfClass:UIVisualEffectView.class]) {
            UIVisualEffectView *effect=(UIVisualEffectView *)view;
            CGRect frame=[effect convertRect:effect.bounds toView:window];
            CGFloat width=CGRectGetWidth(frame), height=CGRectGetHeight(frame);
            if ([effect.effect isKindOfClass:UIBlurEffect.class] && width>=218 && width<=440 && height>=66 &&
                height<CGRectGetHeight(window.bounds)*0.85 &&
                fabs(CGRectGetMidX(frame)-CGRectGetMidX(window.bounds))<=16 &&
                fabs(CGRectGetMidY(frame)-CGRectGetMidY(window.bounds))<=72) {
                if (candidate) return nil; // Ambiguous hierarchy: leave UIKit alone.
                candidate=effect;
            }
            continue; // Do not traverse internal backdrop/vibrancy layers.
        }
        if (queue.count+view.subviews.count>160) return nil;
        [queue addObjectsFromArray:view.subviews];
    }
    return candidate;
}

static void LARestoreNativeCard(LANativeCardStyle *style) {
    UIVisualEffectView *view=style.surface;
    if (!view) { [style.chrome detach]; return; }
    style.busy=YES;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (style.appliedEffect && view.effect==style.appliedEffect) view.effect=style.originalEffect;
    if (view.layer.cornerRadius==style.appliedRadius) view.layer.cornerRadius=style.radius;
    [style.chrome detach];
    [CATransaction commit];
    style.busy=NO;
}

// A native card receives only material and border changes: no added views,
// text-field reparenting, action interception or dismissal.
static void LAUpdateNativeCard(UIAlertController *alert, LAConfig config, BOOL permitted) {
    LANativeCardStyle *style=objc_getAssociatedObject(alert,&kNativeStyle);
    if (style.busy) return;
    UIVisualEffectView *view=permitted ? LAFindNativeCard(alert.viewIfLoaded) : nil;
    if (style && style.surface!=view) {
        LARestoreNativeCard(style);
        objc_setAssociatedObject(alert,&kNativeStyle,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        style=nil;
    }
    if (!view) return;
    BOOL dark=alert.traitCollection.userInterfaceStyle==UIUserInterfaceStyleDark;
    CGFloat radius=MIN(config.cornerRadius,MIN(view.bounds.size.width,view.bounds.size.height)/2.0);
    if (!style) {
        style=[LANativeCardStyle new];
        style.surface=view;
        style.radius=view.layer.cornerRadius;
        style.chrome=[LAGlassPlatterChrome new];
        objc_setAssociatedObject(alert,&kNativeStyle,style,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIVisualEffect *current=view.effect;
    BOOL ownsEffect=style.appliedEffect && current==style.appliedEffect;
    BOOL changeEffect=!ownsEffect || style.dark!=dark;
    if (!ownsEffect) style.originalEffect=current;
    if (view.layer.cornerRadius!=style.appliedRadius) style.radius=view.layer.cornerRadius;
    style.busy=YES;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (changeEffect) {
        style.dark=dark;
        view.effect=LAGlassPlatterMaterial(dark);
        style.appliedEffect=view.effect; // UIVisualEffectView copies on assignment.
    }
    style.appliedRadius=radius;
    if (view.layer.cornerRadius!=radius) view.layer.cornerRadius=radius;
    [style.chrome applyToView:view body:view.bounds radius:radius dark:dark config:config];
    [CATransaction commit];
    style.busy=NO;
}

// One state per presentation; queued updates cannot change a later presentation.
@interface LAPresentation : NSObject
@property(nonatomic) BOOL active;
@property(nonatomic) BOOL entryStarted;
@property(nonatomic) BOOL entryClosed;
@property(nonatomic) BOOL closing;
@property(nonatomic) BOOL updating;
@property(nonatomic) BOOL queued;
@property(nonatomic) BOOL locationWidthLocked;
@property(nonatomic) BOOL locationUsesWideGlass;
@property(nonatomic) const char *locationWidthReason;
@property(nonatomic) unsigned long traceID;
@property(nonatomic) const char *lastRoute;
@property(nonatomic) const char *lastReason;
@property(nonatomic) const char *lastBackdropClass;
@end
@implementation LAPresentation
@end

static id LAReadObject(id object, const char *method) {
    SEL selector=sel_registerName(method);
    if (![object respondsToSelector:selector]) return nil;
    NSMethodSignature *sig=[object methodSignatureForSelector:selector];
    if (sig.numberOfArguments!=2 || sig.methodReturnType[0]!='@') return nil;
    return ((id(*)(id,SEL))objc_msgSend)(object,selector);
}

static BOOL LALocationRectUsable(CGRect r) {
    return !CGRectIsEmpty(r) && !CGRectIsInfinite(r) && isfinite(r.origin.x) &&
        isfinite(r.origin.y) && isfinite(r.size.width) && isfinite(r.size.height);
}

static CGRect LACardRectInWindow(UIView *view, UIWindow *window) {
    return window && view.window==window ? [view convertRect:view.bounds toView:window] : CGRectNull;
}

static CGFloat LAHorizontalProjection(UIView *view, UIWindow *window) {
    if (!LALocationRectUsable(LACardRectInWindow(view,window)) || !CATransform3DIsAffine(view.layer.transform)) return NAN;
    CGPoint p=[view convertPoint:CGPointZero toView:window];
    CGPoint x=[view convertPoint:CGPointMake(1,0) toView:window];
    CGPoint y=[view convertPoint:CGPointMake(0,1) toView:window];
    CGFloat sx=x.x-p.x, sy=y.y-p.y;
    if (!(fabs(sx-sy)<.01 && fabs(x.y-p.y)<.01 && fabs(y.x-p.x)<.01)) return NAN;
    return sx;
}

// Keep UIKit's headers and actions in their original hierarchy.
// The replacement decoration is fully reversible.
@interface LANativeParts : NSObject
@property(nonatomic,weak) UIView *outer;
@property(nonatomic,weak) UIView *group;
@property(nonatomic,weak) UIView *header;
@property(nonatomic,weak) UIView *actions;
@property(nonatomic,weak) UIView *backdrop;
@property(nonatomic) CGRect backdropFrame;
@property(nonatomic,strong) UIView *decoration;
@property(nonatomic,weak) UIView *decorationAnchor;
@property(nonatomic,strong) UIVisualEffectView *glass;
@property(nonatomic,strong) LAGlassPlatterFill *fill;
@property(nonatomic,strong) LAGlassPlatterChrome *chrome;
@property(nonatomic,copy) NSArray<CALayer *> *actionCapsules;
@property(nonatomic,strong) NSMapTable<UIView *,NSValue *> *hostHeights;
@property(nonatomic,strong) NSHashTable<UIView *> *textViews;
@property(nonatomic,weak) UIView *centerCarrier;
@property(nonatomic) CGAffineTransform centerOriginal;
@property(nonatomic) CGAffineTransform centerApplied;
@property(nonatomic,weak) UILabel *denialSource;
@property(nonatomic,strong) UILabel *denialCaption;
@property(nonatomic,strong) UIColor *denialInk;
@property(nonatomic,copy) NSAttributedString *denialRich;
@property(nonatomic) CGAffineTransform stripTransform;
@property(nonatomic) CGAffineTransform textTransform;
@property(nonatomic,weak) CALayer *entryLayer;
@property(nonatomic,weak) UIView *mapViewport;
@property(nonatomic) BOOL mapRounded;
@property(nonatomic) BOOL mapWasClipped;
@property(nonatomic) CGFloat originalMapRadius;
@property(nonatomic) CGFloat appliedMapRadius;
@property(nonatomic,copy) CALayerCornerCurve originalMapCurve;
@property(nonatomic) BOOL backdropWasHidden;
@end
@implementation LANativeParts
@end

static UIView *LAFindUniqueView(UIView *root, Class cls) {
    if (!root || !cls) return nil;
    NSMutableArray<UIView *> *queue=[NSMutableArray arrayWithObject:root];
    UIView *match=nil;
    for (NSUInteger i=0;i<queue.count;i++) {
        UIView *view=queue[i];
        if ([view isKindOfClass:cls]) {
            if (match) return nil;
            match=view;
        }
        if (queue.count+view.subviews.count>192) return nil;
        [queue addObjectsFromArray:view.subviews];
    }
    return match;
}

static LANativeParts *LAResolveNativeParts(UIView *root, BOOL location, const char **failure,
                                          const char **backdropClass) {
    if (failure) *failure="location-root-unavailable";
    if (!root.window || root.hidden || root.alpha<=0.01) return nil;
    if (failure) *failure="location-group-unmatched";
    UIView *group=LAFindUniqueView(root,objc_getClass("_UIAlertControllerInterfaceActionGroupView"));
    UIView *outer=group.superview;
    if (!outer || ![group isDescendantOfView:root] || outer.window!=root.window) return nil;
    if (failure) *failure="location-header-unmatched";
    UIView *header=LAFindUniqueView(group,objc_getClass("_UIInterfaceActionGroupHeaderScrollView"));
    if (!header) return nil;
    if (failure) *failure="location-parts-unmatched";
    id actions=LAReadObject(group,"actionSequenceView");
    id backdrop=LAReadObject(group,"backgroundView");
    Class sequence=objc_getClass("_UIInterfaceActionRepresentationsSequenceView");
    if (!sequence || ![actions isKindOfClass:sequence] ||
        ![actions isKindOfClass:UIView.class] || ![backdrop isKindOfClass:UIView.class]) return nil;
    UIView *surface=backdrop;
    if (backdropClass) *backdropClass=object_getClassName(surface);
    if (failure) *failure="location-backdrop-hierarchy";
    UIView *parent=surface.superview;
    if (!parent || surface.window!=root.window || ![actions isDescendantOfView:group] ||
        surface==group || ![surface isDescendantOfView:group] ||
        [actions isDescendantOfView:surface] || [header isDescendantOfView:surface] ||
        [surface isDescendantOfView:actions] || [surface isDescendantOfView:header]) return nil;
    if (location) {
        // The identified location prompt provides a separate backgroundView.
        // Its private material and internal drawing subviews need not be plain UIKit.
        if (failure) *failure="location-backdrop-interactive";
        NSMutableArray<UIView *> *pending=[NSMutableArray arrayWithObject:surface];
        for (NSUInteger i=0;i<pending.count;i++) {
            UIView *view=pending[i];
            if ([view isKindOfClass:UIControl.class] || view.isAccessibilityElement ||
                (view.userInteractionEnabled && view.gestureRecognizers.count)) return nil;
            NSArray<UIView *> *children=view.subviews;
            if (pending.count+children.count>192) return nil;
            [pending addObjectsFromArray:children];
        }
    } else {
        // Keep generic alerts on the existing, narrower background allowlist.
        if ([surface isKindOfClass:UIVisualEffectView.class]) {
            UIVisualEffectView *effectView=(UIVisualEffectView *)surface;
            if (![effectView.effect isKindOfClass:UIBlurEffect.class] || effectView.contentView.subviews.count) return nil;
        } else if (object_getClass(surface)!=UIView.class || surface.subviews.count || !surface.backgroundColor) {
            return nil;
        }
    }
    if (failure) *failure="location-backdrop-transform";
    CGAffineTransform transform=surface.transform;
    if (location) {
        if (!CATransform3DIsAffine(surface.layer.transform) || transform.b!=0 || transform.c!=0 ||
            !(transform.a>0 && transform.d>0)) return nil;
    } else if (!CGAffineTransformIsIdentity(transform)) return nil;
    if (failure) *failure="location-backdrop-bounds";
    CGRect bounds=surface.bounds;
    if (CGRectIsEmpty(bounds) || CGRectIsInfinite(bounds) || !isfinite(bounds.origin.x) ||
        !isfinite(bounds.origin.y) || !isfinite(bounds.size.width) || !isfinite(bounds.size.height)) return nil;
    if (failure) *failure="location-backdrop-frame";
    CGRect frame=location ? [surface convertRect:bounds toView:parent] : surface.frame;
    if (!isfinite(frame.origin.x) || !isfinite(frame.origin.y) || !isfinite(frame.size.width) ||
        !isfinite(frame.size.height) || CGRectIsEmpty(frame) || CGRectIsInfinite(frame)) return nil;
    LANativeParts *parts=[LANativeParts new];
    parts.outer=outer; parts.group=group; parts.header=header; parts.actions=actions; parts.backdrop=surface;
    parts.backdropFrame=frame;
    return parts;
}

static BOOL LASameNativeParts(LANativeParts *a, LANativeParts *b) {
    return a && b && a.group==b.group && a.outer==b.outer && a.header==b.header &&
        a.actions==b.actions && a.backdrop==b.backdrop;
}

// Widen only the decorative glass. Resizing UIKit's content carrier causes
// Auto Layout and the remote map to anchor their fixed-width content at its left edge.
static BOOL LALocationGlassFits(UIView *parent, UIWindow *window, CGRect target) {
    for (UIView *view=parent; view && view!=window; view=view.superview) {
        // A custom mask is not necessarily rectangular, even inside bounds.
        if (view.maskView || view.layer.mask) return NO;
        if ((view.clipsToBounds || view.layer.masksToBounds) &&
            !CGRectContainsRect(CGRectInset(view.bounds,-.5,-.5),[view convertRect:target fromView:window])) return NO;
    }
    return YES;
}

static UIView *LALocationGlassMount(UIView *root, LANativeParts *parts, UIView *map,
                                    UIView *__autoreleasing *anchor, CGRect *frame, const char **reason) {
    *reason="location-width-geometry";
    UIWindow *window=root.window;
    CGRect card=LACardRectInWindow(parts.backdrop,window);
    CGRect safe=UIEdgeInsetsInsetRect(window.bounds,window.safeAreaInsets);
    CGFloat scale=LAHorizontalProjection(parts.backdrop,window);
    if (!LALocationRectUsable(card) || !LALocationRectUsable(safe) || !(scale>.15 && scale<4)) return nil;
    CGFloat center=CGRectGetMidX(card);
    CGFloat width=LALocationGlassWidth(center,CGRectGetWidth(card),CGRectGetMinX(safe),CGRectGetMaxX(safe),scale,LACardWidth);
    if (width<=CGRectGetWidth(card)+1) return nil;
    *reason="location-width-content-axes";
    for (UIView *native in @[parts.header,parts.actions,map]) {
        CGRect rect=LACardRectInWindow(native,window);
        if (!LALocationRectUsable(rect) || fabs(CGRectGetMidX(rect)-center)>4*scale ||
            CGRectGetWidth(rect)>CGRectGetWidth(card)+2*scale) return nil;
    }
    // The same center and height as the native backdrop; no subview geometry writes.
    CGRect target=CGRectInset(card,-(width-CGRectGetWidth(card))/2,0);
    *reason="location-width-clipped";
    // Prefer the original drawing slot. If an inner stock-width wrapper clips
    // the glass, use the first viable ancestor inside this same alert root.
    for (UIView *branch=parts.backdrop; branch && branch!=root; branch=branch.superview) {
        UIView *parent=branch.superview;
        if (!parent || parent==window) break;
        CGRect projected=[parent convertRect:target fromView:window];
        if (LALocationRectUsable(projected) && LALocationGlassFits(parent,window,target)) {
            *anchor=branch;
            *frame=projected;
            *reason="location-glass-centered";
            return parent;
        }
    }
    return nil;
}

// Grow only the lower boundary of parents that would otherwise reject a tap
// on the last row. Keep their local origins, widths and other children fixed.
static void LASetHostHeight(UIView *host, CGFloat height) {
    CGRect b=host.bounds;
    CGFloat dy=height-CGRectGetHeight(b);
    if (fabs(dy)<.01) return;
    BOOL resize=host.autoresizesSubviews;
    host.autoresizesSubviews=NO;
    CGPoint position=host.layer.position;
    position.x+=host.transform.c*host.layer.anchorPoint.y*dy;
    position.y+=host.transform.d*host.layer.anchorPoint.y*dy;
    b.size.height=height;
    host.bounds=b;
    host.layer.position=position;
    host.autoresizesSubviews=resize;
}

// Translate the existing alert branch, never the window/dimmer or a map alone.
// A decoration mounted outside that branch gets the very same screen rect.
static void LARestoreLocationCenter(LANativeParts *parts) {
    UIView *carrier=parts.centerCarrier;
    if (carrier && CGAffineTransformEqualToTransform(carrier.transform,parts.centerApplied))
        carrier.transform=parts.centerOriginal;
    parts.centerCarrier=nil;
}

static BOOL LACenterLocationCard(UIView *root, LANativeParts *parts, CGRect *body) {
    UIView *parent=parts.decoration.superview;
    UIWindow *window=parent.window;
    CGRect current=[parent convertRect:*body toView:window];
    id<UICoordinateSpace> screen=window.windowScene.screen.coordinateSpace;
    CGRect display=screen ? [window convertRect:screen.bounds fromCoordinateSpace:screen] : window.bounds;
    if (!LALocationRectUsable(current) || !LALocationRectUsable(display)) return NO;
    CGRect target=current;
    target.origin.x=LACenteredOrigin(CGRectGetMinX(display),CGRectGetWidth(display),CGRectGetWidth(current));
    target.origin.y=LACenteredOrigin(CGRectGetMinY(display),CGRectGetHeight(display),CGRectGetHeight(current));
    CGRect safe=UIEdgeInsetsInsetRect(window.bounds,window.safeAreaInsets);
    if (!CGRectContainsRect(CGRectInset(safe,-.5,-.5),target)) return NO;

    // Include card-sized clipping/hit-test wrappers but stop at the full-screen host.
    UIView *carrier=parts.centerCarrier ?: parts.group;
    if (!carrier || carrier==window || ![parts.group isDescendantOfView:carrier] ||
        ![carrier isDescendantOfView:root]) return NO;
    if (!parts.centerCarrier) {
        while (carrier!=root) {
            UIView *up=carrier.superview;
            CGRect box=LACardRectInWindow(up,window);
            if (!up || up==window || !LALocationRectUsable(box) ||
                CGRectGetHeight(box)>CGRectGetHeight(target)+16 || CGRectGetWidth(box)>CGRectGetWidth(target)+16 ||
                CGRectGetHeight(box)>=CGRectGetHeight(display)-1 || [up isKindOfClass:UIScrollView.class]) break;
            carrier=up;
        }
    }
    UIView *owner=carrier.superview;
    if (!owner || !CATransform3DIsAffine(carrier.layer.transform)) return NO;
    CGPoint now=[owner convertPoint:current.origin fromView:window];
    CGPoint goal=[owner convertPoint:target.origin fromView:window];
    CGAffineTransform shift=carrier.transform;
    if (!parts.centerCarrier || !CGAffineTransformEqualToTransform(shift,parts.centerApplied))
        parts.centerOriginal=shift;
    shift.tx+=goal.x-now.x;
    shift.ty+=goal.y-now.y;
    if (!isfinite(shift.tx) || !isfinite(shift.ty)) return NO;
    parts.centerCarrier=carrier;
    if (fabs(goal.x-now.x)>.01 || fabs(goal.y-now.y)>.01) carrier.transform=shift;
    parts.centerApplied=carrier.transform;
    CGRect content=LACardRectInWindow(parts.backdrop,window);
    if (!LALocationRectUsable(content) || fabs(CGRectGetMidX(content)-CGRectGetMidX(target))>.5 ||
        fabs(CGRectGetMinY(content)-CGRectGetMinY(target))>.5) return NO;
    *body=[parent convertRect:target fromView:window];
    return LALocationRectUsable(*body);
}

static void LAClearLocationDenial(LANativeParts *parts) {
    UILabel *source=parts.denialSource;
    if (source && [source.textColor isEqual:UIColor.clearColor] &&
        [LAHomeActionKey(LAActionLabelTitle(source)) isEqualToString:LAHomeActionKey(parts.denialCaption.text)]) {
        source.textColor=parts.denialInk;
        if (parts.denialRich) source.attributedText=parts.denialRich;
    }
    parts.denialSource=nil;
    parts.denialInk=nil;
    parts.denialRich=nil;
    [parts.denialCaption removeFromSuperview];
    parts.denialCaption=nil;
}

// Draw only the confirmed refusal title in the unclipped, non-interactive
// decoration. UIKit keeps its action, label, accessibility and touch handling.
// Use native row coordinates, not the action array order or the last index.
static BOOL LAUpdateLocationDenial(UIAlertController *alert, LANativeParts *parts, LAActionStrip strip) {
    NSArray<UIAlertAction *> *actions=alert.actions;
    NSArray<NSString *> *denyKeys=@[@"不允许",@"不允許",@"don’tallow",@"don'tallow",@"拒绝",@"拒絕",@"deny"];
    UIAlertAction *denial=nil, *cancel=nil;
    NSMutableSet<NSString *> *names=[NSMutableSet new];
    for (UIAlertAction *action in actions) {
        NSString *key=LAHomeActionKey(action.title);
        if (!key.length || [names containsObject:key]) return NO;
        [names addObject:key];
        if (action.style==UIAlertActionStyleCancel) cancel=action;
        if ([denyKeys containsObject:key]) {
            if (denial) return NO;
            denial=action;
        }
    }
    if (!denial) denial=cancel;
    if (!denial) {
        LAClearLocationDenial(parts);
        return YES;
    }
    NSString *key=LAHomeActionKey(denial.title);
    UIView *sequence=parts.actions;
    UILabel *native=nil;
    int row=-1;
    unsigned occupied=0;
    for (UILabel *label in parts.textViews) {
        NSString *name=LAHomeActionKey(LAActionLabelTitle(label));
        if (!name.length || ![names containsObject:name] || CGRectIsEmpty(label.bounds)) continue;
        CGRect rect=[label convertRect:label.bounds toView:sequence];
        int slot=LANativeActionSlot(CGRectGetMidY(rect)-CGRectGetMinY(sequence.bounds),
                                    CGRectGetHeight(sequence.bounds),(unsigned)actions.count);
        if (slot<0) continue;
        if ([name isEqualToString:key]) {
            if (row>=0 && row!=slot) return NO;
            row=slot;
            if (!native || (!label.hidden && label.alpha>.01)) native=label;
        } else if (!label.hidden && label.alpha>.01) occupied|=1u<<slot;
    }
    row=LAConfirmedActionSlot(row,occupied,(unsigned)actions.count);
    if (row<0) return NO;
    UIView *card=parts.decoration;
    CGFloat mid=LAActionStripY(strip,(unsigned)row)+strip.height/2;
    CGPoint point=CGPointMake(CGRectGetMidX(card.bounds),mid);
    for (UIView *v=sequence;v && v!=card.window;v=v.superview) {
        if (!CGRectContainsPoint(v.bounds,[v convertPoint:point fromView:card])) return NO;
    }
    if (parts.denialSource!=native || ![parts.denialCaption.text isEqualToString:denial.title])
        LAClearLocationDenial(parts);
    UILabel *caption=parts.denialCaption;
    if (!caption) {
        caption=[UILabel new];
        caption.userInteractionEnabled=NO;
        caption.isAccessibilityElement=NO;
        caption.textAlignment=NSTextAlignmentCenter;
        caption.textColor=UIColor.systemRedColor;
        caption.text=denial.title;
        [card addSubview:caption];
        parts.denialCaption=caption;
    }
    UIFont *font=native.font ?: [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    if (![caption.font isEqual:font]) caption.font=font;
    CGRect rect=CGRectMake(point.x-strip.width/2,mid-strip.height/2,strip.width,strip.height);
    if (!CGRectEqualToRect(caption.frame,rect)) caption.frame=rect;
    caption.alpha=denial.enabled ? 1 : .45;
    if (native && ![native.textColor isEqual:UIColor.clearColor]) {
        parts.denialSource=native;
        parts.denialInk=native.textColor;
        parts.denialRich=native.attributedText;
        native.textColor=UIColor.clearColor;
    }
    return YES;
}

static void LARestoreLocationExtent(LANativeParts *parts) {
    LAClearLocationDenial(parts);
    UIView *sequence=parts.actions;
    if (parts.textViews && CGAffineTransformEqualToTransform(sequence.transform,parts.stripTransform))
        sequence.transform=CGAffineTransformIdentity;
    for (UIView *v in parts.textViews) {
        if (CGAffineTransformEqualToTransform(v.transform,parts.textTransform)) v.transform=CGAffineTransformIdentity;
    }
    parts.textViews=nil;
    for (UIView *host in parts.hostHeights) {
        CGPoint saved=[parts.hostHeights objectForKey:host].CGPointValue;
        if (fabs(CGRectGetHeight(host.bounds)-saved.y)<.01) LASetHostHeight(host,saved.x);
    }
    parts.hostHeights=nil;
    LARestoreLocationCenter(parts);
}

// Adjust one continuous native coordinate space, not individual action frames.
// The inverse on the text leaves glyphs at their original point size. No
// replacement buttons, identifiers, tap forwarding or action reordering.
static BOOL LAExtendLocationBottom(UIAlertController *alert, LANativeParts *parts,
                                   CGRect *glassFrame, LAActionStrip *strip) {
    UIView *card=parts.decoration, *sequence=parts.actions, *map=parts.mapViewport;
    UIView *parent=card.superview, *owner=sequence.superview;
    UIWindow *window=card.window;
    NSUInteger count=alert.actions.count;
    if (!window || sequence.window!=window || map.window!=window || !owner || !parent ||
        count<2 || count>8 || !LALocationRectUsable(sequence.bounds)) return NO;
    if (!CGAffineTransformIsIdentity(sequence.transform) &&
        (!parts.textViews || !CGAffineTransformEqualToTransform(sequence.transform,parts.stripTransform))) return NO;
    // Measure from the unchanged map and stock backdrop every time; never
    // accumulate height from the previous pass or the transformed action strip.
    CGRect body=*glassFrame;
    CGRect panel=[map convertRect:map.bounds toView:parent];
    CGFloat top=CGRectGetMaxY(panel)-CGRectGetMinY(body);
    CGFloat h=CGRectGetHeight(sequence.bounds);
    if (!LALocationRectUsable(panel) || top<0 || !LAResolveActionStrip(CGRectGetWidth(body),top,h,(unsigned)count,strip)) return NO;
    body.size.height=LAActionStripHeight(CGRectGetHeight(body),*strip);
    if (!LACenterLocationCard(alert.viewIfLoaded,parts,&body)) return NO;
    CGRect projected=[parent convertRect:body toView:window];
    panel=[map convertRect:map.bounds toView:parent];
    if (fabs(CGRectGetMaxY(panel)-CGRectGetMinY(body)-top)>.5) return NO;
    CGRect slots=body;
    slots.origin.y+=LAActionStripTop(*strip);
    slots.size.height=strip->pitch*count;
    CGRect local=[owner convertRect:slots fromView:parent];
    CGFloat sy=CGRectGetHeight(local)/h;
    CGFloat ty=CGRectGetMinY(local)+sequence.layer.anchorPoint.y*CGRectGetHeight(local)-sequence.layer.position.y;
    if (!(sy>.6 && sy<2) || !isfinite(ty) || fabs(ty)>150) return NO;
    NSMutableArray<UIView *> *queue=[NSMutableArray arrayWithObject:sequence];
    NSHashTable<UIView *> *texts=[NSHashTable weakObjectsHashTable];
    for (NSUInteger i=0;i<queue.count;i++) {
        UIView *v=queue[i];
        if ([v isKindOfClass:UILabel.class]) {
            if (!CGAffineTransformIsIdentity(v.transform) &&
                !([parts.textViews containsObject:v] && CGAffineTransformEqualToTransform(v.transform,parts.textTransform))) return NO;
            [texts addObject:v];
        } else {
            if (queue.count+v.subviews.count>192) return NO;
            [queue addObjectsFromArray:v.subviews];
        }
    }
    if (texts.count+1<count) return NO;
    if (!parts.hostHeights) parts.hostHeights=[NSMapTable weakToStrongObjectsMapTable];
    BOOL inside=YES;
    for (UIView *host=owner; host && host!=window; host=host.superview) {
        CGRect boundary=(host==parent || [parent isDescendantOfView:host]) ? body : slots;
        CGFloat needed=CGRectGetMaxY([host convertRect:boundary fromView:parent])-CGRectGetMinY(host.bounds);
        CGFloat current=CGRectGetHeight(host.bounds);
        NSValue *old=[parts.hostHeights objectForKey:host];
        CGFloat original=old && fabs(current-old.CGPointValue.y)<.01 ? old.CGPointValue.x : current;
        if (!isfinite(needed) || needed>current+180) return NO;
        CGFloat target=MAX(original,needed);
        if (fabs(target-current)>.01) {
            if (!inside || !CATransform3DIsAffine(host.layer.transform)) return NO;
            [parts.hostHeights setObject:[NSValue valueWithCGPoint:CGPointMake(original,target)] forKey:host];
            LASetHostHeight(host,target);
        }
        if (host==alert.viewIfLoaded) inside=NO;
    }
    if (!LALocationGlassFits(parent,window,projected)) return NO;
    for (UIView *v in parts.textViews) {
        if (![texts containsObject:v] && CGAffineTransformEqualToTransform(v.transform,parts.textTransform))
            v.transform=CGAffineTransformIdentity;
    }
    parts.textViews=texts;
    parts.stripTransform=CGAffineTransformMake(1,0,0,sy,0,ty);
    parts.textTransform=CGAffineTransformMake(1,0,0,1/sy,0,0);
    if (!CGAffineTransformEqualToTransform(sequence.transform,parts.stripTransform)) sequence.transform=parts.stripTransform;
    for (UIView *v in texts) {
        if (!CGAffineTransformEqualToTransform(v.transform,parts.textTransform)) v.transform=parts.textTransform;
    }
    CGRect actual=[sequence convertRect:sequence.bounds toView:parent];
    CGRect after=[map convertRect:map.bounds toView:parent];
    if (fabs(CGRectGetMinY(actual)-CGRectGetMinY(slots))>.5 ||
        fabs(CGRectGetMaxY(actual)-CGRectGetMaxY(slots))>.5 ||
        fabs(CGRectGetMaxY(after)-CGRectGetMaxY(panel))>.5) return NO;
    *glassFrame=body;
    return YES;
}

static void LAClearNativeActionCapsules(LANativeParts *parts) {
    for (CALayer *pill in parts.actionCapsules) [pill removeFromSuperlayer];
    parts.actionCapsules=nil;
}

static void LAUpdateNativeActionCapsules(UIAlertController *alert, LANativeParts *parts, LAActionStrip strip, BOOL dark) {
    UIView *card=parts.decoration;
    NSUInteger count=alert.actions.count;
    CGRect body=card.bounds;
    // The decoration sits behind native content. Its own layer is above the blur
    // subview, so the sequence's narrower clipping rect never cuts off a pill.
    CALayer *host=card.layer;
    if (parts.actionCapsules.count!=count) {
        LAClearNativeActionCapsules(parts);
        NSMutableArray<CALayer *> *pills=[NSMutableArray arrayWithCapacity:count];
        for (NSUInteger i=0;i<count;i++) [pills addObject:[CALayer layer]];
        parts.actionCapsules=pills;
    }
    UIColor *fill=LAButtonCapsuleFill(dark);
    for (NSUInteger i=0;i<count;i++) {
        CALayer *pill=parts.actionCapsules[i];
        CGRect geometry=CGRectMake(CGRectGetMidX(body)-strip.width/2,LAActionStripY(strip,(unsigned)i),
                                   strip.width,strip.height);
        if (!CGRectEqualToRect(pill.frame,geometry)) pill.frame=geometry;
        if (pill.cornerRadius!=strip.height/2) pill.cornerRadius=strip.height/2;
        if (!pill.backgroundColor || !CGColorEqualToColor(pill.backgroundColor,fill.CGColor)) pill.backgroundColor=fill.CGColor;
        if (pill.superlayer!=host) [host insertSublayer:pill above:parts.glass.layer];
    }
}

// Move glass and native content together only when they share an isolated
// card-sized carrier. Never animate the window, dimmer, or remote map alone.
static void LAPlayNativeLocationEntrance(LANativeParts *parts, LAPresentation *state, LAConfig config) {
    if (!state || state.entryStarted || state.entryClosed || !config.springMotion || UIAccessibilityIsReduceMotionEnabled()) return;
    UIView *group=parts.group;
    UIView *glass=parts.decoration;
    UIWindow *window=group.window;
    CGRect card=LACardRectInWindow(parts.backdrop,window);
    CGRect extended=LACardRectInWindow(glass,window);
    if (!LALocationRectUsable(card) || !LALocationRectUsable(extended)) return;
    UIView *carrier=group;
    if (![glass isDescendantOfView:carrier]) carrier=group.superview;
    if (!carrier || carrier==window || ![glass isDescendantOfView:carrier]) return;
    CGRect rect=LACardRectInWindow(carrier,window);
    if (!LALocationRectUsable(rect) || CGRectGetHeight(rect)>CGRectGetHeight(extended)+16 ||
        CGRectGetWidth(rect)>CGRectGetWidth(card)+64 || fabs(CGRectGetMidX(rect)-CGRectGetMidX(card))>4 ||
        fabs(CGRectGetMinY(rect)-CGRectGetMinY(card))>8) return;
    if (carrier!=group) {
        for (UIView *subview in carrier.subviews) {
            if (subview!=group && subview!=glass && !subview.hidden && subview.alpha>.01) return;
        }
    }
    state.entryStarted=YES;
    parts.entryLayer=carrier.layer;
    LAPlayAlertEntrance(parts.entryLayer,YES);
}

static void LARestoreNativeParts(UIAlertController *alert) {
    LANativeParts *parts=objc_getAssociatedObject(alert,&kNativeParts);
    if (!parts) return;
    objc_setAssociatedObject(alert,&kNativeParts,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    UIView *map=parts.mapViewport;
    if (map && parts.mapRounded) {
        if (map.layer.cornerRadius==parts.appliedMapRadius) map.layer.cornerRadius=parts.originalMapRadius;
        if (parts.originalMapCurve && [map.layer.cornerCurve isEqualToString:kCACornerCurveContinuous])
            map.layer.cornerCurve=parts.originalMapCurve;
        if (map.clipsToBounds) map.clipsToBounds=parts.mapWasClipped;
    }
    [parts.entryLayer removeAnimationForKey:@"la.entry.motion"];
    LARestoreLocationExtent(parts);
    LAClearNativeActionCapsules(parts);
    if (parts.backdrop.hidden) parts.backdrop.hidden=parts.backdropWasHidden;
    [parts.chrome detach];
    [parts.decoration removeFromSuperview];
    [CATransaction commit];
}

static BOOL LAApplyNativeParts(UIAlertController *alert, LAConfig config, UIView *map, const char **failure,
                               const char **backdropClass, const char **layoutReason) {
    LANativeParts *next=LAResolveNativeParts(alert.viewIfLoaded,map!=nil,failure,backdropClass);
    if (map && !next) return NO;
    if (map) {
        if (failure) *failure="location-map-ancestry";
        // The hosted map must occupy its own panel, not the header or actions.
        if (!next.group || map==next.group || map.window!=next.group.window ||
            ![map isDescendantOfView:next.group] || [next.header isDescendantOfView:map] ||
            [next.actions isDescendantOfView:map] || [map isDescendantOfView:next.actions] ||
            [next.backdrop isDescendantOfView:map] || [map isDescendantOfView:next.backdrop]) return NO;
        if (failure) *failure="location-map-geometry";
        CGRect frame=[map convertRect:map.bounds toView:next.group];
        CGRect actions=[next.actions convertRect:next.actions.bounds toView:next.group];
        if (CGRectIsEmpty(actions) || CGRectIsEmpty(frame) || CGRectIsInfinite(frame) ||
            CGRectGetWidth(frame)<120 || CGRectGetHeight(frame)<60 ||
            !CGRectContainsRect(CGRectInset(next.group.bounds,-2,-2),frame) ||
            CGRectGetMaxY(frame)>CGRectGetMinY(actions)+2) return NO;
        next.mapViewport=map;
    }
    LANativeParts *parts=objc_getAssociatedObject(alert,&kNativeParts);
    if (parts && (!next || parts.outer!=next.outer || parts.group!=next.group ||
        parts.header!=next.header || parts.actions!=next.actions || parts.backdrop!=next.backdrop ||
        parts.mapViewport!=next.mapViewport)) {
        LARestoreNativeParts(alert);
        parts=nil;
        LANativeParts *restored=LAResolveNativeParts(alert.viewIfLoaded,map!=nil,failure,backdropClass);
        if (!LASameNativeParts(next,restored)) return NO;
        restored.mapViewport=map;
        next=restored;
    }
    UIView *backdrop=next.backdrop;
    UIView *anchor=backdrop;
    UIView *parent=backdrop.superview;
    CGRect glassFrame=next.backdropFrame;
    LAPresentation *state=objc_getAssociatedObject(alert,&kPresentation);
    BOOL wideGlass=NO;
    if (map) {
        const char *reason=state.locationWidthReason ?: "location-width-late";
        // Do not start a width change after appearance. Existing wide glass
        // tracks later UIKit layout passes independently of bottom expansion.
        if (state && (!state.locationWidthLocked || state.locationUsesWideGlass)) {
            UIView *mount=LALocationGlassMount(alert.viewIfLoaded,next,map,&anchor,&glassFrame,&reason);
            if (mount) {
                parent=mount;
                wideGlass=YES;
            }
        }
        state.locationWidthReason=reason;
        if (layoutReason) *layoutReason=reason;
    }
    if (failure) *failure="location-backdrop-unavailable";
    if (!parent || anchor.superview!=parent || (!parts && backdrop.hidden)) return NO;
    BOOL dark=alert.traitCollection.userInterfaceStyle==UIUserInterfaceStyleDark;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!parts) {
        parts=next;
        parts.backdropWasHidden=backdrop.hidden;
        parts.originalMapRadius=map.layer.cornerRadius;
        parts.originalMapCurve=map.layer.cornerCurve;
        parts.mapWasClipped=map.clipsToBounds;
        parts.decoration=[[UIView alloc] initWithFrame:glassFrame];
        parts.decoration.userInteractionEnabled=NO;
        parts.decoration.accessibilityElementsHidden=YES;
        parts.glass=[[UIVisualEffectView alloc] initWithEffect:nil];
        parts.fill=[LAGlassPlatterFill new];
        parts.glass.clipsToBounds=YES;
        parts.glass.layer.cornerCurve=kCACornerCurveContinuous;
        parts.chrome=[LAGlassPlatterChrome new];
        [parts.decoration addSubview:parts.glass];
        objc_setAssociatedObject(alert,&kNativeParts,parts,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (parts.decoration.superview!=parent || parts.decorationAnchor!=anchor) {
        [parts.chrome detach];
        [parent insertSubview:parts.decoration belowSubview:anchor];
        parts.decorationAnchor=anchor;
    }
    [parts.fill applyToView:parts.glass dark:dark transparency:config.glassTransparency];
    BOOL attached=parts.decoration.superview==parent && parts.decoration.window==backdrop.window;
    LAActionStrip strip={0};
    BOOL extended=attached && map && config.capsuleButtons && LAExtendLocationBottom(alert,parts,&glassFrame,&strip);
    if (extended) {
        if (!CGRectEqualToRect(parts.decoration.frame,glassFrame)) parts.decoration.frame=glassFrame;
        extended=LAUpdateLocationDenial(alert,parts,strip);
    }
    if (!extended && map) {
        LARestoreLocationExtent(parts);
        LAClearNativeActionCapsules(parts);
        CGRect stock=[backdrop convertRect:backdrop.bounds toView:parent];
        glassFrame=CGRectInset(stock,-(CGRectGetWidth(glassFrame)-CGRectGetWidth(stock))/2,0);
    }
    if (!CGRectEqualToRect(parts.decoration.frame,glassFrame)) parts.decoration.frame=glassFrame;
    if (attached && !backdrop.hidden) backdrop.hidden=YES;
    if (attached && wideGlass) state.locationUsesWideGlass=YES;
    if (extended) LAUpdateNativeActionCapsules(alert,parts,strip,dark);
    if (attached && map && config.capsuleButtons && layoutReason)
        *layoutReason=extended ? (parts.denialCaption ? "location-centered-denial" : "location-action-extended")
                               : "location-action-area-pending";
    CGRect body=parts.decoration.bounds;
    if (!CGRectEqualToRect(parts.glass.frame,body)) parts.glass.frame=body;
    CGFloat radius=MIN(config.cornerRadius,MIN(body.size.width,body.size.height)/2.0);
    if (parts.glass.layer.cornerRadius!=radius) parts.glass.layer.cornerRadius=radius;
    [parts.chrome applyToView:parts.decoration body:body radius:radius dark:dark config:config];
    if (attached && map && !parts.mapRounded) {
        CGFloat mapRadius=MIN(16,MIN(map.bounds.size.width,map.bounds.size.height)/2);
        parts.appliedMapRadius=mapRadius;
        parts.mapRounded=YES;
        if (map.layer.cornerRadius!=mapRadius) map.layer.cornerRadius=mapRadius;
        if (![map.layer.cornerCurve isEqualToString:kCACornerCurveContinuous]) map.layer.cornerCurve=kCACornerCurveContinuous;
        if (!map.clipsToBounds) map.clipsToBounds=YES;
    }
    if (attached && map) LAPlayNativeLocationEntrance(parts,state,config);
    [CATransaction commit];
    if (!attached) {
        if (failure) *failure="location-decoration-unattached";
        LARestoreNativeParts(alert);
    }
    return attached;
}

static BOOL LASharingNotification(id item) {
    Class cls=objc_getClass("SBUserNotificationAlert");
    if (!cls || ![item isKindOfClass:cls]) return NO;
    Ivar ivar=class_getInstanceVariable(cls,"_originatingPID");
    const char *type=ivar ? ivar_getTypeEncoding(ivar) : NULL;
    if (!type || strcmp(type,@encode(int))!=0) return NO;
    ptrdiff_t offset=ivar_getOffset(ivar);
    if (offset<0 || (size_t)offset+sizeof(int)>class_getInstanceSize(object_getClass(item))) return NO;
    int pid=0;
    memcpy(&pid,(const char *)(__bridge const void *)item+offset,sizeof(pid));
    if (pid<=0) return NO;
    typedef int (*LAProcName)(int,void *,uint32_t);
    static LAProcName nameForPID;
    static dispatch_once_t once;
    dispatch_once(&once,^{ nameForPID=(LAProcName)dlsym(RTLD_DEFAULT,"proc_name"); });
    char name[256]={0};
    int length=nameForPID ? nameForPID(pid,name,sizeof(name)) : 0;
    return length>0 && strncmp(name,"sharingd",sizeof(name))==0;
}

// Leave security-sensitive, remote and custom content in the system's own UI.
static BOOL LARequiresStockUI(UIAlertController *alert) {
    NSBundle *bundle=NSBundle.mainBundle;
    if ([bundle.bundleIdentifier isEqualToString:@"com.apple.InCallService"] ||
        [NSProcessInfo.processInfo.processName isEqualToString:@"InCallService"]) return YES;
    id item=LAReadObject(alert,"alertItem");
    if (gDesktop && ([alert.viewIfLoaded.window isHidden] || LASharingNotification(item))) return YES;
    id identifier=LAReadObject(item,"extensionIdentifier");
    if ([identifier isKindOfClass:NSString.class] && [identifier length]) return YES;
    for (UIViewController *child in alert.childViewControllers) {
        if ([NSStringFromClass(child.class) hasPrefix:@"_SBSUICFUserNotificationContent"]) return YES;
    }
    return NO;
}

// Recognize the native location prompt by its notification extension, never
// by displayed text. This is only for visual decoration, not authorization.
static BOOL LAIsLocationPrompt(UIAlertController *alert) {
    if (!gDesktop) return NO;
    Class controllerClass=objc_getClass("_SBAlertController");
    Class itemClass=objc_getClass("SBUserNotificationAlert");
    if (!controllerClass || !itemClass || ![alert isKindOfClass:controllerClass]) return NO;
    id item=LAReadObject(alert,"alertItem");
    if (![item isKindOfClass:itemClass]) return NO;
    id extension=LAReadObject(item,"extensionIdentifier");
    return [extension isKindOfClass:NSString.class] &&
        [extension isEqualToString:@"com.apple.corelocation.CoreLocationVanillaWhenInUseAuthPromptPlugin"];
}

// Look only inside the alert's existing child-controller hierarchy. Clip the
// single native map host in place; never move it or add a touchable view.
static UIView *LANativeLocationViewport(UIAlertController *alert, const char **failure) {
    if (failure) *failure="location-host-not-ready";
    if (alert.preferredStyle!=UIAlertControllerStyleAlert || alert.textFields.count || alert.actions.count<2) return nil;
    UIView *root=alert.viewIfLoaded;
    Class hostClass=objc_getClass("_SBSUICFUserNotificationContentHostViewController");
    if (!root.window || root.window.isHidden) return nil;
    if (!hostClass) {
        if (failure) *failure="location-host-class-unavailable";
        return nil;
    }
    id item=LAReadObject(alert,"alertItem");
    if (!item || LASharingNotification(item)) return nil;
    if (failure) *failure="location-host-unmatched";
    NSMutableArray<UIViewController *> *queue=[NSMutableArray arrayWithObject:alert];
    UIView *match=nil;
    for (NSUInteger i=0;i<queue.count;i++) {
        UIViewController *controller=queue[i];
        if ([controller isKindOfClass:hostClass]) {
            UIView *view=controller.viewIfLoaded;
            if (view && LAReadObject(controller,"userNotification")==item && !view.hidden && view!=root &&
                view.window==root.window && [view isDescendantOfView:root]) {
                if (match) {
                    if (failure) *failure="location-host-ambiguous";
                    return nil;
                }
                match=view;
            }
            continue;
        }
        if (queue.count+controller.childViewControllers.count>32) return nil;
        [queue addObjectsFromArray:controller.childViewControllers];
    }
    return match;
}

static const char *LACommonBlockReason(UIAlertController *alert, LAConfig config) {
    if (!config.enabled) return "disabled";
    if (UIAccessibilityIsVoiceOverRunning() || UIAccessibilityIsReduceTransparencyEnabled() ||
        UIContentSizeCategoryIsAccessibilityCategory(alert.traitCollection.preferredContentSizeCategory)) return "accessibility";
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion>25) return "os-version";
    // This system dialog may use native glass only; it must never enter the overlay.
    if (LAIsLocationPrompt(alert)) return "location-native";
    if (LARequiresStockUI(alert)) return "stock-only";
    // Do not replace a single-button dialog with only its button if we cannot
    // read its content. Native UIKit can still display hosted or rich content.
    if (alert.preferredStyle==UIAlertControllerStyleAlert && alert.actions.count==1 && !alert.textFields.count &&
        !alert.title.length && !alert.message.length && !LAAttributedContent(alert,YES).length &&
        !LAAttributedContent(alert,NO).length) return "unreadable-content";
    for (UIAlertAction *action in alert.actions) {
        if (LAReadObject(action,"_contentViewController")) return "custom-action";
    }
    return NULL;
}

// A non-null result explains why the custom layout is not used. No alert text,
// arguments, app identifiers or action labels are included in diagnostics.
static const char *LAOverlayBlockReason(UIAlertController *alert, LAConfig config) {
    if (!config.capsuleButtons) return "native-buttons";
    if (alert.preferredStyle!=UIAlertControllerStyleAlert && alert.preferredStyle!=UIAlertControllerStyleActionSheet) return "style";
    if (alert.preferredStyle==UIAlertControllerStyleActionSheet && alert.traitCollection.userInterfaceIdiom==UIUserInterfaceIdiomPad) return "popover";
    if (!alert.actions.count) return "no-actions";
    for (UIAlertAction *action in alert.actions) {
        if (!action.title.length) return "untitled-action";
        if (!LAStateForAction(action)) return "action-not-captured";
    }
    return NULL;
}

static os_log_t LADesktopLogger(void) {
    static os_log_t log;
    static dispatch_once_t once;
    dispatch_once(&once,^{ log=os_log_create("com.ning.liquidalert","desktop-route"); });
    return log;
}

// Keep only synthetic routing data, never prompt contents or location. Disk
// writes run on a separate serial queue and coalesce layout bursts.
static void LARecordDesktopRoute(NSString *line) {
    if (!line.length || [line lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>=256) return;
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once,^{ queue=dispatch_queue_create("com.ning.liquidalert.desktop-diagnostics",DISPATCH_QUEUE_SERIAL); });
    dispatch_async(queue,^{
        static NSMutableArray<NSString *> *recent;
        static BOOL flushPending;
        if (!recent) recent=[NSMutableArray new];
        if (recent.count>=24) [recent removeObjectAtIndex:0];
        [recent addObject:line];
        if (flushPending) return;
        flushPending=YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25*NSEC_PER_SEC)),queue,^{
            flushPending=NO;
            if (!LAGetConfig().desktopDiagnostics) { [recent removeAllObjects]; return; }
            NSString *report=[recent componentsJoinedByString:@"\n"];
            [report writeToFile:LA_DESKTOP_DIAGNOSTICS_PATH atomically:YES encoding:NSUTF8StringEncoding error:nil];
        });
    });
}

static void LATraceRoute(LAPresentation *state, UIAlertController *alert, LAConfig config,
                         const char *route, const char *reason, const char *backdropClass) {
    if (!gDesktop || !config.desktopDiagnostics || !state) return;
    if (state.lastRoute && state.lastReason && strcmp(state.lastRoute,route)==0 && strcmp(state.lastReason,reason)==0 &&
        state.lastBackdropClass==backdropClass) return;
    static unsigned long serial;
    if (!state.traceID) state.traceID=++serial;
    state.lastRoute=route;
    state.lastReason=reason;
    state.lastBackdropClass=backdropClass;
    if (backdropClass) {
        os_log_with_type(LADesktopLogger(),OS_LOG_TYPE_DEFAULT,
            "id=%lu class=%{public}s style=%ld route=%{public}s reason=%{public}s backdrop=%{public}s",
            state.traceID,object_getClassName(alert),(long)alert.preferredStyle,route,reason,backdropClass);
    } else {
        os_log_with_type(LADesktopLogger(),OS_LOG_TYPE_DEFAULT,
            "id=%lu class=%{public}s style=%ld route=%{public}s reason=%{public}s",
            state.traceID,object_getClassName(alert),(long)alert.preferredStyle,route,reason);
    }
    LARecordDesktopRoute([NSString stringWithFormat:@"id=%lu class=%s style=%ld route=%s reason=%s%s%.*s",
        state.traceID,object_getClassName(alert),(long)alert.preferredStyle,route,reason,
        backdropClass ? " backdrop=" : "",64,backdropClass ?: ""]);
}

static void LAShowNative(UIAlertController *alert) {
    LAPane *pane=objc_getAssociatedObject(alert,&kPane);
    if (!pane) return;
    [pane.card.layer removeAnimationForKey:@"la.entry.fade"];
    [pane.card.layer removeAnimationForKey:@"la.entry.motion"];
    [pane restoreInputs];
    for (LAButton *button in pane.buttons) {
        LAActionState *state=LAStateForAction(button.nativeAction);
        if (state.button==button) state.button=nil;
    }
    [NSLayoutConstraint deactivateConstraints:pane.hostConstraints ?: @[]];
    [pane removeFromSuperview];
    UIView *root=pane.nativeRoot;
    if (pane.suppressed) {
        root.hidden=pane.rootHidden;
        root.alpha=pane.rootAlpha;
    }
    objc_setAssociatedObject(alert,&kPane,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void LAUseNativeRoute(UIAlertController *alert, LAPresentation *state, LAConfig config,
                             BOOL permitted, const char *reason, const char *backdropClass) {
    LAShowNative(alert);
    BOOL canDecorate=permitted && alert.preferredStyle==UIAlertControllerStyleAlert && alert.actions.count;
    if (canDecorate && LAApplyNativeParts(alert,config,nil,NULL,NULL,NULL)) {
        LAUpdateNativeCard(alert,config,NO);
        LATraceRoute(state,alert,config,"native-glass",reason,backdropClass);
        return;
    }
    LARestoreNativeParts(alert);
    // Keep the older, in-place material fallback for the explicit App setting.
    LAUpdateNativeCard(alert,config,canDecorate && !gDesktop && !config.capsuleButtons);
    BOOL materialOnly=objc_getAssociatedObject(alert,&kNativeStyle)!=nil;
    LATraceRoute(state,alert,config,materialOnly ? "material-only" : "stock",reason,backdropClass);
}

static LAPane *LAApplyPresentation(UIAlertController *alert, BOOL rebuild) {
    LAPresentation *state=objc_getAssociatedObject(alert,&kPresentation);
    if (!state.active || state.closing || state.updating || alert.isBeingDismissed) return nil;
    LAPane *shown=objc_getAssociatedObject(alert,&kPane);
    if (shown.closing) return nil;
    state.updating=YES;
    @try {
        LAConfig config=LAGetConfig();
        const char *excluded=LACommonBlockReason(alert,config);
        if (excluded) {
            const char *backdropClass=NULL;
            if (strcmp(excluded,"location-native")==0) {
                LAShowNative(alert);
                const char *failure="location-host-unmatched";
                const char *layoutReason="location-width-late";
                UIView *map=LANativeLocationViewport(alert,&failure);
                if (map && LAApplyNativeParts(alert,config,map,&failure,config.desktopDiagnostics ? &backdropClass : NULL,&layoutReason)) {
                    LAUpdateNativeCard(alert,config,NO);
                    LATraceRoute(state,alert,config,"native-glass",layoutReason,backdropClass);
                    return nil;
                }
                excluded=failure;
            }
            LAUseNativeRoute(alert,state,config,NO,excluded,backdropClass);
            return nil;
        }
        const char *blocked=LAOverlayBlockReason(alert,config);
        if (blocked) {
            LAUseNativeRoute(alert,state,config,YES,blocked,NULL);
            return nil;
        }
        UIView *root=alert.viewIfLoaded;
        UIView *host=alert.presentationController.containerView ?: root.superview;
        if (!root || !host || root==host || [host isKindOfClass:UIWindow.class] || !host.window || CGRectIsEmpty(host.bounds) ||
            [host isDescendantOfView:root] || (root.superview && ![root isDescendantOfView:host])) {
            LAUseNativeRoute(alert,state,config,YES,"host-unavailable",NULL);
            return nil;
        }
        LAPane *pane=objc_getAssociatedObject(alert,&kPane);
        if (pane && pane.nativeRoot!=root) { LAShowNative(alert); pane=nil; }
        NSArray<LAFieldPlacement *> *inputs=nil;
        if (!pane || rebuild || pane.inputs.count!=alert.textFields.count) {
            NSMutableSet<UITextField *> *placed=[NSMutableSet new];
            for (LAFieldPlacement *saved in pane.inputs) [placed addObject:saved.field];
            inputs=LAInputPlacements(alert,root,placed);
            if (!inputs) { LAUseNativeRoute(alert,state,config,YES,"input-hierarchy",NULL); return nil; }
        }
        LARestoreNativeParts(alert);
        LAUpdateNativeCard(alert,config,NO);
        if (!pane) {
            pane=[[LAPane alloc] initWithAlert:alert config:config frame:host.bounds];
            pane.nativeRoot=root;
            pane.rootHidden=root.hidden;
            pane.rootAlpha=root.alpha;
            pane.glass=[[LiquidAlertGlassView alloc] initWithFrame:CGRectZero config:config];
            [pane.card insertSubview:pane.glass atIndex:0];
            pane.translatesAutoresizingMaskIntoConstraints=NO;
            objc_setAssociatedObject(alert,&kPane,pane,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } else if (rebuild) {
            pane.config=config;
            [pane.glass updateAppearance:config];
            [pane rebuildContent];
        }
        BOOL moved=pane.superview!=host;
        if (moved) {
            [NSLayoutConstraint deactivateConstraints:pane.hostConstraints ?: @[]];
            [pane removeFromSuperview];
            [host addSubview:pane];
            pane.hostConstraints=@[[pane.topAnchor constraintEqualToAnchor:host.topAnchor],
                [pane.leadingAnchor constraintEqualToAnchor:host.leadingAnchor],
                [pane.trailingAnchor constraintEqualToAnchor:host.trailingAnchor],
                [pane.bottomAnchor constraintEqualToAnchor:host.bottomAnchor]];
            [NSLayoutConstraint activateConstraints:pane.hostConstraints];
        }
        if (pane.superview!=host || pane.window!=host.window) {
            LAUseNativeRoute(alert,state,config,YES,"host-changed",NULL);
            return nil;
        }
        [pane mountInputs:inputs];
        // Only suppress after the sibling overlay has a valid window and layout.
        if (moved) {
            [pane setNeedsLayout];
            [pane layoutIfNeeded];
            if (CGRectIsEmpty(pane.card.bounds)) { LAUseNativeRoute(alert,state,config,YES,"empty-layout",NULL); return nil; }
        }
        if (objc_getAssociatedObject(alert,&kPresentation)!=state || state.closing || alert.isBeingDismissed) return nil;
        if (root.alpha!=0) root.alpha=0;
        if (!root.hidden) root.hidden=YES;
        pane.suppressed=YES;
        if (host.subviews.lastObject!=pane) [host bringSubviewToFront:pane];
        if (moved || rebuild || inputs.count) [pane setNeedsLayout];
        if (!state.entryStarted && !state.entryClosed && config.springMotion) {
            state.entryStarted=YES;
            LAPlayAlertEntrance(pane.card.layer,NO);
        }
        LATraceRoute(state,alert,config,"overlay",pane.homeRemovalOrder ? "home-removal-order" : "mounted",NULL);
        return pane;
    } @finally { state.updating=NO; }
}

static void LAQueueRefresh(UIAlertController *alert) {
    if (!NSThread.isMainThread) return;
    LAPresentation *state=objc_getAssociatedObject(alert,&kPresentation);
    if (!state.active || state.queued || state.closing || state.updating) return;
    state.queued=YES;
    __weak UIAlertController *weakAlert=alert;
    dispatch_async(dispatch_get_main_queue(),^{
        UIAlertController *current=weakAlert;
        state.queued=NO;
        if (!current || objc_getAssociatedObject(current,&kPresentation)!=state || !state.active || state.closing) return;
        LAApplyPresentation(current,YES);
    });
}

static LAPresentation *LAEnsurePresentation(UIAlertController *alert) {
    LAPresentation *state=objc_getAssociatedObject(alert,&kPresentation);
    if (!state) {
        state=[LAPresentation new];
        objc_setAssociatedObject(alert,&kPresentation,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

static void LADidLoad(UIAlertController *alert, SEL sel) {
    ((void(*)(id,SEL))gDidLoad)(alert,sel);
    if (!NSThread.isMainThread) return;
    LAPresentation *state=LAEnsurePresentation(alert);
    // A controller can load its view long before it is presented.
    if (!state.active && !state.closing && alert.isBeingPresented) state.active=YES;
    if (state.active) LAApplyPresentation(alert,NO);
}

static void LAWillAppear(UIAlertController *alert, SEL sel, BOOL animated) {
    BOOL main=NSThread.isMainThread;
    LAPresentation *state=main ? LAEnsurePresentation(alert) : nil;
    if (state && LAIsLocationPrompt(alert)) {
        state.active=YES;
        state.closing=NO;
    }
    ((void(*)(id,SEL,BOOL))gWillAppear)(alert,sel,animated);
    if (!state) return;
    state.active=YES;
    state.closing=NO;
    LAPane *pane=objc_getAssociatedObject(alert,&kPane);
    pane.alpha=1;
    pane.closing=NO;
    LAApplyPresentation(alert,YES);
}

static void LADidAppear(UIAlertController *alert, SEL sel, BOOL animated) {
    ((void(*)(id,SEL,BOOL))gDidAppear)(alert,sel,animated);
    if (!NSThread.isMainThread) return;
    LAPresentation *state=LAEnsurePresentation(alert);
    state.locationWidthLocked=YES;
    if (!state.closing && alert.viewIfLoaded.window) state.active=YES;
    LAPane *pane=LAApplyPresentation(alert,YES);
    state.entryClosed=YES;
    UITextField *first=alert.textFields.firstObject;
    if (pane.window && first && !first.isFirstResponder && [first isDescendantOfView:pane]) [first becomeFirstResponder];
}

static void LADidLayout(UIAlertController *alert, SEL sel) {
    ((void(*)(id,SEL))gDidLayout)(alert,sel);
    if (!NSThread.isMainThread) return;
    LAPresentation *state=objc_getAssociatedObject(alert,&kPresentation);
    if (state.active && !state.closing) LAApplyPresentation(alert,NO);
}

static void LAWillDisappear(UIAlertController *alert, SEL sel, BOOL animated) {
    LAPresentation *state=NSThread.isMainThread ? objc_getAssociatedObject(alert,&kPresentation) : nil;
    LAPane *pane=state ? objc_getAssociatedObject(alert,&kPane) : nil;
    state.closing=YES;
    pane.closing=YES;
    if (pane && animated) {
        [pane.card.layer removeAnimationForKey:@"la.entry.fade"];
        [pane.card.layer removeAnimationForKey:@"la.entry.motion"];
        LAConfig config=LAGetConfig();
        BOOL reduced=UIAccessibilityIsReduceMotionEnabled();
        BOOL scaleExit=config.springMotion && !pane.actionSheet && !reduced;
        CGAffineTransform exitTransform=scaleExit ? CGAffineTransformMakeScale(.95,.95) : CGAffineTransformIdentity;
        [UIView animateWithDuration:reduced ? .12 : .16 delay:0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseInOut
                         animations:^{
            [pane.glass fadeOutEffect];
            pane.alpha=0;
            if (scaleExit) pane.card.transform=exitTransform;
        } completion:nil];
        id<UIViewControllerTransitionCoordinator> coordinator=alert.transitionCoordinator;
        if (coordinator) {
            [coordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> ctx) {
                if (ctx.isCancelled && objc_getAssociatedObject(alert,&kPresentation)==state) {
                    state.closing=NO;
                    pane.closing=NO;
                    pane.alpha=1;
                    pane.card.transform=CGAffineTransformIdentity;
                    [pane.glass restoreEffect];
                    LAQueueRefresh(alert);
                }
            }];
        }
    }
    ((void(*)(id,SEL,BOOL))gWillDisappear)(alert,sel,animated);
}

static void LADidDisappear(UIAlertController *alert, SEL sel, BOOL animated) {
    LAPresentation *state=NSThread.isMainThread ? objc_getAssociatedObject(alert,&kPresentation) : nil;
    ((void(*)(id,SEL,BOOL))gDidDisappear)(alert,sel,animated);
    if (!state || objc_getAssociatedObject(alert,&kPresentation)!=state) return;
    state.closing=YES;
    state.active=NO;
    LARestoreNativeParts(alert);
    LAUpdateNativeCard(alert,(LAConfig){0},NO);
    LAShowNative(alert);
    if (state.traceID) LATraceRoute(state,alert,LAGetConfig(),"restored","did-disappear",NULL);
    objc_setAssociatedObject(alert,&kPresentation,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void LAContentChanged(UIAlertController *alert, SEL sel, id value) {
    IMP original=gSetTitle;
    if (sel==@selector(setMessage:)) original=gSetMessage;
    else if (sel==@selector(setPreferredAction:)) original=gSetPreferred;
    else if (sel==sel_registerName("setAttributedTitle:")) original=gSetAttributedTitle;
    else if (sel==sel_registerName("setAttributedMessage:")) original=gSetAttributedMessage;
    else if (sel==sel_registerName("_setAttributedTitle:")) original=gSetPrivateAttributedTitle;
    else if (sel==sel_registerName("_setAttributedMessage:")) original=gSetPrivateAttributedMessage;
    else if (sel==@selector(addAction:)) original=gAddAction;
    else if (sel==@selector(preferredContentSizeDidChangeForChildContentContainer:)) original=gContentSizeChanged;
    else if (sel==@selector(traitCollectionDidChange:)) original=gTraitsChanged;
    ((void(*)(id,SEL,id))original)(alert,sel,value);
    if (sel==@selector(traitCollectionDidChange:)) {
        LAPresentation *state=objc_getAssociatedObject(alert,&kPresentation);
        if (state.active && !state.closing && !state.updating) {
            LAApplyPresentation(alert,YES);
            return;
        }
    }
    LAQueueRefresh(alert);
}

static void LAAddTextField(UIAlertController *alert, SEL sel, void (^configure)(UITextField *)) {
    ((void(*)(id,SEL,void (^)(UITextField *)))gAddField)(alert,sel,configure);
    LAQueueRefresh(alert);
}

static UIAlertAction *LAMakeAction(id cls, SEL sel, NSString *title, UIAlertActionStyle style, LAActionHandler handler) {
    UIAlertAction *action=((UIAlertAction *(*)(id,SEL,NSString *,UIAlertActionStyle,LAActionHandler))gActionFactory)(cls,sel,title,style,handler);
    if (action) {
        LAActionState *state=[LAActionState new];
        state.handler=handler;
        objc_setAssociatedObject(action,&kAction,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return action;
}

static void LASetActionEnabled(UIAlertAction *action, SEL sel, BOOL enabled) {
    ((void(*)(id,SEL,BOOL))gSetEnabled)(action,sel,enabled);
    if (!NSThread.isMainThread) return;
    LAButton *button=LAStateForAction(action).button;
    if (button && button.acceptsUpdates) [button syncEnabled:action.enabled];
}

typedef struct { Class cls; SEL sel; IMP imp; IMP *original; const char *types; } LAHook;

__attribute__((constructor)) static void LiquidAlertInit(void) {
    @autoreleasepool {
        const char *process=getprogname();
        if (!process) return;
        NSBundle *bundle=NSBundle.mainBundle;
        gDesktop=strcmp(process,"SpringBoard")==0;
        if (gDesktop!=[bundle.bundleIdentifier isEqualToString:@"com.apple.springboard"] ||
            ![bundle.bundlePath.pathExtension isEqualToString:@"app"]) return;
        static dispatch_once_t once;
        dispatch_once(&once,^{
            Class alert=objc_getClass("UIAlertController"), action=objc_getClass("UIAlertAction");
            if (!alert || !action) return;
            LAHook hooks[]={
                {object_getClass(action),@selector(actionWithTitle:style:handler:),(IMP)LAMakeAction,&gActionFactory,NULL},
                {action,@selector(setEnabled:),(IMP)LASetActionEnabled,&gSetEnabled,NULL},
                {alert,@selector(viewDidLoad),(IMP)LADidLoad,&gDidLoad,NULL},
                {alert,@selector(viewWillAppear:),(IMP)LAWillAppear,&gWillAppear,NULL},
                {alert,@selector(viewDidAppear:),(IMP)LADidAppear,&gDidAppear,NULL},
                {alert,@selector(viewDidLayoutSubviews),(IMP)LADidLayout,&gDidLayout,NULL},
                {alert,@selector(preferredContentSizeDidChangeForChildContentContainer:),(IMP)LAContentChanged,&gContentSizeChanged,NULL},
                {alert,@selector(traitCollectionDidChange:),(IMP)LAContentChanged,&gTraitsChanged,NULL},
                {alert,@selector(viewWillDisappear:),(IMP)LAWillDisappear,&gWillDisappear,NULL},
                {alert,@selector(viewDidDisappear:),(IMP)LADidDisappear,&gDidDisappear,NULL},
                {alert,@selector(addAction:),(IMP)LAContentChanged,&gAddAction,NULL},
                {alert,@selector(addTextFieldWithConfigurationHandler:),(IMP)LAAddTextField,&gAddField,NULL},
                {alert,@selector(setTitle:),(IMP)LAContentChanged,&gSetTitle,NULL},
                {alert,@selector(setMessage:),(IMP)LAContentChanged,&gSetMessage,NULL},
                {alert,@selector(setPreferredAction:),(IMP)LAContentChanged,&gSetPreferred,NULL},
            };
            for (NSUInteger i=0;i<sizeof(hooks)/sizeof(*hooks);i++) {
                LAHook *hook=&hooks[i];
                Method method=class_getInstanceMethod(hook->cls,hook->sel);
                if (!method) return;
                IMP original=method_getImplementation(method);
                if (!original || original==hook->imp) return;
                *hook->original=original;
                hook->types=method_getTypeEncoding(method);
            }
            for (NSUInteger i=0;i<sizeof(hooks)/sizeof(*hooks);i++) {
                LAHook *hook=&hooks[i];
                class_replaceMethod(hook->cls,hook->sel,hook->imp,hook->types);
            }
            // The rich-text setters are private and optional; absence must not
            // prevent the public layout hooks from being installed.
            const struct { const char *name; IMP *saved; } richHooks[]={
                {"_setAttributedTitle:",&gSetPrivateAttributedTitle}, {"_setAttributedMessage:",&gSetPrivateAttributedMessage},
                {"setAttributedTitle:",&gSetAttributedTitle}, {"setAttributedMessage:",&gSetAttributedMessage}
            };
            for (NSUInteger i=0;i<sizeof(richHooks)/sizeof(*richHooks);i++) {
                SEL sel=sel_registerName(richHooks[i].name);
                Method m=class_getInstanceMethod(alert,sel);
                if (!m || method_getNumberOfArguments(m)!=3) continue;
                char ret[16]={0}, arg[16]={0};
                method_getReturnType(m,ret,sizeof(ret));
                method_getArgumentType(m,2,arg,sizeof(arg));
                if (ret[0]!='v' || arg[0]!='@') continue;
                IMP imp=method_getImplementation(m);
                if (!imp || imp==(IMP)LAContentChanged) continue;
                *richHooks[i].saved=imp;
                class_replaceMethod(alert,sel,(IMP)LAContentChanged,method_getTypeEncoding(m));
            }
            if (gDesktop && LAGetConfig().desktopDiagnostics) {
                os_log_with_type(LADesktopLogger(),OS_LOG_TYPE_DEFAULT,"hooks-ready");
                LARecordDesktopRoute(@"hooks-ready");
            }
        });
    }
}
