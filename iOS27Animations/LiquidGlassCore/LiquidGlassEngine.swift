import Foundation
import Metal
import UIKit
import simd

/// 1:1 Swift port of @glass-hq/liquid-glass optical recipes, color matrices, and 13-tap blur pyramid.
enum LGMaterial: Int {
    case regular = 0
    case clear = 1
    case lens = 2
    case knob = 3
    case thumb = 4
}

enum LGAppearanceMode: Int {
    case auto = 0
    case light = 1
    case dark = 2
}

struct LGRecipeBuilder {
    static let fieldCount = 71
    private static let pi = Float.pi

    @inline(__always)
    private static func clamp01(_ v: Float) -> Float {
        min(1.0, max(0.0, v))
    }

    @inline(__always)
    private static func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float {
        a + (b - a) * t
    }

    static func baseNone() -> [Float] {
        var r = [Float](repeating: 0.0, count: fieldCount)
        r[Int(LG_INNER_HEIGHT)] = 1.0
        r[Int(LG_OUTER_HEIGHT)] = 1.0
        r[Int(LG_BLUR_DEPTH)] = -10.0
        r[Int(LG_BLUR_AT_0)] = 1.0
        r[Int(LG_BLUR_AT_1)] = 1.0
        r[Int(LG_BLUR_AT_2)] = 1.0
        r[Int(LG_BLUR_AT_3)] = 1.0
        r[Int(LG_FACE_WHITE)] = 1.0
        r[Int(LG_FACE_SATURATION)] = 1.0
        r[Int(LG_MAX_LUMA)] = 1.0
        r[Int(LG_BLEED_WHITE)] = 1.0
        r[Int(LG_BLEED_SATURATION)] = 1.0
        r[Int(LG_RING_BLUR)] = 1.0
        r[Int(LG_RING_MASK)] = 1.0
        r[Int(LG_SHADOW_RADIUS)] = 1.0
        r[Int(LG_SHADOW_OFFSET)] = 8.0
        r[Int(LG_SHADOW_ALPHA)] = 1.0
        r[Int(LG_RIM_AMOUNT)] = 0.4
        r[Int(LG_RIM_SPREAD)] = (5.0 * pi) / 12.0
        r[Int(LG_HIGHLIGHT_SPREAD)] = (80.0 * pi) / 180.0
        r[Int(LG_HIGHLIGHT_SATURATION)] = 1.1765
        r[Int(LG_HIGHLIGHT_GAIN)] = 0.9118
        r[Int(LG_HIGHLIGHT_LIFT)] = 0.1471
        r[Int(LG_FRINGE_ANGLE)] = pi / 2.0
        r[Int(LG_FRINGE_BAND)] = 1.0
        r[Int(LG_WARP_HEIGHT)] = 1.0
        r[Int(LG_CONTENT_HEIGHT)] = 1.0
        r[Int(LG_GLOW_GAIN)] = 1.67
        r[Int(LG_OPACITY)] = 1.0
        r[Int(LG_SHARP)] = 1.0
        return r
    }

    private static func applyRim(_ r: inout [Float], pixelRatio: Float) {
        let pixel = 1.0 / max(pixelRatio, 1.0)
        if pixel < 0.5 {
            r[Int(LG_RIM_HEIGHT)] = 1.6 * pixel
            r[Int(LG_RIM_OFFSET)] = -1.6 * pixel
            r[Int(LG_RIM_BIAS)] = -0.3
        } else {
            r[Int(LG_RIM_HEIGHT)] = pixel
            r[Int(LG_RIM_OFFSET)] = -pixel
            r[Int(LG_RIM_BIAS)] = -0.25
        }
    }

    private static func highlightSpreadFor(_ side: Float) -> Float {
        lerp((80.0 * pi) / 180.0, pi / 2.0, clamp01((side - 96.0) / 96.0))
    }

