#!/usr/bin/env python3
"""Local static gate: C99 forward declarations, plist validity, GlassPlatter geometry, and arm64/arm64e clang syntax check."""

import os
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def check_c99_forward_decls() -> None:
    src_files = [
        os.path.join(ROOT, "Sources", "LiquidAlertRuntime.m"),
        os.path.join(ROOT, "Sources", "LiquidAlertGlassView.m"),
        os.path.join(ROOT, "Sources", "Tweak.m"),
        os.path.join(ROOT, "Prefs", "LiquidAlertPrefsController.m"),
    ]
    def_re = re.compile(r"^\s*static\s+[\w\s\*<>]+\b([A-Za-z_]\w*)\s*\([^;]*\)\s*\{")
    decl_re = re.compile(r"^\s*static\s+[\w\s\*<>]+\b([A-Za-z_]\w*)\s*\([^)]*\)\s*;")

    errors = []
    for path in src_files:
        with open(path, "r", encoding="utf-8") as fp:
            lines = fp.readlines()

        decls = {}
        defs = {}
        for idx, line in enumerate(lines, 1):
            m = decl_re.match(line)
            if m:
                decls.setdefault(m.group(1), idx)
            m = def_re.match(line)
            if m:
                defs[m.group(1)] = idx

        for fn, def_line in defs.items():
            # Skip __attribute__((constructor)) entry point
            if def_line > 1 and "constructor" in lines[def_line - 2]:
                continue
            call_re = re.compile(rf"\b{re.escape(fn)}\s*\(")
            first_use = None
            for idx, line in enumerate(lines, 1):
                if idx == def_line:
                    break
                if idx == decls.get(fn):
                    continue
                if line.strip().startswith("//"):
                    continue
                if call_re.search(line):
                    first_use = idx
                    break
            if first_use is not None and (fn not in decls or decls[fn] > first_use):
                errors.append(
                    f"{os.path.relpath(path, ROOT)}: static function '{fn}' used at line {first_use} before definition at line {def_line} without forward declaration"
                )

    if errors:
        raise RuntimeError("C99 forward declaration check failed:\n" + "\n".join(errors))
    print("[OK] C99 forward declarations verified across all ObjC sources")


def check_plists() -> None:
    plists = [
        "Packaging/LiquidAlert.plist",
        "Packaging/libSandy_rootless.plist",
        "Packaging/libSandy_roothide.plist",
        "Prefs/entry.plist",
        "Prefs/Resources/Info.plist",
        "Prefs/Resources/Root.plist",
    ]
    for rel in plists:
        full = os.path.join(ROOT, rel)
        with open(full, "rb") as fp:
            data = plistlib.load(fp)
        assert isinstance(data, dict) and len(data) > 0, f"Empty plist: {rel}"
    print(f"[OK] {len(plists)} plist files parsed cleanly")


def check_preferences_stub() -> None:
    stub_path = os.path.join(ROOT, "Prefs", "Stubs", "Preferences.framework", "Preferences.tbd")
    with open(stub_path, "r", encoding="utf-8") as fp:
        stub = fp.read()
    target_lists = re.findall(r"targets:\s*\[([^]]+)\]", stub)
    assert len(target_lists) == 2, "Preferences stub must declare file and export targets"
    for targets in target_lists:
        assert {t.strip() for t in targets.split(",")} == {"arm64-ios", "arm64e-ios"}, (
            "Preferences exports must cover both arm64 and arm64e"
        )
    classes = re.search(r"objc-classes:\s*\[([^]]+)\]", stub)
    assert classes and {t.strip() for t in classes.group(1).split(",")} >= {
        "PSListController", "PSSpecifier"
    }, "Missing Preferences class exports"
    ivars = re.search(r"objc-ivars:\s*\[([^]]+)\]", stub)
    assert ivars and "PSListController._specifiers" in {
        t.strip() for t in ivars.group(1).split(",")
    }, "Missing _OBJC_IVAR_$_PSListController._specifiers export"
    print("[OK] Preferences classes & _specifiers ivar exported for both architectures")


