// Modified for liquid 3D: rounded rectangle geometry, based on GlassPlatter df6eca8. See Vendor/GlassPlatter.
import Accelerate
import QuartzCore
import UIKit

/// Glass-only platter extracted from the hosted 27TabBar 0.2.50 appearance.
public final class L3GlassPlatterView: UIView {
    private static let darkEdgeGlow: [CGFloat] = [53, 38, 25, 10, 8, 7, 6, 5, 4, 4, 3, 3, 2, 2, 2, 1, 1]
    private static let lightEdgeGlow: [CGFloat] = [43, 30, 17, 6, 4, 3, 2, 2, 1, 1]
    private let platter = UIVisualEffectView(effect: nil)
    private var animator: UIViewPropertyAnimator?
    private var fillStyle: UIUserInterfaceStyle?
    var transparency: CGFloat = 25 {
        didSet { if transparency != oldValue { fillStyle = nil; setNeedsLayout() } }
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
    private struct EdgeTileKey: Hashable {
        let width, height: Int
        let bodyW, bodyH, bodyX, bodyY: Int
        let radiusQ, scaleQ: Int
        let dark: Bool
    }
    private struct ShadowTileKey: Hashable {
        let width, height: Int
        let barW, barH: Int
        let radiusQ: Int
    }
    private static var edgeCache: [EdgeTileKey: (shade: CGImage, glow: CGImage)] = [:]
    private static var edgeCacheOrder: [EdgeTileKey] = []
    private static var shadowCache: [ShadowTileKey: CGImage] = [:]
    private static var shadowCacheOrder: [ShadowTileKey] = []
    private static var memoryObserverInstalled = false
    private static func installMemoryObserverIfNeeded() {
        guard !memoryObserverInstalled else { return }
        memoryObserverInstalled = true
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { _ in
            edgeCache.removeAll(keepingCapacity: false)
            edgeCacheOrder.removeAll(keepingCapacity: false)
            shadowCache.removeAll(keepingCapacity: false)
            shadowCacheOrder.removeAll(keepingCapacity: false)
        }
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
        didSet { if cornerRadius != oldValue { setNeedsLayout() } }
    }
    public override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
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
        guard window != nil, bounds.width > 2, bounds.height > 2 else { return }
        updateFill()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let radius = min(max(cornerRadius, 0), min(bounds.width, bounds.height) / 2)
        if layer.cornerRadius != radius { layer.cornerRadius = radius }
        // Keep the outer rim and shadow visible; only the material body is clipped.
        layer.masksToBounds = false
        if platter.frame != bounds { platter.frame = bounds }
        if platter.layer.cornerRadius != radius { platter.layer.cornerRadius = radius }
        // Keep the material in the rounded body. A square effect superlayer must not show at the corners.
        platter.layer.masksToBounds = true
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
        fillStyle = nil
        if window == nil {
            animator?.stopAnimation(true)
            animator = nil
            platter.effect = nil
            edgeKey = nil; shadowKey = nil
            edgeGlowLayer.contents = nil; edgeShadeLayer.contents = nil
            shadowLayer.contents = nil; shadowLayer.mask = nil
        } else { setNeedsLayout() }
    }

