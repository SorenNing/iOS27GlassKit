#!/usr/bin/env python3
"""Compile production C++ policy; source contracts cover ObjC lifecycle & RootHide wiring."""
from pathlib import Path
import os
import platform
import re
import shlex
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
INTEGRATION = ROOT / 'integration'

CPP = r'''
#include "LF27StatePolicy.hpp"
#include <cassert>
#include <limits>
using namespace LF27Policy;
int main() {
    const double nan = std::numeric_limits<double>::quiet_NaN();
    const double inf = std::numeric_limits<double>::infinity();
    assert(valid({.02, 0}) && valid({1, 1}));
    for (double bad : {0., -.1, .019, 1.001, nan, inf, -inf})
        assert(!valid({bad, .5}));
    for (double bad : {-.001, 1.001, nan, inf, -inf})
        assert(!valid({.5, bad}));
    assert(persistenceDelay == .75);
    assert(std::fabs(persistenceTolerance - .0375) < 1e-15);
    LastOnState s;
    assert(!s.hasValue && !s.dirty && !s.due(100));
    assert(!s.restore({0, .5}) && !s.hasValue);
    assert(s.restore({.4, .3}) && s.hasValue && !s.dirty);
    assert(!s.observe({.7, .6}, false, 10));
    assert(!s.observe({.7, .6}, true, nan));
    assert(!s.observe({.7, .6}, true, inf));
    assert(!s.observe({nan, .6}, true, 10));
    assert(!s.observe({0, .6}, true, 10)); // OFF cannot replace last-on.
    assert(s.value.intensity == .4 && s.value.width == .3);
    assert(s.observe({.7, .6}, true, 10));
    assert(s.deadline == 10.75 && !s.due(10.749999) && s.due(10.75));
    assert(!s.due(nan) && !s.due(inf));
    assert(!s.observe({.7, .6}, true, 10.5));
    assert(s.deadline == 10.75); // Unchanged input must not postpone a save.
    assert(s.observe({.8, .6}, true, 10.5));
    assert(s.deadline == 11.25 && !s.due(10.75) && s.due(11.25));
    assert(!s.observe({0, 0}, true, 11));
    assert(s.dirty && s.value.intensity == .8 && s.value.width == .6);
    s.didSave();
    assert(!s.dirty && s.deadline == 0 && !s.due(20));
    assert(!s.restore({inf, 0}) && s.value.intensity == .8);
    Recovery recovery;
    assert(!recovery.consume(false, true) && recovery.remaining == 1);
    assert(!recovery.consume(true, false) && recovery.remaining == 1);
    assert(recovery.consume(true, true) && recovery.remaining == 0);
    for (int i = 0; i < 10; ++i) assert(!recovery.consume(true, true));
    recovery.newOnCycle();
    assert(recovery.consume(true, true) && !recovery.consume(true, true));
    for (int mask = 0; mask < 4; ++mask) {
        bool main = mask & 1, external = mask & 2;
        assert(mainDisplay(main, external) == (main && !external));
    }
    // UI presentation must never require ISP backend binding.
    for (int mask = 0; mask < 16; ++mask) {
        bool a = mask & 1, r = mask & 2, w = mask & 4, suppressed = mask & 8;
        assert(canPresent(a, r, w, suppressed) == (a && r && w && !suppressed));
    }
    assert(cameraBundle("com.apple.camera"));
    assert(!cameraBundle(nullptr) && !cameraBundle("com.apple.Camera"));
    assert(!cameraBundle("com.apple.camera.other"));
}
'''


def body(source, signature):
    match = re.search(re.escape(signature) + r'\s*\{', source)
    assert match, 'Missing definition: ' + signature
    start = match.end() - 1
    depth = 0
    for end in range(start, len(source)):
        depth += (source[end] == '{') - (source[end] == '}')
        if depth == 0:
            return source[start + 1:end]
    raise AssertionError('Unclosed definition: ' + signature)


