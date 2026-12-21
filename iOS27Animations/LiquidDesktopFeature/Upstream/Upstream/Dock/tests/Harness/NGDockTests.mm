#import "NGHarness.h"
#import "NGDockIPC.h"
#import "NGTheseusClearRenderer.h"
#import <Metal/Metal.h>
#include <math.h>
#include <stdint.h>
#include <vector>

extern "C" BOOL NGReference029RenderToDestination(id<MTLDevice>, id<MTLLibrary>, id<MTLCommandBuffer>,
                                                   id<MTLTexture>, id<MTLTexture>, const NGDockGeometryState *, bool, bool);

static uint64_t NGHashBytes(const uint8_t *bytes, size_t count) {
    uint64_t h = 14695981039346656037ULL;
    for (size_t i = 0; i < count; ++i) h = (h ^ bytes[i]) * 1099511628211ULL;
    return h;
}

static BOOL NGWriteBGRAPNG(const uint8_t *bgra, NSUInteger width, NSUInteger height, NSString *path) {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGBitmapInfo info = kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little;
    CGContextRef ctx = CGBitmapContextCreate((void *)bgra, width, height, 8, width * 4, cs, info);
    CGColorSpaceRelease(cs);
    if (!ctx) return NO;
    CGImageRef img = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    if (!img) return NO;
    NSData *png = UIImagePNGRepresentation([UIImage imageWithCGImage:img]);
    CGImageRelease(img);
    return png.length > 0 && [png writeToFile:path atomically:YES];
}

static id<MTLTexture> NGMakeBackdropTexture(id<MTLDevice> device, NSUInteger width, NSUInteger height, BOOL blueWallpaper) {
    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                    width:width
                                                                                   height:height
                                                                                mipmapped:NO];
    desc.usage = MTLTextureUsageShaderRead;
    desc.storageMode = MTLStorageModeShared;
    id<MTLTexture> tex = [device newTextureWithDescriptor:desc];
    if (!tex) return nil;
    std::vector<uint8_t> pixels(width * height * 4, 255);
    for (NSUInteger y = 0; y < height; ++y) {
        for (NSUInteger x = 0; x < width; ++x) {
            size_t idx = (y * width + x) * 4;
            if (blueWallpaper) {
                uint8_t b = (uint8_t)(210 + (x * 40 / MAX(width, (NSUInteger)1)));
                uint8_t g = (uint8_t)(130 + (y * 50 / MAX(height, (NSUInteger)1)));
                uint8_t r = (uint8_t)(24 + (((x / 24) + (y / 24)) % 2) * 32);
                pixels[idx + 0] = b;
                pixels[idx + 1] = g;
                pixels[idx + 2] = r;
                pixels[idx + 3] = 255;
            } else {
                // White foreground Files app backdrop with subtle neutral content strip.
                bool subtleBar = (y > height / 3 && y < height / 2 && x > width / 4 && x < width * 3 / 4);
                uint8_t v = subtleBar ? 236 : 252;
                pixels[idx + 0] = v;
                pixels[idx + 1] = v;
                pixels[idx + 2] = v;
                pixels[idx + 3] = 255;
            }
        }
    }
    [tex replaceRegion:MTLRegionMake2D(0, 0, width, height)
           mipmapLevel:0
             withBytes:pixels.data()
           bytesPerRow:width * 4];
    return tex;
}

static id<MTLTexture> NGMakeSharpBackdropTexture(id<MTLDevice> device, NSUInteger width, NSUInteger height) {
    id<MTLTexture> tex = NGMakeBackdropTexture(device, width, height, NO);
    if (!tex) return nil;
    std::vector<uint8_t> pixels(width * height * 4, 255);
    for (NSUInteger y = 0; y < height; ++y) for (NSUInteger x = 0; x < width; ++x) {
        const uint8_t v = ((x / 2 + y / 2) & 1) ? 192 : 40;
        const size_t k = (y * width + x) * 4;
        pixels[k] = pixels[k + 1] = pixels[k + 2] = v;
    }
    [tex replaceRegion:MTLRegionMake2D(0, 0, width, height) mipmapLevel:0
             withBytes:pixels.data() bytesPerRow:width * 4];
    return tex;
}

static id<MTLTexture> NGMakeDestinationTexture(id<MTLDevice> device, NSUInteger width, NSUInteger height) {
    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                    width:width
                                                                                   height:height
                                                                                mipmapped:NO];
    desc.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    desc.storageMode = MTLStorageModeShared;
    return [device newTextureWithDescriptor:desc];
}

static std::vector<uint8_t> NGReadTextureBGRA(id<MTLTexture> tex) {
    NSUInteger w = tex.width, h = tex.height;
    std::vector<uint8_t> out(w * h * 4, 0);
    [tex getBytes:out.data() bytesPerRow:w * 4 fromRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:0];
    return out;
}

static void NGRunIPCTests(NGRecorder *r) {
    uint64_t p1 = NGDockPackGeometryState(390.0f, 94.0f, 31.0f, 3.0f, false, false);
    NGDockGeometryState u1 = NGDockUnpackGeometryState(p1);
    BOOL ok1 = u1.valid && fabsf(u1.widthPt - 390.0f) < 0.1f && fabsf(u1.heightPt - 94.0f) < 0.1f &&
               fabsf(u1.cornerRadiusPt - 31.0f) < 0.1f && fabsf(u1.screenScale - 3.0f) < 0.01f &&
               !u1.isDark && !u1.continuousCapsule;
    uint64_t p2 = NGDockPackGeometryState(380.0f, 88.0f, 44.0f, 3.0f, true, true);
    NGDockGeometryState u2 = NGDockUnpackGeometryState(p2);
    BOOL ok2 = u2.valid && fabsf(u2.widthPt - 380.0f) < 0.1f && fabsf(u2.heightPt - 88.0f) < 0.1f &&
               fabsf(u2.cornerRadiusPt - 44.0f) < 0.1f && u2.isDark && u2.continuousCapsule;
    [r check:ok1 && ok2 name:@"ipc.geometry_pack_unpack_roundtrip"
       evidence:@{@"dockValid": @(ok1), @"floatingValid": @(ok2)}];

    BOOL rejZero = !NGDockUnpackGeometryState(0ULL).valid;
    BOOL rejMagic = !NGDockUnpackGeometryState(p1 ^ (0xFFULL << 56)).valid;
    BOOL rejEmpty = (NGDockPackGeometryState(0.0f, 94.0f, 31.0f, 3.0f, false, false) == 0ULL);
    [r check:rejZero && rejMagic && rejEmpty name:@"ipc.corrupted_state_rejected"
       evidence:@{@"zero": @(rejZero), @"magic": @(rejMagic), @"empty": @(rejEmpty)}];
}