def check_glass_platter() -> None:
    root = Path(ROOT)
    renderer = (root / "Sources/LiquidAlertGlassView.m").read_text()
    hooks = (root / "Sources/Tweak.m").read_text()
    builder = (root / "tools/build.py").read_text()
    assert not list((root / "Sources").glob("*.metal"))
    for forbidden in ("<Metal/", "captureBackdrop", "drawViewHierarchy", "metallib", '"-framework", "Metal"'):
        assert forbidden not in renderer + hooks + builder, forbidden
    for required in ('UIBlurEffectStyleSystemUltraThinMaterialDark', 'UIBlurEffectStyleSystemUltraThinMaterialLight',
                     '@"plusL"', 'LAGPSampleRim', 'shadowPath', 'NSCache'):
        assert required in renderer, required
    assert "[style.chrome applyToView:view body:view.bounds radius:radius dark:dark config:config]" in hooks
    assert "[style.chrome detach]" in hooks
    with (root / "Prefs/Resources/Root.plist").open("rb") as fp:
        keys = {item.get("key") for item in plistlib.load(fp)["items"]}
    assert {"BlurRadius", "TintStrength", "BendDepth"}.isdisjoint(keys)
    assert {"CornerRadius", "RimGlow", "RimShade", "CardShadow"} <= keys
    assert {"DesktopAppearance", "DestructiveFill", "BorderWidth"}.isdisjoint(keys)
    for name in ("LICENSE-GlassDialog", "LICENSE-GlassPlatter", "NOTICE-GlassPlatter"):
        assert (root / name).is_file() and name in builder
    cc = shutil.which("cc") or shutil.which("clang")
    if not cc:
        raise RuntimeError("C compiler required for GlassPlatter geometry checks")
    with tempfile.TemporaryDirectory() as td:
        exe = str(Path(td) / "platter-math")
        subprocess.run([cc, "-std=c11", "-Wall", "-Wextra", "-Werror", "-O2", "-I", str(root / "Sources"),
                        str(root / "tools/test_platter_math.c"), "-lm", "-o", exe], check=True)
        subprocess.run([exe], check=True)
    print("[OK] GlassPlatter source, settings, notices and no snapshot/Metal dependencies")


def check_clang_syntax() -> None:
    clang = shutil.which("clang-19") or shutil.which("clang")
    if not clang:
        print("[SKIP] clang not found")
        return

    sdk_candidates = [
        "/opt/theos/sdks/iPhoneOS16.5.sdk",
        "/tmp/sdk/iPhoneOS16.5.sdk",
        "/tmp/qqsdk/iPhoneOS16.5.sdk",
    ]
    sdk = next((p for p in sdk_candidates if os.path.isdir(p)), None)
    if not sdk:
        print("[SKIP] iPhoneOS SDK not found locally")
        return

    sources = [
        "Sources/LiquidAlertRuntime.m",
        "Sources/LiquidAlertGlassView.m",
        "Sources/Tweak.m",
        "Prefs/LiquidAlertPrefsController.m",
    ]
    checked = 0
    for arch, triple in (("arm64", "arm64-apple-ios15.0"), ("arm64e", "arm64e-apple-ios15.0")):
        for rel in sources:
            full = os.path.join(ROOT, rel)
            cmd = [
                clang,
                "-fsyntax-only",
                "-target", triple,
                "-isysroot", sdk,
                "-fobjc-arc",
                "-Wall", "-Wextra", "-Werror",
                "-Wno-unused-command-line-argument",
                full,
            ]
            res = subprocess.run(cmd, capture_output=True, text=True)
            if res.returncode != 0:
                raise RuntimeError(f"Syntax check failed for {rel} ({arch}):\n{res.stderr}")
            checked += 1
    print(f"[OK] {checked}/{checked} dual-arch (arm64 + arm64e) clang -Wall -Wextra -Werror syntax checks passed")