def stop_contract(source):
    stop = re.sub(r'\s+', '', body(source, '- (void)stop'))
    required = ('if(self.terminating)return;',
                'if(self.started)[selfcaptureTorchState];',
                '[selfflushTorchState];', '[selfdropElement:',
                'self.terminating=YES;', 'self.started=NO;')
    positions = [stop.index(token) for token in required]
    assert positions == sorted(positions), 'stop must capture/flush before teardown'
    assert 'dispatch_' not in stop and 'scheduleTorchStateSave' not in stop


def source_contracts():
    raw = (INTEGRATION / 'LF27Integration.mm').read_text()
    source = re.sub(r'//[^\n]*|/\*.*?\*/', '', raw, flags=re.S)
    stop_contract(source)
    # Negative control: old exit implementation must fail this contract.
    old = source.replace('if (self.started) [self captureTorchState];', '', 1)
    stop_start = old.index('- (void)stop {')
    old = old[:stop_start] + old[stop_start:].replace('[self flushTorchState];', '', 1)
    try:
        stop_contract(old)
    except (AssertionError, ValueError):
        pass
    else:
        raise AssertionError('Old stop bug was not detected')

    # RootHide & Rootless entry path resolution contract.
    entry = (ROOT / 'src/LF27Entry.mm').read_text()
    assert 'Library/Application Support/LiquidFlashlight27.bundle' in entry
    assert 'Application Support/LiquidFlashlight27.bundle' in entry
    assert 'stringByResolvingSymlinksInPath' in entry

    # Animator must prefer SBFFluidBehaviorSettings and match void/id via "v@" (NOT "V@" which 'V' strips as oneway!).
    anim = (ROOT / 'frontend/LF27NativeAnimator.mm').read_text()
    assert 'SBFFluidBehaviorSettings' in anim
    assert '"v@"' in anim and '"V@"' not in anim

    # Aperture controller must query systemApertureControllerForMainDisplay directly before scene fallback.
    ap = re.sub(r'\s+', '', body(source, 'static id LF27ApertureController(void)'))
    assert ap.index('systemApertureControllerForMainDisplay') < ap.index('LF27MainWindowScene()')

    # Protocols must be optional so stripped protocol symbols never abort class creation.
    create = body(source, 'static bool LF27CreateElementClass(NSString **outError)')
    assert 'if (p) class_addProtocol(cls, p);' in create

    # initWithIdentifier: MUST receive an SAElementIdentifying object, NEVER a raw NSString literal.
    assert 'LF27MakeIdentifier()' in source
    assert 'initWithIdentifier:identifier contentProvider:cp' in source
    assert 'initWithIdentifier:@"' not in source
    assert 'SAElementIdentifying' in source
    assert '@catch (NSException *e)' in body(source, '- (void)refresh')

    # Hook installer must have pure ObjC runtime fallback if MSHookMessageEx is unavailable.
    hook = body(source, 'static bool LF27HookObjCMethod(Class cls, SEL sel, IMP replacement, IMP *outOriginal)')
    assert 'class_addMethod' in hook and 'method_setImplementation' in hook

    # Persistence / layout / dismiss contracts.
    capture = re.sub(r'\s+', '', body(source, '- (void)captureTorchState'))
    assert 'self.started&&!self.terminating' in capture
    flush = re.sub(r'\s+', '', body(source, '- (void)flushTorchState'))
    assert flush.index('[self.persistenceTimerinvalidate]') < flush.index('LF27WriteSavedState')
    assert 'if(!_lastOn.dirty)return;' in flush and '_lastOn.didSave()' in flush
    assert 'CFPreferencesSynchronize(gStateDomain' in source
    layout = re.sub(r'\s+', '', body(source, '- (void)layoutInContainer:(UIView *)container'))
    assert 'container.window.screen==UIScreen.mainScreen' in layout
    assert 'panel.hidden=!canShow;' in layout
    assert 'panel.alpha=canShow?1.0:0.0;' in layout
    panel = (ROOT / 'frontend/LF27PanelController.mm').read_text()
    dismiss = re.sub(r'\s+', '', body(panel, '- (void)scheduleDismissIfOff'))
    assert 'if(!self.isReady||!_expanded||_active||_directActive||_touching||_model.intensity>=_settings.minimumIntensity)return;' in dismiss

    # Pure 27.3 lifecycle, real iOS 17 elastic spring injection, cross-window touch protection & minimum overhead contracts (0.1.7).
    install = body(source, 'static bool LF27InstallHooks(NSString **outError)')
    assert 'LF27InitHotSelectors();' in install
    assert 'SBSystemApertureViewController' in install
    for sel in ('gestureRecognizer:shouldReceiveTouch:',
                'gestureRecognizerShouldBegin:',
                'gestureRecognizer:shouldRecognizeSimultaneouslyWithGestureRecognizer:',
                '_collapseExpandedElementIfPossible',
                '_handleResizePan:',
                '_propertyUpdateBlockArrayForPropertyIdentity:ofObject:withDescription:withTransitionDescription:forceSingle:behaviorSettingsArray:updateDescriptionsArray:'):
        assert sel in install, f'Missing iOS 17 hook: {sel}'
    assert '_resizePanGesture' in install and '_interactionLongPressGesture' in install
    assert 'SBSAContainerViewDescription' in install
    assert 'SBSystemApertureSettings' in install
    assert 'customInterfaceElementTransitionSettings' in install
    assert 'compactInterfaceElementTransitionSettings' in install
    # Regressions permanently banned in 0.1.7:
    assert 'setIDCornerRadius:' not in source and 'setID0CornerRadius:' not in source
    assert '650 * NSEC_PER_MSEC' not in source
    assert 'queue:NSOperationQueue.mainQueue' not in source
    assert 'insertSubview:panel atIndex:0' not in source
    assert 'bringSubviewToFront:panel' in source
    assert 'LF27TouchInsideView' in source and 'LF27GestureInsideView' in source
    assert 'setPreferredLayoutMode:", 2' in body(source, '- (void)refresh')
    assert 'setPreferredLayoutMode:", 3' not in body(source, '- (void)refresh')
    recv = body(source, 'static bool LF27AVCShouldReceiveTouch(id self, SEL cmd, id gesture, id touch)')
    assert 'dispatch_after(' in recv and 'dismissExpanded:' in recv
    assert 'dismissExpanded:' in body(source, 'static bool LF27AVCCollapse(id self, SEL cmd)')
    assert 'applyTransitionLayoutInContainer:' in body(source, 'static void LF27WillTransition(id self, SEL cmd, CGSize size, UIView *container, id coordinator)')
    assert 'kLF27PopExpandResponse = 0.44' in source and 'kLF27PopExpandDamping = 0.62' in source
    assert 'LF27ZeroDelayPan' in panel and 'shouldBeRequiredToFailByGestureRecognizer:' in panel
    assert 'canBePreventedByGestureRecognizer:' in panel
    assert '[state.panel invalidate];' in body(source, '- (void)dropElement:(NSString *)reason')
    assert '- (void)invalidate' in anim
    pkg = (ROOT / 'frontend/LF27PackageController.mm').read_text()
    assert 'gLF27VerifiedBundlePath' in pkg
    assert 'flushTorchStateAsync' in body(source, 'static void LF27SetLayoutMode(id self, SEL cmd, long long mode, long long reason)')
    assert 'LF27ShouldSuppressHardwareEcho' in body(source, 'static void LF27StockLevel(id self, SEL cmd, unsigned long long level)')

    # 0.1.8 contracts: single left compact icon (no trailing icon), stock capsule preemption + fallback,
    # off-main-thread coalesced drag hardware writes, cached aperture controller, snappy tracking, Flashlight 27 name.
    assert 'setTrailingContentViewProvider:' not in source
    assert 'Flashlight-Leading-Expanded-D83' not in source
    assert 'stockPreempted' in body(source, 'static void LF27StockLevel(id self, SEL cmd, unsigned long long level)')
    assert 'restoreStockActivityIfNeeded' in body(source, '- (void)refresh')
    assert 'gInStockLevel = true;' in body(source, '- (void)restoreStockActivityIfNeeded')
    assert 'enqueueAsyncHardwareIntensity:' in body(source, '- (void)panelRequestedIntensity:(double)intensity width:(double)width')
    assert 'setFlashlightLevel:withError:' in source
    assert 'LF27CancelPendingHWWrites()' in body(source, '- (void)panelRequestedPower:(BOOL)on')
    assert 'LF27CancelPendingHWWrites()' in body(source, '- (void)dropElement:(NSString *)reason')
    assert 'gCachedApertureController' in ap
    assert '0.92, 0.11' in anim
    assert '_lastWidthForGeom' in pkg and '_lastIntensityForDimmer' in pkg
    ctl = (ROOT / 'control').read_text()
    assert 'Name: Flashlight 27' in ctl and 'Version: 0.1.15' in ctl

    # 0.1.9+0.1.10+0.1.11+0.1.13 contracts: keep CABackdropLayer disabled / giant shouldRasterize off / opaque clipped host view /
    # collapsed panel.hidden / sensor-shadow query cache & drag fast-path / 80-120Hz active ProMotion floor / refresh echo guard /
    # non-vector allowsEdgeAntialiasing off / leaf allowsGroupOpacity off / low-quality 2px mask blur / 16-instance luminance-matched beam /
    # stateTransitions frame-rate relax / settled-tail CATransaction guard / cached panel scale & unit size / async debounce timer flush /
    # 22Hz drag HW coalescing with deadband / drag-safe capture, while preserving luminous beam, rainbow, glyph and indicator brightness.
    assert 'LF27OptimizePackageLayers' in pkg
    assert 'layer.shouldRasterize = NO;' in pkg
    assert 'layer.allowsEdgeAntialiasing = NO;' in pkg
    assert 'layer.allowsGroupOpacity = NO;' in pkg
    assert 'inputQuality' in pkg
    assert 'LF27RelaxTransitionFrameRates' in pkg
    assert 'if (widthChanged || intensityChanged)' in pkg
    assert 'layer != ticksringLayer' in pkg
    assert 'rep.instanceCount = 16;' in pkg
    assert '_spreadBeamLayer.opacity = 0.165f;' in pkg
    assert 'LF27IndicatorBoost' in pkg
    assert 'b.straightOpacity * 1.85' in pkg
    assert 'b.rainOpacity * 3.0' in pkg
    assert 'b.flashlightOpacity * 1.65' in pkg
    assert 'LF27.BeamBackdropDisabled' in pkg
    assert '_view.clipsToBounds = YES;' in pkg and '_view.layer.masksToBounds = YES;' in pkg
    assert 'view.backgroundColor=UIColor.blackColor;view.opaque=YES;view.clipsToBounds=YES;' in panel
    assert '_cachedDisplayScale' in panel and '_hasUnitPreferredSize' in panel
    assert 'minimumFrameRate=80' in (ROOT / 'frontend/LF27Math.hpp').read_text()
    assert 'CAFrameRateRangeMake(st.minimumFrameRate,' in anim
    assert 'CAFrameRateRangeMake(80.0f, 120.0f, 120.0f)' in body(source, 'static void LF27ConfigureFluidBehavior(id behavior, double response, double damping)')
    assert 'self.sensorShadowQueried' in layout
    assert 'if(self.panel.isInteracting&&!self.transitioning)return;' in layout
    refresh_body = body(source, '- (void)refresh')
    assert 'self.applyingPanelWrite = YES;' in refresh_body and 'self.suppressHardwareRefreshUntil' in refresh_body
    assert 'flushTorchStateAsync' in body(source, '- (void)scheduleTorchStateSave')
    assert 'gHWWorkerScheduled' in body(source, '- (void)enqueueAsyncHardwareIntensity:(double)intensity width:(double)width')
    assert 'gHWLastCommittedIntensity' in body(source, '- (void)enqueueAsyncHardwareIntensity:(double)intensity width:(double)width')
    assert 'self.state.panel.isInteracting' in body(source, '- (void)panelRequestedIntensity:(double)intensity width:(double)width')

    # 0.1.12+0.1.13 contracts: detached minimal-orb tap-to-expand + window-level hitTest bypass + setHitTestingEnabled guard +
    # ancestor allowsHitTesting activation + snapshot view guard + full AVC gesture cancellation + landscape centering/sensor-shadow fix.
    assert 'LF27AVCHandleContainerTapAction' in source and '_handleContainerTapAction:' in source
    assert 'LF27EVCHandleTap' in source and 'LF27EVCSuperHandleTap' in source and 'handleTap:' in source
    assert 'LF27EVCHandleElementTap' in source and 'handleElementTap:' in source
    assert 'LF27EVCInsertSnapshotView' in source and '_insertSnapshotView:' in source
    assert 'LF27ElementViewHitTest' in source and 'SAUIElementView' in source and 'hitTest:withEvent:' in source
    assert 'LF27ContainerViewHitTest' in source and 'SBSystemApertureContainerView' in source
    assert 'LF27ContainerSetHitTestingEnabled' in source and 'setHitTestingEnabled:' in source
    assert 'LF27ApertureWindowHitTest' in source and 'SBSystemApertureWindow' in source
    assert 'LF27EnsureExpandedInteractionReady' in source and 'setAllowsHitTesting:' in source
    assert 'LF27AVCHandleContainerResizeGesture' in source and '_handleContainerResizeGesture:' in source
    assert 'LF27AVCHandleContainerDefaultPressGesture' in source and '_handleContainerDefaultPressGesture:' in source
    assert 'LF27AVCHandleInteractionLongPress' in source and '_handleInteractionLongPress:' in source
    assert 'LF27FindApertureContainer' in source and 'SBSystemApertureContainerView' in source
    assert 'LF27VisibleCenterInContainer' in source and 'LF27IsLandscapeContainer' in source
    assert 'fmin(size.width, size.height) > 150.0' in body(source, 'static void LF27WillTransition(id self, SEL cmd, CGSize size, UIView *container, id coordinator)')
    assert 'fmin(b.size.width, b.size.height) > 150.0' in body(source, 'static double LF27ContainerDescCornerRadius(id self, SEL cmd)')
    assert 'SAUIElementViewController' in source and 'SAUILayoutSpecifyingElementViewController' in source
    assert 'd[@"version"] = @"0.1.15";' in source and 'd[@"tapExpandHits"]' in source and 'd[@"landscapeLayoutHits"]' in source
    assert 'd[@"windowHitPasses"]' in source and 'd[@"containerHitPasses"]' in source and 'd[@"hitTestForces"]' in source
    assert 'd[@"sendEventBeganInside"]' in source and 'd[@"panReenables"]' in source and 'd[@"directTouchFallbacks"]' in source and 'd[@"crossWindowCaptures"]' in source
    assert 'LF27AppSendEvent' in source and 'handleDirectTouchPhase:' in source and 'ensureInteractionReady' in source and 'setHitTestsAsOpaque:' in source
    assert 'ensureInteractionReady' in panel and 'handleDirectTouchPhase:' in panel and 'didMoveToWindow' in panel
    assert 'd[@"version"] = @"0.1.15";' in (ROOT / 'src/LF27Entry.mm').read_text()

    # 0.1.15 contracts: RootHide .jbroot/jbroot() path resolution + lazy AVFlashlight binding +
    # user-action startup wakeup + connectedScenes fallback + postinst media restart + Fat rootless slices.
    assert 'LF27ResolveJBRoot' in entry and '.jbroot/Library/Application Support/LiquidFlashlight27.bundle' in entry
    assert '.jbroot' in source and 'jbroot' in source
    media_src = (ROOT / 'backend/LF27Media.mm').read_text()
    assert '.jbroot' in media_src and 'jbroot' in media_src
    start_body = body(source, '- (void)start')
    assert 'ivarObject(self.torch, "_flashlight")' not in start_body
    assert 'ensureHardwareBound' in start_body and 'LF27InstallHooks' in start_body
    read_body = body(source, '- (bool)readBrightness:(double *)value')
    assert 'ensureHardwareBound' in read_body and 'pendingAsyncReadFollowup' in read_body
    assert 'startFromUserAction' in body(source, 'static void LF27StockLevel(id self, SEL cmd, unsigned long long level)')
    assert 'startFromUserAction' in body(source, 'static void LF27HardwareSetter(id self, SEL cmd, float level)')
    assert 'connectedScenes' in body(source, 'static id LF27MainWindowScene(void)')
    build_src = (ROOT / 'tools/build.py').read_text()
    assert 'POSTINST' in build_src and 'mediaserverd' in build_src and 'cameracaptured' in build_src and 'lipo' in build_src
    tap_body = body(source, '- (void)tap:(UITapGestureRecognizer *)tap')
    assert '[self expandFromUserTap];' in tap_body and 'dismissExpanded' not in tap_body
    expand_tap_body = body(source, '- (void)expandFromUserTap')
    assert '[self alertWithUserEscalation:YES];' in expand_tap_body and '0.35' in expand_tap_body
    alert_body = body(source, '- (void)alertWithUserEscalation:(BOOL)fromUserTap')
    assert 'gSelSetPreferredLayoutModeReason' in alert_body and '3LL, 3LL' in alert_body
    assert 'gSelExpandFromUserAction' in alert_body and '!fromUserTap && !s.alertAssertion' in alert_body
    dismiss_body = body(source, '- (void)dismissExpanded:(NSString *)reason')
    assert 'gSelSetPreferredLayoutModeReason' in dismiss_body and '2LL, 3LL' in dismiss_body
    trans_body = body(source, '- (void)applyTransitionLayoutInContainer:(UIView *)container targetSize:(CGSize)size expanding:(BOOL)expanding')
    assert 'LF27VisibleCenterInContainer' in trans_body and 'LF27EnsureExpandedInteractionReady' in trans_body
    assert 'self.cachedMinimalView.alpha' in trans_body and 'self.cachedMinimalView.userInteractionEnabled' in trans_body
    assert 'LF27VisibleCenterInContainer' in layout and 'LF27IsLandscapeContainer' in layout and 'LF27EnsureExpandedInteractionReady' in layout
    assert 'self.cachedMinimalView.alpha' in layout and 'self.cachedMinimalView.userInteractionEnabled' in layout


