import Metal
import MetalKit
import UIKit
import QuartzCore
import IOSurface
import CoreVideo

struct I27TBCaptureResult {
    let texture: MTLTexture
    let surface: IOSurface
    let meanColor: I27TBCaptureColor
}

struct I27TBCaptureColor: Equatable {
    var red: CGFloat
    var green: CGFloat
    var blue: CGFloat

    var luminance: CGFloat { 0.2126 * red + 0.7152 * green + 0.0722 * blue }

    static func grey(_ value: CGFloat) -> I27TBCaptureColor {
        I27TBCaptureColor(red: value, green: value, blue: value)
    }
}

enum I27TBCaptureStatistics {
    static func meanColor(of image: CGImage) -> I27TBCaptureColor {
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return .grey(0.5) }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return I27TBCaptureColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255)
    }
}

private final class I27TBSurfacePool {
    private var cache: [I27TBSurfaceDimensions: [IOSurface]] = [:]
    private var insertionOrder: [I27TBSurfaceDimensions] = []
    private var totalCount = 0
    private var totalBytes = 0
    private let lock = NSLock()
    private let maxSurfacesPerSize = 5
    private let maxTotalCount = 12
    private let maxTotalBytes = 8 * 1024 * 1024

    struct I27TBSurfaceDimensions: Hashable {
        let width: Int
        let height: Int
    }

    func requestSurface(dimensions: I27TBSurfaceDimensions) -> IOSurface? {
        lock.lock()
        defer { lock.unlock() }

        if var available = cache[dimensions], !available.isEmpty {
            let surface = available.removeLast()
            totalCount = max(0, totalCount - 1)
            totalBytes = max(0, totalBytes - IOSurfaceGetAllocSize(surface))
            if available.isEmpty {
                cache.removeValue(forKey: dimensions)
                insertionOrder.removeAll { $0 == dimensions }
            } else {
                cache[dimensions] = available
            }
            return surface
        }

        return makeSurface(dimensions: dimensions)
    }

    func returnSurface(_ surface: IOSurface) {
        lock.lock()
        defer { lock.unlock() }

        let dims = I27TBSurfaceDimensions(
            width: IOSurfaceGetWidth(surface),
            height: IOSurfaceGetHeight(surface)
        )

        let bytes = IOSurfaceGetAllocSize(surface)
        guard bytes <= maxTotalBytes, (cache[dims]?.count ?? 0) < maxSurfacesPerSize else {
            return
        }

        while (totalCount >= maxTotalCount || totalBytes + bytes > maxTotalBytes),
              let oldest = insertionOrder.first {
            if var bucket = cache[oldest], !bucket.isEmpty {
                let evicted = bucket.removeFirst()
                totalCount = max(0, totalCount - 1)
                totalBytes = max(0, totalBytes - IOSurfaceGetAllocSize(evicted))
                if bucket.isEmpty {
                    cache.removeValue(forKey: oldest)
                    insertionOrder.removeFirst()
                } else {
                    cache[oldest] = bucket
                }
            } else {
                cache.removeValue(forKey: oldest)
                insertionOrder.removeFirst()
            }
        }

        if cache[dims] == nil {
            insertionOrder.append(dims)
        }
        cache[dims, default: []].append(surface)
        totalCount += 1
        totalBytes += bytes
    }

    func clearCache() {
        lock.lock()
        defer { lock.unlock() }
        cache.removeAll()
        insertionOrder.removeAll()
        totalCount = 0
        totalBytes = 0
    }

    private func makeSurface(dimensions: I27TBSurfaceDimensions) -> IOSurface? {
        // Metal wants 16-byte row alignment
        let rowAlignment = 16
        let bytesPerPixel = 4
        let bytesPerRow = ((dimensions.width * bytesPerPixel) + rowAlignment - 1) & ~(rowAlignment - 1)

        let props: [IOSurfacePropertyKey: Any] = [
            .width: dimensions.width,
            .height: dimensions.height,
            .bytesPerElement: bytesPerPixel,
            .bytesPerRow: bytesPerRow,
            .allocSize: bytesPerRow * dimensions.height,
            .pixelFormat: kCVPixelFormatType_32BGRA
        ]
        return IOSurfaceCreate(props as CFDictionary)
    }
}