def check_alert_lifecycle() -> None:
    root = Path(ROOT)
    src = (root / "Sources/Tweak.m").read_text()

    def section(start, end):
        return src.split(start, 1)[1].split(end, 1)[0]

    selectors = {"viewDidLoad", "viewWillAppear:", "viewDidAppear:", "viewDidLayoutSubviews",
                 "viewWillDisappear:", "viewDidDisappear:", "traitCollectionDidChange:",
                 "preferredContentSizeDidChangeForChildContentContainer:", "addAction:",
                 "addTextFieldWithConfigurationHandler:", "setTitle:", "setMessage:",
                 "setPreferredAction:", "actionWithTitle:style:handler:", "setEnabled:"}
    init = src.split("static void LiquidAlertInit(void)", 1)[1]
    assert selectors <= set(re.findall(r"@selector\((\w+:?(?:\w+:)*)\)", init))
    assert 'strcmp(process,"SpringBoard")==0' in init
    assert 'isEqualToString:@"com.apple.springboard"' in init
    assert "LA_KEY_DESKTOP_APPEARANCE" not in src and "desktopAppearance" not in src
    assert "dispatch_once(&once" in init
    assert init.index("*hook->original=original;") < init.index("class_replaceMethod(")
    assert "presentViewController:animated:completion:" not in src and not re.search(r"\bgPresent\b", src)
    assert "origin==getpid()" not in src
    assert 'strncmp(name,"sharingd",sizeof(name))==0' in src
    assert 'LAReadObject(item,"extensionIdentifier")' in src

    mount = section("static LAPane *LAApplyPresentation(", "static void LAQueueRefresh(")
    for required in ("alert.presentationController.containerView ?: root.superview",
                     "[host isKindOfClass:UIWindow.class]", "pane.window!=host.window",
                     "[NSLayoutConstraint activateConstraints:pane.hostConstraints]",
                     "[host bringSubviewToFront:pane]"):
        assert required in mount, required
    assert mount.index("[host addSubview:pane]") < mount.index("root.hidden=YES")
    assert mount.index("[pane mountInputs:inputs]") < mount.index("root.hidden=YES")
    gate = "if (!state.entryStarted && !state.entryClosed && config.springMotion)"
    assert gate in mount and "moved && animated" not in mount
    assert mount.index("root.hidden=YES") < mount.index("LAPlayAlertEntrance(pane.card.layer,NO)")
    assert mount.index("state.entryStarted=YES") < mount.index("LAPlayAlertEntrance(pane.card.layer,NO)")
    entry = section("static void LAPlayAlertEntrance(", "@implementation LAPane")
    assert "UIAccessibilityIsReduceMotionEnabled()" in entry and "if (reduced) return;" in entry
    assert "CASpringAnimation" in entry and "motion.additive=YES" in entry
    assert "motion.duration=motion.settlingDuration" in entry and "preferredFrameRateRange" in entry
    assert 'addAnimation:fade forKey:@"la.entry.fade"' in entry
    assert 'addAnimation:motion forKey:@"la.entry.motion"' in entry
    appeared = section("static void LADidAppear(", "static void LADidLayout(")
    assert appeared.index("LAApplyPresentation(") < appeared.index("state.entryClosed=YES;")
    for start, end, imp in (("LAWillAppear", "LADidAppear", "gWillAppear"),
                             ("LADidAppear", "LADidLayout", "gDidAppear"),
                             ("LADidLayout", "LAWillDisappear", "gDidLayout")):
        body = section("static void " + start + "(", "static void " + end + "(")
        assert body.index(imp) < body.index("LAApplyPresentation(")
    refresh = section("static void LAQueueRefresh(", "static void LADidLoad(")
    assert "dispatch_async(dispatch_get_main_queue()" in refresh
    assert "objc_getAssociatedObject(current,&kPresentation)!=state" in refresh
    leaving = section("static void LAWillDisappear(", "static void LADidDisappear(")
    assert leaving.index("pane.closing=YES") < leaving.index("gWillDisappear")
    left = section("static void LADidDisappear(", "static void LAContentChanged(")
    assert left.index("gDidDisappear") < left.index("LAShowNative(alert)")
    restore = section("static void LAShowNative(", "static LAPane *LAApplyPresentation(")
    assert "[pane restoreInputs]" in restore and "root.hidden=pane.rootHidden" in restore
    assert "root.alpha=pane.rootAlpha" in restore and "[pane removeFromSuperview]" in restore

    for required in ("static const CGFloat LACardWidth = 328.0;", "[alert.textFields copy]",
                     "[self.fieldStack addArrangedSubview:field]", "[parent insertArrangedSubview:field",
                     "[NSLayoutConstraint deactivateConstraints:saved.constraints]", "constraint.active=YES",
                     "keyboardLayoutGuide.layoutFrame", "UIKeyboardWillChangeFrameNotification",
                     "[first becomeFirstResponder]", "UIAlertControllerStyleActionSheet",
                     "state.handler=handler", "[button sendActionsForControlEvents:UIControlEventTouchUpInside]"):
        assert required in src, required
    assert src.count("forControlEvents:UIControlEventEditingDidEndOnExit]") == 2
    choose = section("- (void)choose:(LAButton *)button {", "- (void)fieldDidEndOnExit:")
    assert choose.index("self.closing=YES") < choose.index("[self endEditing:YES]") < choose.index("objc_msgSend")
    assert "else {\n        LAActionHandler handler=[state.handler copy];" in choose
    assert "completion:^{ if (handler) handler(action); }" in choose

    plist = plistlib.loads((root / "Prefs/Resources/Root.plist").read_bytes())["items"]
    assert sum(i.get("action") == "previewInput:" for i in plist) == 1
    print("[OK] Alert lifecycle: multi-stage mount, native input/action forwarding, queued refresh and teardown")


