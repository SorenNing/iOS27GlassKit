#!/usr/bin/env python3
"""Verify hosted TabBar drag-lens two-step backdrop capture (no page text/icon bleed,
no pure-color fake overhang, dark-mode lightVeil fix, original Metal shader untouched).

On Linux: enforces generated source & manifest gates.
On macOS CI: extracts and compiles the actual production `blurPremultipliedBGRA` from
`Generated/I27TB_BackgroundCaptureDraw.swift` against real Apple Accelerate + CoreGraphics
and verifies light-mode, dark-mode, overhang ambient tint, rim sharpness, and edge safety.
"""
import hashlib
import json
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
FEATURE = ROOT / 'iOS27Animations/TabBarFeature'
GEN = FEATURE / 'Generated'

bg_draw = (GEN / 'I27TB_BackgroundCaptureDraw.swift').read_text()
vl_cap = (GEN / 'I27TB_ViewLayerCapture.swift').read_text()
renderer = (GEN / 'I27TB_TheseusRenderer.swift').read_text()
view = (GEN / 'I27TB_TheseusView.swift').read_text()
tabbar = (GEN / 'I27TB_TheseusTabBar.swift').read_text()
driver = (GEN / 'I27TB_DisplayLinkDriver.swift').read_text()
morph = (GEN / 'I27TB_LensMorph.swift').read_text()

# 1. Source gates
assert 'import Accelerate' in bg_draw
assert 'vImageBoxConvolve_ARGB8888' in bg_draw
assert 'vImage_Flags(kvImageEdgeExtend)' in bg_draw
assert 'backdropBlurRadius: CGFloat = 0' in bg_draw
assert 'backdropOverlay: ((CGContext, UIView) -> Void)? = nil' in bg_draw
assert 'backdropStripRegion: CGRect? = nil' in bg_draw
assert 'static func buildBackdropStrip(' in bg_draw
assert 'static func blitBackdropStrip(' in bg_draw
assert 'Self.blurPremultipliedBGRA(' in bg_draw
assert 'I27TBBackgroundCaptureDraw.blurPremultipliedBGRA(' in vl_cap
assert 'I27TBBackgroundCaptureDraw.blitBackdropStrip(' in vl_cap
assert 'backdropBlurRadius: ngBackdropBlurRadius' in renderer
assert 'backdropOverlay: ngBackdropOverlay' in renderer
assert 'backdropStripRegion: ngBackdropStripRegion?()' in renderer
assert 'computeHostedFrameSignature(' in renderer
assert 'ngDrawableStarved' in renderer
assert 'var ngBackdropBlurRadius: CGFloat = 0' in view
assert 'var ngBackdropOverlay: ((CGContext, UIView) -> Void)?' in view
assert 'var ngBackdropStripRegion: (() -> CGRect?)?' in view
assert 'func ngInvalidateBackdropStrip()' in view
assert 'glassView.ngBackdropBlurRadius = 16.0' in tabbar
assert 'self?.ngDrawHostedLensBackdrop(in: context, from: sourceView)' in tabbar
assert 'self?.ngHostedStripRegion()' in tabbar
assert 'glassView.setCaptureExcludedViews([self, ngExcludedBar].compactMap { $0 })' in tabbar
assert 'if ngUseHostPosition { theseusView?.setCaptureExcludedViews(exclusions) }' in tabbar
assert 'UIColor(white: dark ? 0.16 : 0.98, alpha: reduce ? 1.0 : 0.94)' in tabbar
assert 'context.setBlendMode(.plusLighter)' in tabbar
# 0.6.6 removes selectionView.layer.render from hosted backdrop to prevent double-refracted giant gray ellipse
assert 'selectionView.layer.render(in: context)' not in tabbar
# 0.6.6 fixed full-bar Metal viewport + GPU cache + 1x Retina clarity + QQ reparenting protection
assert 'performFixedViewportRender' in renderer
assert 'ngCachedFullSource' in renderer
assert 'ngFixedCanvasFrame' in tabbar
assert 'ngHostedNoWeightJump' in tabbar
assert 'ngBeginReparenting' in tabbar
assert 'drawScaledBackdropStrip' in bg_draw and 'drawScaledBackdropStrip' in vl_cap
# Hosted refraction + anti-wobble gates: lens sits above itemsContainerView with full item refraction,
# while disabling hosted item-twin scaling, bar lift, and vertical press stretch wobble.
assert 'contentView.bringSubviewToFront(glassView)' in tabbar
assert 'glassView.captureItemLayer = { [weak self] context, sourceView in' in tabbar
assert 'config.lensChain?.itemWarp = 0' not in tabbar
assert 'config.lensChain?.itemLensing = 0' not in tabbar
assert 'private func setLensItemProgress(_ progress: CGFloat) {\n        lensItemProgress = progress\n        guard !ngUseHostPosition else { return }' in tabbar
assert 'private func startLensStretch() {\n        guard !ngUseHostPosition else { return }' in tabbar
assert 'private func setBarLifted(_ lifted: Bool) {\n        guard !ngUseHostPosition else { return }' in tabbar
# 120Hz ProMotion frame-rate gates
assert 'UIScreen.main.maximumFramesPerSecond' in driver
assert 'framesPerSecond: .max' in morph
assert 'framesPerSecond: continuousUpdate ? .max' in renderer