    static func makeRegular(side: Float, dark: Bool, pixelRatio: Float) -> [Float] {
        let large = clamp01((side - 64.0) / 96.0)
        var r = baseNone()
        applyRim(&r, pixelRatio: pixelRatio)

        r[Int(LG_INNER_AMOUNT)] = -min(side / 2.0, 60.0)
        r[Int(LG_INNER_HEIGHT)] = min(side / 4.0, 20.0)
        r[Int(LG_OUTER_AMOUNT)] = max(16.0, side / 4.0)
        r[Int(LG_OUTER_HEIGHT)] = max(16.0, side / 5.0)
        r[Int(LG_OUTER_OPACITY)] = 0.6

        r[Int(LG_BLUR)] = 5.0
        r[Int(LG_BLUR_DEPTH)] = -side / 2.0
        r[Int(LG_BLUR_AT_0)] = 0.8 * large
        r[Int(LG_BLUR_AT_1)] = 0.4 * large
        r[Int(LG_BLUR_AT_2)] = 0.5
        r[Int(LG_BLUR_AT_3)] = 1.0

        r[Int(LG_FILL_BLUR)] = 8.0
        r[Int(LG_FILL_DARKEN)] = dark ? 0.9 : 0.0
        r[Int(LG_FILL_LIGHTEN)] = dark ? 0.0 : 0.9
        r[Int(LG_FILL_NORMAL)] = 0.5

        r[Int(LG_FACE_WHITE)] = dark ? 1.125 : 1.03
        r[Int(LG_FACE_BLACK)] = dark ? 0.125 : 0.4
        r[Int(LG_FACE_SATURATION)] = dark ? 1.3 : 1.2
        r[Int(LG_FACE_VEIL)] = dark ? 0.0 : 0.2
        r[Int(LG_MAX_LUMA)] = dark ? max(0.35, 0.6 * (1.0 - large)) : 0.94

        r[Int(LG_BLEED)] = 0.35 * side
        r[Int(LG_BLEED_BLUR)] = large > 0.0 ? min(0.35 * side, 160.0) : 0.0
        r[Int(LG_BLEED_OPACITY)] = (dark ? 0.8 : 0.5) * large
        r[Int(LG_BLEED_WHITE)] = dark ? 0.5 : 1.0
        r[Int(LG_BLEED_BLACK)] = dark ? 0.125 : 0.9
        r[Int(LG_BLEED_SATURATION)] = dark ? 1.0 : 1.2
        r[Int(LG_BLEED_DARKENS)] = dark ? 0.0 : 1.0

        r[Int(LG_OVALIZATION)] = large > 0.0 ? 0.5 : 0.0

        r[Int(LG_RING_WIDTH)] = 4.0
        r[Int(LG_RING_BLUR)] = 5.0
        r[Int(LG_RING_OFFSET)] = 8.0
        r[Int(LG_RING_OPACITY)] = 0.06
        r[Int(LG_RING_MASK)] = 1.0

        r[Int(LG_SHADOW_OPACITY)] = lerp(0.04, dark ? 0.6 : 0.4, large)
        r[Int(LG_SHADOW_RADIUS)] = lerp(4.0, 24.0, large)
        r[Int(LG_SHADOW_ALPHA)] = 0.3

        r[Int(LG_RIM_SPREAD)] = dark ? (5.0 * pi) / 12.0 : (106.0 * pi) / 180.0
        r[Int(LG_HIGHLIGHT)] = 1.0
        r[Int(LG_HIGHLIGHT_SPREAD)] = highlightSpreadFor(side)
        r[Int(LG_GLOW_GAIN)] = dark ? 4.0 : 1.67
        r[Int(LG_SHARP)] = 0.0
        return r
    }

    static func makeClear(side: Float, pixelRatio: Float) -> [Float] {
        var r = baseNone()
        applyRim(&r, pixelRatio: pixelRatio)

        r[Int(LG_INNER_AMOUNT)] = -min(0.65 * side, 60.0)
        r[Int(LG_INNER_HEIGHT)] = min(0.36 * side, 20.0)
        r[Int(LG_OUTER_AMOUNT)] = 0.2 * side
        r[Int(LG_OUTER_HEIGHT)] = 0.125 * side

        r[Int(LG_BLUR)] = 0.75
        r[Int(LG_BLUR_DEPTH)] = -side / 2.0
        r[Int(LG_BLUR_AT_0)] = 1.0
        r[Int(LG_BLUR_AT_1)] = 0.5
        r[Int(LG_BLUR_AT_2)] = 0.5
        r[Int(LG_BLUR_AT_3)] = 1.0

        r[Int(LG_FACE_WHITE)] = 1.08
        r[Int(LG_FACE_BLACK)] = 0.125
        r[Int(LG_FACE_SATURATION)] = 1.06

        r[Int(LG_RING_MASK)] = 0.0
        r[Int(LG_SHADOW_ALPHA)] = 0.1

        r[Int(LG_HIGHLIGHT)] = 1.0
        r[Int(LG_HIGHLIGHT_SPREAD)] = highlightSpreadFor(side)
        r[Int(LG_HIGHLIGHT_SATURATION)] = 1.3333
        r[Int(LG_HIGHLIGHT_GAIN)] = 1.2667
        r[Int(LG_HIGHLIGHT_LIFT)] = 0.2
        return r
    }

