"""Execute the actual direct-replacement core with minimal UIKit doubles on macOS.
No device attach, injection, project build or GPU rendering. --emit-fixture PATH
emits the same deterministic fixture for syntax-only checks on Linux.
"""
from pathlib import Path
import argparse, subprocess, sys, tempfile, unittest
P=Path(__file__).resolve().parents[1]
S=P/'src/GFFolder.mm'
PREFIX=r'''#define GF_FRONTEND_TEST 1
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <notify.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <unistd.h>
#include "GFFolderIPC.h"
#include "GFFolderSlots.h"
typedef NS_ENUM(NSInteger, UIUserInterfaceStyle) { UIUserInterfaceStyleLight=1, UIUserInterfaceStyleDark=2 };
@interface UITraitCollection:NSObject
@property UIUserInterfaceStyle userInterfaceStyle;
@end
@implementation UITraitCollection
@end
@interface UIScreen:NSObject
@property CGFloat scale;
@end
@implementation UIScreen
@end
@class UIWindow;
@interface UIView:NSObject
@property(strong) CALayer *layer;
@property CGRect bounds;
@property(weak) UIView *superview;
@property(strong) NSArray<UIView *> *subviews;
@property(weak) UIWindow *window;
@property(strong) UITraitCollection *traitCollection;
@property BOOL clipsToBounds;
+ (Class)layerClass;
- (CGRect)convertRect:(CGRect)rect toView:(UIView *)view;
@end
@implementation UIView
+ (Class)layerClass { return CALayer.class; }
- (instancetype)init { if ((self=[super init])) { _layer=[[[self class] layerClass] layer]; _subviews=@[];
 _traitCollection=[UITraitCollection new]; _traitCollection.userInterfaceStyle=UIUserInterfaceStyleLight; } return self; }
- (CGRect)convertRect:(CGRect)rect toView:(UIView *)view { (void)view; return rect; }
@end
@interface UIWindow:UIView
@property(strong) UIScreen *screen;
@end
@implementation UIWindow
@end
@interface GFTestMaterial:UIView
@end
@implementation GFTestMaterial
@end
@interface GFTestSmallFolder:UIView
@property(nonatomic,strong) UIView *backgroundView;
@property double continuousCornerRadius;
@end
@implementation GFTestSmallFolder
- (void)setBackgroundView:(UIView *)bg {
    _backgroundView = bg;
    if (bg) { bg.superview = self; self.subviews = @[bg]; }
    else { self.subviews = @[]; }
}
@end
@interface GFTestAdditionalItemsIndicator:GFTestSmallFolder
@end
@implementation GFTestAdditionalItemsIndicator
@end
@interface GFTestLibrary:UIView
- (void)_updateVisualStyling;
@end
@implementation GFTestLibrary
- (void)_updateVisualStyling {
    CGColorSpaceRef sp = CGColorSpaceCreateDeviceRGB();
    const CGFloat c[] = {0.725,0.725,0.725,0.5};
    CGColorRef col = CGColorCreate(sp,c);
    self.layer.backgroundColor = col;
    CGColorRelease(col); CGColorSpaceRelease(sp);
    self.layer.compositingFilter = @"vibrantColorMatrix";
}
@end
@interface GFTestFilter:NSObject
@property(copy) NSString *type;
@property double inputRadius;
+ (instancetype)filterWithType:(NSString *)name;
@end
@implementation GFTestFilter
+ (instancetype)filterWithType:(NSString *)name { GFTestFilter *f=[self new]; f.type=name; return f; }
@end
// Real CALayer geometry/masks/animations, only private filter/config properties are doubled.
@interface GFTestBackdropLayer:CALayer
@property(copy) NSArray *testFilters;
@property NSUInteger filterWrites;
@property BOOL enabled;
@property double scale;
@property BOOL ignoresScreenClip;
@property double marginWidth;
@property double zoom;
@property BOOL allowsInPlaceFiltering;
@property BOOL reducesCaptureBitDepth;
@property BOOL zoomEnabled;
@property(copy) NSString *groupName;
@property(copy) NSString *groupNamespace;
@property BOOL usesGlobalGroupNamespace;
@property BOOL layerUsesCoreImageFilters;
@property BOOL windowServerAware;
@end
@implementation GFTestBackdropLayer
- (NSArray *)filters { return _testFilters; }
- (void)setFilters:(NSArray *)filters { ++_filterWrites; _testFilters=[filters copy]; }
@end
static uint64_t gPacked[1024]={};
static uint32_t gNextToken=0;
static uint32_t GFRegister(const char *,int *token) { *token=(int)++gNextToken; return NOTIFY_STATUS_OK; }
static uint32_t GFSet(int token,uint64_t value) { gPacked[token]=value; return NOTIFY_STATUS_OK; }
static uint32_t GFGet(int token,uint64_t *value) { *value=token==1?GF_FOLDER_READY_IDENTITY_HOOKED:gPacked[token]; return NOTIFY_STATUS_OK; }
static uint32_t GFCheck(int,int *changed) { *changed=1; return NOTIFY_STATUS_OK; }
static uint32_t GFPost(const char *) { return NOTIFY_STATUS_OK; }
static uint32_t GFCancel(int) { return NOTIFY_STATUS_OK; }
#define notify_register_check GFRegister
#define notify_set_state GFSet
#define notify_get_state GFGet
#define notify_check GFCheck
#define notify_post GFPost
#define notify_cancel GFCancel
'''