# 2. Original Metal shader must remain byte-identical to upstream 0.5
manifest = json.loads((FEATURE / 'source-manifest.json').read_text())
shader_rel = 'Vendor/Theseus/Sources/Theseus/Shaders/TheseusShaders.metal'
shader_bytes = (FEATURE / 'Upstream' / shader_rel).read_bytes()
assert hashlib.sha256(shader_bytes).hexdigest() == manifest['files'][shader_rel]

# 3. Both CI workflows must run this regression
for wf in ('.github/workflows/build-roothide.yml', '.github/workflows/build-arm64-rootless.yml'):
    assert 'tests/tabbar-lens-backdrop-regression.py' in (ROOT / wf).read_text(), wf

print('PASS hosted lens two-step backdrop source gates & unmodified shader check', flush=True)

if not shutil.which('xcrun'):
    print('SKIP macOS Accelerate/CoreGraphics production pixel regression: requires macOS xcrun; NOT executed locally')
    sys.exit(0)

# Extract exact production blurPremultipliedBGRA, alignedStripRect, and blitBackdropStrip from Generated/I27TB_BackgroundCaptureDraw.swift
start = bg_draw.index('static func blurPremultipliedBGRA(')
end = bg_draw.index('\n    func invalidate()', start)
prod_blur = bg_draw[start:end]

align_start = bg_draw.index('static func alignedStripRect(')
align_end = bg_draw.index('\n    static func buildBackdropStrip(', align_start)
prod_align = bg_draw[align_start:align_end]

blit_start = bg_draw.index('static func blitBackdropStrip(')
blit_end = bg_draw.rindex('\n}')
prod_blit = bg_draw[blit_start:blit_end]