    static func makeLifted(kind: LGMaterial, side: Float, dark: Bool, pixelRatio: Float) -> [Float] {
        let knob = (kind != .lens)
        var r = baseNone()
        var tmp = baseNone()
        applyRim(&tmp, pixelRatio: pixelRatio)
        let rimBias = tmp[Int(LG_RIM_BIAS)]

        r[Int(LG_INNER_AMOUNT)] = -min((knob ? 0.3 : 0.15) * side, 60.0)
        r[Int(LG_INNER_HEIGHT)] = min((knob ? 0.18 : 0.1) * side, 20.0)
        r[Int(LG_FACE_BLACK)] = knob ? 0.1 : 0.0
        r[Int(LG_BLEED_DARKENS)] = dark ? 0.0 : 1.0

        r[Int(LG_RING_WIDTH)] = 4.0
        r[Int(LG_RING_BLUR)] = 3.0
        r[Int(LG_RING_OFFSET)] = 8.0
        r[Int(LG_RING_OPACITY)] = knob ? (dark ? 0.4 : 0.15) : 0.1
        r[Int(LG_RING_MASK)] = 0.0

        r[Int(LG_SHADOW_OPACITY)] = knob ? 0.0018 : 0.001
        r[Int(LG_SHADOW_RADIUS)] = 8.0
        r[Int(LG_SHADOW_OFFSET)] = 7.0

        r[Int(LG_RIM_AMOUNT)] = 0.5
        r[Int(LG_RIM_HEIGHT)] = 1.0
        r[Int(LG_RIM_SPREAD)] = (2.0 * pi) / 3.0
        r[Int(LG_RIM_OFFSET)] = -2.0 / max(pixelRatio, 1.0)
        r[Int(LG_RIM_BIAS)] = rimBias

        r[Int(LG_HIGHLIGHT)] = 1.0
        r[Int(LG_HIGHLIGHT_SPREAD)] = highlightSpreadFor(side)

        r[Int(LG_FRINGE)] = knob ? 0.0 : (side / 19.0)
        r[Int(LG_FRINGE_ANGLE)] = -pi / 12.0
        r[Int(LG_FRINGE_BAND)] = 14.0

        r[Int(LG_WARP_AMOUNT)] = (kind == .thumb) ? 0.0 : 9.0
        r[Int(LG_WARP_HEIGHT)] = 36.0

        r[Int(LG_LABEL_AMOUNT)] = -17.5
        r[Int(LG_LABEL_HEIGHT)] = 11.2
        r[Int(LG_CONTENT_AMOUNT)] = knob ? 0.0 : (-0.2 * side)
        r[Int(LG_CONTENT_HEIGHT)] = knob ? 1.0 : (0.16 * side)
        return r
    }

    static func make(material: LGMaterial, side: Float, dark: Bool, pixelRatio: Float) -> [Float] {
        switch material {
        case .regular: return makeRegular(side: side, dark: dark, pixelRatio: pixelRatio)
        case .clear:   return makeClear(side: side, pixelRatio: pixelRatio)
        case .lens, .knob, .thumb:
            return makeLifted(kind: material, side: side, dark: dark, pixelRatio: pixelRatio)
        }
    }

    /// 1:1 original recipe.ts `lowered`: lowered lens/knob/thumb states.
    static func lowered(kind: LGMaterial) -> [Float] {
        var r = baseNone()
        switch kind {
        case .knob:
            r[Int(LG_BLUR)] = 6.0
            r[Int(LG_WARP_AMOUNT)] = 50.0
            r[Int(LG_WARP_HEIGHT)] = 36.0
        case .thumb:
            r[Int(LG_BLUR)] = 6.0
        default:
            break
        }
        return r
    }

    static func mix(_ a: [Float], _ b: [Float], t: Float) -> [Float] {
        let k = clamp01(t)
        if k <= 0.0 { return a }
        if k >= 1.0 { return b }
        var out = [Float](repeating: 0.0, count: fieldCount)
        for i in 0..<fieldCount {
            out[i] = a[i] + (b[i] - a[i]) * k
        }
        return out
    }

