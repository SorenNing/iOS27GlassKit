import Accelerate
import Metal
import QuartzCore
import UIKit

/// Captures with `layer.render(in:)` into a reused bitmap, copied into one of
/// three textures so a frame still on the GPU never sees the next one's pixels.
final class I27TBBackgroundCaptureDraw {

    private final class I27TBCaptureResources {
        let width: Int
        let height: Int
        let byteCost: Int
        let context: CGContext
        let textures: [MTLTexture]
        var textureIndex = 0
        var lastUsed: UInt64

        init?(device: MTLDevice, width: Int, height: Int, colorSpace: CGColorSpace, lastUsed: UInt64) {
            let (pixels, pixelsOverflow) = width.multipliedReportingOverflow(by: height)
            let (byteCost, bytesOverflow) = pixels.multipliedReportingOverflow(by: 16)
            guard !pixelsOverflow, !bytesOverflow else { return nil }
            guard let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
            ) else { return nil }
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
            descriptor.usage = .shaderRead
            descriptor.storageMode = .shared
            var textures: [MTLTexture] = []
            for _ in 0..<3 {
                guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
                textures.append(texture)
            }
            self.width = width
            self.height = height
            self.byteCost = byteCost
            self.context = context
            self.textures = textures
            self.lastUsed = lastUsed
        }
    }

    final class I27TBCachedBackdropStrip {
        weak var sourceView: UIView?
        let region: CGRect
        let effectiveScale: CGFloat
        let width: Int
        let height: Int
        let bytesPerRow: Int
        let pixels: [UInt8]
        let blurRadius: CGFloat
        let isDark: Bool

        init(sourceView: UIView, region: CGRect, effectiveScale: CGFloat, width: Int, height: Int,
             bytesPerRow: Int, pixels: [UInt8], blurRadius: CGFloat, isDark: Bool) {
            self.sourceView = sourceView
            self.region = region
            self.effectiveScale = effectiveScale
            self.width = width
            self.height = height
            self.bytesPerRow = bytesPerRow
            self.pixels = pixels
            self.blurRadius = blurRadius
            self.isDark = isDark
        }
    }

    private let device: MTLDevice
    private var resources: [I27TBCaptureResources] = []
    private var resourceClock: UInt64 = 0
    private let maxCachedSizes = 3
    private let maxCachedBytes = 16 * 1024 * 1024
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private var blurScratch: [UInt8] = []
    private var cachedStrip: I27TBCachedBackdropStrip?

    init(device: MTLDevice) {
        self.device = device
    }

    deinit {
        invalidate()
    }

    func captureTexture(
        from sourceView: UIView,
        region: CGRect,
        scale: CGFloat = 1.0,
        excludedViews: [UIView] = [],
        opaqueBackdrop: Bool = false,
        limitCompensation: Bool = false,
        backdropBlurRadius: CGFloat = 0,
        backdropOverlay: ((CGContext, UIView) -> Void)? = nil,
        backdropStripRegion: CGRect? = nil
    ) -> (texture: MTLTexture, meanColor: I27TBCaptureColor)? {
        let screenScale = sourceView.window?.screen.scale ?? UIScreen.main.scale
        let effectiveScale = screenScale * scale
        let width = Int(ceil(region.width * effectiveScale - 0.001))
        let height = Int(ceil(region.height * effectiveScale - 0.001))
        guard width > 0, height > 0 else { return nil }

        resourceClock &+= 1
        let capture: I27TBCaptureResources
        if let cached = resources.first(where: { $0.width == width && $0.height == height }) {
            cached.lastUsed = resourceClock
            capture = cached
        } else {
            guard let created = I27TBCaptureResources(device: device, width: width, height: height,
                                                 colorSpace: colorSpace, lastUsed: resourceClock) else { return nil }
            if created.byteCost <= maxCachedBytes {
                while !resources.isEmpty,
                      resources.count >= maxCachedSizes || resources.reduce(0, { $0 + $1.byteCost }) > maxCachedBytes - created.byteCost {
                    guard let oldest = resources.indices.min(by: { resources[$0].lastUsed < resources[$1].lastUsed }) else { break }
                    resources.remove(at: oldest)
                }
                resources.append(created)
            }
            capture = created
        }
        let ctx = capture.context
        guard let data = ctx.data else { return nil }

        // Cached blurred backdrop strip: capture & blur the full bar-wide strip ONCE
        // per drag gesture instead of re-rasterizing the entire host view hierarchy
        // via layer.render(in:) on every drag frame (60-120 Hz).
        if backdropBlurRadius > 0,
           let stripRect = backdropStripRegion,
           stripRect.width > 0, stripRect.height > 0 {
            let stripScale = min(effectiveScale, max(1.0, effectiveScale * 0.5))
            let aligned = Self.alignedStripRect(stripRect, scale: stripScale)
            let dark = sourceView.traitCollection.userInterfaceStyle == .dark
            let strip: I27TBCachedBackdropStrip?
            if let existing = cachedStrip,
               existing.sourceView === sourceView,
               existing.region == aligned,
               abs(existing.effectiveScale - stripScale) < 0.001,
               abs(existing.blurRadius - backdropBlurRadius) < 0.01,
               existing.isDark == dark {
                strip = existing
            } else {
                let built = Self.buildBackdropStrip(
                    from: sourceView,
                    alignedRegion: aligned,
                    effectiveScale: stripScale,
                    excludedViews: excludedViews,
                    limitCompensation: limitCompensation,
                    backdropBlurRadius: backdropBlurRadius,
                    colorSpace: colorSpace,
                    scratch: &blurScratch
                )
                cachedStrip = built
                strip = built
            }
            if let strip {
                ctx.saveGState()
                if abs(strip.effectiveScale - effectiveScale) < 0.001 {
                    Self.blitBackdropStrip(
                        strip,
                        region: region,
                        effectiveScale: effectiveScale,
                        into: data,
                        width: width,
                        height: height,
                        bytesPerRow: ctx.bytesPerRow
                    )
                    ctx.translateBy(x: 0, y: CGFloat(height))
                    ctx.scaleBy(x: effectiveScale, y: -effectiveScale)
                    ctx.translateBy(x: -region.origin.x, y: -region.origin.y)
                } else {
                    ctx.translateBy(x: 0, y: CGFloat(height))
                    ctx.scaleBy(x: effectiveScale, y: -effectiveScale)
                    ctx.translateBy(x: -region.origin.x, y: -region.origin.y)
                    Self.drawScaledBackdropStrip(strip, in: ctx, colorSpace: colorSpace)
                }
                if let backdropOverlay {
                    UIGraphicsPushContext(ctx)
                    backdropOverlay(ctx, sourceView)
                    UIGraphicsPopContext()
                }
                ctx.restoreGState()
                capture.textureIndex = (capture.textureIndex + 1) % capture.textures.count
                let texture = capture.textures[capture.textureIndex]
                texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: data, bytesPerRow: ctx.bytesPerRow)
                return (texture, Self.meanColor(of: data, width: width, height: height, bytesPerRow: ctx.bytesPerRow))
            }
        }

        let hiddenStates = excludedViews.map { $0.isHidden }
        var compensation: [I27TBCaptureCompensation.I27TBEntry] = []
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        UIView.performWithoutAnimation {
            excludedViews.forEach { $0.isHidden = true }
            // Must follow the exclusion hiding above so excluded subtrees are skipped.
            compensation = I27TBCaptureCompensation.begin(in: sourceView, region: limitCompensation ? region : nil)
        }
        CATransaction.commit()

        var restored = false
        func restoreVisibility() {
            guard !restored else { return }
            restored = true
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            UIView.performWithoutAnimation {
                I27TBCaptureCompensation.end(compensation)
                for (view, wasHidden) in zip(excludedViews, hiddenStates) {
                    view.isHidden = wasHidden
                }
            }
            CATransaction.commit()
        }
        defer { restoreVisibility() }

        ctx.saveGState()
        ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
        if opaqueBackdrop || backdropBlurRadius > 0 {
            let winBg = sourceView.window?.backgroundColor?.resolvedColor(with: sourceView.traitCollection)
            let floorColor = (winBg != nil && winBg!.cgColor.alpha >= 0.99)
                ? winBg!
                : UIColor.systemBackground.resolvedColor(with: sourceView.traitCollection)
            ctx.setFillColor(floorColor.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: effectiveScale, y: -effectiveScale)
        ctx.translateBy(x: -region.origin.x, y: -region.origin.y)

        // layer.render(in:), not drawHierarchy: drawHierarchy snapshots the screen,
        // including this glass's own last frame, and feeds the glass back into itself.
        UIGraphicsPushContext(ctx)
        sourceView.layer.render(in: ctx)
        UIGraphicsPopContext()
        restoreVisibility()
        I27TBCaptureEdges.extend(
            data,
            width: width,
            height: height,
            bytesPerRow: ctx.bytesPerRow,
            region: region,
            visible: I27TBCaptureEdges.visibleBounds(of: sourceView),
            scale: effectiveScale
        )
        if backdropBlurRadius > 0 {
            Self.blurPremultipliedBGRA(
                data,
                width: width,
                height: height,
                bytesPerRow: ctx.bytesPerRow,
                sigmaPoints: backdropBlurRadius,
                effectiveScale: effectiveScale,
                scratch: &blurScratch
            )
        }
        if let backdropOverlay {
            UIGraphicsPushContext(ctx)
            backdropOverlay(ctx, sourceView)
            UIGraphicsPopContext()
        }
        ctx.restoreGState()

        capture.textureIndex = (capture.textureIndex + 1) % capture.textures.count
        let texture = capture.textures[capture.textureIndex]
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: data, bytesPerRow: ctx.bytesPerRow)
        return (texture, Self.meanColor(of: data, width: width, height: height, bytesPerRow: ctx.bytesPerRow))
    }

    /// Premultiplied average over a 16 x 16 grid of samples.
    static func meanColor(of data: UnsafeMutableRawPointer, width: Int, height: Int, bytesPerRow: Int) -> I27TBCaptureColor {
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        var red = 0, green = 0, blue = 0, count = 0
        for row in 0..<16 {
            let y = min(height - 1, (row * 2 + 1) * height / 32)
            for column in 0..<16 {
                let x = min(width - 1, (column * 2 + 1) * width / 32)
                let offset = y * bytesPerRow + x * 4
                blue += Int(pixels[offset])
                green += Int(pixels[offset + 1])
                red += Int(pixels[offset + 2])
                count += 1
            }
        }
        let scale = CGFloat(count) * 255
        return I27TBCaptureColor(red: CGFloat(red) / scale, green: CGFloat(green) / scale, blue: CGFloat(blue) / scale)
    }

    /// Fast 3-pass box blur approximating a Gaussian of `sigmaPoints` in premultiplied BGRA8888.
    /// Reuses a single backing buffer for both the ping-pong pixels and vImage's
    /// internal temporary workspace (zero heap allocations per drag frame).
    static func blurPremultipliedBGRA(
        _ data: UnsafeMutableRawPointer,
        width: Int,
        height: Int,
        bytesPerRow: Int,
        sigmaPoints: CGFloat,
        effectiveScale: CGFloat,
        scratch: inout [UInt8]
    ) {
        guard sigmaPoints > 0.1, effectiveScale > 0, width >= 3, height >= 3, bytesPerRow >= width * 4 else { return }
        let byteCount = bytesPerRow * height
        let sigmaPx = sigmaPoints * effectiveScale
        var k = Int(floor(sigmaPx * 3.0 * sqrt(2.0 * CGFloat.pi) / 4.0 + 0.5))
        if k < 3 { k = 3 }
        if k > 65 { k = 65 }
        if (k & 1) == 0 { k += 1 }
        let kernel = UInt32(k)
        let flags = vImage_Flags(kvImageEdgeExtend)
        let ok = vImage_Error(kvImageNoError)
        var primary = vImage_Buffer(
            data: data,
            height: vImagePixelCount(height),
            width: vImagePixelCount(width),
            rowBytes: bytesPerRow
        )
        var probe = vImage_Buffer(
            data: data,
            height: vImagePixelCount(height),
            width: vImagePixelCount(width),
            rowBytes: bytesPerRow
        )
        let tempQuery = vImageBoxConvolve_ARGB8888(
            &primary, &probe, nil, 0, 0, kernel, kernel, nil,
            vImage_Flags(kvImageEdgeExtend) | vImage_Flags(kvImageGetTempBufferSize)
        )
        let tempBytes = tempQuery > 0 ? Int(tempQuery) : 0
        let alignedPixels = (byteCount + 15) & ~15
        let totalNeeded = alignedPixels + tempBytes
        if scratch.count < totalNeeded {
            scratch = [UInt8](repeating: 0, count: totalNeeded)
        }
        scratch.withUnsafeMutableBytes { raw in
            guard let scratchBase = raw.baseAddress else { return }
            let workBuffer: UnsafeMutableRawPointer? = tempBytes > 0 ? scratchBase.advanced(by: alignedPixels) : nil
            var temp = vImage_Buffer(
                data: scratchBase,
                height: vImagePixelCount(height),
                width: vImagePixelCount(width),
                rowBytes: bytesPerRow
            )
            guard vImageBoxConvolve_ARGB8888(&primary, &temp, workBuffer, 0, 0, kernel, kernel, nil, flags) == ok else { return }
            guard vImageBoxConvolve_ARGB8888(&temp, &primary, workBuffer, 0, 0, kernel, kernel, nil, flags) == ok else { return }
            guard vImageBoxConvolve_ARGB8888(&primary, &temp, workBuffer, 0, 0, kernel, kernel, nil, flags) == ok else { return }
            memcpy(data, scratchBase, byteCount)
        }
    }

    func invalidate() {
        resources.removeAll()
        resourceClock = 0
        cachedStrip = nil
        blurScratch.removeAll(keepingCapacity: false)
    }

    func invalidateBackdropStrip() {
        cachedStrip = nil
    }

    static func alignedStripRect(_ rect: CGRect, scale: CGFloat) -> CGRect {
        guard scale > 0, rect.width > 0, rect.height > 0 else { return .zero }
        let minX = floor(rect.minX * scale) / scale
        let minY = floor(rect.minY * scale) / scale
        let maxX = ceil(rect.maxX * scale) / scale
        let maxY = ceil(rect.maxY * scale) / scale
        return CGRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
    }

    static func buildBackdropStrip(
        from sourceView: UIView,
        alignedRegion: CGRect,
        effectiveScale: CGFloat,
        excludedViews: [UIView],
        limitCompensation: Bool,
        backdropBlurRadius: CGFloat,
        colorSpace: CGColorSpace,
        scratch: inout [UInt8]
    ) -> I27TBCachedBackdropStrip? {
        let width = Int((alignedRegion.width * effectiveScale).rounded())
        let height = Int((alignedRegion.height * effectiveScale).rounded())
        guard width >= 3, height >= 3, width <= 4096, height <= 2048 else { return nil }
        let bytesPerRow = width * 4
        let (byteCount, overflow) = bytesPerRow.multipliedReportingOverflow(by: height)
        guard !overflow, byteCount <= 8 * 1024 * 1024 else { return nil }

        let hiddenStates = excludedViews.map { $0.isHidden }
        var compensation: [I27TBCaptureCompensation.I27TBEntry] = []
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        UIView.performWithoutAnimation {
            excludedViews.forEach { $0.isHidden = true }
            compensation = I27TBCaptureCompensation.begin(in: sourceView, region: limitCompensation ? alignedRegion : nil)
        }
        CATransaction.commit()

        var restored = false
        func restoreVisibility() {
            guard !restored else { return }
            restored = true
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            UIView.performWithoutAnimation {
                I27TBCaptureCompensation.end(compensation)
                for (view, wasHidden) in zip(excludedViews, hiddenStates) {
                    view.isHidden = wasHidden
                }
            }
            CATransaction.commit()
        }
        defer { restoreVisibility() }

        var pixels = [UInt8](repeating: 0, count: byteCount)
        let rendered: Bool = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: colorSpace,
                      bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
                  ) else { return false }
            ctx.saveGState()
            let winBg = sourceView.window?.backgroundColor?.resolvedColor(with: sourceView.traitCollection)
            let floorColor = (winBg != nil && winBg!.cgColor.alpha >= 0.99)
                ? winBg!
                : UIColor.systemBackground.resolvedColor(with: sourceView.traitCollection)
            ctx.setFillColor(floorColor.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            ctx.translateBy(x: 0, y: CGFloat(height))
            ctx.scaleBy(x: effectiveScale, y: -effectiveScale)
            ctx.translateBy(x: -alignedRegion.origin.x, y: -alignedRegion.origin.y)
            UIGraphicsPushContext(ctx)
            sourceView.layer.render(in: ctx)
            UIGraphicsPopContext()
            ctx.restoreGState()
            restoreVisibility()
            I27TBCaptureEdges.extend(
                base,
                width: width,
                height: height,
                bytesPerRow: bytesPerRow,
                region: alignedRegion,
                visible: I27TBCaptureEdges.visibleBounds(of: sourceView),
                scale: effectiveScale
            )
            Self.blurPremultipliedBGRA(
                base,
                width: width,
                height: height,
                bytesPerRow: bytesPerRow,
                sigmaPoints: backdropBlurRadius,
                effectiveScale: effectiveScale,
                scratch: &scratch
            )
            return true
        }
        guard rendered else { return nil }
        return I27TBCachedBackdropStrip(
            sourceView: sourceView,
            region: alignedRegion,
            effectiveScale: effectiveScale,
            width: width,
            height: height,
            bytesPerRow: bytesPerRow,
            pixels: pixels,
            blurRadius: backdropBlurRadius,
            isDark: sourceView.traitCollection.userInterfaceStyle == .dark
        )
    }

    static func drawScaledBackdropStrip(_ strip: I27TBCachedBackdropStrip, in ctx: CGContext, colorSpace: CGColorSpace) {
        let cfData = strip.pixels.withUnsafeBytes { Data($0) } as CFData
        guard let provider = CGDataProvider(data: cfData),
              let image = CGImage(
                width: strip.width,
                height: strip.height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: strip.bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              ) else { return }
        ctx.saveGState()
        ctx.translateBy(x: strip.region.minX, y: strip.region.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(origin: .zero, size: strip.region.size))
        ctx.restoreGState()
    }

    static func blitBackdropStrip(
        _ strip: I27TBCachedBackdropStrip,
        region: CGRect,
        effectiveScale: CGFloat,
        into dst: UnsafeMutableRawPointer,
        width: Int,
        height: Int,
        bytesPerRow: Int
    ) {
        guard width > 0, height > 0, strip.width > 0, strip.height > 0,
              bytesPerRow >= width * 4 else { return }
        let offsetX = Int(((region.origin.x - strip.region.origin.x) * effectiveScale).rounded())
        let offsetY = Int(((region.origin.y - strip.region.origin.y) * effectiveScale).rounded())
        let dstBytes = dst.assumingMemoryBound(to: UInt8.self)
        let validStart = min(width, max(0, -offsetX))
        let validEnd = max(validStart, min(width, strip.width - offsetX))
        let copyPixels = validEnd - validStart
        strip.pixels.withUnsafeBytes { raw in
            guard let srcBytes = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            for y in 0..<height {
                let srcY = min(max(y + offsetY, 0), strip.height - 1)
                let srcRow = srcBytes.advanced(by: srcY * strip.bytesPerRow)
                let dstRow = dstBytes.advanced(by: y * bytesPerRow)
                if validStart > 0 {
                    let b0 = srcRow[0], b1 = srcRow[1], b2 = srcRow[2], b3 = srcRow[3]
                    for x in 0..<validStart {
                        let o = x * 4
                        dstRow[o] = b0; dstRow[o + 1] = b1; dstRow[o + 2] = b2; dstRow[o + 3] = b3
                    }
                }
                if copyPixels > 0 {
                    memcpy(dstRow.advanced(by: validStart * 4),
                           srcRow.advanced(by: (validStart + offsetX) * 4),
                           copyPixels * 4)
                }
                if validEnd < width {
                    let last = (strip.width - 1) * 4
                    let b0 = srcRow[last], b1 = srcRow[last + 1], b2 = srcRow[last + 2], b3 = srcRow[last + 3]
                    for x in validEnd..<width {
                        let o = x * 4
                        dstRow[o] = b0; dstRow[o + 1] = b1; dstRow[o + 2] = b2; dstRow[o + 3] = b3
                    }
                }
            }
        }
    }
}