def fixture_source():
    source=S.read_text()
    # Mechanical host adaptation only: exclude UIKit imports, app constructor and
    # lifecycle IMP installers. Core functions/classes below are copied verbatim.
    core=source[source.index('static bool GFUsedSlots'):source.index('// Each class gets an owned method entry')]
    core=core.replace('@"CABackdropLayer"','@"GFTestBackdropLayer"').replace('@"CAFilter"','@"GFTestFilter"').replace('@"MTMaterialView"','@"GFTestMaterial"')
    core=core.replace('@"SBHLibraryCategoryPodBackgroundView"','@"GFTestLibrary"')
    core=core.replace('@"SBFolderIconImageView"','@"GFTestSmallFolder"')
    core=core.replace('@"SBHLibraryAdditionalItemsIndicatorIconImageView"','@"GFTestAdditionalItemsIndicator"')
    return PREFIX+core+CASES

CASES=r'''
static unsigned assertions=0;
#define CHECK(x) do { ++assertions; if (!(x)) { fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x); exit(1); } } while(0)
static NSString *Type(CALayer *layer) { return [(GFTestFilter *)layer.filters.firstObject type]; }
int main(void) { @autoreleasepool {
    GFPreferencesLoaded=YES; GFEnabledCache=YES;
    // Consume readiness token before geometry producer registrations.
    CHECK(GFReadyState()==GF_FOLDER_READY_IDENTITY_HOOKED);
    GFInstallLayerHook(); GFInstallLayerHook();
    GFInstallLibraryLayerClass(); GFInstallLibraryLayerClass();
    GFInstallLibraryStylingHook(); GFInstallLibraryStylingHook();
    CHECK([GFTestLibrary layerClass] == GFTestBackdropLayer.class);
    CHECK([UIView layerClass] == CALayer.class);
    UIWindow *window=[UIWindow new]; window.screen=[UIScreen new]; window.screen.scale=3;
    UIView *owner=[UIView new]; owner.window=window;
    owner.layer.shadowOpacity=0.33f; owner.layer.shadowRadius=4;
    owner.layer.shadowOffset=CGSizeMake(1,2);
    CGPathRef originalShadow=CGPathCreateWithRect(CGRectMake(1,2,3,4),NULL);
    owner.layer.shadowPath=originalShadow; CGPathRelease(originalShadow);
    CGPathRef savedShadow=owner.layer.shadowPath;
    GFTestMaterial *material=[GFTestMaterial new]; material.superview=owner;
    material.bounds=CGRectMake(0,0,80,80); material.layer.cornerRadius=18;
    owner.subviews=@[material];
    GFTestBackdropLayer *layer=[GFTestBackdropLayer layer];
    layer.bounds=material.bounds; layer.cornerRadius=18; layer.enabled=YES; layer.scale=0.25;
    layer.groupName=@"system-group"; layer.groupNamespace=@"system-ns";
    layer.layerUsesCoreImageFilters=YES; layer.windowServerAware=YES;
    GFTestFilter *stock=[GFTestFilter filterWithType:@"stock"];
    layer.filters=@[stock];
    CALayer *mask=[CALayer layer]; mask.bounds=layer.bounds; layer.mask=mask;
    layer.position=CGPointMake(40,40); layer.opacity=0.7;
    CATransform3D transform=CATransform3DMakeScale(0.8,0.9,1); layer.transform=transform;
    material.layer.sublayers=@[layer];
    CAAnimationGroup *animation=[CAAnimationGroup animation]; animation.duration=10;
    [layer addAnimation:animation forKey:@"native-transition"];
    NSArray *keys=layer.animationKeys; CGPoint position=layer.position;
    GFRefresh(owner);
    GFFolderBinding *binding=objc_getAssociatedObject(owner,&GFBindingKey);
    CHECK(binding.active); CHECK(binding.backdrop==layer); CHECK(owner.subviews.count==1);
    CHECK([Type(layer) hasPrefix:@GF_FOLDER_FILTER_PREFIX]);
    CHECK(layer.mask==mask); CHECK(CGPointEqualToPoint(layer.position,position));
    CHECK(CATransform3DEqualToTransform(layer.transform,transform)); CHECK(fabs(layer.opacity-0.7)<0.001);
    CHECK([layer.animationKeys isEqual:keys]); CHECK(layer.scale==1); CHECK(layer.enabled);
    CHECK([layer.groupName containsString:@"slot"]);
    NSString *name=binding.filterName; uint32_t slot=binding.slot;
    GFTestFilter *updated=[GFTestFilter filterWithType:@"new-system-recipe"];
    NSUInteger writes=layer.filterWrites;
    layer.filters=@[updated];
    CHECK(layer.filterWrites==writes); // no stock/empty frame was submitted
    CHECK([Type(layer) isEqual:name]); CHECK(binding.originalFilters.firstObject==updated);
    CHECK(fabs(owner.layer.shadowOpacity-0.0156)<0.000001);
    CHECK(fabs(owner.layer.shadowRadius-2.8)<0.00001);
    CHECK(fabs(owner.layer.shadowOffset.width)<0.00001 && fabs(owner.layer.shadowOffset.height-8.03)<0.00001);
    CHECK(owner.layer.shadowPath!=NULL);
    // Geometry and theme churn preserve the exact CAFilter object, not only
    // an equal type string. The backend receives the live theme in shared IPC.
    id stable=layer.filters.firstObject;
    for (unsigned i=0;i<128;++i) {
        material.bounds=CGRectMake(0,0,80+(i%17),80+(i%13));
        layer.bounds=material.bounds;
        owner.traitCollection.userInterfaceStyle=(i&1)?UIUserInterfaceStyleDark:UIUserInterfaceStyleLight;
        GFRefresh(owner);
        CHECK(layer.filters.firstObject==stable);
        CHECK(GFFolderUnpackGeometryState(binding.packed).isDark==!!(i&1));
    }
    CHECK(layer.filterWrites==writes);
    // Steady-state repeated refreshes do zero filter/transaction rewrites.
    for (unsigned i=0;i<64;++i) GFRefresh(owner);
    CHECK(layer.filterWrites==writes);
    layer.enabled=NO; GFRefresh(owner); CHECK(layer.enabled);
    // Scaling to 0.25 mid-transition stays 1.0 while active, and restores 0.25 on disable.
    layer.scale=0.25; CHECK(layer.scale==1.0);
    // Verified 17.2 properties stay protected while active (ignoresScreenClip locked NO
    // to prevent offscreen right/bottom black refraction) and restore on disable.
    CHECK(!layer.ignoresScreenClip && fabs(layer.marginWidth)<0.0001 && fabs(layer.zoom)<0.0001 && !layer.allowsInPlaceFiltering);
    layer.ignoresScreenClip=YES; CHECK(!layer.ignoresScreenClip);
    layer.marginWidth=24.0; CHECK(fabs(layer.marginWidth)<0.0001);
    layer.zoom=0.05; CHECK(fabs(layer.zoom)<0.0001);
    layer.allowsInPlaceFiltering=YES; CHECK(!layer.allowsInPlaceFiltering);
    // Group isolation stays locked against MTMaterialView shared-group overwrites and restores on disable.
    layer.groupName=@"SBFolderSharedGroup"; CHECK([layer.groupName isEqual:binding.groupName]);
    layer.groupNamespace=@"global-ns"; CHECK([layer.groupNamespace isEqual:@"com.ning.glassfolder.glass"]);
    layer.usesGlobalGroupNamespace=YES; CHECK(!layer.usesGlobalGroupNamespace);
    owner.window=nil; GFRefresh(owner);
    CHECK(objc_getAssociatedObject(owner,&GFBindingKey)==binding); CHECK(binding.slot==slot);
    CHECK([Type(layer) isEqual:name]); owner.window=window; GFRefresh(owner);
    CHECK(binding.backdrop==layer); CHECK([layer.animationKeys isEqual:keys]);
    // The material layer can be replaced during an opening/cross-fade. Both
    // remain custom during the handoff; the old binding is retired separately.
    GFTestBackdropLayer *replacement=[GFTestBackdropLayer layer];
    replacement.bounds=layer.bounds; replacement.cornerRadius=18; replacement.scale=0.5;
    replacement.filters=@[stock]; material.layer.sublayers=@[replacement];
    GFRefresh(owner);
    GFFolderBinding *current=objc_getAssociatedObject(owner,&GFBindingKey);
    CHECK(current.active && current!=binding && current.backdrop==replacement);
    CHECK([Type(layer) hasPrefix:@GF_FOLDER_FILTER_PREFIX]);
    CHECK([Type(replacement) hasPrefix:@GF_FOLDER_FILTER_PREFIX]);
    CHECK(GFLifecycle(owner).previousBinding==binding);
    // A different, unassociated backdrop setter must remain untouched.
    GFTestBackdropLayer *other=[GFTestBackdropLayer layer]; other.filters=@[stock];
    CHECK(other.filters.firstObject==stock);
    // Ambiguity cannot steal a layer or affect its existing owner.
    CALayer *root=[CALayer layer]; GFTestBackdropLayer *extra=[GFTestBackdropLayer layer];
    root.sublayers=@[other,extra]; UIView *ambiguous=[UIView new]; ambiguous.layer=root;
    CHECK(GFNativeBackdrop(ambiguous)==nil);
    // Library background upgrades via +layerClass, strips native visual styling
    // while active, hosts shadow on unclipped superview, and restores styling.
    UIView *librarySup=[UIView new]; librarySup.window=window; librarySup.bounds=CGRectMake(0,0,170,170);
    GFTestLibrary *library=[GFTestLibrary new]; library.window=window; library.superview=librarySup;
    library.bounds=CGRectMake(0,0,170,170); library.clipsToBounds=YES; library.layer.masksToBounds=YES;
    library.layer.cornerRadius=32;
    CHECK([library.layer isKindOfClass:GFTestBackdropLayer.class]);
    GFTestBackdropLayer *libraryLayer=(GFTestBackdropLayer *)library.layer;
    libraryLayer.bounds=library.bounds;
    libraryLayer.filters=@[stock];
    [library _updateVisualStyling];
    CHECK(libraryLayer.backgroundColor!=NULL && libraryLayer.compositingFilter!=nil);
    CHECK(GFMaterial(library)==nil);
    CHECK(GFBackdropHost(library,GFLifecycle(library))==library);
    GFRefresh(library);
    GFFolderBinding *libraryBinding=objc_getAssociatedObject(library,&GFBindingKey);
    CHECK(libraryBinding.active && libraryBinding.material==library);
    CHECK(libraryBinding.backdrop==libraryLayer && library.subviews.count==0);
    CHECK([Type(libraryLayer) hasPrefix:@GF_FOLDER_FILTER_PREFIX]);
    CHECK(libraryLayer.backgroundColor==NULL && libraryLayer.compositingFilter==nil);
    CHECK(fabs(librarySup.layer.shadowOpacity-0.0156)<0.000001 && librarySup.layer.shadowPath!=NULL);
    [library _updateVisualStyling];
    CHECK(libraryLayer.backgroundColor==NULL && libraryLayer.compositingFilter==nil);
    // A nested native backdrop is supported without touching sibling icons.
    GFTestLibrary *nested=[GFTestLibrary new]; nested.window=window; nested.bounds=library.bounds;
    nested.layer=[CALayer layer];
    CALayer *wrapper=[CALayer layer]; GFTestBackdropLayer *nestedLayer=[GFTestBackdropLayer layer];
    nestedLayer.bounds=nested.bounds; nestedLayer.filters=@[stock];
    wrapper.sublayers=@[nestedLayer]; nested.layer.sublayers=@[wrapper];
    GFRefresh(nested);
    CHECK(((GFFolderBinding *)objc_getAssociatedObject(nested,&GFBindingKey)).backdrop==nestedLayer);
    // Ambiguous category background: refuse; never pick the first backdrop.
    GFTestLibrary *multiple=[GFTestLibrary new]; multiple.window=window; multiple.bounds=library.bounds;
    multiple.layer=[CALayer layer];
    GFTestBackdropLayer *left=[GFTestBackdropLayer layer],*right=[GFTestBackdropLayer layer];
    left.bounds=right.bounds=multiple.bounds; left.filters=right.filters=@[stock];
    multiple.layer.sublayers=@[left,right]; GFRefresh(multiple);
    CHECK(objc_getAssociatedObject(multiple,&GFBindingKey)==nil);
    CHECK(left.filters.firstObject==stock && right.filters.firstObject==stock);
    // Ordinary views cannot use this category-only self-layer admission.
    UIView *unrelated=[UIView new]; unrelated.window=window; unrelated.bounds=library.bounds;
    GFTestBackdropLayer *unrelatedLayer=[GFTestBackdropLayer layer];
    unrelatedLayer.bounds=unrelated.bounds; unrelatedLayer.filters=@[stock]; unrelated.layer=unrelatedLayer;
    GFRefresh(unrelated); CHECK(objc_getAssociatedObject(unrelated,&GFBindingKey)==nil);
    CHECK(unrelatedLayer.filters.firstObject==stock);
    // Never steal a layer already bound to a different target.
    GFTestLibrary *second=[GFTestLibrary new]; second.window=window; second.bounds=library.bounds;
    second.layer=libraryLayer; GFRefresh(second);
    CHECK(objc_getAssociatedObject(second,&GFBindingKey)==nil);
    CHECK(GFAssociatedBinding(libraryLayer,&GFLayerBindingKey)==libraryBinding);
    // Home Screen small folder swaps MTMaterialView for a pure CABackdropLayer via native setBackgroundView:,
    // excludes additional-items indicator and solid Reduce Transparency backgrounds, and restores cleanly.
    GFTestSmallFolder *smallFolder=[GFTestSmallFolder new]; smallFolder.window=window;
    smallFolder.bounds=CGRectMake(0,0,64,64); smallFolder.continuousCornerRadius=14.4;
    GFTestMaterial *smallMat=[GFTestMaterial new]; smallMat.bounds=smallFolder.bounds; smallMat.layer.cornerRadius=14.4;
    smallFolder.backgroundView=smallMat;
    GFRefresh(smallFolder);
    CHECK([smallFolder.backgroundView isKindOfClass:GFSmallBackdropView.class]);
    CHECK([smallFolder.backgroundView.layer isKindOfClass:GFTestBackdropLayer.class]);
    CHECK(fabs(smallFolder.backgroundView.layer.cornerRadius-14.4)<0.01);
    CHECK(smallFolder.backgroundView.layer.masksToBounds);
    GFFolderBinding *smallBinding=objc_getAssociatedObject(smallFolder,&GFBindingKey);
    CHECK(smallBinding.active && smallBinding.backdrop==smallFolder.backgroundView.layer);
    CHECK([Type(smallBinding.backdrop) hasPrefix:@GF_FOLDER_FILTER_PREFIX]);
    GFTestAdditionalItemsIndicator *indicator=[GFTestAdditionalItemsIndicator new]; indicator.window=window;
    indicator.bounds=CGRectMake(0,0,64,64); indicator.backgroundView=[GFTestMaterial new];
    GFRefresh(indicator);
    CHECK(![indicator.backgroundView isKindOfClass:GFSmallBackdropView.class]);
    GFTestSmallFolder *solidFolder=[GFTestSmallFolder new]; solidFolder.window=window;
    solidFolder.bounds=CGRectMake(0,0,64,64); solidFolder.backgroundView=[UIView new];
    GFRefresh(solidFolder);
    CHECK(![solidFolder.backgroundView isKindOfClass:GFSmallBackdropView.class]);
    puts("SMALL_FOLDER_PURE_BACKDROP_OK swapped=1 indicator_excluded=1 solid_excluded=1");
    puts("LIBRARY_NATIVE_BACKDROP_OK self=1 nested=1 ambiguous_rejected=1 unrelated_rejected=1 owner_preserved=1");
    // Only explicit disable restores the latest system recipe/configuration.
    GFEnabledCache=NO; GFRefresh(owner); GFRefresh(library); GFRefresh(nested); GFRefresh(smallFolder);
    CHECK(smallFolder.backgroundView==nil && objc_getAssociatedObject(smallFolder,&GFBindingKey)==nil);
    CHECK(libraryLayer.filters.firstObject==stock && nestedLayer.filters.firstObject==stock);
    CHECK(libraryLayer.backgroundColor!=NULL && [libraryLayer.compositingFilter isEqual:@"vibrantColorMatrix"]);
    CHECK(fabs(librarySup.layer.shadowOpacity)<0.000001);
    CHECK(objc_getAssociatedObject(owner,&GFBindingKey)==nil);
    CHECK(layer.filters.firstObject==updated); CHECK(layer.scale==0.25);
    CHECK(replacement.filters.firstObject==stock); CHECK(replacement.scale==0.5);
    CHECK(fabs(owner.layer.shadowOpacity-0.33)<0.000001);
    CHECK(owner.layer.shadowRadius==4);
    CHECK(CGSizeEqualToSize(owner.layer.shadowOffset,CGSizeMake(1,2)));
    CHECK(CGPathEqualToPath(owner.layer.shadowPath,savedShadow));
    CHECK([layer.groupName isEqual:@"SBFolderSharedGroup"]); CHECK([layer.groupNamespace isEqual:@"global-ns"]); CHECK(layer.usesGlobalGroupNamespace);
    CHECK(layer.mask==mask); CHECK(CATransform3DEqualToTransform(layer.transform,transform));
    CHECK([layer.animationKeys isEqual:keys]); CHECK(other.filters.firstObject==stock);
    puts("DIRECT_NATIVE_LAYER_REPLACEMENT_OK"); printf("assertions=%u\n",assertions);
} return 0; }
'''