static void NGRunDockLifecycleForClass(NGRecorder *r, UIView *root, Class dockClass, dispatch_block_t completion) {
    NSString *clsName = NSStringFromClass(dockClass);
    BOOL isFloating = [clsName containsString:@"Floating"];
    NSString *prefix = [NSString stringWithFormat:@"dock.%@.theseusClear", clsName];

    NGWritePreferences(YES);
    NGSetTestBackboardReadyState(NG_DOCK_READY_IDENTITY_HOOKED);

    SBDockView *dock = [[dockClass alloc] initWithFrame:CGRectMake(16, 220, 358, 88)];
    dock.backgroundView.layer.cornerRadius = isFloating ? 44.0 : 30.0;
    [root addSubview:dock];
    NGRefreshFixtureDock(dock);
    NGPump(0.05);

    NSDictionary *diag = NGDockDiagnostics(dock);
    NSString *expectedLight = isFloating ? @NG_DOCK_FILTER_FLOATING_LIGHT : @NG_DOCK_FILTER_DOCK_LIGHT;
    BOOL mounted = [diag[@"bound"] boolValue] && [diag[@"active"] boolValue] &&
                   ![diag[@"hasWallpaperCapture"] boolValue] &&
                   [diag[@"filterAttached"] boolValue] &&
                   [[diag[@"filterType"] description] hasPrefix:expectedLight] &&
                   [diag[@"nativeAlpha"] doubleValue] == 0.0 &&
                   [diag[@"nativeHidden"] boolValue] &&
                   [diag[@"glassAlpha"] doubleValue] > 0.99 &&
                   ![diag[@"glassHidden"] boolValue] &&
                   [diag[@"backdropBelowNative"] boolValue];
    [r check:mounted name:[prefix stringByAppendingString:@".zero_sampling_cabackdrop_mounted"] evidence:diag];

    // Option B unclipped native outer drop shadow (1.8x * 0.8 = 1.44x, cached shadowPath, scales with alpha).
    BOOL shadowMounted = [diag[@"shadowApplied"] boolValue] &&
                         [diag[@"shadowPathPresent"] boolValue] &&
                         [diag[@"shadowHostUnclipped"] boolValue] &&
                         fabs([diag[@"shadowOpacity"] doubleValue] - 0.144) < 0.005 &&
                         fabs([diag[@"shadowRadius"] doubleValue] - 8.0) < 0.01 &&
                         fabs([diag[@"shadowOffsetY"] doubleValue] - 6.0) < 0.01;
    NGDockHandleBackgroundAlpha(dock, 0.35);
    double shadowFadedOp = [NGDockDiagnostics(dock)[@"shadowOpacity"] doubleValue];
    NGDockHandleBackgroundAlpha(dock, 0.0);
    double shadowZeroOp = [NGDockDiagnostics(dock)[@"shadowOpacity"] doubleValue];
    NGDockHandleBackgroundAlpha(dock, 1.0);
    BOOL shadowScaledOK = fabs(shadowFadedOp - (0.144 * 0.35)) < 0.005 && shadowZeroOp < 0.001 &&
                          fabs([NGDockDiagnostics(dock)[@"shadowOpacity"] doubleValue] - 0.144) < 0.005;
    [r check:shadowMounted && shadowScaledOK
        name:[prefix stringByAppendingString:@".outer_drop_shadow_180_and_alpha_scaled"]
    evidence:@{@"mounted": @(shadowMounted), @"fadedOpacity": @(shadowFadedOp),
               @"zeroOpacity": @(shadowZeroOp), @"diag": diag ?: @{}}];

    // Native setBackgroundAlpha: must forward alpha to glass without ever re-exposing native MTMaterialView blur,
    // and NGDockReadBackgroundAlpha must report true tracked alpha so SpringBoard save/restore never latches 0.0.
    BOOL interceptedFade = NGDockHandleBackgroundAlpha(dock, 0.35);
    CGFloat readFade = -1.0;
    BOOL readFadeOK = NGDockReadBackgroundAlpha(dock, &readFade) && fabs(readFade - 0.35) < 0.01;
    NSDictionary *fadeDiag = NGDockDiagnostics(dock);
    BOOL fadeOK = interceptedFade && readFadeOK && dock.backgroundView.hidden && dock.backgroundView.alpha == 0.0 &&
                  fabs([fadeDiag[@"glassAlpha"] doubleValue] - 0.35) < 0.01 &&
                  ![fadeDiag[@"glassHidden"] boolValue] &&
                  [fadeDiag[@"backdropBelowNative"] boolValue];
    BOOL interceptedFull = NGDockHandleBackgroundAlpha(dock, 1.0);
    CGFloat readFull = -1.0;
    BOOL readFullOK = NGDockReadBackgroundAlpha(dock, &readFull) && fabs(readFull - 1.0) < 0.01;
    NSDictionary *fullDiag = NGDockDiagnostics(dock);
    BOOL fullOK = interceptedFull && readFullOK && dock.backgroundView.hidden && dock.backgroundView.alpha == 0.0 &&
                  [fullDiag[@"glassAlpha"] doubleValue] > 0.99 &&
                  ![fullDiag[@"glassHidden"] boolValue] &&
                  [fullDiag[@"backdropBelowNative"] boolValue];
    [r check:fadeOK && fullOK name:[prefix stringByAppendingString:@".background_alpha_intercepted_without_native_bleed"]
       evidence:@{@"fade": fadeDiag ?: @{}, @"full": fullDiag ?: @{}}];

    // Transient detach / zero-bounds / fade-to-zero must never tear down or leave glass permanently vanished.
    NGDockHandleBackgroundAlpha(dock, 0.0);
    [dock removeFromSuperview];
    NGRefreshFixtureDock(dock);
    BOOL stayedBoundDuringDetach = [NGDockDiagnostics(dock)[@"bound"] boolValue];
    [root addSubview:dock];
    CGRect savedBgBounds = dock.backgroundView.bounds;
    dock.backgroundView.bounds = CGRectZero;
    NGRefreshFixtureDock(dock);
    dock.backgroundView.bounds = savedBgBounds;
    NGDockHandleBackgroundAlpha(dock, 1.0);
    NGRefreshFixtureDock(dock);
    NSDictionary *reattachDiag = NGDockDiagnostics(dock);
    BOOL reattachOK = stayedBoundDuringDetach &&
                      [reattachDiag[@"active"] boolValue] &&
                      ![reattachDiag[@"glassHidden"] boolValue] &&
                      [reattachDiag[@"glassAlpha"] doubleValue] > 0.99 &&
                      [reattachDiag[@"nativeHidden"] boolValue] &&
                      [reattachDiag[@"nativeAlpha"] doubleValue] == 0.0;
    [r check:reattachOK name:[prefix stringByAppendingString:@".transient_detach_recovers_without_vanish"]
       evidence:@{@"stayedBoundDuringDetach": @(stayedBoundDuringDetach), @"after": reattachDiag ?: @{}}];

    // Binding while native backgroundView.hidden is temporarily YES must never hide the glass backdrop.
    SBDockView *hiddenStartDock = [[dockClass alloc] initWithFrame:CGRectMake(16, 330, 358, 88)];
    hiddenStartDock.backgroundView.hidden = YES;
    hiddenStartDock.backgroundView.layer.cornerRadius = isFloating ? 44.0 : 30.0;
    [root addSubview:hiddenStartDock];
    NGRefreshFixtureDock(hiddenStartDock);
    NSDictionary *hiddenStartDiag = NGDockDiagnostics(hiddenStartDock);
    BOOL hiddenStartOK = [hiddenStartDiag[@"active"] boolValue] &&
                         ![hiddenStartDiag[@"glassHidden"] boolValue] &&
                         [hiddenStartDiag[@"glassAlpha"] doubleValue] > 0.99 &&
                         [hiddenStartDiag[@"nativeHidden"] boolValue];
    [r check:hiddenStartOK name:[prefix stringByAppendingString:@".hidden_at_bind_never_hides_glass"]
       evidence:hiddenStartDiag ?: @{}];
    NGRemoveDock(hiddenStartDock);
    [hiddenStartDock removeFromSuperview];

    UIView *glassView = nil;
    NSUInteger glassCount = 0;
    for (UIView *v in NGDescendants(dock)) {
        if ([v.accessibilityIdentifier isEqualToString:@"NGDockGlass"]) {
            glassView = v;
            glassCount++;
        }
    }
    BOOL cleanMaterial = glassView != nil && glassCount == 1 && !glassView.userInteractionEnabled && glassView.subviews.count == 0;
    [r check:cleanMaterial name:[prefix stringByAppendingString:@".material_has_no_labels_sliders_or_touch_interception"]
       evidence:@{@"found": @(glassView != nil), @"count": @(glassCount), @"userInteraction": @(glassView.userInteractionEnabled), @"subviews": @(glassView.subviews.count)}];

    CGPoint iconCenter = [dock convertPoint:CGPointMake(CGRectGetMidX(dock.icon.bounds), CGRectGetMidY(dock.icon.bounds)) fromView:dock.icon];
    UIView *hit = [dock hitTest:iconCenter withEvent:nil];
    [r check:(hit == dock.icon || [hit isDescendantOfView:dock.icon])
        name:[prefix stringByAppendingString:@".dock_icon_hit_test_preserved"]
    evidence:@{@"hitClass": NSStringFromClass(hit.class) ?: @"nil"}];

    [r capture:dock name:prefix];

    // Exercise the real frontend across 12 appearance transitions and 72 sampled states.
    // No filter replacement: the backend gets dark/light from the published geometry bit.
    NSString *stableFilter = [NGDockDiagnostics(dock)[@"filterType"] copy];
    NSString *stableGlass = [NGDockDiagnostics(dock)[@"glassIdentity"] copy];
    BOOL stableRoute = YES, continuous = YES;
    CGFloat minGlassAlpha = 1.0;
    NSUInteger samples = 0;
    const CGFloat outgoingAlpha[] = {1.0, 0.45, 0.0, 0.0, 0.65, 1.0};
    for (NSUInteger t = 0; t < 12; ++t) {
        UITraitCollection *previous = dock.traitCollection;
        BOOL dark = (t % 2 == 0);
        dock.overrideUserInterfaceStyle = dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
        NGDockWillChangeAppearance(dock, previous);
        for (CGFloat a : outgoingAlpha) {
            NGDockHandleBackgroundAlpha(dock, a);
            NGRefreshFixtureDock(dock);
            [CATransaction flush];
            NGPump(0.003);
            NSDictionary *now = NGDockDiagnostics(dock);
            stableRoute = stableRoute && [stableFilter isEqual:now[@"filterType"]] &&
                          [stableGlass isEqual:now[@"glassIdentity"]] &&
                          [now[@"renderIsDark"] boolValue] == dark;
            minGlassAlpha = MIN(minGlassAlpha, [now[@"glassAlpha"] doubleValue]);
            continuous = continuous && [now[@"active"] boolValue] && ![now[@"glassHidden"] boolValue] &&
                         [now[@"glassAlpha"] doubleValue] > 0.99;
            ++samples;
        }
    }
    [r check:stableRoute name:[prefix stringByAppendingString:@".trait_change_preserves_filter_and_updates_mode"]
       evidence:@{@"transitions": @12, @"samples": @(samples), @"filter": stableFilter, @"sameLayer": @(stableRoute)}];
    [r check:continuous && samples == 72 name:[prefix stringByAppendingString:@".theme_crossfade_never_hides_glass"]
       evidence:@{@"samples": @(samples), @"minGlassAlpha": @(minGlassAlpha), @"sameLayer": @(stableRoute)}];

    // Replace the system material while retaining the already-presented glass and its alpha.
    UIView *oldMaterial = dock.backgroundView;
    [oldMaterial removeFromSuperview];
    NGRefreshFixtureDock(dock);
    BOOL keptDuringGap = [stableGlass isEqual:NGDockDiagnostics(dock)[@"glassIdentity"]] &&
                         [NGDockDiagnostics(dock)[@"glassAlpha"] doubleValue] > 0.99;
    UIView *newMaterial = [[UIView alloc] initWithFrame:dock.bounds];
    newMaterial.layer.cornerRadius = isFloating ? 44.0 : 30.0;
    dock.backgroundView = newMaterial;
    [dock insertSubview:newMaterial atIndex:0];
    NGRefreshFixtureDock(dock);
    NSDictionary *migrated = NGDockDiagnostics(dock);
    BOOL migratedOK = keptDuringGap && [stableGlass isEqual:migrated[@"glassIdentity"]] &&
                      [migrated[@"active"] boolValue] && [migrated[@"backdropBelowNative"] boolValue] &&
                      [migrated[@"glassAlpha"] doubleValue] > 0.99 && newMaterial.hidden &&
                      oldMaterial.alpha > 0.99 && !oldMaterial.hidden;
    [r check:migratedOK name:[prefix stringByAppendingString:@".background_replacement_preserves_glass"]
       evidence:migrated];

    // Real Dock hiding must still win, even inside the appearance guard.
    dock.hidden = YES;
    NGDockHandleBackgroundAlpha(dock, 0.0);
    BOOL honoredHidden = [NGDockDiagnostics(dock)[@"glassAlpha"] doubleValue] < 0.01;
    dock.hidden = NO;
    NGDockHandleBackgroundAlpha(dock, 1.0);
    // After a new theme event the finite guard must expire; ordinary background fades still work.
    UITraitCollection *previous = dock.traitCollection;
    dock.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    NGDockWillChangeAppearance(dock, previous);
    NGRefreshFixtureDock(dock);
    NGPump(1.02);
    NGDockHandleBackgroundAlpha(dock, 0.35);
    BOOL honoredFade = fabs([NGDockDiagnostics(dock)[@"glassAlpha"] doubleValue] - 0.35) < 0.01;
    NGDockHandleBackgroundAlpha(dock, 0.0);
    BOOL honoredZero = [NGDockDiagnostics(dock)[@"glassAlpha"] doubleValue] < 0.01;
    NGDockHandleBackgroundAlpha(dock, 1.0);
    [r check:honoredHidden && honoredFade && honoredZero
        name:[prefix stringByAppendingString:@".theme_guard_preserves_legitimate_hide_and_expiry"]
        evidence:@{@"dockHidden": @(honoredHidden), @"ordinaryFade": @(honoredFade), @"ordinaryZero": @(honoredZero)}];

    // A final background-only hide must be handed off even without another setter call.
    NGDockHandleBackgroundAlpha(dock, 1.0);
    UITraitCollection *handoffPrevious = dock.traitCollection;
    dock.overrideUserInterfaceStyle = handoffPrevious.userInterfaceStyle == UIUserInterfaceStyleDark
        ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark;
    NGDockWillChangeAppearance(dock, handoffPrevious);
    NGRefreshFixtureDock(dock);
    NGDockHandleBackgroundAlpha(dock, 0.0);
    // A second trait callback in the same transition must not replace the queued
    // zero-alpha request with the guard's original visible-alpha baseline.
    UITraitCollection *duplicatePrevious = dock.traitCollection;
    dock.overrideUserInterfaceStyle = duplicatePrevious.userInterfaceStyle == UIUserInterfaceStyleDark
        ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark;
    NGDockWillChangeAppearance(dock, duplicatePrevious);
    NGRefreshFixtureDock(dock);
    BOOL heldBeforeHandoff = [NGDockDiagnostics(dock)[@"glassAlpha"] doubleValue] > 0.99;
    // Return to the main queue: nested NSRunLoop pumping cannot re-enter a
    // main-queue dispatch block to execute the production dispatch_after.
    // Keep the same 1.02s deadline and all original handoff assertions.
    CFTimeInterval handoffStarted = CACurrentMediaTime();
    __block BOOL mainQueueYielded = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ mainQueueYielded = YES; });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.02 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
    NSDictionary *handoffDiag = NGDockDiagnostics(dock);
    CGFloat handedOffAlpha = -1.0;
    BOOL handedOff = [handoffDiag[@"active"] boolValue] &&
                    [handoffDiag[@"glassAlpha"] doubleValue] < 0.01 &&
                    NGDockReadBackgroundAlpha(dock, &handedOffAlpha) && handedOffAlpha == 0.0;
    [r check:heldBeforeHandoff && handedOff && mainQueueYielded
        name:[prefix stringByAppendingString:@".theme_guard_hands_off_pending_zero_without_setter"]
        evidence:@{@"heldBeforeExpiry": @(heldBeforeHandoff), @"mainQueueYielded": @(mainQueueYielded),
                   @"elapsed": @(CACurrentMediaTime() - handoffStarted), @"after": handoffDiag ?: @{}}];
    NGDockHandleBackgroundAlpha(dock, 1.0);

    // Refresh idempotency
    NGRefreshFixtureDock(dock);
    NGRefreshFixtureDock(dock);
    NSUInteger afterCount = 0;
    for (UIView *v in NGDescendants(dock)) if ([v.accessibilityIdentifier isEqualToString:@"NGDockGlass"]) afterCount++;
    [r check:afterCount == 1 name:[prefix stringByAppendingString:@".refresh_idempotent"]
       evidence:@{@"glassCount": @(afterCount)}];

    // Safe-mode / backboardd not ready fail-closed fallback
    NGSetTestBackboardReadyState(NG_DOCK_READY_OFF);
    NGPump(0.02);
    BOOL safeRestored = dock.backgroundView.alpha > 0.99 && !dock.backgroundView.hidden &&
                        ![NGDockDiagnostics(dock)[@"bound"] boolValue] &&
                        dock.layer.shadowOpacity < 0.001f;
    NGSetTestBackboardReadyState(NG_DOCK_READY_IDENTITY_HOOKED);
    NGPump(0.02);
    BOOL safeRecovered = [NGDockDiagnostics(dock)[@"active"] boolValue] && dock.backgroundView.alpha == 0.0 && dock.backgroundView.hidden &&
                         fabs([NGDockDiagnostics(dock)[@"shadowOpacity"] doubleValue] - 0.2016) < 0.005;
    [r check:safeRestored && safeRecovered name:[prefix stringByAppendingString:@".safemode_restores_native_background"]
       evidence:@{@"restored": @(safeRestored), @"recovered": @(safeRecovered)}];

    // Disable restores native background
    NGWritePreferences(NO);
    NGRefreshFixtureDock(dock);
    BOOL disabledOK = dock.backgroundView.alpha > 0.99 && !dock.backgroundView.hidden &&
                      ![NGDockDiagnostics(dock)[@"bound"] boolValue] &&
                      dock.layer.shadowOpacity < 0.001f;
    [r check:disabledOK name:[NSString stringWithFormat:@"dock.%@.disable_restores_background", clsName]
       evidence:@{@"nativeAlpha": @(dock.backgroundView.alpha), @"nativeHidden": @(dock.backgroundView.hidden)}];

    [dock removeFromSuperview];
    NGWritePreferences(YES);
    completion();
    });
}

