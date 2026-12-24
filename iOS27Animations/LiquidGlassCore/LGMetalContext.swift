import Foundation
import Metal
import UIKit
import Darwin

@MainActor
enum LUI27CaptureState {
    private static var depth: Int = 0
    static var isCapturing: Bool { depth > 0 || I27TBSystemTabIsCapturing() }
    static func begin() {
        depth += 1
        I27TBSystemTabCaptureBegin()
    }
    static func end() {
        if depth > 0 { depth -= 1 }
        I27TBSystemTabCaptureEnd()
    }
}

/// Pure @glass-hq/liquid-glass Metal context shared across ALL in-app glass modules
/// (TabBar, SystemGlass, Glass3D, PopupGlass, GlassEditMenu, Switch, Slider, Segmented).
final class LGMetalContext {
    static let shared: LGMetalContext? = LGMetalContext()

    let device: MTLDevice
    let commandQueue: MTLCommandQueue
    let blurPipelineState: MTLRenderPipelineState
    let glassPipelineState: MTLRenderPipelineState
    let clearEmptyTexture: MTLTexture
    let lightThemeTransitionTexture: MTLTexture
    let darkThemeTransitionTexture: MTLTexture

    private static func makeSolidTexture(device: MTLDevice, bgra: UInt32) -> MTLTexture? {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: 1,
            height: 1,
            mipmapped: false
        )
        desc.usage = .shaderRead
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }
        var px = bgra
        tex.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &px, bytesPerRow: 4)
        return tex
    }

    private static func locateMetallibURL() -> URL? {
        var candidates: [URL] = []
        var info = Dl_info()
        let sym = unsafeBitCast(LGMetalContext.self as AnyObject, to: UnsafeRawPointer.self)
        if dladdr(sym, &info) != 0, let cname = info.dli_fname {
            var resolvedBuf = [CChar](repeating: 0, count: Int(PATH_MAX))
            let resolvedPath: String
            if realpath(cname, &resolvedBuf) != nil {
                resolvedPath = String(cString: resolvedBuf)
            } else {
                resolvedPath = String(cString: cname)
            }
            let dylibURL = URL(fileURLWithPath: resolvedPath)
            let dylibDir = dylibURL.deletingLastPathComponent()
            // Resolve jbroot prefix (works for both RootHide random jbroot and /var/jb rootless)
            for marker in ["/Library/MobileSubstrate/DynamicLibraries/", "/usr/lib/TweakInject/"] {
                if let range = resolvedPath.range(of: marker, options: .backwards) {
                    let jbRoot = String(resolvedPath[..<range.lowerBound])
                    let appSup = URL(fileURLWithPath: jbRoot)
                        .appendingPathComponent("Library/Application Support/iOS27Animations/TabBarResources.bundle/default.metallib")
                    candidates.append(appSup)
                }
            }
            candidates.append(dylibDir.appendingPathComponent("LiquidGlass.metallib"))
            candidates.append(dylibDir.appendingPathComponent("default.metallib"))
        }
        candidates.append(URL(fileURLWithPath: "/var/jb/Library/Application Support/iOS27Animations/TabBarResources.bundle/default.metallib"))
        candidates.append(URL(fileURLWithPath: "/Library/Application Support/iOS27Animations/TabBarResources.bundle/default.metallib"))

        let fm = FileManager.default
        for url in candidates {
            if fm.fileExists(atPath: url.path) {
                return url
            }
        }
        return nil
    }

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else {
            return nil
        }

        let library: MTLLibrary?
        if let url = Self.locateMetallibURL() {
            library = try? device.makeLibrary(URL: url)
        } else {
            library = device.makeDefaultLibrary()
        }

        guard let lib = library,
              let vert = lib.makeFunction(name: "lgVertexPassthrough"),
              let blurFrag = lib.makeFunction(name: "lgBlurPyramidFragment"),
              let glassFrag = lib.makeFunction(name: "lgGlassFragment") else {
            return nil
        }

        let blurDesc = MTLRenderPipelineDescriptor()
        blurDesc.vertexFunction = vert
        blurDesc.fragmentFunction = blurFrag
        blurDesc.colorAttachments[0].pixelFormat = .bgra8Unorm

        let glassDesc = MTLRenderPipelineDescriptor()
        glassDesc.vertexFunction = vert
        glassDesc.fragmentFunction = glassFrag
        glassDesc.colorAttachments[0].pixelFormat = .bgra8Unorm
        glassDesc.colorAttachments[0].isBlendingEnabled = false

        guard let blurPSO = try? device.makeRenderPipelineState(descriptor: blurDesc),
              let glassPSO = try? device.makeRenderPipelineState(descriptor: glassDesc),
              let emptyTex = Self.makeSolidTexture(device: device, bgra: 0x00000000),
              let lightTransTex = Self.makeSolidTexture(device: device, bgra: 0xFFF5F5F7),
              let darkTransTex = Self.makeSolidTexture(device: device, bgra: 0xFF141416) else {
            return nil
        }

        self.device = device
        self.commandQueue = queue
        self.blurPipelineState = blurPSO
        self.glassPipelineState = glassPSO
        self.clearEmptyTexture = emptyTex
        self.lightThemeTransitionTexture = lightTransTex
        self.darkThemeTransitionTexture = darkTransTex
    }
}