    // MARK: - Color Matrices (1:1 LGColor.cpp)

    private static let lumaWeights: [Float] = [0.2126, 0.7152, 0.0722]

    static func toneMatrix(white: Float, black: Float, saturation: Float, veil: Float) -> (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) {
        let keep = 1.0 - veil
        var rows: [SIMD4<Float>] = [.zero, .zero, .zero]
        for row in 0..<3 {
            var vals: [Float] = [0, 0, 0, keep * black + veil]
            for col in 0..<3 {
                vals[col] = keep * (lumaWeights[col] * (white - black - saturation) + (row == col ? saturation : 0.0))
            }
            rows[row] = SIMD4<Float>(vals[0], vals[1], vals[2], vals[3])
        }
        return (rows[0], rows[1], rows[2])
    }

    private static func shifted(_ color: [Float], vividness: Float, lightness: Float) -> [Float] {
        let high = max(color[0], max(color[1], color[2]))
        let low = min(color[0], min(color[1], color[2]))
        let light = (high + low) * 0.5
        let chroma = high - low
        let range: (Float) -> Float = { at in 1.0 - abs(2.0 * at - 1.0) }
        let goal = light * lightness
        let scale = (vividness * range(goal)) / max(range(light), 1e-6)
        return [
            goal + (chroma > 0.0 ? (color[0] - light) * scale : 0.0),
            goal + (chroma > 0.0 ? (color[1] - light) * scale : 0.0),
            goal + (chroma > 0.0 ? (color[2] - light) * scale : 0.0),
        ]
    }

    static func tintMatrix(red: Float, green: Float, blue: Float, dark: Bool) -> (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) {
        let color = [red, green, blue]
        let high = max(red, max(green, blue))
        let low = min(red, min(green, blue))
        var rows: [SIMD4<Float>] = [.zero, .zero, .zero]

        if high - low < 1.0 / 512.0 {
            let white = max(high + (1.0 - high) * 0.8, 1.0 / 256.0)
            let black = min(high * 0.2, 255.0 / 256.0)
            let diag = 0.25 / white / (1.0 - black)
            let offset = ((0.75 * high) / white + 1.0 - 1.0 / white) / (1.0 - black)
            rows[0] = SIMD4<Float>(diag, 0, 0, offset)
            rows[1] = SIMD4<Float>(0, diag, 0, offset)
            rows[2] = SIMD4<Float>(0, 0, diag, offset)
            return (rows[0], rows[1], rows[2])
        }

        let from: Float = 0.15
        let to: Float = dark ? 0.75 : 1.0
        let deep = dark ? color : shifted(color, vividness: 1.2, lightness: 0.6).map(clamp01)
        let pale = dark ? shifted(color, vividness: 0.95, lightness: 1.1) : color

        for row in 0..<3 {
            let slope = (pale[row] - deep[row]) / (to - from)
            let offset = deep[row] - slope * from
            rows[row] = SIMD4<Float>(slope * lumaWeights[0], slope * lumaWeights[1], slope * lumaWeights[2], offset)
        }
        return (rows[0], rows[1], rows[2])
    }
}

/// GPU 13-tap blur pyramid + 1:1 @glass-hq/liquid-glass render encoder helper.
final class LGRendererBridge {
    private var mipTexture: MTLTexture?
    private var levelViews: [MTLTexture] = []

    func releaseIdleResources() {
        levelViews.removeAll(keepingCapacity: false)
        mipTexture = nil
    }