final class I27TBViewLayerCapture {

    private let device: MTLDevice
    private let surfacePool = I27TBSurfacePool()
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private var blurScratch: [UInt8] = []
    private var cachedStrip: I27TBBackgroundCaptureDraw.I27TBCachedBackdropStrip?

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
    ) -> I27TBCaptureResult? {
        let screenScaleForStrip = sourceView.window?.screen.scale ?? UIScreen.main.scale
        let renderScaleForStrip = screenScaleForStrip * scale
        var prebuiltStrip: I27TBBackgroundCaptureDraw.I27TBCachedBackdropStrip? = nil
        if backdropBlurRadius > 0,
           let stripRect = backdropStripRegion,
           stripRect.width > 0, stripRect.height > 0,
           region.width > 0, region.height > 0 {
            let stripScale = min(renderScaleForStrip, max(1.0, renderScaleForStrip * 0.5))
            let aligned = I27TBBackgroundCaptureDraw.alignedStripRect(stripRect, scale: stripScale)
            let dark = sourceView.traitCollection.userInterfaceStyle == .dark
            if let existing = cachedStrip,
               existing.sourceView === sourceView,
               existing.region == aligned,
               abs(existing.effectiveScale - stripScale) < 0.001,
               abs(existing.blurRadius - backdropBlurRadius) < 0.01,
               existing.isDark == dark {
                prebuiltStrip = existing
            } else {
                let built = I27TBBackgroundCaptureDraw.buildBackdropStrip(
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
                prebuiltStrip = built
            }
        }

        let previousVisibility = prebuiltStrip == nil ? excludedViews.map { $0.isHidden } : []
        var compensation: [I27TBCaptureCompensation.I27TBEntry] = []
        if prebuiltStrip == nil {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            UIView.performWithoutAnimation {
                excludedViews.forEach { $0.isHidden = true }
                // Must follow the exclusion hiding above so excluded subtrees are skipped.
                compensation = I27TBCaptureCompensation.begin(in: sourceView, region: limitCompensation ? region : nil)
            }
            CATransaction.commit()
        }

        var restored = prebuiltStrip != nil
        func restoreVisibility() {
            guard !restored else { return }
            restored = true
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            UIView.performWithoutAnimation {
                I27TBCaptureCompensation.end(compensation)
                for (view, wasHidden) in zip(excludedViews, previousVisibility) {
                    view.isHidden = wasHidden
                }
            }
            CATransaction.commit()
        }
        defer { restoreVisibility() }

        let screenScale = sourceView.window?.screen.scale ?? UIScreen.main.scale
        let renderScale = screenScale * scale

        guard region.width > 0 && region.height > 0 else { return nil }

        let pixelWidth = Int(ceil(region.width * renderScale - 0.001))
        let pixelHeight = Int(ceil(region.height * renderScale - 0.001))

        guard pixelWidth > 0 && pixelHeight > 0 else { return nil }

        let dims = I27TBSurfacePool.I27TBSurfaceDimensions(width: pixelWidth, height: pixelHeight)
        guard let surface = surfacePool.requestSurface(dimensions: dims) else {
            return nil
        }

        guard IOSurfaceLock(surface, [], nil) == 0 else {
            surfacePool.returnSurface(surface)
            return nil
        }

        defer {
            IOSurfaceUnlock(surface, [], nil)
        }

        let bytesPerRow = IOSurfaceGetBytesPerRow(surface)
        let baseAddress = IOSurfaceGetBaseAddress(surface)

        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(
            data: baseAddress,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            surfacePool.returnSurface(surface)
            return nil
        }

        ctx.saveGState()
        if let prebuiltStrip {
            if abs(prebuiltStrip.effectiveScale - renderScale) < 0.001 {
                I27TBBackgroundCaptureDraw.blitBackdropStrip(
                    prebuiltStrip,
                    region: region,
                    effectiveScale: renderScale,
                    into: baseAddress,
                    width: pixelWidth,
                    height: pixelHeight,
                    bytesPerRow: bytesPerRow
                )
                ctx.translateBy(x: 0, y: CGFloat(pixelHeight))
                ctx.scaleBy(x: renderScale, y: -renderScale)
                ctx.translateBy(x: -region.origin.x, y: -region.origin.y)
            } else {
                ctx.translateBy(x: 0, y: CGFloat(pixelHeight))
                ctx.scaleBy(x: renderScale, y: -renderScale)
                ctx.translateBy(x: -region.origin.x, y: -region.origin.y)
                I27TBBackgroundCaptureDraw.drawScaledBackdropStrip(prebuiltStrip, in: ctx, colorSpace: colorSpace)
            }
        } else {
            ctx.clear(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
            if opaqueBackdrop || backdropBlurRadius > 0 {
                let winBg = sourceView.window?.backgroundColor?.resolvedColor(with: sourceView.traitCollection)
                let floorColor = (winBg != nil && winBg!.cgColor.alpha >= 0.99)
                    ? winBg!
                    : UIColor.systemBackground.resolvedColor(with: sourceView.traitCollection)
                ctx.setFillColor(floorColor.cgColor)
                ctx.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
            }
            ctx.translateBy(x: 0, y: CGFloat(pixelHeight))
            ctx.scaleBy(x: renderScale, y: -renderScale)
            ctx.translateBy(x: -region.origin.x, y: -region.origin.y)

            UIGraphicsPushContext(ctx)
            sourceView.layer.render(in: ctx)
            UIGraphicsPopContext()
            restoreVisibility()
            I27TBCaptureEdges.extend(
                baseAddress,
                width: pixelWidth,
                height: pixelHeight,
                bytesPerRow: bytesPerRow,
                region: region,
                visible: I27TBCaptureEdges.visibleBounds(of: sourceView),
                scale: renderScale
            )
            if backdropBlurRadius > 0 {
                I27TBBackgroundCaptureDraw.blurPremultipliedBGRA(
                    baseAddress,
                    width: pixelWidth,
                    height: pixelHeight,
                    bytesPerRow: bytesPerRow,
                    sigmaPoints: backdropBlurRadius,
                    effectiveScale: renderScale,
                    scratch: &blurScratch
                )
            }
        }
        if let backdropOverlay {
            UIGraphicsPushContext(ctx)
            backdropOverlay(ctx, sourceView)
            UIGraphicsPopContext()
        }
        ctx.restoreGState()
        let meanColor = I27TBBackgroundCaptureDraw.meanColor(
            of: baseAddress,
            width: pixelWidth,
            height: pixelHeight,
            bytesPerRow: bytesPerRow
        )

        let texDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: pixelWidth,
            height: pixelHeight,
            mipmapped: false
        )
        texDesc.usage = [.shaderRead]
        texDesc.storageMode = .shared

        guard let texture = device.makeTexture(
            descriptor: texDesc,
            iosurface: surface,
            plane: 0
        ) else {
            surfacePool.returnSurface(surface)
            return nil
        }

        return I27TBCaptureResult(texture: texture, surface: surface, meanColor: meanColor)
    }

    func recycleSurface(_ surface: IOSurface) {
        surfacePool.returnSurface(surface)
    }

    func invalidate() {
        surfacePool.clearCache()
        cachedStrip = nil
        blurScratch.removeAll(keepingCapacity: false)
    }

    func invalidateBackdropStrip() {
        cachedStrip = nil
    }
}