def main():
    source_contracts()
    cxx = shlex.split(os.environ.get('CXX', ''))
    if not cxx:
        candidates = ('clang++', 'g++') if sys.platform == 'darwin' else ('g++', 'clang++')
        cxx = next(([shutil.which(c)] for c in candidates if shutil.which(c)), [])
    if not cxx or not shutil.which(cxx[0]):
        raise RuntimeError('Set CXX or install clang++/g++')
    with tempfile.TemporaryDirectory(prefix='lf27-policy-', dir='/tmp' if sys.platform.startswith('linux') else None) as temp:
        cpp, executable = Path(temp) / 'policy.cpp', Path(temp) / 'policy-test'
        cpp.write_text('#include <initializer_list>\n' + CPP)
        command = cxx + ['-std=c++17', '-Wall', '-Wextra', '-Werror', '-UNDEBUG',
                         '-I', str(INTEGRATION), str(cpp), '-o', str(executable)]
        print('+', shlex.join(command), flush=True)
        subprocess.run(command, check=True, timeout=180)
        loader = Path('/lib') / f'ld-musl-{platform.machine()}.so.1'
        command = [str(loader), str(executable)] if sys.platform.startswith('linux') and loader.is_file() else [str(executable)]
        print('+', shlex.join(command), flush=True)
        subprocess.run(command, check=True, timeout=20)
    print('PASS: decoupled UI/ISP policy, .75 debounce, RootHide path/hook/animator/protocol contracts, stop flush negative control')


if __name__ == '__main__':
    main()
