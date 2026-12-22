// Modified for GlassSystemUI: rounded rectangle geometry, based on GlassPlatter df6eca8. See Vendor/GlassPlatter.
import Accelerate
import QuartzCore
import UIKit

/// Glass-only platter extracted from the hosted 27TabBar 0.2.50 appearance.
@objc(I27GSGlassPlatterView)
public final class I27GSGlassPlatterView: UIView {
    private static let darkEdgeGlow: [CGFloat] = [53, 38, 25, 10, 8, 7, 6, 5, 4, 4, 3, 3, 2, 2, 2, 1, 1]
    private static let lightEdgeGlow: [CGFloat] = [43, 30, 17, 6, 4, 3, 2, 2, 1, 1]
    private static let sRGBSpace: CGColorSpace? = CGColorSpace(name: CGColorSpace.sRGB)
    private static let darkBlurEffect = UIBlurEffect(style: .systemUltraThinMaterialDark)
    private static let lightBlurEffect = UIBlurEffect(style: .systemUltraThinMaterialLight)
    private static let maxCacheEntries = 24

    private struct EdgeCacheKey: Hashable {
        let tw, th, trimX, trimY: Int
        let bxQ, byQ, bwQ, bhQ: Int
        let radiusQ, scaleQ: Int
        let dark: Bool
    }
    private struct ShadowCacheKey: Hashable {
        let tw, th, trimX, trimY: Int
        let bwQ, bhQ, radiusQ, marginQ: Int
    }
    private static var edgeCache: [EdgeCacheKey: (shade: CGImage, glow: CGImage)] = [:]
    private static var edgeCacheOrder: [EdgeCacheKey] = []
    private static var shadowCache: [ShadowCacheKey: CGImage] = [:]
    private static var shadowCacheOrder: [ShadowCacheKey] = []
    private static var memWarningInstalled = false

    @objc private static func handleMemoryWarning() {
        edgeCache.removeAll(keepingCapacity: false)
        edgeCacheOrder.removeAll(keepingCapacity: false)
        shadowCache.removeAll(keepingCapacity: false)
        shadowCacheOrder.removeAll(keepingCapacity: false)
    }