/// Fast, adaptive dirty-rect backdrop & content texture capturer for UIKit windows.
/// Uses ultra-fast subtree-culled CALayer.render(in:) (<0.4ms) for normal UIKit/CA hierarchies
/// and only falls back to GPU drawHierarchy on subtrees that actually host an external CAMetalLayer (e.g. Photos).
final class LGTextureCapturer {
    private var texture: MTLTexture?
    private var pixelBuffer: [UInt8] = []
    private var isCapturing = false
    private(set) var lastUsedGPUHierarchy = false

    private func ensureTexture(device: MTLDevice, width: Int, height: Int) -> MTLTexture? {
        guard width > 0, height > 0 else { return nil }
        if let existing = texture, existing.width == width, existing.height == height {
            return existing
        }
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        desc.storageMode = .shared
        texture = device.makeTexture(descriptor: desc)
        return texture
    }

    @MainActor
    private static func containsExternalMetalLayer(_ view: UIView, depth: Int = 0) -> Bool {
        if view is LGGlassSurface || view is LGTabBar { return false }
        if view.layer is CAMetalLayer || view.layer is CAEAGLLayer { return true }
        if depth >= 8 { return false }
        for sub in view.subviews {
            if sub.isHidden || sub.alpha <= 0.01 || sub.layer.opacity <= 0.01 { continue }
            if containsExternalMetalLayer(sub, depth: depth + 1) { return true }
        }
        return false
    }

    @MainActor
    private func canDescendContainer(_ view: UIView) -> Bool {
        if view.subviews.isEmpty { return false }
        if view is UIImageView || view is UILabel || view is UIVisualEffectView || view is UITableViewCell || view is UICollectionViewCell {
            return false
        }
        if view.layer.mask != nil || view.layer.cornerRadius > 0.5 || view.layer.shadowOpacity > 0.01 {
            return false
        }
        if !view.transform.isIdentity { return false }
        if view.layer.contents != nil { return false }
        return true
    }

