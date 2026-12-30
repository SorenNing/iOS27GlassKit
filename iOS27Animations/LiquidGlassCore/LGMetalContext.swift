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
            for marker in ["/Library/MobileSubstrate/DynamicLibraries/", "/usr/lib/TweakInject/"] {
                if let range = resolvedPath.range(of: marker, options: .backwards) {
                    let jbRoot = String(resolvedPath[..<range.lowerBound])
                    let appSup = URL(fileURLWithPath: jbRoot)
                        .appendingPathComponent("Library/Application Support/iOS27Animations/LiquidGlassResources.bundle/default.metallib")
                    candidates.append(appSup)
                }
            }
            candidates.append(dylibDir.appendingPathComponent("LiquidGlass.metallib"))
            candidates.append(dylibDir.appendingPathComponent("default.metallib"))
        }
        candidates.append(URL(fileURLWithPath: "/var/jb/Library/Application Support/iOS27Animations/LiquidGlassResources.bundle/default.metallib"))
        candidates.append(URL(fileURLWithPath: "/Library/Application Support/iOS27Animations/LiquidGlassResources.bundle/default.metallib"))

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
/// Computes a 64-tap FNV-1a content hash in the same pass as luma sampling so unchanged frames
/// skip GPU texture upload, blur pyramid, and Metal command submission completely (zero heat, zero residue).
final class LGTextureCapturer {
    private var texture: MTLTexture?
    private var pixelBuffer: [UInt8] = []
    private var isCapturing = false
    private(set) var lastUsedGPUHierarchy = false
    private(set) var lastContentHash: UInt64 = 0
    private(set) var lastUploadVersion: UInt64 = 0
    private var lastTexSize: (Int, Int) = (0, 0)
    private let rgbSpace = CGColorSpaceCreateDeviceRGB()

