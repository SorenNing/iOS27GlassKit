import Accelerate
import QuartzCore
import UIKit

/// Glass-only platter extracted from the hosted 27TabBar 0.2.50 appearance.
@objc(I27EMMenuGlassPlatterView)
final class I27EMMenuGlassPlatterView: UIView {
    private static let bodyInset: CGFloat = 2.0 / 3.0
    private static let chromeSideInset: CGFloat = 1.0 / 3.0
    private static let chromeOutset: CGFloat = 1.0 / 6.0
    private var chromeRect: CGRect { bounds.insetBy(dx: Self.chromeSideInset, dy: -Self.chromeOutset) }
    private static let darkEdgeGlow: [CGFloat] = [53, 38, 25, 10, 8, 7, 6, 5, 4, 4, 3, 3, 2, 2, 2, 1, 1]
    private static let lightEdgeGlow: [CGFloat] = [43, 30, 17, 6, 4, 3, 2, 2, 1, 1]
    private let platter = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialLight))
    private var menuStyle: UIUserInterfaceStyle = .light

    func setMenuAppearance(dark: Bool) {
        let style: UIUserInterfaceStyle = dark ? .dark : .light
        guard style != menuStyle else { return }
        menuStyle = style
        platter.overrideUserInterfaceStyle = style
        platter.effect = UIBlurEffect(style: dark ? .systemUltraThinMaterialDark : .systemUltraThinMaterialLight)
        applyAppearance()
    }

    private let shadowLayer = CALayer()
    private let edgeShadeLayer = CALayer()
    private let edgeGlowLayer = CALayer()
    private var edgeKey: [CGFloat]?
    private var shadowSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        shadowLayer.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull()]
        layer.addSublayer(shadowLayer)
        platter.overrideUserInterfaceStyle = .light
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

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > bounds.height, bounds.height > 2 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let body = chromeRect.insetBy(dx: Self.bodyInset, dy: Self.bodyInset)
        platter.frame = body
        platter.layer.cornerRadius = body.height / 2
        updateEdges()
        updateShadow()
        CATransaction.commit()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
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

    private func updateEdges() {
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : UIScreen.main.scale
        let raw = chromeRect.insetBy(dx: -1, dy: -1)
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
        edgeShadeLayer.frame = frame
        edgeGlowLayer.frame = frame
        let dark = menuStyle == .dark
        let key: [CGFloat] = [chromeRect.width, chromeRect.height, frame.width, frame.height,
                              frame.minX, frame.minY, scale, dark ? 1 : 0]
        guard key != edgeKey else { return }
        edgeKey = key
        let body = chromeRect.insetBy(dx: Self.bodyInset, dy: Self.bodyInset)
            .offsetBy(dx: -frame.minX, dy: -frame.minY)
        let images = Self.edgeImages(size: frame.size, body: body, scale: scale, isDark: dark, antialias: true)
        edgeShadeLayer.contentsScale = scale
        edgeGlowLayer.contentsScale = scale
        edgeShadeLayer.contents = images.shade
        edgeGlowLayer.contents = images.glow
    }

    private func updateShadow() {
        let size = bounds.size
        guard size != shadowSize else { return }
        shadowSize = size
        let sigma: CGFloat = 2.8
        let offset: CGFloat = 8.03
        let margin = (sigma * 3 + offset).rounded(.up)
        shadowLayer.frame = bounds.insetBy(dx: -margin, dy: -margin)
        shadowLayer.contentsScale = 2
        shadowLayer.contents = Self.shadowImage(bar: size, margin: margin, sigma: sigma,
                                                offset: offset, opacity: 0.012, scale: 2)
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

    private static func edgeImages(size: CGSize, body: CGRect, scale: CGFloat, isDark: Bool, antialias: Bool = false) -> (shade: CGImage?, glow: CGImage?) {
        let width = Int((size.width * scale).rounded()), height = Int((size.height * scale).rounded())
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return (nil, nil) }
        var shade = [UInt8](repeating: 0, count: width * height * 4)
        var glow = [UInt8](repeating: 0, count: width * height * 4)
        let glowProfile = isDark ? darkEdgeGlow : lightEdgeGlow
        let radius = body.height * scale / 2
        let centerX = body.midX * scale, centerY = body.midY * scale
        let straight = body.width * scale / 2 - radius
        func profile(_ values: [CGFloat], at depth: CGFloat) -> CGFloat {
            let position = depth - 0.5
            guard position < CGFloat(values.count - 1) else { return 0 }
            if position <= 0 { return values[0] }
            let index = Int(position)
            let fraction = position - CGFloat(index)
            return values[index] + (values[index + 1] - values[index]) * fraction
        }
        for y in 0..<height {
            for x in 0..<width {
                let dx = CGFloat(x) + 0.5 - centerX, dy = CGFloat(y) + 0.5 - centerY
                let qx = abs(dx) - straight, qy = abs(dy)
                var normalX: CGFloat = 0, normalY: CGFloat = dy < 0 ? -1 : 1
                var distance: CGFloat
                if qx > 0 {
                    let length = max((qx * qx + qy * qy).squareRoot(), 0.0001)
                    distance = length - radius
                    normalX = qx / length
                    normalY = (dy < 0 ? -1 : 1) * qy / length
                } else {
                    distance = qy - radius
                }
                let side = pow(normalX * normalX, 3)
                let vertical = pow(normalY * normalY, 0.8)
                var shadeAlpha: CGFloat = 0
                var glowLevel: CGFloat = 0
                if antialias {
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
                        shadeAlpha += 0.021 * exp(-pow(depth / 35, 2)) * normalX * normalX * inside
                    }
                } else if distance >= 0 {
                    if distance < 1 {
                        shadeAlpha = isDark ? 0.70 * side : 0.12 + 0.23 * side
                    } else if distance < 2 {
                        shadeAlpha = isDark ? 0.34 * side : 0.06 + 0.11 * side
                    }
                } else {
                    let depth = -distance
                    glowLevel = profile(glowProfile, at: depth) * vertical
                    if normalY < 0 {
                        shadeAlpha = 0.016 * exp(-pow((depth - 33) / 18, 2)) * normalY * normalY
                    }
                    shadeAlpha += 0.021 * exp(-pow(depth / 35, 2)) * normalX * normalX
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

    static func shadowImage(bar: CGSize, margin: CGFloat, sigma: CGFloat, offset: CGFloat, opacity: CGFloat, scale: CGFloat) -> CGImage? {
        let width = Int(((bar.width + 2 * margin) * scale).rounded())
        let height = Int(((bar.height + 2 * margin) * scale).rounded())
        let rows = max(Int((bar.height * scale).rounded()), 1)
        guard width > 0, height > 0 else { return nil }
        let spread = max(sigma * scale, 0.5) * 2.0.squareRoot()
        let radius = bar.height * scale / 2
        let left = margin * scale
        var horizontal = [Float](repeating: 0, count: rows * width)
        for row in 0..<rows {
            let y = CGFloat(row) + 0.5 - radius
            let half = max(radius * radius - y * y, 0).squareRoot()
            let start = left + radius - half
            let end = left + bar.width * scale - radius + half
            for column in 0..<width {
                let x = CGFloat(column) + 0.5
                horizontal[row * width + column] = Float(0.5 * (erfc((x - end) / spread) - erfc((x - start) / spread)))
            }
        }
        let top = (margin + offset) * scale
        let norm = 1 / (max(sigma * scale, 0.5) * (2 * CGFloat.pi).squareRoot())
        var vertical = [Float](repeating: 0, count: height * rows)
        for pixel in 0..<height {
            for row in 0..<rows {
                let distance = (CGFloat(pixel) - CGFloat(row) - top) / max(sigma * scale, 0.5)
                vertical[pixel * rows + row] = Float(norm * exp(-0.5 * distance * distance))
            }
        }
        var coverage = [Float](repeating: 0, count: height * width)
        vDSP_mmul(vertical, 1, horizontal, 1, &coverage, 1, vDSP_Length(height), vDSP_Length(width), vDSP_Length(rows))
        var bytes = [UInt8](repeating: 0, count: height * width * 4)
        for index in 0..<(height * width) {
            bytes[index * 4 + 3] = UInt8(min(max(CGFloat(coverage[index]) * opacity, 0), 1) * 255 + 0.5)
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return bytes.withUnsafeMutableBytes { buffer -> CGImage? in
            CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
    }
}