    private func ensureMipTexture(device: MTLDevice, width: Int, height: Int) -> MTLTexture? {
        guard width > 0, height > 0 else { return nil }
        if let existing = mipTexture, existing.width == width, existing.height == height {
            return existing
        }
        let maxDim = max(width, height)
        let levels = max(1, Int(floor(log2(Double(maxDim)))) + 1)
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: true
        )
        desc.mipmapLevelCount = levels
        desc.usage = [.shaderRead, .renderTarget]
        desc.storageMode = .private
        guard let next = device.makeTexture(descriptor: desc) else { return nil }
        var views: [MTLTexture] = []
        views.reserveCapacity(levels - 1)
        for i in 1..<levels {
            guard let view = next.makeTextureView(pixelFormat: next.pixelFormat, textureType: .type2D,
                levels: i..<(i + 1), slices: 0..<1) else { return nil }
            views.append(view)
        }
        levelViews = views
        mipTexture = next
        return next
    }

    func buildBlurPyramid(
        from source: MTLTexture,
        device: MTLDevice,
        blurPipeline: MTLRenderPipelineState,
        commandBuffer: MTLCommandBuffer
    ) -> MTLTexture? {
        guard let mip = ensureMipTexture(device: device, width: source.width, height: source.height) else {
            return nil
        }

        if let blit = commandBuffer.makeBlitCommandEncoder() {
            blit.copy(
                from: source,
                sourceSlice: 0,
                sourceLevel: 0,
                sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                sourceSize: MTLSize(width: source.width, height: source.height, depth: 1),
                to: mip,
                destinationSlice: 0,
                destinationLevel: 0,
                destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
            )
            blit.endEncoding()
        }

        let levels = mip.mipmapLevelCount
        if levels <= 1 { return mip }

        for dstLevel in 1..<levels {
            let srcLevel = dstLevel - 1
            let srcW = max(1, mip.width >> srcLevel)
            let srcH = max(1, mip.height >> srcLevel)
            let dstView = levelViews[dstLevel - 1]

            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = dstView
            pass.colorAttachments[0].loadAction = .dontCare
            pass.colorAttachments[0].storeAction = .store

            guard let enc = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
            enc.setRenderPipelineState(blurPipeline)
            enc.setFragmentTexture(mip, index: 0)
            var blurUniforms = LGBlurUniforms(
                texelSize: SIMD2<Float>(1.0 / Float(srcW), 1.0 / Float(srcH)),
                level: Float(srcLevel),
                _pad: 0.0
            )
            enc.setFragmentBytes(&blurUniforms, length: MemoryLayout<LGBlurUniforms>.size, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
        }

        return mip
    }

    func encodeLiquidGlass(
        commandBuffer: MTLCommandBuffer,
        device: MTLDevice,
        blurPipeline: MTLRenderPipelineState,
        glassPipeline: MTLRenderPipelineState,
        originalSourceTexture: MTLTexture,
        itemTexture: MTLTexture?,
        clearItemTexture: MTLTexture?,
        destinationTexture: MTLTexture,
        viewSizePx: SIMD2<Float>,
        paddingPt: CGPoint,
        cornerRadiusPt: CGFloat,
        stretchScale: CGPoint,
        shapeOffsetPt: CGPoint,
        scale: CGFloat,
        opacity: CGFloat,
        isDark: Bool,
        isLens: Bool,
        featureModule: LGFeatureModule = .controls,
        liftedMaterial: LGMaterial = .lens,
        lensLift: Float,
        tintRed: CGFloat,
        tintGreen: CGFloat,
        tintBlue: CGFloat,
        tintAlpha: CGFloat,
        glowAmount: Float,
        glowFill: Float,
        glowCenterPt: CGPoint,
        glowRadiusPt: Float,
        mergeShapes: [(frame: CGRect, cornerRadius: CGFloat)],
        mergeSmoothingPt: CGFloat,
        softEdgePt: Float = 0.0,
        morphSides: SIMD3<Float>? = nil,
        opticalGains: SIMD3<Float> = SIMD3<Float>(repeating: 1),
        viewportRect: (x: Int, y: Int, width: Int, height: Int)?,
        backdropMapTransform: SIMD4<Float>? = nil,
        backdropDensityPt: Float? = nil,
        precomputedMipBackdrop: MTLTexture? = nil
    ) -> Bool {
        let mipBackdrop: MTLTexture
        if let pre = precomputedMipBackdrop {
            mipBackdrop = pre
        } else if let built = buildBlurPyramid(
            from: originalSourceTexture,
            device: device,
            blurPipeline: blurPipeline,
            commandBuffer: commandBuffer
        ) {
            mipBackdrop = built
        } else {
            return false
        }

        let safeScale = max(Float(scale), 1.0)
        let viewW = max(1.0, viewSizePx.x / safeScale)
        let viewH = max(1.0, viewSizePx.y / safeScale)
        let innerW = max(1.0, viewW - 2.0 * Float(paddingPt.x))
        let innerH = max(1.0, viewH - 2.0 * Float(paddingPt.y))
        let shortSide: Float
        if !mergeShapes.isEmpty {
            var m = Float.greatestFiniteMagnitude
            for sh in mergeShapes {
                m = min(m, Float(max(1.0, min(sh.frame.width, sh.frame.height))))
            }
            shortSide = m.isFinite ? m : min(innerW, innerH)
        } else {
            shortSide = min(innerW, innerH)
        }

        // Resolve appearance mode from per-module user settings (Auto / Light / Dark)
        let appearanceRaw = LUI27Config.shared.appearanceMode(for: featureModule)
        let resolvedDark: Bool
        if appearanceRaw == LGAppearanceMode.light.rawValue {
            resolvedDark = false
        } else if appearanceRaw == LGAppearanceMode.dark.rawValue {
            resolvedDark = true
        } else {
            resolvedDark = isDark
        }

        // Build 1:1 @glass-hq/liquid-glass 71-field recipe (exact upstream recipe.ts values)
        var recipe: [Float]
        if isLens {
            let kind: LGMaterial = (liftedMaterial == .knob || liftedMaterial == .thumb) ? liftedMaterial : .lens
            let lifted = LGRecipeBuilder.make(material: kind, side: shortSide, dark: resolvedDark, pixelRatio: safeScale)
            let lowered = LGRecipeBuilder.lowered(kind: kind)
            recipe = LGRecipeBuilder.mix(lowered, lifted, t: max(0.0, min(1.0, lensLift)))
        } else {
            let matRaw = LUI27Config.shared.materialMode(for: featureModule)
            let mat: LGMaterial = (matRaw == LGMaterial.clear.rawValue) ? .clear : .regular
            recipe = LGRecipeBuilder.make(material: mat, side: morphSides?.x ?? shortSide, dark: resolvedDark, pixelRatio: safeScale)
            if let sides = morphSides, sides.z > 0 {
                let srcMaterial: LGMaterial = LUI27Config.shared.systemGlassMaterialMode == 1 ? .clear : .regular
                let srcMode = LUI27Config.shared.systemGlassAppearanceMode
                let source = LGRecipeBuilder.make(material: srcMaterial, side: sides.y,
                    dark: srcMode == 0 ? isDark : srcMode == 2, pixelRatio: safeScale)
                recipe = LGRecipeBuilder.mix(recipe, source, t: lgClamp(sides.z))
            }
            if opticalGains != SIMD3<Float>(repeating: 1) {
                recipe[Int(LG_HIGHLIGHT)] *= opticalGains.x
                recipe[Int(LG_RIM_BIAS)] *= opticalGains.y
                recipe[Int(LG_RING_OPACITY)] *= opticalGains.y
                recipe[Int(LG_SHADOW_OPACITY)] *= opticalGains.z
                if mat == .clear && opticalGains.z > 1 {
                    recipe[Int(LG_SHADOW_OPACITY)] = (opticalGains.z - 1) * 0.04
                }
            }
        }

        recipe[Int(LG_OPACITY)] = Float(max(0.0, min(1.0, opacity)))

        if tintAlpha > 0.001 {
            recipe[Int(LG_TINT_RED)] = Float(tintRed)
            recipe[Int(LG_TINT_GREEN)] = Float(tintGreen)
            recipe[Int(LG_TINT_BLUE)] = Float(tintBlue)
            recipe[Int(LG_TINT_AMOUNT)] = Float(min(1.0, tintAlpha))
        }

        if LUI27Config.shared.fingerGlowEnabled && (glowAmount > 0.001 || glowFill > 0.001) {
            recipe[Int(LG_GLOW)] = glowAmount
            recipe[Int(LG_GLOW_FILL)] = glowFill
            recipe[Int(LG_GLOW_X)] = Float(glowCenterPt.x + paddingPt.x)
            recipe[Int(LG_GLOW_Y)] = Float(glowCenterPt.y + paddingPt.y)
            recipe[Int(LG_GLOW_RADIUS)] = max(1.0, glowRadiusPt)
        }

        var u = LGGlassUniforms()
        // in.unitUV (0..1) * viewW/viewH -> surface point coordinates (0..viewW, 0..viewH)
        u.fragmentTransform = SIMD4<Float>(viewW, viewH, 0.0, 0.0)
        // surface point coordinates -> backdrop UV (0..1)
        u.mapTransform = backdropMapTransform ?? SIMD4<Float>(1.0 / viewW, 1.0 / viewH, 0.0, 0.0)

        // Backdrop density (exact texels per logical point so lgLevel(radius, density) matches upstream glass.frag 1:1)
        let densityX = backdropDensityPt ?? (Float(mipBackdrop.width) / viewW)
        u.density = max(0.05, densityX)
        u.pixel = 1.0 / safeScale
        u.melt = Float(max(0.0, mergeSmoothingPt))
        u.soft = max(0.0, softEdgePt)
        u.hasContent = (isLens && itemTexture != nil) ? 1 : 0
        u.tintOut = resolvedDark ? 0 : 1

        // Populate shapes & radii
        let shapeCount = mergeShapes.isEmpty ? 1 : min(mergeShapes.count, Int(LG_MAX_SHAPES))
        u.count = Int32(shapeCount)

        withUnsafeMutablePointer(to: &u.shapes) { sp in
            sp.withMemoryRebound(to: SIMD4<Float>.self, capacity: Int(LG_MAX_SHAPES)) { sbuf in
                withUnsafeMutablePointer(to: &u.radii) { rp in
                    rp.withMemoryRebound(to: SIMD4<Float>.self, capacity: Int(LG_MAX_SHAPES)) { rbuf in
                        if mergeShapes.isEmpty {
                            let hw = (innerW * 0.5) * Float(max(0.25, stretchScale.x))
                            let hh = (innerH * 0.5) * Float(max(0.25, stretchScale.y))
                            let cx = viewW * 0.5 + Float(shapeOffsetPt.x)
                            let cy = viewH * 0.5 + Float(shapeOffsetPt.y)
                            let rad = min(Float(cornerRadiusPt), min(hw, hh))
                            sbuf[0] = SIMD4<Float>(cx, cy, hw, hh)
                            rbuf[0] = SIMD4<Float>(rad, rad, rad, rad)
                        } else {
                            for i in 0..<shapeCount {
                                let sh = mergeShapes[i]
                                let cx = Float(sh.frame.midX + paddingPt.x)
                                let cy = Float(sh.frame.midY + paddingPt.y)
                                let hw = Float(sh.frame.width * 0.5)
                                let hh = Float(sh.frame.height * 0.5)
                                let rad = min(Float(sh.cornerRadius), min(hw, hh))
                                sbuf[i] = SIMD4<Float>(cx, cy, hw, hh)
                                rbuf[i] = SIMD4<Float>(rad, rad, rad, rad)
                            }
                        }
                    }
                }
            }
        }

        // Populate 71-field recipe
        withUnsafeMutablePointer(to: &u.recipe) { rp in
            rp.withMemoryRebound(to: Float.self, capacity: LGRecipeBuilder.fieldCount) { rbuf in
                for i in 0..<LGRecipeBuilder.fieldCount {
                    rbuf[i] = recipe[i]
                }
            }
        }

        // Populate tone, bleed, tint matrices
        let faceM = LGRecipeBuilder.toneMatrix(
            white: recipe[Int(LG_FACE_WHITE)],
            black: recipe[Int(LG_FACE_BLACK)],
            saturation: recipe[Int(LG_FACE_SATURATION)],
            veil: recipe[Int(LG_FACE_VEIL)]
        )
        u.faceMatrix = faceM

        let bleedM = LGRecipeBuilder.toneMatrix(
            white: recipe[Int(LG_BLEED_WHITE)],
            black: recipe[Int(LG_BLEED_BLACK)],
            saturation: recipe[Int(LG_BLEED_SATURATION)],
            veil: 0.0
        )
        u.bleedMatrix = bleedM

        let tintM = LGRecipeBuilder.tintMatrix(
            red: recipe[Int(LG_TINT_RED)],
            green: recipe[Int(LG_TINT_GREEN)],
            blue: recipe[Int(LG_TINT_BLUE)],
            dark: resolvedDark
        )
        u.tintMatrix = tintM

        // Render pass
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = destinationTexture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            return false
        }
        if let vp = viewportRect {
            encoder.setViewport(MTLViewport(
                originX: Double(vp.x),
                originY: Double(vp.y),
                width: Double(vp.width),
                height: Double(vp.height),
                znear: 0.0,
                zfar: 1.0
            ))
            encoder.setScissorRect(MTLScissorRect(x: vp.x, y: vp.y, width: vp.width, height: vp.height))
        }

        encoder.setRenderPipelineState(glassPipeline)
        encoder.setFragmentTexture(mipBackdrop, index: 0)
        encoder.setFragmentTexture(itemTexture ?? clearItemTexture, index: 1)
        encoder.setFragmentBytes(&u, length: MemoryLayout<LGGlassUniforms>.size, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        return true
    }
}