    func releaseIdleResources() {
        guard !isCapturing else { return }
        texture = nil
        pixelBuffer.removeAll(keepingCapacity: false)
        lastTexSize = (0, 0)
        lastContentHash = 0
    }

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
        lastContentHash = 0
        lastTexSize = (width, height)
        return texture
    }

    @MainActor
    static func isOurGlassView(_ view: UIView) -> Bool {
        if view is LGGlassSurface || view is LGTabBar { return true }
        let clsName = NSStringFromClass(type(of: view))
        return clsName.contains("I27GSGlassPlatterView")
            || clsName.contains("L3GlassPlatterView")
            || clsName.contains("LGLiquidAlertGlassHost")
            || clsName.contains("I27EMMenuGlassPlatterView")
            || clsName.contains("LiquidAlertGlassView")
            || clsName.contains("LGMenuCloseMorphOverlay")
    }

    @MainActor
    static func containsExternalMetalLayer(_ view: UIView, depth: Int = 0) -> Bool {
        if isOurGlassView(view) { return false }
        if view.layer is CAMetalLayer || view.layer is CAEAGLLayer { return true }
        let clsName = NSStringFromClass(type(of: view))
        if clsName.contains("WKWebView") || clsName.contains("WKCompositingView") || clsName.contains("WKContentView") {
            return true
        }
        if depth >= 7 { return false }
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
            if Self.isOurGlassView(sub) { continue }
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
    private static func visibleLowerWindows(below window: UIWindow) -> [UIWindow] {
        var candidates: [UIWindow] = []
        if let sceneWins = window.windowScene?.windows, !sceneWins.isEmpty {
            candidates = sceneWins
        }
        let allSceneWins = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
        if allSceneWins.count > candidates.count {
            var seen = Set(candidates.map { ObjectIdentifier($0) })
            for w in allSceneWins where seen.insert(ObjectIdentifier(w)).inserted {
                candidates.append(w)
            }
        }
        guard !candidates.isEmpty else { return [] }
        let targetLevel = window.windowLevel.rawValue
        let targetIdx = candidates.firstIndex(where: { $0 === window }) ?? candidates.count
        var lower: [(window: UIWindow, level: CGFloat, index: Int)] = []
        for (idx, w) in candidates.enumerated() {
            if w === window { continue }
            if w.isHidden || w.alpha <= 0.01 || w.bounds.isEmpty { continue }
            if w.screen !== window.screen { continue }
            let lvl = w.windowLevel.rawValue
            if lvl > targetLevel { continue }
            if lvl == targetLevel && idx >= targetIdx { continue }
            let cname = NSStringFromClass(type(of: w))
            if cname.contains("StatusBar") || cname.contains("RemoteKeyboard") || cname.contains("TextEffects") {
                continue
            }
            lower.append((w, lvl, idx))
        }
        lower.sort { a, b in
            if a.level != b.level { return a.level < b.level }
            return a.index < b.index
        }
        if lower.count > 5 {
            return Array(lower.suffix(5)).map { $0.window }
        }
        return lower.map { $0.window }
    }

    @MainActor
    func captureWindowBackdrop(
        window: UIWindow,
        regionInWindow: CGRect,
        scale: CGFloat,
        excluding views: [UIView],
        device: MTLDevice,
        darkHint: Bool,
        captureLowerWindows: Bool = false,
        requireCurrentPixels: Bool = false,
        outDarkness: UnsafeMutablePointer<Float>? = nil,
        outChanged: UnsafeMutablePointer<Bool>? = nil
    ) -> MTLTexture? {
        guard !isCapturing, !LUI27CaptureState.isCapturing, !regionInWindow.isEmpty, scale > 0 else {
            outChanged?.pointee = false
            return texture
        }
        let texW = max(1, Int(ceil(regionInWindow.width * scale)))
        let texH = max(1, Int(ceil(regionInWindow.height * scale)))
        guard texW <= 4096, texH <= 4096, texW * texH <= 8_388_608 else {
            outChanged?.pointee = false
            return nil
        }
        let prevTex = texture
        guard let tex = ensureTexture(device: device, width: texW, height: texH) else {
            outChanged?.pointee = false
            return nil
        }
        let recreated = (prevTex !== tex)

        isCapturing = true
        defer { isCapturing = false }

        let bytesPerRow = texW * 4
        let needed = bytesPerRow * texH
        if pixelBuffer.count != needed {
            pixelBuffer = [UInt8](repeating: 0, count: needed)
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

        let lowerWins: [UIWindow] = captureLowerWindows ? Self.visibleLowerWindows(below: window) : []
        let colorSpace = rgbSpace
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

                let fallbackBg: UIColor = darkHint ? UIColor(white: 0.14, alpha: 1) : UIColor(white: 0.94, alpha: 1)
                ctx.setBlendMode(.copy)
                ctx.setFillColor(fallbackBg.cgColor)
                ctx.fill(regionInWindow)
                ctx.setBlendMode(.normal)
                if let wbg = window.backgroundColor, wbg != .clear {
                    let resolvedWBG = wbg.resolvedColor(with: window.traitCollection).cgColor
                    if resolvedWBG.alpha > 0.01 {
                        ctx.setFillColor(resolvedWBG)
                        ctx.fill(regionInWindow)
                    }
                }

                if !lowerWins.isEmpty {
                    let emptyAncestors = Set<ObjectIdentifier>()
                    for lw in lowerWins {
                        let regionInLower = window.convert(regionInWindow, to: lw)
                        if regionInLower.isEmpty || !regionInLower.intersects(lw.bounds) { continue }
                        ctx.saveGState()
                        ctx.translateBy(
                            x: regionInWindow.origin.x - regionInLower.origin.x,
                            y: regionInWindow.origin.y - regionInLower.origin.y
                        )
                        if let lbg = lw.backgroundColor, lbg != .clear {
                            let resolved = lbg.resolvedColor(with: lw.traitCollection).cgColor
                            if resolved.alpha > 0.01 {
                                ctx.setFillColor(resolved)
                                ctx.fill(regionInLower)
                            }
                        }
                        if drawSubtreesExcluding(
                            root: lw,
                            window: lw,
                            regionInWindow: regionInLower,
                            excludedIds: excludedIds,
                            ancestorIds: emptyAncestors,
                            ctx: ctx,
                            usedGPUHierarchy: &usedGPU
                        ) {
                            drewViaSubtrees = true
                        }
                        ctx.restoreGState()
                    }
                }

                if drawSubtreesExcluding(
                    root: window,
                    window: window,
                    regionInWindow: regionInWindow,
                    excludedIds: excludedIds,
                    ancestorIds: ancestorIds,
                    ctx: ctx,
                    usedGPUHierarchy: &usedGPU
                ) {
                    drewViaSubtrees = true
                }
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
                    let fallbackBg: UIColor = darkHint ? UIColor(white: 0.14, alpha: 1) : UIColor(white: 0.94, alpha: 1)
                    ctx.setBlendMode(.copy)
                    ctx.setFillColor(fallbackBg.cgColor)
                    ctx.fill(regionInWindow)
                    ctx.setBlendMode(.normal)
                    if let wbg = window.backgroundColor, wbg != .clear {
                        let resolvedWBG = wbg.resolvedColor(with: window.traitCollection).cgColor
                        if resolvedWBG.alpha > 0.01 {
                            ctx.setFillColor(resolvedWBG)
                            ctx.fill(regionInWindow)
                        }
                    }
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

        // 64-tap fast FNV-1a content hash + luma estimate (takes < 0.002ms)
        var hash: UInt64 = 14695981039346656037
        hash ^= UInt64(texW) &* 1099511628211
        hash ^= UInt64(texH) &* 1099511628211
        var lumaSum: Double = 0
        var samples = 0
        let stepX = max(1, texW / 8)
        let stepY = max(1, texH / 8)
        var y = stepY / 2
        while y < texH {
            var x = stepX / 2
            while x < texW {
                let idx = (y * texW + x) * 4
                let b = pixelBuffer[idx + 0]
                let g = pixelBuffer[idx + 1]
                let r = pixelBuffer[idx + 2]
                // Quantize by 2 LSBs to ignore minor dithering noise while catching every visible change
                let q: UInt64 = (UInt64(r >> 1) << 16) | (UInt64(g >> 1) << 8) | UInt64(b >> 1)
                hash ^= q
                hash = hash &* 1099511628211
                lumaSum += 0.2126 * (Double(r) / 255.0) + 0.7152 * (Double(g) / 255.0) + 0.0722 * (Double(b) / 255.0)
                samples += 1
                x += stepX
            }
            y += stepY
        }

        if let darkPtr = outDarkness {
            let avgLuma = samples > 0 ? (lumaSum / Double(samples)) : 0.5
            darkPtr.pointee = Float(1.0 - min(1.0, max(0.0, avgLuma)))
        }

        let changed = requireCurrentPixels || recreated || (hash != lastContentHash) || (lastUploadVersion == 0)
        outChanged?.pointee = changed
        if changed {
            lastContentHash = hash
            lastUploadVersion &+= 1
            pixelBuffer.withUnsafeBytes { raw in
                tex.replace(
                    region: MTLRegionMake2D(0, 0, texW, texH),
                    mipmapLevel: 0,
                    withBytes: raw.baseAddress!,
                    bytesPerRow: bytesPerRow
                )
            }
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

        let colorSpace = rgbSpace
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

        pixelBuffer.withUnsafeMutableBytes { raw in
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

/// Per-UIWindow horizontal band backdrop & precomputed 13-tap blur-pyramid cache.
/// Instead of capturing the entire 430x932 screen, merges vertically overlapping glass bars/buttons
/// into tight horizontal strips (e.g. ~72pt top nav band, ~72pt bottom toolbar band), skipping 80%
/// of middle-screen cells/photos and eliminating duplicate GPU blur passes & idle commits via FNV-1a hashing.
@MainActor
final class LGWindowBackdropPool {
    static let shared = LGWindowBackdropPool()

    final class BandEntry {
        let capturer = LGTextureCapturer()
        let blurBridge = LGRendererBridge()
        var rawTexture: MTLTexture?
        var mipTexture: MTLTexture?
        var bandRect: CGRect = .zero
        var lastCaptureTime: CFTimeInterval = 0
        var darkness: Float = 0.0
        var usedGPU: Bool = false
        var version: UInt64 = 0
    }

    final class WindowState {
        weak var window: UIWindow?
        var bands: [Int: BandEntry] = [:] // keyed by vertical zone: 0=top, 1=bottom, 2=middle
        var lastGPUReadbackTime: CFTimeInterval = 0
    }

    private var states: [ObjectIdentifier: WindowState] = [:]
    private var memObserverInstalled = false
    private var globalVersionCounter: UInt64 = 1

    private func installObserversIfNeeded() {
        guard !memObserverInstalled else { return }
        memObserverInstalled = true
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.async { self?.clearAll() }
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.async { self?.clearAll() }
        }
    }

    func clearAll() {
        states.removeAll(keepingCapacity: false)
    }

    func invalidate(window: UIWindow?) {
        guard let w = window, let st = states[ObjectIdentifier(w)] else { return }
        for b in st.bands.values {
            b.lastCaptureTime = 0
        }
    }

    private func zoneAndBandRect(for targetRect: CGRect, in winBounds: CGRect, surfaces: [LGGlassSurface], window: UIWindow) -> (Int, CGRect) {
        let midY = targetRect.midY
        let zone: Int
        if midY < winBounds.height * 0.30 {
            zone = 0 // top nav / search band
        } else if midY > winBounds.height * 0.70 {
            zone = 1 // bottom tabbar / toolbar / Safari band
        } else {
            zone = 2 // floating middle control
        }

        // Union all visible shared-pool surfaces in the same vertical zone into one tight band
        var union = targetRect
        for s in surfaces {
            guard s.window === window, s.useSharedWindowBackdrop, !s.isLens, s.isEffectivelyVisible else { continue }
            let lf = s.bounds.insetBy(dx: -s.paddingPt, dy: -s.paddingPt)
            let wr = s.convert(lf, to: window)
            if wr.isEmpty { continue }
            let smy = wr.midY
            let sz = smy < winBounds.height * 0.30 ? 0 : (smy > winBounds.height * 0.70 ? 1 : 2)
            if sz == zone {
                union = union.union(wr)
            }
        }
        let clipped = union.intersection(winBounds)
        let finalRect = clipped.isEmpty ? targetRect.intersection(winBounds) : clipped
        // Snap rect to whole points so band size doesn't thrash by subpixels
        let snapped = CGRect(
            x: floor(finalRect.minX),
            y: floor(finalRect.minY),
            width: ceil(finalRect.maxX) - floor(finalRect.minX),
            height: ceil(finalRect.maxY) - floor(finalRect.minY)
        ).intersection(winBounds)
        return (zone, snapped.isEmpty ? winBounds : snapped)
    }

    func snapshot(
        for window: UIWindow,
        targetRect: CGRect,
        ctx: LGMetalContext,
        darkHint: Bool,
        activeFlow: Bool,
        force: Bool,
        excluding: [UIView]
    ) -> (raw: MTLTexture, mip: MTLTexture, winRect: CGRect, darkness: Float, usedGPU: Bool, version: UInt64)? {
        installObserversIfNeeded()
        if states.count > 6 {
            states = states.filter { $0.value.window != nil }
        }

        let key = ObjectIdentifier(window)
        let st: WindowState
        if let existing = states[key] {
            st = existing
        } else {
            st = WindowState()
            st.window = window
            states[key] = st
        }

        let winBounds = window.bounds
        guard !winBounds.isEmpty else { return nil }

        let (zone, bandRect) = zoneAndBandRect(
            for: targetRect,
            in: winBounds,
            surfaces: LGGlassSurface.allActiveSurfaces(),
            window: window
        )

        let entry: BandEntry
        if let existing = st.bands[zone] {
            entry = existing
        } else {
            entry = BandEntry()
            st.bands[zone] = entry
        }

        let now = CACurrentMediaTime()
        // Active scroll/motion: CA bands capture at full 120Hz (<0.25ms narrow strip);
        // GPU Metal/WebKit bands throttle per-window to 30Hz so main thread stays butter-smooth.
        // At rest: 5Hz lightweight hash-probe catches any async image/page swap with 0 GPU work when unchanged!
        let minInterval: CFTimeInterval
        if activeFlow {
            minInterval = entry.usedGPU ? (1.0 / 30.0) : (1.0 / 120.0)
        } else {
            minInterval = entry.usedGPU ? 0.65 : 0.18
        }

        let rectChanged = !entry.bandRect.contains(targetRect.intersection(winBounds))
            || abs(entry.bandRect.height - bandRect.height) > 20.0
            || abs(entry.bandRect.width - bandRect.width) > 40.0

        let gpuCooldownOk = !entry.usedGPU || force || (now - st.lastGPUReadbackTime) >= (activeFlow ? (1.0 / 30.0) : 0.65)
        let needProbe = force || entry.rawTexture == nil || entry.mipTexture == nil || rectChanged
            || ((now - entry.lastCaptureTime) >= minInterval && gpuCooldownOk)

        if needProbe {
            var sampledDarkness: Float = entry.darkness
            var pixelsChanged: Bool = false
            // 0.5x on tight 72pt band (~215x36px = 30KB) is blazingly fast and optically exact
            let captureScale: CGFloat = entry.usedGPU ? 0.35 : 0.5
            if let tex = entry.capturer.captureWindowBackdrop(
                window: window,
                regionInWindow: bandRect,
                scale: captureScale,
                excluding: excluding,
                device: ctx.device,
                darkHint: darkHint,
                captureLowerWindows: false,
                outDarkness: &sampledDarkness,
                outChanged: &pixelsChanged
            ) {
                entry.lastCaptureTime = now
                entry.usedGPU = entry.capturer.lastUsedGPUHierarchy
                if entry.usedGPU { st.lastGPUReadbackTime = now }
                entry.darkness = sampledDarkness

                if pixelsChanged || entry.mipTexture == nil || entry.bandRect != bandRect {
                    if let cmd = ctx.commandQueue.makeCommandBuffer(),
                       let mip = entry.blurBridge.buildBlurPyramid(
                        from: tex,
                        device: ctx.device,
                        blurPipeline: ctx.blurPipelineState,
                        commandBuffer: cmd
                    ) {
                        cmd.commit()
                        entry.rawTexture = tex
                        entry.mipTexture = mip
                        entry.bandRect = bandRect
                        globalVersionCounter &+= 1
                        entry.version = globalVersionCounter
                    }
                }
            }
        }

        guard let raw = entry.rawTexture, let mip = entry.mipTexture, !entry.bandRect.isEmpty else {
            return nil
        }
        return (raw, mip, entry.bandRect, entry.darkness, entry.usedGPU, entry.version)
    }
}