swift_harness = f'''import Accelerate
import CoreGraphics
import Foundation

final class I27TBCachedBackdropStrip {{
    let region: CGRect
    let width: Int
    let height: Int
    let bytesPerRow: Int
    let pixels: [UInt8]
    init(region: CGRect, width: Int, height: Int, bytesPerRow: Int, pixels: [UInt8]) {{
        self.region = region
        self.width = width
        self.height = height
        self.bytesPerRow = bytesPerRow
        self.pixels = pixels
    }}
}}

enum ProductionBlurHarness {{
    {prod_blur}
    {prod_align}
    {prod_blit}
}}

func makeBGRA(width: Int, height: Int) -> (CGContext, UnsafeMutableRawPointer, Int) {{
    let bpr = width * 4
    let raw = calloc(height, bpr)!
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    let ctx = CGContext(data: raw, width: width, height: height, bitsPerComponent: 8,
                        bytesPerRow: bpr, space: space, bitmapInfo: info)!
    return (ctx, raw, bpr)
}}

func pixelBGRA(_ raw: UnsafeMutableRawPointer, bpr: Int, x: Int, y: Int) -> (r: Double, g: Double, b: Double) {{
    let p = raw.assumingMemoryBound(to: UInt8.self)
    let o = y * bpr + x * 4
    return (Double(p[o + 2]), Double(p[o + 1]), Double(p[o]))
}}

func runScene(dark: Bool) {{
    let w = 220, h = 176
    let (ctx, raw, bpr) = makeBGRA(width: w, height: h)
    defer {{ free(raw) }}

    // UIKit top-down coordinate system matching BackgroundCaptureDraw (effectiveScale = 1.5)
    ctx.saveGState()
    ctx.setFillColor(red: dark ? 22.0/255.0 : 1.0, green: dark ? 22.0/255.0 : 1.0,
                     blue: dark ? 26.0/255.0 : 1.0, alpha: 1.0)
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.translateBy(x: 0, y: CGFloat(h))
    ctx.scaleBy(x: 1.5, y: -1.5)

    // Draw high-contrast sharp text stripes & vivid red icon right under the bar & overhang
    let textLuma: CGFloat = dark ? 245.0/255.0 : 0.0
    ctx.setFillColor(red: textLuma, green: textLuma, blue: textLuma, alpha: 1.0)
    for row in stride(from: 24.0, to: 60.0, by: 12.0) {{
        ctx.fill(CGRect(x: 10, y: row, width: 120, height: 6))
    }}
    // Vivid red app icon extending across bottom bar edge into the overhang
    ctx.setFillColor(red: 245.0/255.0, green: 35.0/255.0, blue: 95.0/255.0, alpha: 1.0)
    ctx.fill(CGRect(x: 12, y: 62, width: 46, height: 46))

    // Negative control: verify old unblurred semi-transparent capture WOULD leak > 45/255 contrast!
    let pDarkBefore = pixelBGRA(raw, bpr: bpr, x: 40, y: 40)
    let pLightBefore = pixelBGRA(raw, bpr: bpr, x: 40, y: 49)
    let rawContrast = abs(pDarkBefore.r - pLightBefore.r)
    let oldLeakedContrast = rawContrast * (1.0 - 0.75) * (1.0 - (dark ? 0.76 : 0.22))
    precondition(rawContrast > 200.0, "Negative control failed: scene must have sharp text contrast")
    if !dark {{
        precondition(oldLeakedContrast > 40.0, "Negative control failed: old light leak should exceed 40/255")
    }}

    // Step 1: production 3-pass vImage blur (sigma = 16pt, effectiveScale = 1.5)
    var scratch: [UInt8] = []
    ProductionBlurHarness.blurPremultipliedBGRA(raw, width: w, height: h, bytesPerRow: bpr,
                                                sigmaPoints: 16.0, effectiveScale: 1.5, scratch: &scratch)

    // Step 2: hosted platter overlay (matches ngDrawHostedLensBackdrop exactly)
    let platterRect = CGRect(x: 8, y: 20, width: 180, height: 64)
    let platterPath = CGPath(roundedRect: platterRect, cornerWidth: 32, cornerHeight: 32, transform: nil)
    let tone: CGFloat = dark ? 0.16 : 0.98
    ctx.addPath(platterPath)
    ctx.setFillColor(red: tone, green: tone, blue: tone, alpha: 0.94)
    ctx.fillPath()
    // Crisp bar outline rim (models barEdgeShadeLayer)
    ctx.addPath(platterPath)
    ctx.setStrokeColor(red: dark ? 0.45 : 0.70, green: dark ? 0.45 : 0.70, blue: dark ? 0.48 : 0.72, alpha: 1.0)
    ctx.setLineWidth(1.5)
    ctx.strokePath()
    ctx.restoreGState()

    // Check 1a: interior leak across sharp text stripes, strictly inside the
    // straight capsule body (left semicircle ends at x=(8+32)*1.5=60px; rim at y=30px).
    var minTL = 255.0, maxTL = 0.0
    for y in 38..<78 {{
        for x in 65..<160 {{
            let px = pixelBGRA(raw, bpr: bpr, x: x, y: y)
            let l = 0.2126 * px.r + 0.7152 * px.g + 0.0722 * px.b
            minTL = min(minTL, l)
            maxTL = max(maxTL, l)
        }}
    }}
    let textSpread = maxTL - minTL
    precondition(textSpread < 5.0, "Interior text stripes leaked! dark=\\(dark) textSpread=\\(textSpread)")

    // Check 1b: full interior mean tone & bounded ambient variation (incl. over red icon x=65..87, y=93..116)
    var minL = 255.0, maxL = 0.0, sumL = 0.0, cnt = 0.0
    for y in 42..<116 {{
        for x in 65..<160 {{
            let px = pixelBGRA(raw, bpr: bpr, x: x, y: y)
            let l = 0.2126 * px.r + 0.7152 * px.g + 0.0722 * px.b
            minL = min(minL, l)
            maxL = max(maxL, l)
            sumL += l
            cnt += 1
        }}
    }}
    let spread = maxL - minL
    let meanL = sumL / cnt
    precondition(spread < 12.0, "Interior variation too high! dark=\\(dark) spread=\\(spread)")
    if dark {{
        precondition(meanL >= 32.0 && meanL <= 55.0, "Dark platter tone wrong: \\(meanL)")
    }} else {{
        precondition(meanL >= 240.0 && meanL <= 253.0, "Light platter tone wrong: \\(meanL)")
    }}

    // Check 2: overhang outside bar bottom (pt y=88..96 -> px y=132..144) has real red ambient tint
    // near red icon (px x=35..70) vs neutral far right (px x=165..200) -> NOT pure solid color!
    let redOverhang = pixelBGRA(raw, bpr: bpr, x: 52, y: 138)
    let rightOverhang = pixelBGRA(raw, bpr: bpr, x: 180, y: 138)
    let redDelta = redOverhang.r - redOverhang.b
    let rightDelta = abs(rightOverhang.r - rightOverhang.b)
    precondition(redDelta > 20.0, "Overhang lost real ambient page tint! dark=\\(dark) redDelta=\\(redDelta)")
    precondition(rightDelta < 5.0, "Right overhang unexpectedly tinted: \\(rightDelta)")

    // Check 3: bar bottom rim stays sharp across the outline for Metal refraction
    let insideRim = pixelBGRA(raw, bpr: bpr, x: 120, y: 120)
    let onRim = pixelBGRA(raw, bpr: bpr, x: 120, y: 126)
    let rimStep = abs(insideRim.r - onRim.r)
    precondition(rimStep > 25.0, "Bar rim lost sharpness for refraction! dark=\\(dark) rimStep=\\(rimStep)")

    print("PASS scene dark=\\(dark): interiorMean=\\(String(format: "%.1f", meanL)) interiorSpread=\\(String(format: "%.2f", spread)) overhangRedDelta=\\(String(format: "%.1f", redDelta)) rimStep=\\(String(format: "%.1f", rimStep))")
}}

runScene(dark: false)
runScene(dark: true)

// Safety checks: degenerate sizes and varying scales
do {{
    var scratch: [UInt8] = []
    var tiny = [UInt8](repeating: 128, count: 2 * 2 * 4)
    tiny.withUnsafeMutableBytes {{ raw in
        ProductionBlurHarness.blurPremultipliedBGRA(raw.baseAddress!, width: 2, height: 2, bytesPerRow: 8,
                                                    sigmaPoints: 16.0, effectiveScale: 1.5, scratch: &scratch)
    }}
    precondition(tiny.allSatisfy {{ $0 == 128 }}, "2x2 guard must no-op cleanly")
    for scale in [CGFloat(1.0), CGFloat(1.5), CGFloat(3.0)] {{
        var buf = [UInt8](repeating: 200, count: 80 * 60 * 4)
        buf.withUnsafeMutableBytes {{ raw in
            ProductionBlurHarness.blurPremultipliedBGRA(raw.baseAddress!, width: 80, height: 60, bytesPerRow: 80 * 4,
                                                        sigmaPoints: 16.0, effectiveScale: scale, scratch: &scratch)
        }}
        precondition(buf[0] >= 198 && buf[0] <= 202, "Uniform buffer drifted at scale \\(scale): \\(buf[0])")
    }}
    print("PASS edge-case & multi-scale Accelerate vImage blur safety")
}}

// Production cached backdrop strip alignment & fast-blit crop/clamp verification
do {{
    let aligned = ProductionBlurHarness.alignedStripRect(CGRect(x: 10.3, y: 800.2, width: 400.1, height: 100.4), scale: 1.5)
    precondition(aligned.minX <= 10.3 && aligned.maxX >= 410.4, "alignedStripRect must cover source X bounds")
    precondition(aligned.minY <= 800.2 && aligned.maxY >= 900.6, "alignedStripRect must cover source Y bounds")

    let sw = 60, sh = 40, sbpr = sw * 4
    var spix = [UInt8](repeating: 0, count: sh * sbpr)
    for y in 0..<sh {{
        for x in 0..<sw {{
            let o = y * sbpr + x * 4
            spix[o] = UInt8((x * 3) & 255)
            spix[o + 1] = UInt8((y * 5) & 255)
            spix[o + 2] = UInt8((x + y) & 255)
            spix[o + 3] = 255
        }}
    }}
    let strip = I27TBCachedBackdropStrip(region: CGRect(x: 0, y: 100, width: 40, height: 40.0 / 1.5),
                                         width: sw, height: sh, bytesPerRow: sbpr, pixels: spix)
    // Interior crop at offset (x=10pt -> 15px, y=104pt -> 6px)
    let dw = 20, dh = 12, dbpr = dw * 4
    var dst = [UInt8](repeating: 0, count: dh * dbpr)
    dst.withUnsafeMutableBytes {{ raw in
        ProductionBlurHarness.blitBackdropStrip(strip, region: CGRect(x: 10, y: 104, width: 20.0/1.5, height: 12.0/1.5),
                                                effectiveScale: 1.5, into: raw.baseAddress!, width: dw, height: dh, bytesPerRow: dbpr)
    }}
    precondition(dst[0] == UInt8((15 * 3) & 255) && dst[1] == UInt8((6 * 5) & 255), "interior blit pixel mismatch")
    // Left/right/out-of-bounds clamping must never crash and must repeat edge texels cleanly
    for ox in [CGFloat(-20), CGFloat(-200), CGFloat(35), CGFloat(200)] {{
        dst.withUnsafeMutableBytes {{ raw in
            ProductionBlurHarness.blitBackdropStrip(strip, region: CGRect(x: ox, y: 90, width: 20.0/1.5, height: 12.0/1.5),
                                                    effectiveScale: 1.5, into: raw.baseAddress!, width: dw, height: dh, bytesPerRow: dbpr)
        }}
        precondition(dst[3] == 255, "clamped edge alpha must remain 255")
    }}
    print("PASS production cached backdrop strip align + fast-blit edge-clamping")
}}
'''

with tempfile.TemporaryDirectory(prefix='tabbar-lens-backdrop-') as tmp:
    src = pathlib.Path(tmp) / 'main.swift'
    exe = pathlib.Path(tmp) / 'lens-backdrop-test'
    src.write_text(swift_harness)
    subprocess.run(['xcrun', 'swiftc', '-swift-version', '5', str(src), '-o', str(exe)], check=True)
    res = subprocess.run([str(exe)], capture_output=True, text=True, timeout=30)
    print(res.stdout, flush=True)
    if res.returncode != 0:
        print(res.stderr, file=sys.stderr, flush=True)
        raise SystemExit(res.returncode)