    @MainActor
    private func drawSubtreesExcluding(
        root: UIView,
        window: UIWindow,
        regionInWindow: CGRect,
        excludedIds: Set<ObjectIdentifier>,
        ancestorIds: Set<ObjectIdentifier>,
        ctx: CGContext,
        usedGPUHierarchy: inout Bool,
        depth: Int = 0
    ) -> Bool {
        var drewAny = false
        for sub in root.subviews {
            let sid = ObjectIdentifier(sub)
            if excludedIds.contains(sid) { continue }
            if sub.isHidden || sub.alpha <= 0.01 || sub.layer.opacity <= 0.01 { continue }

            let frameInWin = sub.convert(sub.bounds, to: window)
            if frameInWin.isEmpty || !frameInWin.intersects(regionInWindow) { continue }

            let shouldDescend = ancestorIds.contains(sid)
                || (depth < 8 && canDescendContainer(sub) && !Self.containsExternalMetalLayer(sub))

            if shouldDescend {
                ctx.saveGState()
                if sub.clipsToBounds || sub.layer.masksToBounds {
                    ctx.clip(to: frameInWin)
                }
                if let bg = sub.backgroundColor, bg != .clear {
                    let effectiveTrait = (sub.traitCollection.userInterfaceStyle == .unspecified) ? window.traitCollection : sub.traitCollection
                    let resolvedCG = bg.resolvedColor(with: effectiveTrait).cgColor
                    if resolvedCG.alpha > 0.01 {
                        ctx.setFillColor(resolvedCG)
                        ctx.fill(frameInWin)
                    }
                }
                if drawSubtreesExcluding(
                    root: sub,
                    window: window,
                    regionInWindow: regionInWindow,
                    excludedIds: excludedIds,
                    ancestorIds: ancestorIds,
                    ctx: ctx,
                    usedGPUHierarchy: &usedGPUHierarchy,
                    depth: depth + 1
                ) {
                    drewAny = true
                }
                ctx.restoreGState()
            } else {
                ctx.saveGState()
                ctx.translateBy(x: frameInWin.origin.x, y: frameInWin.origin.y)
                if Self.containsExternalMetalLayer(sub) {
                    usedGPUHierarchy = true
                    UIGraphicsPushContext(ctx)
                    let ok = sub.drawHierarchy(
                        in: CGRect(origin: .zero, size: frameInWin.size),
                        afterScreenUpdates: false
                    )
                    UIGraphicsPopContext()
                    if !ok {
                        sub.layer.render(in: ctx)
                    }
                } else {
                    sub.layer.render(in: ctx)
                }
                ctx.restoreGState()
                drewAny = true
            }
        }
        return drewAny
    }