    // Like LiquidAlert, scrub just the live effect. Never fade the text or rim.
    private func updateFill() {
        let style = traitCollection.userInterfaceStyle
        guard window != nil, style != fillStyle else { return }
        fillStyle = style
        animator?.stopAnimation(true)
        animator = nil
        let material: UIBlurEffect.Style = style == .dark ? .systemUltraThinMaterialDark : .systemUltraThinMaterialLight
        platter.effect = nil
        guard transparency < 100 else { return }
        let effect = UIBlurEffect(style: material)
        guard transparency > 0 else { platter.effect = effect; return }
        let a = UIViewPropertyAnimator(duration: 1, curve: .linear) { [weak target = self.platter] in
            target?.effect = effect
        }
        a.scrubsLinearly = true
        a.startAnimation()
        a.pauseAnimation()
        a.fractionComplete = 1 - transparency / 100
        animator = a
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
        Self.installMemoryObserverIfNeeded()
        let cacheKey = EdgeTileKey(
            width: tile.width,
            height: tile.height,
            bodyW: tile.trimX == 0 ? Int((body.width * scale).rounded()) : -1,
            bodyH: tile.trimY == 0 ? Int((body.height * scale).rounded()) : -1,
            bodyX: Int((body.minX * scale).rounded()),
            bodyY: Int((body.minY * scale).rounded()),
            radiusQ: Int((min(max(cornerRadius, 0), min(body.width, body.height) / 2) * scale * 4).rounded()),
            scaleQ: Int((scale * 10).rounded()),
            dark: dark
        )
        let shade: CGImage
        let glow: CGImage
        if let cached = Self.edgeCache[cacheKey] {
            shade = cached.shade
            glow = cached.glow
        } else {
            let images = Self.edgeImages(tile: tile, body: body, radius: cornerRadius, scale: scale, isDark: dark)
            guard let s = images.shade, let g = images.glow else { return }
            shade = s; glow = g
            if Self.edgeCacheOrder.count >= 4 {
                let oldest = Self.edgeCacheOrder.removeFirst()
                Self.edgeCache.removeValue(forKey: oldest)
            }
            Self.edgeCache[cacheKey] = (s, g)
            Self.edgeCacheOrder.append(cacheKey)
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
        shadowLayer.frame = bounds.insetBy(dx: -margin, dy: -margin)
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
        Self.installMemoryObserverIfNeeded()
        let sKey = ShadowTileKey(
            width: tile.width,
            height: tile.height,
            barW: Int((bar.width * scale).rounded()),
            barH: Int((bar.height * scale).rounded()),
            radiusQ: Int((corner * scale * 4).rounded())
        )
        let image: CGImage
        if let cached = Self.shadowCache[sKey] {
            image = cached
        } else {
            guard let rendered = Self.shadowImage(tile: tile, bar: bar, cornerRadius: corner, margin: margin, sigma: sigma,
                                                  offset: offset, opacity: 0.012, scale: scale) else { return }
            image = rendered
            if Self.shadowCacheOrder.count >= 4 {
                let oldest = Self.shadowCacheOrder.removeFirst()
                Self.shadowCache.removeValue(forKey: oldest)
            }
            Self.shadowCache[sKey] = rendered
            Self.shadowCacheOrder.append(sKey)
        }
        shadowKey = key
        shadowLayer.contentsScale = scale
        shadowLayer.contentsCenter = tile.center
        shadowLayer.contents = image
    }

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
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return (nil, nil) }
        var shade = [UInt8](repeating: 0, count: width * height * 4)
        var glow = [UInt8](repeating: 0, count: width * height * 4)
        let glowProfile = isDark ? darkEdgeGlow : lightEdgeGlow
        let radius = min(max(requestedRadius, 0), min(body.width, body.height) / 2) * scale
        let centerX = body.midX * scale, centerY = body.midY * scale
        let straightX = body.width * scale / 2 - radius
        let straightY = body.height * scale / 2 - radius
        func profile(_ values: [CGFloat], at depth: CGFloat) -> CGFloat {
            let position = depth - 0.5
            guard position < CGFloat(values.count - 1) else { return 0 }
            if position <= 0 { return values[0] }
            let index = Int(position)
            let fraction = position - CGFloat(index)
            return values[index] + (values[index + 1] - values[index]) * fraction
        }
        for y in 0..<height {
            let dy = CGFloat(y < height / 2 ? y : y + tile.trimY) + 0.5 - centerY
            for x in 0..<width {
                let dx = CGFloat(x < width / 2 ? x : x + tile.trimX) + 0.5 - centerX
                let qx = abs(dx) - straightX, qy = abs(dy) - straightY
                let sy: CGFloat = dy < 0 ? -1 : 1
                let normalX: CGFloat, normalY: CGFloat, distance: CGFloat
                if qx > 0 && qy > 0 {
                    let length = (qx * qx + qy * qy).squareRoot()
                    distance = length - radius
                    normalX = qx / length
                    normalY = sy * qy / length
                } else if qx > qy {
                    distance = qx - radius
                    normalX = 1
                    normalY = 0
                } else {
                    distance = qy - radius
                    normalX = 0
                    normalY = sy
                }
                if distance < -56 || distance > 3 { continue }
                let nx2 = normalX * normalX
                let side = nx2 * nx2 * nx2
                let vertical: CGFloat = normalY == 0 ? 0 : (normalX == 0 ? 1 : pow(normalY * normalY, 0.8))
                var shadeAlpha: CGFloat = 0
                var glowLevel: CGFloat = 0
                let inside = ngRimCoverage(distance, normalX: normalX, normalY: normalY)
                let near = ngRimCoverage(distance - 1, normalX: normalX, normalY: normalY)
                let far = ngRimCoverage(distance - 2, normalX: normalX, normalY: normalY)
                shadeAlpha = (near - inside) * (isDark ? 0.70 * side : 0.12 + 0.23 * side)
                    + (far - near) * (isDark ? 0.34 * side : 0.06 + 0.11 * side)
                if inside > 0 {
                    let depth = max(-distance, 0)
                    glowLevel = profile(glowProfile, at: depth) * vertical * inside
                    if normalY < 0 {
                        shadeAlpha += 0.016 * exp(-pow((depth - 33) / 18, 2)) * normalY * normalY * inside
                    }
                    if normalX != 0 { shadeAlpha += 0.021 * exp(-pow(depth / 35, 2)) * normalX * normalX * inside }
                }
                let offset = (y * width + x) * 4
                let shadeByte = UInt8(min(max(shadeAlpha, 0), 1) * 255)
                shade[offset + 3] = shadeByte
                let glowByte = UInt8(min(max(glowLevel, 0), 255))
                glow[offset] = glowByte
                glow[offset + 1] = glowByte
                glow[offset + 2] = glowByte
                glow[offset + 3] = glowByte
            }
        }
        func image(_ bytes: inout [UInt8]) -> CGImage? {
            bytes.withUnsafeMutableBytes { buffer -> CGImage? in
                CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                          space: space, bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)?.makeImage()
            }
        }
        return (image(&shade), image(&glow))
    }

    private static func shadowImage(tile: Tile, bar: CGSize, cornerRadius: CGFloat, margin: CGFloat, sigma: CGFloat, offset: CGFloat, opacity: CGFloat, scale: CGFloat) -> CGImage? {
        let width = tile.width, height = tile.height
        let rows = max(Int((bar.height * scale).rounded()), 1)
        guard width > 0, height > 0 else { return nil }
        let spread = max(sigma * scale, 0.5) * 2.0.squareRoot()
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
        var bytes = [UInt8](repeating: 0, count: height * width * 4)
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
                    bytes[start + i * 4] = UInt8(min(max(CGFloat(src[i]) * opacity, 0), 1) * 255 + 0.5)
                    src[i] = 0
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
                        line[column] = Float(0.5 * (erfc((x - end) / spread) - erfc((x - start) / spread)))
                    }
                }
                let lo = max(0, row + first), hi = min(height, row + last + 1)
                for pixel in lo..<hi {
                    var weight = weights[pixel - row - first]
                    let dest = base.advanced(by: (pixel % slots) * width)
                    vDSP_vsma(line, 1, &weight, dest, 1, dest, 1, vDSP_Length(width))
                }
                flush(lo)
            }
            for pixel in (rows + first)..<height { flush(pixel) }
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return bytes.withUnsafeMutableBytes { buffer -> CGImage? in
            CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
    }
}