    private static func installMemoryWarningObserverIfNeeded() {
        guard !memWarningInstalled else { return }
        memWarningInstalled = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleMemoryWarning),
            name: UIApplication.didReceiveMemoryWarningNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleMemoryWarning),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
    }

    private static func lookupEdgeCache(_ key: EdgeCacheKey) -> (shade: CGImage, glow: CGImage)? {
        guard let hit = edgeCache[key] else { return nil }
        if edgeCacheOrder.last != key, let idx = edgeCacheOrder.firstIndex(of: key) {
            edgeCacheOrder.remove(at: idx)
            edgeCacheOrder.append(key)
        }
        return hit
    }

    private static func storeEdgeCache(_ key: EdgeCacheKey, value: (shade: CGImage, glow: CGImage)) {
        installMemoryWarningObserverIfNeeded()
        if edgeCache[key] == nil {
            if edgeCacheOrder.count >= maxCacheEntries {
                let oldest = edgeCacheOrder.removeFirst()
                edgeCache.removeValue(forKey: oldest)
            }
            edgeCacheOrder.append(key)
        }
        edgeCache[key] = value
    }

    private static func lookupShadowCache(_ key: ShadowCacheKey) -> CGImage? {
        guard let hit = shadowCache[key] else { return nil }
        if shadowCacheOrder.last != key, let idx = shadowCacheOrder.firstIndex(of: key) {
            shadowCacheOrder.remove(at: idx)
            shadowCacheOrder.append(key)
        }
        return hit
    }

    private static func storeShadowCache(_ key: ShadowCacheKey, value: CGImage) {
        installMemoryWarningObserverIfNeeded()
        if shadowCache[key] == nil {
            if shadowCacheOrder.count >= maxCacheEntries {
                let oldest = shadowCacheOrder.removeFirst()
                shadowCache.removeValue(forKey: oldest)
            }
            shadowCacheOrder.append(key)
        }
        shadowCache[key] = value
    }

    private static func makeOwnedCGImage(buffer: UnsafeMutableRawPointer, count: Int, width: Int, height: Int, bitmapInfo: CGBitmapInfo, space: CGColorSpace) -> CGImage? {
        guard let provider = CGDataProvider(dataInfo: nil, data: buffer, size: count, releaseData: { _, data, _ in
            data.deallocate()
        }) else {
            buffer.deallocate()
            return nil
        }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    private let platter = UIVisualEffectView(effect: nil)
    private var lastGlow: Float = -1
    private var lastShade: Float = -1
    private var lastShadow: Float = -1

    @discardableResult
    func strengths(_ glow: Double, _ shade: Double, _ shadow: Double) -> Bool {
        let g = Float(glow / 100)
        let sh = Float(shade / 100)
        let sd = Float(shadow / 100)
        if abs(g - lastGlow) < 0.0005 && abs(sh - lastShade) < 0.0005 && abs(sd - lastShadow) < 0.0005 {
            return false
        }
        lastGlow = g; lastShade = sh; lastShadow = sd
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        edgeGlowLayer.opacity = g
        edgeShadeLayer.opacity = sh
        shadowLayer.opacity = sd
        CATransaction.commit()
        return true
    }

    private var animator: UIViewPropertyAnimator?
    private var fillStyle: UIUserInterfaceStyle?
    private var fillTransparency: CGFloat = -1
    var useScrubbedBlur: Bool = true
    var transparency: CGFloat = 25 {
        didSet { if abs(transparency - oldValue) > 0.01 { fillTransparency = -1; setNeedsLayout() } }
    }
    private let shadowLayer = CALayer()
    private let edgeShadeLayer = CALayer()
    private let edgeGlowLayer = CALayer()
    private struct EdgeKey: Equatable {
        let bounds, frame: CGRect
        let scale, radius: CGFloat
        let dark: Bool
    }
    private struct ShadowKey: Equatable {
        let bounds: CGRect
        let radius: CGFloat
    }
    private var edgeKey: EdgeKey?
    private var shadowKey: ShadowKey?

    // Keep both caps at native resolution. Only the middle of a constant strip
    // can expand. Short axes stay intact, even on a one-row menu.
    private struct Tile {
        let width, height, trimX, trimY: Int
        let center: CGRect
        init(_ size: CGSize, scale: CGFloat, cap: Int) {
            let w = Int((size.width * scale).rounded())
            let h = Int((size.height * scale).rounded())
            let tw = min(w, 2 * cap + 4), th = min(h, 2 * cap + 4)
            width = tw; height = th; trimX = w - tw; trimY = h - th
            let x = w > tw ? CGFloat(cap) / CGFloat(tw) : 0
            let y = h > th ? CGFloat(cap) / CGFloat(th) : 0
            center = CGRect(x: x, y: y, width: 1 - 2 * x, height: 1 - 2 * y)
        }
    }
    public var cornerRadius: CGFloat = 20 {
        didSet { if abs(cornerRadius - oldValue) > 0.05 { setNeedsLayout() } }
    }

    @discardableResult
    func configure(radius: Double, transparency newTransparency: Double, glow: Double, shade: Double, shadow: Double) -> Bool {
        var changed = false
        let r = CGFloat(radius)
        if abs(cornerRadius - r) > 0.05 {
            cornerRadius = r
            changed = true
        }
        if strengths(glow, shade, shadow) {
            changed = true
        }
        let t = CGFloat(newTransparency)
        if abs(transparency - t) > 0.01 {
            transparency = t
            changed = true
        }
        if edgeKey == nil || shadowKey == nil {
            changed = true
        }
        return changed
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    deinit {
        I27GSGlassPlatterView.stopAnimator(animator)
        animator = nil
    }

    private static func stopAnimator(_ animator: UIViewPropertyAnimator?) {
        guard let a = animator else { return }
        let cleanup = {
            switch a.state {
            case .active:
                a.stopAnimation(true)
            case .stopped:
                a.finishAnimation(at: .current)
            case .inactive:
                break
            @unknown default:
                break
            }
        }
        if Thread.isMainThread {
            cleanup()
        } else {
            DispatchQueue.main.async(execute: cleanup)
        }
    }

    private func setup() {
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        shadowLayer.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull()]
        layer.addSublayer(shadowLayer)
        layer.cornerCurve = .circular
        platter.layer.cornerCurve = .circular
        platter.isUserInteractionEnabled = false
        platter.clipsToBounds = true
        addSubview(platter)
        for edge in [edgeShadeLayer, edgeGlowLayer] {
            edge.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull()]
            layer.addSublayer(edge)
        }
        edgeGlowLayer.compositingFilter = "plusL"
        applyAppearance()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 2, bounds.height > 2 else { return }
        updateFill()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let radius = min(max(cornerRadius, 0), min(bounds.width, bounds.height) / 2)
        if layer.cornerRadius != radius { layer.cornerRadius = radius }
        // Keep the outer rim and shadow visible; only the material body is clipped.
        if layer.masksToBounds { layer.masksToBounds = false }
        if platter.frame != bounds { platter.frame = bounds }
        if platter.layer.cornerRadius != radius { platter.layer.cornerRadius = radius }
        // Keep the material in the rounded body. A square effect superlayer must not show at the corners.
        if !platter.layer.masksToBounds { platter.layer.masksToBounds = true }
        updateEdges()
        updateShadow()
        CATransaction.commit()
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) ||
            traitCollection.displayScale != previousTraitCollection?.displayScale {
            applyAppearance()
        }
    }

    private func applyAppearance() {
        edgeKey = nil
        setNeedsLayout()
        if window != nil && bounds.width > 2 && bounds.height > 2 {
            UIView.performWithoutAnimation {
                self.layoutIfNeeded()
            }
        }
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            let needsFill = (fillStyle != traitCollection.userInterfaceStyle || fillTransparency < 0) || (useScrubbedBlur && animator?.state != .active && transparency > 0 && transparency < 100)
            if edgeKey == nil || shadowKey == nil || needsFill {
                setNeedsLayout()
                layoutIfNeeded()
            }
        }
    }

    // Apply live UIBlurEffect directly with platter.alpha (no paused UIViewPropertyAnimator)
    // so there is zero first-frame flash, zero animator invalidation on scroll/dark mode,
    // and rims/shadows/text remain at full opacity.
    private func updateFill() {
        let style = traitCollection.userInterfaceStyle
        let clamped = min(max(transparency, 0), 100)
        if useScrubbedBlur {
            let needsAnimator = clamped > 0 && clamped < 100
            let animatorAlive = !needsAnimator || (animator != nil && animator?.state == .active)
            guard window != nil, (style != fillStyle || clamped != fillTransparency || !animatorAlive) else { return }
            fillStyle = style
            fillTransparency = clamped
            UIView.performWithoutAnimation {
                I27GSGlassPlatterView.stopAnimator(animator)
                animator = nil
                platter.alpha = 1
                platter.effect = nil
                guard clamped < 100 else { return }
                let effect = style == .dark ? Self.darkBlurEffect : Self.lightBlurEffect
                guard clamped > 0 else { platter.effect = effect; return }
                let a = UIViewPropertyAnimator(duration: 1, curve: .linear) { [weak target = self.platter] in
                    target?.effect = effect
                }
                a.scrubsLinearly = true
                a.startAnimation()
                a.pauseAnimation()
                a.fractionComplete = 1 - clamped / 100
                animator = a
            }
            return
        }
        guard style != fillStyle || clamped != fillTransparency else { return }
        fillStyle = style
        fillTransparency = clamped
        UIView.performWithoutAnimation {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if clamped >= 100 {
                platter.effect = nil
                platter.alpha = 0
            } else {
                platter.effect = style == .dark ? Self.darkBlurEffect : Self.lightBlurEffect
                platter.alpha = 1 - clamped / 100
            }
            CATransaction.commit()
        }
    }

    private func updateEdges() {
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : UIScreen.main.scale
        let raw = bounds.insetBy(dx: -1, dy: -1)
        var frame = raw
        if let window {
            let inWindow = convert(raw, to: window)
            if abs(inWindow.width - raw.width) < 0.01, abs(inWindow.height - raw.height) < 0.01 {
                let minX = floor(inWindow.minX * scale) / scale
                let minY = floor(inWindow.minY * scale) / scale
                let maxX = ceil(inWindow.maxX * scale) / scale
                let maxY = ceil(inWindow.maxY * scale) / scale
                frame = CGRect(x: raw.minX + minX - inWindow.minX, y: raw.minY + minY - inWindow.minY,
                               width: maxX - minX, height: maxY - minY)
            }
        }
        let dark = traitCollection.userInterfaceStyle == .dark
        let key = EdgeKey(bounds: bounds, frame: frame, scale: scale, radius: cornerRadius, dark: dark)
        guard key != edgeKey else { return }
        let body = bounds.offsetBy(dx: -frame.minX, dy: -frame.minY)
        // Both straight-edge profiles quantize to zero after 56 pixels.
        // Include the 1pt outer rim, pixel rounding and two guard pixels.
        let cap = Int(ceil(max(cornerRadius * scale, 56) + scale)) + 3
        let tile = Tile(frame.size, scale: scale, cap: cap)
        let cacheKey = EdgeCacheKey(
            tw: tile.width, th: tile.height, trimX: tile.trimX, trimY: tile.trimY,
            bxQ: Int((body.origin.x * 16).rounded()),
            byQ: Int((body.origin.y * 16).rounded()),
            bwQ: Int((body.size.width * 16).rounded()),
            bhQ: Int((body.size.height * 16).rounded()),
            radiusQ: Int((cornerRadius * 16).rounded()),
            scaleQ: Int((scale * 16).rounded()),
            dark: dark
        )
        let shade: CGImage
        let glow: CGImage
        if let cached = Self.lookupEdgeCache(cacheKey) {
            shade = cached.shade
            glow = cached.glow
        } else {
            let images = Self.edgeImages(tile: tile, body: body, radius: cornerRadius, scale: scale, isDark: dark)
            guard let s = images.shade, let g = images.glow else { return }
            shade = s; glow = g
            Self.storeEdgeCache(cacheKey, value: (s, g))
        }
        edgeKey = key
        edgeShadeLayer.frame = frame; edgeGlowLayer.frame = frame
        edgeShadeLayer.contentsCenter = tile.center; edgeGlowLayer.contentsCenter = tile.center
        edgeShadeLayer.contentsScale = scale
        edgeGlowLayer.contentsScale = scale
        edgeShadeLayer.contents = shade
        edgeGlowLayer.contents = glow
    }

    private func updateShadow() {
        let size = bounds.size
        let key = ShadowKey(bounds: bounds, radius: cornerRadius)
        guard key != shadowKey else { return }
        let sigma: CGFloat = 2.8
        let offset: CGFloat = 8.03
        let margin = (sigma * 3 + offset).rounded(.up)
        let targetFrame = bounds.insetBy(dx: -margin, dy: -margin)
        if shadowLayer.frame != targetFrame { shadowLayer.frame = targetFrame }
        // Use the actual bounds, with circle corners shared by material and shadow.
        let outer = shadowLayer.bounds
        let body = outer.insetBy(dx: margin, dy: margin)
        let corner = min(max(cornerRadius, 0), min(body.width, body.height) / 2)
        let outside = UIBezierPath(rect: outer)
        outside.append(UIBezierPath(roundedRect: body, cornerRadius: corner))
        let mask = (shadowLayer.mask as? CAShapeLayer) ?? CAShapeLayer()
        mask.frame = outer
        mask.path = outside.cgPath
        mask.fillRule = .evenOdd
        shadowLayer.mask = mask
        // Preserve the 2x shadow, its offset and the complete rounded ends.
        // 8 sigma leaves < 1e-14 coverage outside the retained blur margin.
        let scale: CGFloat = 2
        let cap = Int(ceil((margin + corner + abs(offset) + 8 * sigma) * scale)) + 2
        let tile = Tile(outer.size, scale: scale, cap: cap)
        let bar = CGSize(width: size.width - CGFloat(tile.trimX) / scale,
                         height: size.height - CGFloat(tile.trimY) / scale)
        let cacheKey = ShadowCacheKey(
            tw: tile.width, th: tile.height, trimX: tile.trimX, trimY: tile.trimY,
            bwQ: Int((bar.width * 16).rounded()),
            bhQ: Int((bar.height * 16).rounded()),
            radiusQ: Int((corner * 16).rounded()),
            marginQ: Int((margin * 16).rounded())
        )
        let image: CGImage
        if let cached = Self.lookupShadowCache(cacheKey) {
            image = cached
        } else {
            guard let built = Self.shadowImage(tile: tile, bar: bar, cornerRadius: corner, margin: margin, sigma: sigma,
                                               offset: offset, opacity: 0.012, scale: scale) else { return }
            image = built
            Self.storeShadowCache(cacheKey, value: built)
        }
        shadowKey = key
        shadowLayer.contentsScale = scale
        shadowLayer.contentsCenter = tile.center
        shadowLayer.contents = image
    }

    @inline(__always)
    static func ngRimCoverage(_ distance: CGFloat, normalX: CGFloat, normalY: CGFloat) -> CGFloat {
        let major = max(abs(normalX), abs(normalY))
        let minor = min(abs(normalX), abs(normalY))
        let outer = (major + minor) / 2
        let offset = abs(distance)
        if offset >= outer { return distance < 0 ? 1 : 0 }
        if offset <= (major - minor) / 2 || minor < 0.0001 {
            return min(max(0.5 - distance / major, 0), 1)
        }
        let tail = outer - offset
        let area = tail * tail / (2 * major * minor)
        return distance < 0 ? 1 - area : area
    }

    private static func edgeImages(tile: Tile, body: CGRect, radius requestedRadius: CGFloat, scale: CGFloat, isDark: Bool) -> (shade: CGImage?, glow: CGImage?) {
        let width = tile.width, height = tile.height
        guard width > 0, height > 0, let space = sRGBSpace else { return (nil, nil) }
        let pixelCount = width * height
        let byteCount = pixelCount * 4
        let shade32 = UnsafeMutablePointer<UInt32>.allocate(capacity: pixelCount)
        let glow32 = UnsafeMutablePointer<UInt32>.allocate(capacity: pixelCount)
        shade32.initialize(repeating: 0, count: pixelCount)
        glow32.initialize(repeating: 0, count: pixelCount)

        let glowProfile = isDark ? darkEdgeGlow : lightEdgeGlow
        let glowCountMinus1 = CGFloat(glowProfile.count - 1)
        let radius = min(max(requestedRadius, 0), min(body.width, body.height) / 2) * scale
        let centerX = body.midX * scale, centerY = body.midY * scale
        let straightX = body.width * scale / 2 - radius
        let straightY = body.height * scale / 2 - radius
        let halfW = width / 2
        let halfH = height / 2

        @inline(__always)
        func profile(_ values: [CGFloat], at depth: CGFloat) -> CGFloat {
            let position = depth - 0.5
            guard position < glowCountMinus1 else { return 0 }
            if position <= 0 { return values[0] }
            let index = Int(position)
            let fraction = position - CGFloat(index)
            return values[index] + (values[index + 1] - values[index]) * fraction
        }

        // Precompute per-column qx and vertical straight-edge shade byte (normalX=1, normalY=0, glow=0).
        var qxs = [CGFloat](repeating: 0, count: width)
        var vShade = [UInt8](repeating: 0, count: width)
        let vNearWeight: CGFloat = isDark ? 0.70 : 0.35
        let vFarWeight: CGFloat = isDark ? 0.34 : 0.17
        let hNearWeight: CGFloat = isDark ? 0.0 : 0.12
        let hFarWeight: CGFloat = isDark ? 0.0 : 0.06
        for x in 0..<width {
            let dx = CGFloat(x < halfW ? x : x + tile.trimX) + 0.5 - centerX
            let qx = abs(dx) - straightX
            qxs[x] = qx
            let dist = qx - radius
            if dist >= -56 && dist <= 3 {
                let inside = ngRimCoverage(dist, normalX: 1, normalY: 0)
                let near = ngRimCoverage(dist - 1, normalX: 1, normalY: 0)
                let far = ngRimCoverage(dist - 2, normalX: 1, normalY: 0)
                var sa = (near - inside) * vNearWeight + (far - near) * vFarWeight
                if inside > 0 {
                    let depth = max(-dist, 0)
                    let u = depth / 35
                    sa += 0.021 * exp(-(u * u)) * inside
                }
                vShade[x] = UInt8(min(max(sa, 0), 1) * 255)
            }
        }


        qxs.withUnsafeBufferPointer { qxBuf in
            vShade.withUnsafeBufferPointer { vShadeBuf in
                let qxBase = qxBuf.baseAddress!
                let vShadeBase = vShadeBuf.baseAddress!
                for y in 0..<height {
                    let dy = CGFloat(y < halfH ? y : y + tile.trimY) + 0.5 - centerY
                    let qy = abs(dy) - straightY
                    let sy: CGFloat = dy < 0 ? -1 : 1
                    let rowPixel = y * width

                    // Precompute horizontal straight-edge pixel (normalX=0, normalY=sy, dist=qy-radius).
                    let hDist = qy - radius
                    var hShade32: UInt32 = 0
                    var hGlow32: UInt32 = 0
                    if hDist >= -56 && hDist <= 3 {
                        let inside = ngRimCoverage(hDist, normalX: 0, normalY: sy)
                        let near = ngRimCoverage(hDist - 1, normalX: 0, normalY: sy)
                        let far = ngRimCoverage(hDist - 2, normalX: 0, normalY: sy)
                        var sa = (near - inside) * hNearWeight + (far - near) * hFarWeight
                        var gl: CGFloat = 0
                        if inside > 0 {
                            let depth = max(-hDist, 0)
                            gl = profile(glowProfile, at: depth) * inside
                            if sy < 0 {
                                let t = (depth - 33) / 18
                                sa += 0.016 * exp(-(t * t)) * inside
                            }
                        }
                        let sb = UInt32(UInt8(min(max(sa, 0), 1) * 255))
                        let gb = UInt32(UInt8(min(max(gl, 0), 255)))
                        hShade32 = sb << 24
                        hGlow32 = gb | (gb << 8) | (gb << 16) | (gb << 24)
                    }

                    if qy <= 0 {
                        // Straight vertical side + interior band: no corner pixels on this row.
                        if hShade32 == 0 && hGlow32 == 0 {
                            for x in 0..<width where qxBase[x] > qy {
                                let sb = vShadeBase[x]
                                if sb != 0 {
                                    shade32[rowPixel + x] = UInt32(sb) << 24
                                }
                            }
                        } else {
                            for x in 0..<width {
                                let qx = qxBase[x]
                                if qx > qy {
                                    let sb = vShadeBase[x]
                                    if sb != 0 {
                                        shade32[rowPixel + x] = UInt32(sb) << 24
                                    }
                                } else {
                                    if hShade32 != 0 { shade32[rowPixel + x] = hShade32 }
                                    if hGlow32 != 0 { glow32[rowPixel + x] = hGlow32 }
                                }
                            }
                        }
                    } else {
                        // Top/bottom band containing horizontal straight edge and rounded corners.
                        let minRad = max(radius - 56, 0)
                        let minDistSq = minRad * minRad
                        let maxRad = radius + 3
                        let maxDistSq = maxRad * maxRad
                        let qySq = qy * qy
                        for x in 0..<width {
                            let qx = qxBase[x]
                            if qx <= 0 {
                                if hShade32 != 0 { shade32[rowPixel + x] = hShade32 }
                                if hGlow32 != 0 { glow32[rowPixel + x] = hGlow32 }
                                continue
                            }
                            let lenSq = qx * qx + qySq
                            if lenSq < minDistSq || lenSq > maxDistSq { continue }
                            let length = lenSq.squareRoot()
                            let distance = length - radius
                            if distance < -56 || distance > 3 { continue }
                            let invLen = 1 / length
                            let normalX = qx * invLen
                            let normalY = sy * qy * invLen
                            let nx2 = normalX * normalX
                            let side = nx2 * nx2 * nx2
                            let inside = ngRimCoverage(distance, normalX: normalX, normalY: normalY)
                            let near = ngRimCoverage(distance - 1, normalX: normalX, normalY: normalY)
                            let far = ngRimCoverage(distance - 2, normalX: normalX, normalY: normalY)
                            var shadeAlpha = (near - inside) * (isDark ? 0.70 * side : 0.12 + 0.23 * side)
                                + (far - near) * (isDark ? 0.34 * side : 0.06 + 0.11 * side)
                            var glowLevel: CGFloat = 0
                            if inside > 0 {
                                let depth = max(-distance, 0)
                                let prof = profile(glowProfile, at: depth)
                                if prof > 0 {
                                    glowLevel = prof * pow(normalY * normalY, 0.8) * inside
                                }
                                if normalY < 0 {
                                    let t = (depth - 33) / 18
                                    if abs(t) < 5.0 {
                                        shadeAlpha += 0.016 * exp(-(t * t)) * normalY * normalY * inside
                                    }
                                }
                                let u = depth / 35
                                if u < 5.0 {
                                    shadeAlpha += 0.021 * exp(-(u * u)) * nx2 * inside
                                }
                            }
                            let sb = UInt32(UInt8(min(max(shadeAlpha, 0), 1) * 255))
                            if sb != 0 { shade32[rowPixel + x] = sb << 24 }
                            if glowLevel > 0 {
                                let gb = UInt32(UInt8(min(max(glowLevel, 0), 255)))
                                if gb != 0 { glow32[rowPixel + x] = gb | (gb << 8) | (gb << 16) | (gb << 24) }
                            }
                        }
                    }
                }
            }
        }

        let info = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
        let shadeImg = makeOwnedCGImage(buffer: UnsafeMutableRawPointer(shade32), count: byteCount, width: width, height: height, bitmapInfo: info, space: space)
        let glowImg = makeOwnedCGImage(buffer: UnsafeMutableRawPointer(glow32), count: byteCount, width: width, height: height, bitmapInfo: info, space: space)
        return (shadeImg, glowImg)
    }

    private static func shadowImage(tile: Tile, bar: CGSize, cornerRadius: CGFloat, margin: CGFloat, sigma: CGFloat, offset: CGFloat, opacity: CGFloat, scale: CGFloat) -> CGImage? {
        let width = tile.width, height = tile.height
        let rows = max(Int((bar.height * scale).rounded()), 1)
        guard width > 0, height > 0, let space = sRGBSpace else { return nil }
        let spread = max(sigma * scale, 0.5) * 2.0.squareRoot()
        let invSpread = 1.0 / spread
        let radius = min(max(cornerRadius, 0), min(bar.width, bar.height) / 2) * scale
        let left = margin * scale
        // The vertical kernel depends only on pixel - row, not on the image
        // dimensions. Accumulate a single horizontal scanline into its support.
        let top = (margin + offset) * scale
        let sd = max(sigma * scale, 0.5)
        let norm = 1 / (sd * (2 * CGFloat.pi).squareRoot())
        let first = Int(floor(top - 8 * sd)), last = Int(ceil(top + 8 * sd))
        let weights: [Float] = (first...last).map { delta in
            let d = (CGFloat(delta) - top) / sd
            return Float(norm * exp(-0.5 * d * d))
        }
        var line = [Float](repeating: 0, count: width)
        let slots = min(height, weights.count)
        var coverage = [Float](repeating: 0, count: slots * width)
        let byteCount = height * width * 4
        let bytesPtr = UnsafeMutablePointer<UInt8>.allocate(capacity: byteCount)
        bytesPtr.initialize(repeating: 0, count: byteCount)
        let halfHeight = bar.height * scale / 2
        let right = left + bar.width * scale
        var previous: CGFloat = -1
        coverage.withUnsafeMutableBufferPointer { output in
            guard let base = output.baseAddress else { return }
            // Flush each row as soon as its last contribution arrives.
            func flush(_ pixel: Int) {
                let src = base.advanced(by: (pixel % slots) * width)
                let start = pixel * width * 4 + 3
                for i in 0..<width {
                    let v = src[i]
                    if v > 0 {
                        bytesPtr[start + i * 4] = UInt8(min(max(CGFloat(v) * opacity, 0), 1) * 255 + 0.5)
                        src[i] = 0
                    }
                }
            }
            for row in 0..<rows {
                let y = max(0, abs(CGFloat(row) + 0.5 - halfHeight) - (halfHeight - radius))
                if y != previous {
                    previous = y
                    let half = max(radius * radius - y * y, 0).squareRoot()
                    let start = left + radius - half, end = right - radius + half
                    for column in 0..<width {
                        let x = CGFloat(column) + 0.5
                        let uStart = (x - start) * invSpread
                        let uEnd = (x - end) * invSpread
                        if uStart <= -6.0 || uEnd >= 6.0 {
                            line[column] = 0
                        } else if uStart >= 6.0 && uEnd <= -6.0 {
                            line[column] = 1
                        } else {
                            let eEnd: Double = uEnd <= -6.0 ? 2.0 : erfc(Double(uEnd))
                            let eStart: Double = uStart >= 6.0 ? 0.0 : erfc(Double(uStart))
                            line[column] = Float(0.5 * (eEnd - eStart))
                        }
                    }
                }
                let lo = max(0, row + first), hi = min(height, row + last + 1)
                for pixel in lo..<hi {
                    var weight = weights[pixel - row - first]
                    if weight == 0 { continue }
                    let dest = base.advanced(by: (pixel % slots) * width)
                    vDSP_vsma(line, 1, &weight, dest, 1, dest, 1, vDSP_Length(width))
                }
                flush(lo)
            }
            for pixel in (rows + first)..<height { flush(pixel) }
        }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        return makeOwnedCGImage(buffer: UnsafeMutableRawPointer(bytesPtr), count: byteCount, width: width, height: height, bitmapInfo: info, space: space)
    }
}