def check_custom_appearance() -> None:
    root = Path(ROOT)
    src = (root / "Sources/Tweak.m").read_text()
    runtime = (root / "Sources/LiquidAlertRuntime.m").read_text()
    renderer = (root / "Sources/LiquidAlertGlassView.m").read_text()
    prefs = plistlib.loads((root / "Prefs/Resources/Root.plist").read_bytes())["items"]
    settings = {item.get("key"): item for item in prefs}
    for key, field in (("RimGlow", "rimGlow"), ("RimShade", "rimShade"), ("CardShadow", "cardShadow")):
        row = settings[key]
        assert (row["cell"], row["min"], row["default"], row["max"]) == ("PSSliderCell", 0, 1, 3)
        assert f"cfg->{field} = LAClampFloat" in runtime
        assert f"config.{field}" in renderer
    sliders = [(i, row) for i, row in enumerate(prefs) if row.get("cell") == "PSSliderCell"]
    assert [(row["key"], prefs[i-1].get("label")) for i, row in sliders] == [
        ("CornerRadius", "卡片外观 · 弹窗圆角"), ("RimGlow", "亮边强度"), ("RimShade", "暗边强度"),
        ("CardShadow", "阴影强度"), ("GlassTransparency", "玻璃透明度")]
    assert all(prefs[i-1].get("cell")=="PSGroupCell" for i, _ in sliders)
    transparent=settings["GlassTransparency"]
    assert (transparent["min"], transparent["default"], transparent["max"]) == (0, 0, 100)
    assert "cfg->glassTransparency = LAClampFloat([v floatValue], 0.0f, 100.0f);" in runtime
    assert "old.glassTransparency==config.glassTransparency" in renderer
    assert "[self.fill applyToView:self.platter dark:dark transparency:self.appearance.glassTransparency]" in renderer
    assert "[parts.fill applyToView:parts.glass dark:dark transparency:config.glassTransparency]" in src
    assert "animator.fractionComplete=1-transparency/100.0" in renderer and "weakView.effect=LAGlassPlatterMaterial(dark)" in renderer
    assert "LA_GP_SHADOW_OPACITY*config.cardShadow" in renderer
    assert "LAGPBoostByte(p.shade,shadeGain)" in renderer and "LAGPBoostByte(p.glow,glowGain)" in renderer
    assert "[saved.capsule removeFromSuperview]" in src and "saved.capsule.userInteractionEnabled=NO" in src
    assert "applyToView:saved.capsule body:body radius:radius dark:dark config:self.config" in src
    buttons = src.split("- (void)rebuildContent {", 1)[1].split("- (void)mountInputs:", 1)[0]
    assert "LASystemActionOrder(actions,labels,root," in buttons and "LASystemActionTextColor(" in buttons
    assert buttons.count("button.backgroundColor=") == 1 and "colorWithRed:" not in buttons
    layout = src.split('NSUInteger count=self.buttons.count;', 1)[1].split('CGFloat h=MIN(y,', 1)[0]
    assert 'LAButtonStackWidth(w)' in src
    assert 'BOOL horizontal=count==2 && !self.actionSheet && available>0;' in layout
    assert 'if (a+b>available) horizontal=NO;' in layout and layout.count('sizeThatFits:') == 2
    assert 'leading+LAButtonSpacing' in layout and 'if (rtl) x=w-x-width;' in layout
    assert 'else row+=i*(LAButtonHeight+LAButtonSpacing);' in layout
    assert 'CGRectMake(x,row,width,LAButtonHeight)' in layout and 'horizontal ? 0 :' in layout
    assert "[alert dismissViewControllerAnimated:YES completion:^{ if (handler) handler(action); }]" in src
    common = src.split("static const char *LACommonBlockReason(", 1)[1].split("static const char *LAOverlayBlockReason(", 1)[0]
    assert 'if (!config.enabled) return "disabled";' in common and "LARequiresStockUI(alert)" in common
    print("[OK] Independent optical sliders, input capsules, UIKit button colors/order and unified master switch")