class Frontend(unittest.TestCase):
    def test_direct_layer_contract(self):
        source=S.read_text()
        for forbidden in ('GFFolderBackdropView','insertSubview','removeFromSuperview','removeAllAnimations',
                          'addAnimation:', 'material.hidden =','GF_FOLDER_HEALTH_SLOT_PREFIX'):
            self.assertNotIn(forbidden,source)
        self.assertIn('GFNativeBackdrop(material)',source)
        self.assertIn('binding.backdrop=layer',source)
        self.assertIn('binding.originalFilters = filters',source)
        self.assertIn('GFInstallLibraryLayerClass',source)
        self.assertIn('GFInstallLibraryStylingHook',source)
        self.assertIn('GFShadowHostLayer',source)
        for sel in ('setEnabled:','setScale:','setBackgroundColor:','setCompositingFilter:'):
            self.assertIn(sel,source)
        self.assertIn('if (tail>=64)',source)
        self.assertIn('if (depth>=6',source)
    def test_native_core_on_macos(self):
        if sys.platform!='darwin':
            self.skipTest('macOS Foundation/QuartzCore execution unavailable on Linux')
        with tempfile.TemporaryDirectory(prefix='gf-direct-native-') as directory:
            source=Path(directory)/'fixture.mm'; exe=Path(directory)/'fixture'
            source.write_text(fixture_source())
            compile=subprocess.run(['xcrun','--sdk','macosx','clang++','-std=c++17','-fobjc-arc','-fblocks',
                '-Isrc',str(source),'-framework','Foundation','-framework','QuartzCore','-framework','CoreGraphics','-o',str(exe)],
                cwd=P,capture_output=True,text=True,timeout=120)
            self.assertEqual(compile.returncode,0,compile.stdout+compile.stderr)
            result=subprocess.run([str(exe)],capture_output=True,text=True,timeout=30)
            self.assertEqual(result.returncode,0,result.stdout+result.stderr)
            self.assertIn('DIRECT_NATIVE_LAYER_REPLACEMENT_OK',result.stdout)
            print(result.stdout,flush=True)
if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('--emit-fixture',type=Path)
    args,remaining=parser.parse_known_args()
    if args.emit_fixture:
        args.emit_fixture.write_text(fixture_source());print('Emitted '+str(args.emit_fixture))
    else:unittest.main(argv=[sys.argv[0],*remaining],verbosity=2)