    @MainActor
    func captureWindowBackdrop(
        window: UIWindow,
        regionInWindow: CGRect,
        scale: CGFloat,
        excluding views: [UIView],
        device: MTLDevice,
        darkHint: Bool,
        outDarkness: UnsafeMutablePointer<Float>? = nil
    ) -> MTLTexture? {
        guard !isCapturing, !LUI27CaptureState.isCapturing, !regionInWindow.isEmpty, scale > 0 else { return texture }
        let texW = max(1, Int(ceil(regionInWindow.width * scale)))
        let texH = max(1, Int(ceil(regionInWindow.height * scale)))
        guard texW <= 2048, texH <= 2048 else { return nil }
        guard let tex = ensureTexture(device: device, width: texW, height: texH) else { return nil }

        isCapturing = true
        defer { isCapturing = false }

        let bytesPerRow = texW * 4
        let needed = bytesPerRow * texH
        if pixelBuffer.count != needed {
            pixelBuffer = [UInt8](repeating: 0, count: needed)
        } else {
            pixelBuffer.withUnsafeMutableBytes { memset($0.baseAddress!, 0, needed) }
        }

        var excludedIds = Set<ObjectIdentifier>()
        var ancestorIds = Set<ObjectIdentifier>()
        for v in views {
            excludedIds.insert(ObjectIdentifier(v))
            var cur = v.superview
            while let p = cur {
                ancestorIds.insert(ObjectIdentifier(p))
                if p === window { break }
                cur = p.superview
            }
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

        LUI27CaptureState.begin()
        var drewViaSubtrees = false
        var usedGPU = false
        pixelBuffer.withUnsafeMutableBytes { raw in
            if let ctx = CGContext(
                data: raw.baseAddress,
                width: texW,
                height: texH,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) {
                ctx.translateBy(x: 0, y: CGFloat(texH))
                ctx.scaleBy(x: scale, y: -scale)
                ctx.translateBy(x: -regionInWindow.origin.x, y: -regionInWindow.origin.y)

                let fallbackBg: UIColor = darkHint ? UIColor(white: 0.08, alpha: 1) : UIColor(white: 0.96, alpha: 1)
                let bg = (window.backgroundColor != nil && window.backgroundColor != .clear) ? window.backgroundColor! : fallbackBg
                ctx.setFillColor(bg.resolvedColor(with: window.traitCollection).cgColor)
                ctx.fill(regionInWindow)

                drewViaSubtrees = drawSubtreesExcluding(
                    root: window,
                    window: window,
                    regionInWindow: regionInWindow,
                    excludedIds: excludedIds,
                    ancestorIds: ancestorIds,
                    ctx: ctx,
                    usedGPUHierarchy: &usedGPU
                )
            }
        }
        lastUsedGPUHierarchy = usedGPU

        if !drewViaSubtrees {
            let prevOpacities = views.map { $0.layer.opacity }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for v in views { v.layer.opacity = 0.0 }
            CATransaction.commit()

            pixelBuffer.withUnsafeMutableBytes { raw in
                if let ctx = CGContext(
                    data: raw.baseAddress,
                    width: texW,
                    height: texH,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                ) {
                    ctx.translateBy(x: 0, y: CGFloat(texH))
                    ctx.scaleBy(x: scale, y: -scale)
                    ctx.translateBy(x: -regionInWindow.origin.x, y: -regionInWindow.origin.y)
                    let fallbackBg: UIColor = darkHint ? UIColor(white: 0.08, alpha: 1) : UIColor(white: 0.96, alpha: 1)
                    let bg = (window.backgroundColor != nil && window.backgroundColor != .clear) ? window.backgroundColor! : fallbackBg
                    ctx.setFillColor(bg.resolvedColor(with: window.traitCollection).cgColor)
                    ctx.fill(regionInWindow)
                    window.layer.render(in: ctx)
                }
            }

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (i, v) in views.enumerated() {
                v.layer.opacity = prevOpacities[i]
            }
            CATransaction.commit()
        }
        LUI27CaptureState.end()

        pixelBuffer.withUnsafeBytes { raw in
            tex.replace(
                region: MTLRegionMake2D(0, 0, texW, texH),
                mipmapLevel: 0,
                withBytes: raw.baseAddress!,
                bytesPerRow: bytesPerRow
            )
        }

        if let darkPtr = outDarkness {
            var lumaSum: Double = 0
            var samples = 0
            let stepX = max(1, texW / 4)
            let stepY = max(1, texH / 4)
            var y = stepY / 2
            while y < texH {
                var x = stepX / 2
                while x < texW {
                    let idx = (y * texW + x) * 4
                    let b = Double(pixelBuffer[idx + 0]) / 255.0
                    let g = Double(pixelBuffer[idx + 1]) / 255.0
                    let r = Double(pixelBuffer[idx + 2]) / 255.0
                    lumaSum += 0.2126 * r + 0.7152 * g + 0.0722 * b
                    samples += 1
                    x += stepX
                }
                y += stepY
            }
            let avgLuma = samples > 0 ? (lumaSum / Double(samples)) : 0.5
            darkPtr.pointee = Float(1.0 - min(1.0, max(0.0, avgLuma)))
        }
        return tex
    }

    @MainActor
    func captureViewContent(
        view: UIView,
        regionInView: CGRect,
        scale: CGFloat,
        device: MTLDevice
    ) -> MTLTexture? {
        guard !isCapturing, !regionInView.isEmpty, scale > 0 else { return texture }
        let texW = max(1, Int(ceil(regionInView.width * scale)))
        let texH = max(1, Int(ceil(regionInView.height * scale)))
        guard texW <= 2048, texH <= 2048 else { return nil }
        guard let tex = ensureTexture(device: device, width: texW, height: texH) else { return nil }

        isCapturing = true
        defer { isCapturing = false }

        let bytesPerRow = texW * 4
        let needed = bytesPerRow * texH
        if pixelBuffer.count != needed {
            pixelBuffer = [UInt8](repeating: 0, count: needed)
        } else {
            pixelBuffer.withUnsafeMutableBytes { memset($0.baseAddress!, 0, needed) }
        }

        let prevOpacity = view.layer.opacity
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view.layer.opacity = 1.0
        CATransaction.commit()

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

        pixelBuffer.withUnsafeMutableBytes { raw in
            if let ctx = CGContext(
                data: raw.baseAddress,
                width: texW,
                height: texH,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) {
                ctx.translateBy(x: 0, y: CGFloat(texH))
                ctx.scaleBy(x: scale, y: -scale)
                ctx.translateBy(x: -regionInView.origin.x, y: -regionInView.origin.y)
                view.layer.render(in: ctx)
            }
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view.layer.opacity = prevOpacity
        CATransaction.commit()

        pixelBuffer.withUnsafeBytes { raw in
            tex.replace(
                region: MTLRegionMake2D(0, 0, texW, texH),
                mipmapLevel: 0,
                withBytes: raw.baseAddress!,
                bytesPerRow: bytesPerRow
            )
        }
        return tex
    }
}