def check_detail_and_home_removal() -> None:
    src = (Path(ROOT) / "Sources/Tweak.m").read_text()
    redraw = src.split("- (void)rebuildContent {", 1)[1].split("- (void)mountInputs:", 1)[0]
    assert 'LAAttributedContent(alert,YES)' in redraw and 'LAAttributedContent(alert,NO)' in redraw
    getter = src.split("static NSAttributedString *LAAttributedContent(", 1)[1].split("static NSAttributedString *LARoundTitleImages(", 1)[0]
    assert getter.index('"_attributedTitle"') < getter.index('"attributedTitle"')
    assert getter.index('"_attributedMessage"') < getter.index('"attributedMessage"')
    assert '"_setAttributedTitle:",&gSetPrivateAttributedTitle' in src
    assert '"_setAttributedMessage:",&gSetPrivateAttributedMessage' in src
    assert 'return "unreadable-content";' in src
    assert "[source enumerateAttributesInRange:" in src and "if (!attributes[key])" in src
    text = src.split("static NSAttributedString *LAStyledAlertText(", 1)[1].split("static NSString *LAHomeActionKey(", 1)[0]
    assert "paragraph.alignment=NSTextAlignmentCenter;" in text
    assert "if (!heading && [original isKindOfClass:NSParagraphStyle.class])" in text
    assert "centered=[original mutableCopy]" in text and "centered.alignment=NSTextAlignmentCenter" in text
    assert "centered.lineBreakMode=NSLineBreakByWordWrapping" in text
    assert "copy.bounds=original.bounds;" in src and "NSAttachmentAttributeName value:copy" in src
    order = src.split("static NSArray<UIAlertAction *> *LAHomeRemovalOrder(", 1)[1].split("// Keep the original UITextField", 1)[0]
    assert "return @[remove,delete,cancel];" in order
    assert "LAHomeActionKey(action.title)" in order and "preferredStyle" not in order
    assert '"home-removal-order" : "mounted"' in src
    assert "homeRemoval ?: LASystemActionOrder" in redraw
    color = src.split("static UIColor *LASystemActionTextColor(", 1)[1].split("static NSAttributedString *", 1)[0]
    assert color.index("return UIColor.systemRedColor;") < color.index('LAReadObject(action,"_titleTextColor")')
    assert redraw.count("button.backgroundColor=") == 1
    print("[OK] Rich detail text and attachments, Home Screen removal order and destructive foreground")