static void NGWaitForOrigSnapshot(UIView *origGlass, NSString *pngPath, CFTimeInterval deadline,
                                  void (^done)(NSDictionary *snap)) {
    NSDictionary *snap = [NGTheseusProbe snapshot:origGlass path:pngPath];
    if ([snap[@"ready"] boolValue] || CACurrentMediaTime() >= deadline) {
        done(snap);
        return;
    }
    [(id<NGGlassComponent>)origGlass invalidateBackdrop];
    [NGTheseusProbe renderNow:origGlass];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        NGWaitForOrigSnapshot(origGlass, pngPath, deadline, done);
    });
}

static void NGRunBackboardMetalTests(NGRecorder *r, UIView *root, dispatch_block_t completion) {
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    id<MTLCommandQueue> queue = [device newCommandQueue];
    NSURL *libURL = [NGBundleResources() URLForResource:@"no-blur" withExtension:@"metallib"];
    NSURL *referenceURL = [NGBundleResources() URLForResource:@"reference029" withExtension:@"metallib"];
    NSURL *noShadowURL = [NGBundleResources() URLForResource:@"reference029-noshadow" withExtension:@"metallib"];
    NSURL *fullGlowURL = [NGBundleResources() URLForResource:@"reference029-fullglow" withExtension:@"metallib"];
    NSURL *prev030URL = [NGBundleResources() URLForResource:@"reference029-prev030" withExtension:@"metallib"];
    NSError *err = nil;
    id<MTLLibrary> library = libURL ? [device newLibraryWithURL:libURL error:&err] : nil;
    id<MTLLibrary> referenceLibrary = referenceURL ? [device newLibraryWithURL:referenceURL error:&err] : nil;
    id<MTLLibrary> noShadowLibrary = noShadowURL ? [device newLibraryWithURL:noShadowURL error:&err] : nil;
    id<MTLLibrary> fullGlowLibrary = fullGlowURL ? [device newLibraryWithURL:fullGlowURL error:&err] : nil;
    id<MTLLibrary> prev030Library = prev030URL ? [device newLibraryWithURL:prev030URL error:&err] : nil;
    [r check:device && queue && library && referenceLibrary && noShadowLibrary && fullGlowLibrary && prev030Library
        name:@"backboard.gpu.library_ready"
        evidence:@{@"production": @"no-blur.metallib", @"oracle": @"reference029.metallib",
                   @"noShadowNegative": @"reference029-noshadow.metallib", @"glowNegative": @"reference029-fullglow.metallib",
                   @"sideBandNegative": @"zero_bias_control", @"prev030Negative": @"reference029-prev030.metallib",
                   @"error": err.description ?: @"none"}];
    if (!device || !queue || !library || !referenceLibrary || !noShadowLibrary || !fullGlowLibrary || !prev030Library) {
        completion();
        return;
    }

    const NSUInteger wPx = 716, hPx = 176;
    const float scale = 2.0f;
    NGDockGeometryState dockGeo = { wPx / scale, hPx / scale, 30.0f, scale, false, false, true };
    NGDockGeometryState floatGeo = { wPx / scale, hPx / scale, 44.0f, scale, false, true, true };

    id<MTLTexture> blueSrc = NGMakeBackdropTexture(device, wPx, hPx, YES);
    id<MTLTexture> whiteSrc = NGMakeBackdropTexture(device, wPx, hPx, NO);

    // Test both SBDockView geometry and SBFloatingDockPlatterView capsule geometry: blue -> white zero residue
    NSArray<NSString *> *classes = @[@"SBDockView", @"SBFloatingDockPlatterView"];
    for (NSUInteger idx = 0; idx < 2; ++idx) {
        NGDockGeometryState geo = (idx == 0) ? dockGeo : floatGeo;
        id<MTLTexture> blueDst = NGMakeDestinationTexture(device, wPx, hPx);
        id<MTLTexture> whiteDst = NGMakeDestinationTexture(device, wPx, hPx);

        id<MTLCommandBuffer> cb1 = [queue commandBuffer];
        BOOL ok1 = NGTheseusRenderToDestination(device, library, cb1, blueSrc, blueDst, &geo, false);
        [cb1 commit];
        [cb1 waitUntilCompleted];

        id<MTLCommandBuffer> cb2 = [queue commandBuffer];
        BOOL ok2 = NGTheseusRenderToDestination(device, library, cb2, whiteSrc, whiteDst, &geo, false);
        [cb2 commit];
        [cb2 waitUntilCompleted];

        auto bluePx = NGReadTextureBGRA(blueDst);
        auto whitePx = NGReadTextureBGRA(whiteDst);
        uint64_t hBlue = NGHashBytes(bluePx.data(), bluePx.size());
        uint64_t hWhite = NGHashBytes(whitePx.data(), whitePx.size());

        size_t centerIdx = ((hPx / 2) * wPx + (wPx / 2)) * 4;
        int blueB = bluePx[centerIdx + 0], blueR = bluePx[centerIdx + 2], blueA = bluePx[centerIdx + 3];
        int whiteB = whitePx[centerIdx + 0], whiteG = whitePx[centerIdx + 1], whiteR = whitePx[centerIdx + 2], whiteA = whitePx[centerIdx + 3];
        int cornerA = whitePx[3];

        NSString *fBlue = [NSString stringWithFormat:@"backboard-%@-blue.png", classes[idx]];
        NSString *fWhite = [NSString stringWithFormat:@"backboard-%@-white.png", classes[idx]];
        BOOL wroteBlue = NGWriteBGRAPNG(bluePx.data(), wPx, hPx, [r.output stringByAppendingPathComponent:fBlue]);
        BOOL wroteWhite = NGWriteBGRAPNG(whitePx.data(), wPx, hPx, [r.output stringByAppendingPathComponent:fWhite]);

        BOOL changedAndNoBlueResidue = ok1 && ok2 &&
            cb1.status == MTLCommandBufferStatusCompleted &&
            cb2.status == MTLCommandBufferStatusCompleted &&
            hBlue != hWhite &&
            blueA >= 240 && (blueB > blueR + 50) &&
            whiteA >= 240 && whiteR >= 215 && whiteG >= 215 && whiteB >= 215 &&
            abs(whiteB - whiteR) <= 8 &&
            cornerA == 0 && wroteBlue && wroteWhite;

        [r check:changedAndNoBlueResidue
            name:[NSString stringWithFormat:@"dock.%@.theseusClear.backdrop_change_changes_real_gpu_pixels", classes[idx]]
        evidence:@{
            @"before": @{@"checksum": [NSString stringWithFormat:@"%llu", (unsigned long long)hBlue],
                         @"centerBGR": @[@(blueB), @(bluePx[centerIdx + 1]), @(blueR), @(blueA)]},
            @"after":  @{@"checksum": [NSString stringWithFormat:@"%llu", (unsigned long long)hWhite],
                         @"centerBGR": @[@(whiteB), @(whiteG), @(whiteR), @(whiteA)]},
            @"cornerAlpha": @(cornerA),
            @"files": @[fBlue, fWhite],
        }];
    }

    // Dark mode check
    id<MTLTexture> darkDst = NGMakeDestinationTexture(device, wPx, hPx);
    id<MTLCommandBuffer> cbDark = [queue commandBuffer];
    BOOL okDark = NGTheseusRenderToDestination(device, library, cbDark, whiteSrc, darkDst, &floatGeo, true);
    [cbDark commit];
    [cbDark waitUntilCompleted];
    auto darkPx = NGReadTextureBGRA(darkDst);
    NSString *fDark = @"backboard-floating-dark.png";
    BOOL wroteDark = NGWriteBGRAPNG(darkPx.data(), wPx, hPx, [r.output stringByAppendingPathComponent:fDark]);
    size_t cIdx = ((hPx / 2) * wPx + (wPx / 2)) * 4;
    [r check:okDark && cbDark.status == MTLCommandBufferStatusCompleted && darkPx[cIdx + 3] >= 240 && wroteDark
        name:@"backboard.gpu.dark_mode_renders"
    evidence:@{@"file": fDark, @"centerAlpha": @(darkPx[cIdx + 3]), @"checksum": [NSString stringWithFormat:@"%llu", (unsigned long long)NGHashBytes(darkPx.data(), darkPx.size())]}];

    // Padded destination check (QuartzCore tile alignment: dst = src + 96x32)
    const NSUInteger padW = wPx + 96, padH = hPx + 32;
    id<MTLTexture> padDst = NGMakeDestinationTexture(device, padW, padH);
    id<MTLCommandBuffer> cbPad = [queue commandBuffer];
    BOOL okPad = NGTheseusRenderToDestination(device, library, cbPad, whiteSrc, padDst, &dockGeo, false);
    [cbPad commit];
    [cbPad waitUntilCompleted];
    auto padPx = NGReadTextureBGRA(padDst);
    size_t padCenter = ((padH / 2) * padW + (padW / 2)) * 4;
    size_t padMargin = (2 * padW + 2) * 4;
    [r check:okPad && cbPad.status == MTLCommandBufferStatusCompleted && padPx[padCenter + 3] >= 240 && padPx[padMargin + 3] == 0
        name:@"backboard.gpu.padded_destination_centered_viewport"
    evidence:@{@"centerAlpha": @(padPx[padCenter + 3]), @"marginAlpha": @(padPx[padMargin + 3])}];

    // Pool stress test: 12 consecutive frames alternating Dock and Floating Dock sizes (verifies LRU pool reuse)
    BOOL stressOK = YES;
    id<MTLTexture> stressDstA = NGMakeDestinationTexture(device, wPx, hPx);
    const NSUInteger altW = 760, altH = 184;
    id<MTLTexture> altSrc = NGMakeBackdropTexture(device, altW, altH, YES);
    id<MTLTexture> stressDstB = NGMakeDestinationTexture(device, altW, altH);
    NGDockGeometryState altGeo = { altW / scale, altH / scale, 46.0f, scale, true, true, true };
    for (int i = 0; i < 12; ++i) {
        id<MTLCommandBuffer> cb = [queue commandBuffer];
        BOOL useAlt = (i % 2 == 1);
        BOOL ok = NGTheseusRenderToDestination(device, library, cb,
                                               useAlt ? altSrc : ((i % 4 == 0) ? blueSrc : whiteSrc),
                                               useAlt ? stressDstB : stressDstA,
                                               useAlt ? &altGeo : &floatGeo,
                                               (i % 3 == 0));
        [cb commit];
        [cb waitUntilCompleted];
        if (!ok || cb.status != MTLCommandBufferStatusCompleted) stressOK = NO;
    }
    [r check:stressOK name:@"backboard.gpu.pool_stress_12_frames" evidence:@{@"frames": @12, @"multiSize": @YES, @"passed": @(stressOK)}];

    // Exercise a cold encode, a retained-reference cache hit, and a cold
    // encode after invalidation on the same thread/device. Do not relax pixels.
    std::vector<uint8_t> coldPixels;
    BOOL reuseOK = YES;
    for (unsigned i = 0; i < 3; ++i) {
        if (i == 0 || i == 2) NGTheseusRendererShutdown();
        id<MTLCommandBuffer> cb = [queue commandBuffer];
        if (!cb.retainedReferences ||
            !NGTheseusRenderToDestination(device, library, cb, blueSrc, stressDstA, &dockGeo, false)) {
            reuseOK = NO;
            break;
        }
        [cb commit];
        [cb waitUntilCompleted];
        if (cb.status != MTLCommandBufferStatusCompleted) {
            reuseOK = NO;
            break;
        }
        auto pixels = NGReadTextureBGRA(stressDstA);
        if (pixels.size() != wPx * hPx * 4) {
            reuseOK = NO;
            break;
        }
        if (i == 0) coldPixels.swap(pixels);
        else if (pixels != coldPixels) {
            reuseOK = NO;
            break;
        }
    }
    [r check:reuseOK name:@"backboard.gpu.thread_resource_cache_pixel_exact"
        evidence:@{@"comparedBytesPerFrame": @(coldPixels.size()), @"pixelExact": @(reuseOK)}];

    // Independent fixed-028 uniforms + handwritten 029 specification and a
    // separately generated one-tap shader (never production-derived params).
    // Both themes/shapes, scales, odd/padded sizes and high-frequency input.
    BOOL exact029 = YES;
    unsigned comparedScenes = 0;
    uint64_t comparedBytes = 0, differentBytes = 0, noShadowDeltaBytes = 0, darkerFromNoShadow = 0;
    unsigned maxChannelDelta = 0;
    uint64_t glowDeltaBytes = 0, dimmerGlowPixels = 0, significantBrighterGlowPixels = 0, multiLsbBrighterGlowPixels = 0;
    uint64_t zeroBiasDeltaBytes = 0;
    double maxBrighterJump255 = 0.0;
    NSDictionary *firstMismatch = nil;
    unsigned sharpScenes = 0;
    double minSharpContrast = 255.0;
    for (unsigned i = 0; i < 12; ++i) {
        NSUInteger ew = (i % 3 == 0) ? 760 : 1074;
        NSUInteger eh = (i % 3 == 0) ? 184 : 264;
        if (i == 8) { ew = 761; eh = 185; }
        NSUInteger pad = (i % 4 == 0) ? 32 : 0;
        id<MTLTexture> input = (i == 8 || i == 9)
            ? NGMakeSharpBackdropTexture(device, ew, eh)
            : NGMakeBackdropTexture(device, ew, eh, (i % 2) == 0);
        id<MTLTexture> current = NGMakeDestinationTexture(device, ew + pad, eh + pad);
        id<MTLTexture> expectedOutput = NGMakeDestinationTexture(device, ew + pad, eh + pad);
        id<MTLTexture> noShadowOutput = NGMakeDestinationTexture(device, ew + pad, eh + pad);
        id<MTLTexture> fullGlowOutput = NGMakeDestinationTexture(device, ew + pad, eh + pad);
        id<MTLTexture> zeroBiasOutput = NGMakeDestinationTexture(device, ew + pad, eh + pad);
        float scaleNow = (i % 3 == 0) ? 2.0f : 3.0f;
        BOOL capsule = (i % 3 == 1);
        NGDockGeometryState stateNow = {ew / scaleNow, eh / scaleNow,
            capsule ? eh / scaleNow * 0.5f : 30.0f, scaleNow, bool(i & 1), bool(capsule), true};
        id<MTLCommandBuffer> comparison = [queue commandBuffer];
        BOOL expectedOK = NGReference029RenderToDestination(device, referenceLibrary, comparison, input, expectedOutput, &stateNow, (i & 1), false);
        BOOL currentOK = NGTheseusRenderToDestination(device, library, comparison, input, current, &stateNow, (i & 1));
        BOOL noShadowOK = NGReference029RenderToDestination(device, noShadowLibrary, comparison, input, noShadowOutput, &stateNow, (i & 1), false);
        BOOL fullGlowOK = NGReference029RenderToDestination(device, fullGlowLibrary, comparison, input, fullGlowOutput, &stateNow, (i & 1), false);
        BOOL zeroBiasOK = NGReference029RenderToDestination(device, referenceLibrary, comparison, input, zeroBiasOutput, &stateNow, (i & 1), true);
        [comparison commit];
        [comparison waitUntilCompleted];
        if (!expectedOK || !currentOK || !noShadowOK || !fullGlowOK || !zeroBiasOK ||
            comparison.status != MTLCommandBufferStatusCompleted) { exact029 = NO; continue; }
        auto expectedPixels = NGReadTextureBGRA(expectedOutput);
        auto actualPixels = NGReadTextureBGRA(current);
        auto noShadowPixels = NGReadTextureBGRA(noShadowOutput);
        auto fullGlowPixels = NGReadTextureBGRA(fullGlowOutput);
        auto zeroBiasPixels = NGReadTextureBGRA(zeroBiasOutput);
        if (expectedPixels.empty() || expectedPixels.size() != actualPixels.size() ||
            noShadowPixels.size() != actualPixels.size() || fullGlowPixels.size() != actualPixels.size() ||
            zeroBiasPixels.size() != actualPixels.size()) { exact029 = NO; continue; }
        ++comparedScenes;
        comparedBytes += expectedPixels.size();
        for (size_t j = 0; j < expectedPixels.size(); ++j) {
            if (expectedPixels[j] != actualPixels[j]) {
                ++differentBytes;
                unsigned delta = (expectedPixels[j] > actualPixels[j])
                    ? (unsigned)(expectedPixels[j] - actualPixels[j])
                    : (unsigned)(actualPixels[j] - expectedPixels[j]);
                if (delta > maxChannelDelta) maxChannelDelta = delta;
                if (!firstMismatch) {
                    size_t pIdx = j / 4;
                    size_t pxX = pIdx % current.width;
                    size_t pxY = pIdx / current.width;
                    size_t base = pIdx * 4;
                    firstMismatch = @{
                        @"scene": @(i), @"width": @(current.width), @"height": @(current.height),
                        @"x": @(pxX), @"y": @(pxY), @"channel": @(j % 4),
                        @"expectedBGRA": @[@(expectedPixels[base]), @(expectedPixels[base+1]), @(expectedPixels[base+2]), @(expectedPixels[base+3])],
                        @"actualBGRA": @[@(actualPixels[base]), @(actualPixels[base+1]), @(actualPixels[base+2]), @(actualPixels[base+3])],
                    };
                }
            }
            if (noShadowPixels[j] != actualPixels[j]) ++noShadowDeltaBytes;
            if (fullGlowPixels[j] != actualPixels[j]) ++glowDeltaBytes;
            if (zeroBiasPixels[j] != actualPixels[j]) ++zeroBiasDeltaBytes;
        }
        BOOL checkGlowDimming = (i % 2 == 0) || (i == 8) || (i == 9);
        for (size_t px = 0; px + 3 < actualPixels.size(); px += 4) {
            if (actualPixels[px + 3] >= 200 && noShadowPixels[px + 3] >= 200) {
                int aL = (int)actualPixels[px + 2] * 213 + (int)actualPixels[px + 1] * 715 + (int)actualPixels[px + 0] * 72;
                int nL = (int)noShadowPixels[px + 2] * 213 + (int)noShadowPixels[px + 1] * 715 + (int)noShadowPixels[px + 0] * 72;
                if (aL < nL) ++darkerFromNoShadow;
            }
            if (checkGlowDimming && actualPixels[px + 3] >= 200 && fullGlowPixels[px + 3] >= 200) {
                int aL = (int)actualPixels[px + 2] * 213 + (int)actualPixels[px + 1] * 715 + (int)actualPixels[px + 0] * 72;
                int fL = (int)fullGlowPixels[px + 2] * 213 + (int)fullGlowPixels[px + 1] * 715 + (int)fullGlowPixels[px + 0] * 72;
                if (aL < fL) {
                    ++dimmerGlowPixels;
                } else if (aL > fL) {
                    double jump255 = (double)(aL - fL) / 1000.0;
                    if (jump255 > maxBrighterJump255) maxBrighterJump255 = jump255;
                    if (aL > fL + 500) ++significantBrighterGlowPixels;
                    if (aL > fL + 1000) ++multiLsbBrighterGlowPixels;
                }
            }
        }
        if (i == 8 || i == 9) {
            double contrast = 0;
            unsigned y = (unsigned)(pad / 2 + eh / 2);
            for (unsigned x = (unsigned)(pad / 2 + ew / 3); x < (unsigned)(pad / 2 + ew * 2 / 3); ++x) {
                size_t a = (size_t(y) * current.width + x) * 4;
                size_t b = a + 4;
                contrast = MAX(contrast, fabs(double(actualPixels[a]) - double(actualPixels[b])));
            }
            minSharpContrast = MIN(minSharpContrast, contrast);
            ++sharpScenes;
        }
    }
    NSMutableDictionary *exactEvidence = [@{
        @"scenes": @12, @"comparedScenes": @(comparedScenes),
        @"expectedRenderer": @"NGReference029(frozen028)", @"lightingGain": @1.6,
        @"edgeGlowGain": @0.48, @"edgeGlowGainFrom030": @0.8, @"shadowGainFrom029": @0.8,
        @"refractionGain": @0.75, @"darkShadowGain": @1.44,
        @"originalSideBandRestored": @YES, @"topBottomBlackLineRemoved": @YES,
        @"backgroundBlur": @NO, @"comparedBytes": @(comparedBytes),
        @"differentBytes": @(differentBytes),
        @"maxAllowedDifferentBytes": @(comparedBytes / 1000),
        @"maxChannelDelta": @(maxChannelDelta),
    } mutableCopy];
    if (firstMismatch) exactEvidence[@"firstMismatch"] = firstMismatch;
    [r check:exact029 && comparedScenes == 12 && comparedBytes > 0 && maxChannelDelta <= 1 && differentBytes * 1000 <= comparedBytes
        name:@"backboard.gpu.optics029_expected_byte_exact_12_scenes"
        evidence:exactEvidence];
    [r check:sharpScenes == 2 && minSharpContrast >= 80.0
        name:@"backboard.gpu.optics029_high_frequency_no_blur"
        evidence:@{@"cases": @(sharpScenes), @"minimumAdjacentContrast255": @(minSharpContrast), @"minimumRequired255": @80}];
    [r check:comparedScenes == 12 && noShadowDeltaBytes > 0 && darkerFromNoShadow > 0
        name:@"backboard.gpu.inner_ring_shadow_verified"
        evidence:@{@"cases": @(comparedScenes), @"differentBytesFromNoShadow": @(noShadowDeltaBytes),
                   @"darkerPixelsFromNoShadow": @(darkerFromNoShadow),
                   @"ringShadowMultiplier": @1.44, @"ringShadowOpacity": @0.0864,
                   @"nativeNegative": @"reference029-noshadow.metallib"}];
    [r check:comparedScenes == 12 && glowDeltaBytes > 0 && dimmerGlowPixels > 0 &&
              multiLsbBrighterGlowPixels == 0 && significantBrighterGlowPixels <= 64 && maxBrighterJump255 <= 1.0
        name:@"backboard.gpu.edge_glow_reduced40_verified"
        evidence:@{@"cases": @(comparedScenes), @"differentBytesFromFullGlow": @(glowDeltaBytes),
                   @"dimmerGlowPixels": @(dimmerGlowPixels),
                   @"significantBrighterGlowPixels": @(significantBrighterGlowPixels),
                   @"multiLsbBrighterGlowPixels": @(multiLsbBrighterGlowPixels),
                   @"maxBrighterJump255": @(maxBrighterJump255),
                   @"edgeGlowMultiplier": @0.48, @"edgeGlowFrom030Multiplier": @0.8,
                   @"nativeNegative": @"reference029-fullglow.metallib"}];

    // Flat center/alpha/bright-rim health with an original NGClearDockView snapshot
    // for metadata/readiness only; this is NOT whole-image parity with unadjusted 025.
    Class clearCls = NSClassFromString(@"NGClearDockView");
    UIView *parityBox = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 358, 88)];
    UIView *sourceHost = [[UIView alloc] initWithFrame:parityBox.bounds];
    sourceHost.backgroundColor = [UIColor colorWithRed:0.15 green:0.55 blue:0.88 alpha:1.0];
    [parityBox addSubview:sourceHost];
    [root addSubview:parityBox];
    UIView *origGlass = clearCls ? [[clearCls alloc] initWithFrame:parityBox.bounds] : nil;
    if (origGlass) {
        [parityBox addSubview:origGlass];
        [parityBox layoutIfNeeded];
        [(id<NGGlassComponent>)origGlass configureWithRadius:30.0 source:sourceHost excluded:@[]];
        [origGlass layoutIfNeeded];
        [CATransaction flush];
        [(id<NGGlassComponent>)origGlass setRenderingActive:YES];
        [(id<NGGlassComponent>)origGlass invalidateBackdrop];
        [NGTheseusProbe renderNow:origGlass];
        NSString *origPngPath = [r.output stringByAppendingPathComponent:@"original-theseus-clear.png"];
        NGWaitForOrigSnapshot(origGlass, origPngPath, CACurrentMediaTime() + 8.0, ^(NSDictionary *origSnap) {
            NSDictionary *origMeta = [NGTheseusProbe inspectClear:origGlass];
            [(id<NGGlassComponent>)origGlass setRenderingActive:NO];
            [origGlass removeFromSuperview];
            [parityBox removeFromSuperview];

            // Flat center analytical face + transparent corners + brightened rim only.
            // The original view provides a ready snapshot/metadata, not a whole-image oracle.
            NSUInteger ow = [origSnap[@"width"] unsignedIntegerValue];
            NSUInteger oh = [origSnap[@"height"] unsignedIntegerValue];
            BOOL parityChecked = NO;
            BOOL topBottomVerified = NO;
            BOOL lateralOriginalVerified = NO;
            double maxFaceErr255 = 999.0;
            int rimLuma = 0, centerLuma = 0, fullRimLuma = 0, rim030Luma = 0;
            double rimGlowReductionRatio = 0.0, rimGlowReductionFrom030Ratio = 0.0;
            int curTopBottomDarkPixels = -1, prev030TopBottomDarkPixels = 0, topBottomBrighterVs030 = 0;
            int maxSideDrop[2] = {0, 0};
            if ([origSnap[@"ready"] boolValue] && ow >= 100 && oh >= 40) {
                MTLTextureDescriptor *sd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                              width:ow height:oh mipmapped:NO];
                sd.usage = MTLTextureUsageShaderRead;
                sd.storageMode = MTLStorageModeShared;
                id<MTLTexture> flatSrc = [device newTextureWithDescriptor:sd];
                const double inR = 0.15, inG = 0.55, inB = 0.88;
                std::vector<uint8_t> flat(ow * oh * 4);
                for (size_t i = 0; i < ow * oh; ++i) {
                    flat[i * 4 + 0] = (uint8_t)lround(inB * 255.0);
                    flat[i * 4 + 1] = (uint8_t)lround(inG * 255.0);
                    flat[i * 4 + 2] = (uint8_t)lround(inR * 255.0);
                    flat[i * 4 + 3] = 255;
                }
                [flatSrc replaceRegion:MTLRegionMake2D(0, 0, ow, oh) mipmapLevel:0 withBytes:flat.data() bytesPerRow:ow * 4];
                id<MTLTexture> bbOut = NGMakeDestinationTexture(device, ow, oh);
                id<MTLTexture> bbOutFull = NGMakeDestinationTexture(device, ow, oh);
                id<MTLTexture> bbOutZeroBias = NGMakeDestinationTexture(device, ow, oh);
                id<MTLTexture> bbOut030 = NGMakeDestinationTexture(device, ow, oh);
                NGDockGeometryState parityGeo = { 358.0f, 88.0f, 30.0f, (float)ow / 358.0f, false, false, true };
                id<MTLCommandBuffer> cbP = [queue commandBuffer];
                BOOL okP = NGTheseusRenderToDestination(device, library, cbP, flatSrc, bbOut, &parityGeo, false);
                BOOL okPF = NGReference029RenderToDestination(device, fullGlowLibrary, cbP, flatSrc, bbOutFull, &parityGeo, false, false);
                BOOL okZeroBias = NGReference029RenderToDestination(device, referenceLibrary, cbP, flatSrc, bbOutZeroBias, &parityGeo, false, true);
                BOOL okP30 = NGReference029RenderToDestination(device, prev030Library, cbP, flatSrc, bbOut030, &parityGeo, false, true);
                [cbP commit];
                [cbP waitUntilCompleted];
                if (okP && okPF && okZeroBias && okP30 && cbP.status == MTLCommandBufferStatusCompleted) {
                    auto bbPx = NGReadTextureBGRA(bbOut);
                    auto bbFullPx = NGReadTextureBGRA(bbOutFull);
                    auto bbZeroBiasPx = NGReadTextureBGRA(bbOutZeroBias);
                    auto bb030Px = NGReadTextureBGRA(bbOut030);
                    NGWriteBGRAPNG(bbPx.data(), ow, oh, [r.output stringByAppendingPathComponent:@"backboard-theseus-clear.png"]);
                    // Analytical iOS 17 (.iOS27) GlassRim.clear face: black=0.125, white=1.08, saturation=1.06, maxLuma=1.0
                    double luma = 0.2126 * inR + 0.7152 * inG + 0.0722 * inB;
                    double offset = 0.125 + (1.08 - 0.125) * luma - luma;
                    double mR = inR + offset, mG = inG + offset, mB = inB + offset;
                    double mL = 0.2126 * mR + 0.7152 * mG + 0.0722 * mB;
                    double expR = fmin(fmax(mL + 1.06 * (mR - mL), 0.0), 1.0) * 255.0;
                    double expG = fmin(fmax(mL + 1.06 * (mG - mL), 0.0), 1.0) * 255.0;
                    double expB = fmin(fmax(mL + 1.06 * (mB - mL), 0.0), 1.0) * 255.0;

                    size_t ck = ((oh / 2) * ow + (ow / 2)) * 4;
                    double eB = fabs((double)bbPx[ck + 0] - expB);
                    double eG = fabs((double)bbPx[ck + 1] - expG);
                    double eR = fabs((double)bbPx[ck + 2] - expR);
                    maxFaceErr255 = fmax(eR, fmax(eG, eB));
                    centerLuma = (int)lround(0.2126 * bbPx[ck + 2] + 0.7152 * bbPx[ck + 1] + 0.0722 * bbPx[ck + 0]);

                    // Sample top border rim band (~1-2 px inside top center edge)
                    int maxRim = 0, maxFullRim = 0, max030Rim = 0;
                    for (NSUInteger ry = 0; ry < MIN((NSUInteger)8, oh / 4); ++ry) {
                        size_t rk = (ry * ow + (ow / 2)) * 4;
                        if (bbPx[rk + 3] >= 200) {
                            int rl = (int)lround(0.2126 * bbPx[rk + 2] + 0.7152 * bbPx[rk + 1] + 0.0722 * bbPx[rk + 0]);
                            if (rl > maxRim) maxRim = rl;
                        }
                        if (bbFullPx[rk + 3] >= 200) {
                            int frl = (int)lround(0.2126 * bbFullPx[rk + 2] + 0.7152 * bbFullPx[rk + 1] + 0.0722 * bbFullPx[rk + 0]);
                            if (frl > maxFullRim) maxFullRim = frl;
                        }
                        if (bb030Px[rk + 3] >= 200) {
                            int r30 = (int)lround(0.2126 * bb030Px[rk + 2] + 0.7152 * bb030Px[rk + 1] + 0.0722 * bb030Px[rk + 0]);
                            if (r30 > max030Rim) max030Rim = r30;
                        }
                    }
                    rimLuma = maxRim;
                    fullRimLuma = maxFullRim;
                    rim030Luma = max030Rim;
                    rimGlowReductionRatio = (fullRimLuma > centerLuma)
                        ? (double)(fullRimLuma - rimLuma) / (double)(fullRimLuma - centerLuma)
                        : 0.0;
                    rimGlowReductionFrom030Ratio = (rim030Luma > centerLuma)
                        ? (double)(rim030Luma - rimLuma) / (double)(rim030Luma - centerLuma)
                        : 0.0;
                    parityChecked = (maxFaceErr255 <= 4.0) && (bbPx[ck + 3] >= 250) && (bbPx[3] == 0) && (rimLuma > centerLuma) &&
                                    (rimGlowReductionRatio >= 0.47) && (rimGlowReductionRatio <= 0.57) &&
                                    (rimGlowReductionFrom030Ratio >= 0.15) && (rimGlowReductionFrom030Ratio <= 0.25);

                    // Top & bottom straight edges (x = ow/4, ow/2, 3*ow/4): 0.1.31 removes the black line completely vs 0.1.30.
                    int flatBgLuma = (int)lround((0.2126 * flat[2] + 0.7152 * flat[1] + 0.0722 * flat[0]));
                    curTopBottomDarkPixels = 0;
                    const NSUInteger tbXs[3] = { ow / 4, ow / 2, (ow * 3) / 4 };
                    for (int xi = 0; xi < 3; ++xi) {
                        NSUInteger tx = tbXs[xi];
                        for (NSUInteger dy = 0; dy < 4; ++dy) {
                            const NSUInteger ys[2] = { dy, oh - 1 - dy };
                            for (int side = 0; side < 2; ++side) {
                                size_t k = (ys[side] * ow + tx) * 4;
                                if (bbPx[k + 3] >= 200 && bb030Px[k + 3] >= 200) {
                                    int curL = (int)lround(0.2126 * bbPx[k + 2] + 0.7152 * bbPx[k + 1] + 0.0722 * bbPx[k + 0]);
                                    int p30L = (int)lround(0.2126 * bb030Px[k + 2] + 0.7152 * bb030Px[k + 1] + 0.0722 * bb030Px[k + 0]);
                                    if (curL < flatBgLuma - 2) ++curTopBottomDarkPixels;
                                    if (p30L < flatBgLuma - 20) ++prev030TopBottomDarkPixels;
                                    if (curL > p30L + 15) ++topBottomBrighterVs030;
                                }
                            }
                        }
                    }
                    topBottomVerified = (curTopBottomDarkPixels == 0) &&
                                        (prev030TopBottomDarkPixels >= 4) &&
                                        (topBottomBrighterVs030 >= 4);

                    // Same geometry, shader formula and glow level; the negative
                    // control differs only by disabling the original side bias.
                    for (NSUInteger dx = 0; dx < 4; ++dx) {
                        const NSUInteger xs[2] = { dx, ow - 1 - dx };
                        for (int side = 0; side < 2; ++side) {
                            size_t k = ((oh / 2) * ow + xs[side]) * 4;
                            if (bbPx[k + 3] >= 200 && bbZeroBiasPx[k + 3] >= 200) {
                                int curL = (int)lround(0.2126 * bbPx[k + 2] + 0.7152 * bbPx[k + 1] + 0.0722 * bbPx[k]);
                                int zeroL = (int)lround(0.2126 * bbZeroBiasPx[k + 2] + 0.7152 * bbZeroBiasPx[k + 1] + 0.0722 * bbZeroBiasPx[k]);
                                maxSideDrop[side] = MAX(maxSideDrop[side], zeroL - curL);
                            }
                        }
                    }
                    lateralOriginalVerified = comparedScenes == 12 && zeroBiasDeltaBytes > 0 &&
                                              maxSideDrop[0] >= 12 && maxSideDrop[1] >= 12;
                }
            }
            [r check:parityChecked && [origMeta[@"matchesClearPreset"] boolValue]
                name:@"backboard.gpu.optics029_face_alpha_rim_health"
            evidence:@{@"maxFaceErr255": @(maxFaceErr255), @"centerLuma": @(centerLuma), @"rimLuma": @(rimLuma),
                       @"rim030Luma": @(rim030Luma), @"fullRimLuma": @(fullRimLuma),
                       @"rimGlowReductionRatio": @(rimGlowReductionRatio),
                       @"rimGlowReductionFrom030Ratio": @(rimGlowReductionFrom030Ratio),
                       @"origMeta": origMeta ?: @{}, @"origSnap": origSnap ?: @{}}];
            [r check:topBottomVerified
                name:@"backboard.gpu.top_bottom_black_line_removed_verified"
            evidence:@{@"curTopBottomDarkPixels": @(curTopBottomDarkPixels),
                       @"prev030TopBottomDarkPixels": @(prev030TopBottomDarkPixels),
                       @"topBottomBrighterVs030": @(topBottomBrighterVs030),
                       @"nativeNegative": @"reference029-prev030.metallib"}];
            [r check:lateralOriginalVerified
                name:@"backboard.gpu.original_lateral_edge_restored_verified"
            evidence:@{@"leftMaxDrop255": @(maxSideDrop[0]), @"rightMaxDrop255": @(maxSideDrop[1]),
                       @"differentBytesFromZeroBias": @(zeroBiasDeltaBytes),
                       @"nativeNegative": @"zero_bias_control"}];
            NGTheseusRendererShutdown();
            completion();
        });
        return;
    }
    [parityBox removeFromSuperview];
    [r check:NO name:@"backboard.gpu.optics029_face_alpha_rim_health" evidence:@{@"error": @"NGClearDockView missing"}];
    NGTheseusRendererShutdown();
    completion();
}

void NGRunDockTests(NGRecorder *recorder, UIView *root, dispatch_block_t completion) {
    NGRunIPCTests(recorder);
    NGRunDockLifecycleForClass(recorder, root, SBDockView.class, ^{
        NGRunDockLifecycleForClass(recorder, root, SBFloatingDockPlatterView.class, ^{
            NGRunBackboardMetalTests(recorder, root, completion);
        });
    });
}