def check_native_routes() -> None:
    root = Path(ROOT)
    src = (root / "Sources/Tweak.m").read_text()
    native = src.split("static LANativeParts *LAResolveNativeParts(", 1)[1].split("static BOOL LASharingNotification(", 1)[0]
    for required in ("_UIAlertControllerInterfaceActionGroupView", "_UIInterfaceActionGroupHeaderScrollView",
                     "_UIInterfaceActionRepresentationsSequenceView", 'LAReadObject(group,"backgroundView")',
                     'LAReadObject(group,"actionSequenceView")', "[actions isDescendantOfView:surface]",
                     "[header isDescendantOfView:surface]", "parts.decoration.userInteractionEnabled=NO",
                     "parts.backdrop.hidden=parts.backdropWasHidden", "[parts.decoration removeFromSuperview]"):
        assert required in native, required
    assert native.index("belowSubview:anchor") < native.index("backdrop.hidden=YES")
    assert re.search(r"if \(attached && !backdrop.hidden\) backdrop.hidden=YES", native)
    assert "prepareForDismissal" not in native and "dismissViewController" not in native
    teardown = src.split("static void LADidDisappear(", 1)[1].split("static void LAContentChanged(", 1)[0]
    assert teardown.index("gDidDisappear") < teardown.index("LARestoreNativeParts(alert)")
    route = src.split("static LAPane *LAApplyPresentation(", 1)[1].split("static void LAQueueRefresh(", 1)[0]
    assert route.index("LACommonBlockReason(") < route.index("LAOverlayBlockReason(")
    excluded = route.split("if (excluded) {", 1)[1].split("const char *blocked=", 1)[0]
    assert 'strcmp(excluded,"location-native")==0' in excluded
    assert "LAApplyNativeParts(alert,config,map,&failure,config.desktopDiagnostics ? &backdropClass : NULL,&layoutReason)" in excluded
    assert 'excluded=failure;' in excluded
    for reason in ('location-host-unmatched', 'location-group-unmatched', 'location-header-unmatched',
                   'location-backdrop-hierarchy', 'location-backdrop-interactive', 'location-backdrop-transform',
                   'location-backdrop-bounds', 'location-backdrop-frame', 'location-map-geometry',
                   'location-decoration-unattached'):
        assert f'"{reason}"' in src
    assert "LAUseNativeRoute(alert,state,config,NO,excluded,backdropClass)" in excluded
    resolver = native.split("static void LARestoreNativeParts(", 1)[0]
    assert 'if (backdropClass) *backdropClass=object_getClassName(surface);' in resolver
    location, generic = resolver.split('    if (location) {', 1)[1].split('    } else {', 1)
    assert 'view.gestureRecognizers.count' in location and 'UIControl.class' in location
    assert 'UIBlurEffect' not in location and 'UIBlurEffect.class' in generic
    assert 'location ? [surface convertRect:bounds toView:parent] : surface.frame' in resolver
    assert 'LAResolveNativeParts(alert.viewIfLoaded,map!=nil,failure,backdropClass)' in native
    assert 'initWithFrame:glassFrame' in native
    assert '[map isDescendantOfView:next.backdrop]' in native
    assert '[next.backdrop isDescendantOfView:map]' in native
    mount = native.split('static UIView *LALocationGlassMount(', 1)[1].split('static void LASetHostHeight(', 1)[0]
    assert 'for (UIView *native in @[parts.header,parts.actions,map])' in mount
    assert 'CGFloat center=CGRectGetMidX(card);' in mount and 'LALocationGlassWidth(center,' in mount
    assert 'CGRectInset(card,-(width-CGRectGetWidth(card))/2,0)' in mount
    assert 'LALocationGlassFits(parent,window,target)' in mount and 'branch!=root' in mount
    assert 'view.layer.masksToBounds' in native and 'view.layer.mask' in native
    assert 'location-glass-centered' in native and 'location-width-clipped' in native
    assert '(!state.locationWidthLocked || state.locationUsesWideGlass)' in native
    assert 'if (attached && wideGlass) state.locationUsesWideGlass=YES;' in native
    assert 'LALocationFrame' not in src and 'LAScaleLocationGroup' not in src
    capsules = native.split('static void LAClearNativeActionCapsules(', 1)[1].split('static void LAPlayNativeLocationEntrance(', 1)[0]
    height = native.split('static BOOL LAExtendLocationBottom(',1)[1].split('static void LAClearNativeActionCapsules(',1)[0]
    assert 'LAResolveActionStrip(CGRectGetWidth(body)' in height and 'LAActionStripY(strip,' in capsules
    assert 'body.size.height=LAActionStripHeight(' in height and '*glassFrame=body;' in height
    assert 'body.origin' not in height and 'body.size.width=' not in height
    assert height.index('body.size.height=LAActionStripHeight(') < height.index('LACenterLocationCard(')
    center = native.split('static BOOL LACenterLocationCard(',1)[1].split('static void LAClearLocationDenial(',1)[0]
    assert 'window.windowScene.screen.coordinateSpace' in center
    assert center.count('LACenteredOrigin(')==2 and '*body=[parent convertRect:target fromView:window]' in center
    assert 'carrier==window' in center and 'parts.centerOriginal;' in native
    assert 'shift.tx+=goal.x-now.x;' in center and 'shift.ty+=goal.y-now.y;' in center
    assert 'LARestoreLocationCenter(parts);' in native and 'LAClearLocationDenial(parts);' in native
    denial = native.split('static BOOL LAUpdateLocationDenial(',1)[1].split('static void LARestoreLocationExtent(',1)[0]
    assert 'LAConfirmedActionSlot(row,occupied' in denial and 'LAActionStripY(strip,(unsigned)row)' in denial
    assert 'CGRectContainsPoint(v.bounds,[v convertPoint:point fromView:card])' in denial
    assert 'caption.text=denial.title;' in denial and 'caption.textColor=UIColor.systemRedColor;' in denial
    assert 'caption.userInteractionEnabled=NO;' in denial and 'caption.isAccessibilityElement=NO;' in denial
    assert 'location-centered-denial' in native and 'extended=LAUpdateLocationDenial(alert,parts,strip);' in native
    assert not re.search(r'sendActions|addTarget|handler|dismiss|actions\[', denial)
    assert 'LAActionStripTop(*strip)' in height and 'LARestoreLocationExtent(parts);' in native
    assert 'CGAffineTransformMake(1,0,0,sy,0,ty)' in height
    assert 'CGAffineTransformMake(1,0,0,1/sy,0,0)' in height
    assert not re.search(r'addTarget|sendActions|setTitleColor|addGestureRecognizer|removeFromSuperview', height)
    assert 'CALayer *host=card.layer' in capsules and 'insertSublayer:pill above:parts.glass.layer' in capsules
    assert 'LAPlanNativeCapsuleRows' not in src and 'LACapsuleRowEdit' not in src
    assert not re.search(r'LAActionLabelsInSequence|UILabel|title|sizeThatFits|\.transform\s*=', capsules)
    assert 'location-action-extended' in native and '[pill removeFromSuperlayer]' in capsules
    assert 'LAButtonCapsuleFill(dark)' in capsules and 'button.backgroundColor=LAButtonCapsuleFill(dark)' in src
    assert not re.search(r'UIVisualEffectView|setTitleColor|addTarget|sendActions', capsules)
    assert 'LAUpdateNativeActionCapsules(alert,parts,strip,dark)' in native
    assert 'location-action-area-pending' in native
    native_entry = native.split('static void LAPlayNativeLocationEntrance(', 1)[1].split('static void LARestoreNativeParts(', 1)[0]
    assert 'state.entryStarted || state.entryClosed' in native_entry
    assert 'carrier==window' in native_entry and 'isDescendantOfView:carrier' in native_entry
    assert 'LAPlayAlertEntrance(parts.entryLayer,YES)' in native_entry
    assert not re.search(r'\.(bounds|center|transform|frame)\s*=(?!=)', mount)
    assert not re.search(r'(map|group|header|actions|backdrop)\.(bounds|center|transform|frame)\s*=(?!=)', native)
    assert 'CGAffineTransformMakeScale' not in native and '[map removeFromSuperview]' not in native
    cc = shutil.which('cc') or shutil.which('clang')
    if not cc:
        raise RuntimeError('C compiler required for location glass geometry checks')
    with tempfile.TemporaryDirectory() as td:
        exe = str(Path(td) / 'location-glass')
        subprocess.run([cc, '-std=c11', '-Wall', '-Wextra', '-Werror', '-I', str(root / 'Sources'),
                        str(root / 'tools/test_location_glass.c'), '-lm', '-o', exe], check=True)
        subprocess.run([exe], check=True)
    did_appear = src.split('static void LADidAppear(',1)[1].split('static void LADidLayout(',1)[0]
    assert did_appear.index('state.locationWidthLocked=YES;') < did_appear.index('LAApplyPresentation(')
    assert 'animateAlongsideTransition' not in did_appear
    assert 'LATraceRoute(state,alert,config,"native-glass",layoutReason,backdropClass)' in excluded
    assert 'backdrop=%{public}s' in src
    assert "return nil;" in excluded and "root.hidden=YES" not in excluded
    apply = native.split('static BOOL LAApplyNativeParts(', 1)[1]
    assert apply.index("map.window!=next.group.window") < apply.index("[map convertRect:")
    assert height.index('sequence.window!=window') < height.index('[sequence convertRect:')
    assert "if (attached && map && !parts.mapRounded)" in native
    assert "map.layer.cornerRadius=parts.originalMapRadius;" in native
    assert "[map removeFromSuperview]" not in src
    assert route.index("LARestoreNativeParts(alert)") < route.index("[host addSubview:pane]")
    trace = src.split("static void LATraceRoute(", 1)[1].split("static void LAShowNative(", 1)[0]
    assert "!gDesktop || !config.desktopDiagnostics" in trace
    assert not re.search(r"alert\.(title|message|textFields|actions)|bundleIdentifier", trace)
    assert 'os_log_create("com.ning.liquidalert","desktop-route")' in src
    assert '"hooks-ready"' in src and '"restored","did-disappear"' in src
    prefs = plistlib.loads((root / "Prefs/Resources/Root.plist").read_bytes())["items"]
    assert [item["default"] for item in prefs if item.get("key") == "DesktopDiagnostics"] == [False]
    assert "#define LA_DEFAULT_DESKTOP_DIAGNOSTICS NO" in (root / "Sources/LiquidAlertConfig.h").read_text()
    assert sum(item.get("action") == "viewDesktopDiagnostics:" for item in prefs) == 1
    reporter = src.split("static void LARecordDesktopRoute(", 1)[1].split("static void LATraceRoute(", 1)[0]
    assert "recent.count>=24" in reporter and "LAGetConfig().desktopDiagnostics" in reporter
    assert "dispatch_async(queue" in reporter and "atomically:YES" in reporter
    assert "LARecordDesktopRoute([NSString stringWithFormat:" in trace
    settings = (root / "Prefs/LiquidAlertPrefsController.m").read_text()
    assert "readDataUpToLength:LA_DESKTOP_DIAGNOSTICS_MAX_BYTES+1" in settings
    assert "[self.navigationController pushViewController:controller animated:YES]" in settings
    assert settings.count("UIPasteboard.generalPasteboard.string=self.report;") == 1
    build = (root / "tools/build.py").read_text()
    prefs_link = build.split('"-bundle",', 1)[1].split("] + prefs_sources)", 1)[0]
    assert '"-framework", "CoreGraphics",' in prefs_link, "Settings bundle must link CoreGraphics for CGRectZero"
    print("[OK] Structured native backdrop, reversible teardown and opt-in on-device route diagnostics")


def main() -> None:
    check_c99_forward_decls()
    check_alert_lifecycle()
    check_native_routes()
    check_custom_appearance()
    check_detail_and_home_removal()
    check_plists()
    check_preferences_stub()
    check_glass_platter()
    check_clang_syntax()
    print("ALL_CHECKS_PASSED")


if __name__ == "__main__":
    main()
