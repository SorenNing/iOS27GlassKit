import Foundation
import CoreGraphics

/// 1:1 Swift port of @glass-hq/liquid-glass motion/spring.ts and motion/flex.ts.

struct LGTiming {
    var response: Float
    var damping: Float
}

final class LGSpring {
    var value: Float
    var target: Float
    var velocity: Float = 0
    var timing: LGTiming

    init(_ value: Float, _ timing: LGTiming) {
        self.value = value
        self.target = value
        self.timing = timing
    }

    func to(_ newTarget: Float, _ newTiming: LGTiming? = nil, impulse: Float = 0) {
        if let t = newTiming { timing = t }
        let w = (2.0 * Float.pi) / max(timing.response, 1e-4)
        velocity += (newTarget - target) * (w * w) * impulse
        target = newTarget
    }

    func jump(_ newValue: Float) {
        value = newValue
        target = newValue
        velocity = 0
    }

    @discardableResult
    func step(_ dt: Float, rest: Float = 1e-3) -> Bool {
        let w = (2.0 * Float.pi) / max(timing.response, 1e-4)
        let k = timing.damping * w
        let x = value - target
        let b = velocity + k * x
        let fall = exp(-k * dt)
        if timing.damping < 1.0 {
            let d = w * sqrt(max(0.0, 1.0 - timing.damping * timing.damping))
            let c = cos(d * dt)
            let s = sin(d * dt)
            let at = x * c + (b / max(d, 1e-6)) * s
            value = target + fall * at
            velocity = fall * (b * c - d * x * s - k * at)
        } else {
            let at = x + b * dt
            value = target + fall * at
            velocity = fall * (b - k * at)
        }
        if abs(value - target) > rest || abs(velocity) > rest * 10.0 {
            return true
        }
        jump(target)
        return false
    }
}

@inline(__always)
func lgClamp(_ v: Float, _ low: Float = 0, _ high: Float = 1) -> Float {
    min(high, max(low, v))
}

@inline(__always)
func lgMix(_ a: Float, _ b: Float, _ t: Float) -> Float {
    a + (b - a) * t
}

func lgSoftLimit(_ value: Float, _ low: Float, _ high: Float) -> Float {
    let give = (high - low) / 3.0
    if give <= 1e-6 { return lgClamp(value, low, high) }
    if value < low { return low + give * tanh((0.55 * (value - low)) / give) }
    if value > high { return high + give * tanh((0.55 * (value - high)) / give) }
    return value
}

struct LGGive {
    var lift: Float
    var stiffness: Float
    var inside: Float
    var held: LGTiming
    var free: LGTiming
    var glow: Float
    var glowAround: Float

    static func of(width: Float, height: Float) -> LGGive {
        let t = lgClamp((min(width, height) - 44.0) / 116.0)
        let u = lgClamp((max(width, height) - 44.0) / 116.0)
        let small = max(width, height) < 120.0
        return LGGive(
            lift: small ? 16.0 : lgMix(16.0, 4.0, t),
            stiffness: small ? 2000.0 : lgMix(6000.0, 24000.0, t),
            inside: 0.25,
            held: LGTiming(response: lgMix(0.262, 0.314, u), damping: 0.625),
            free: LGTiming(response: lgMix(0.4, 0.36, u), damping: lgMix(0.375, 0.6, u)),
            glow: small ? 1.0 : lgMix(1.0, 0.0, t),
            glowAround: small ? 1.0 : lgMix(0.3, 0.2, t)
        )
    }
}

struct LGFingerLight {
    var amount: Float
    var fill: Float
    var x: Float
    var y: Float
    var radius: Float
}

class LGBend {
    let scaleX = LGSpring(1.0, LGTiming(response: 0.3, damping: 1.0))
    let scaleY = LGSpring(1.0, LGTiming(response: 0.3, damping: 1.0))
    let x = LGSpring(0.0, LGTiming(response: 0.3, damping: 1.0))
    let y = LGSpring(0.0, LGTiming(response: 0.3, damping: 1.0))

    func to(_ sx: Float, _ sy: Float, _ dx: Float, _ dy: Float, _ timing: LGTiming) {
        scaleX.to(sx, timing)
        scaleY.to(sy, timing)
        x.to(dx, timing)
        y.to(dy, timing)
    }

    func step(_ dt: Float) -> Bool {
        let m0 = scaleX.step(dt, rest: 1e-5)
        let m1 = scaleY.step(dt, rest: 1e-5)
        let m2 = x.step(dt, rest: 0.01)
        let m3 = y.step(dt, rest: 0.01)
        return m0 || m1 || m2 || m3
    }
}

final class LGFlex: LGBend {
    private let glow = LGSpring(0.0, LGTiming(response: 0.1, damping: 1.0))
    private let around = LGSpring(0.0, LGTiming(response: 0.1, damping: 1.0))
    private let spread = LGSpring(1.0, LGTiming(response: 0.5, damping: 1.0))
    private let glowX = LGSpring(0.0, LGTiming(response: 0.15, damping: 1.0))
    private let glowY = LGSpring(0.0, LGTiming(response: 0.15, damping: 1.0))

    private var give = LGGive.of(width: 44, height: 44)
    private var size: (w: Float, h: Float) = (44, 44)
    private var from: CGPoint?
    private var lift: Float = 0

    var held: Bool { from != nil }

    func press(at: CGPoint, width: Float, height: Float, reducedMotion: Bool = false) {
        give = LGGive.of(width: width, height: height)
        lift = give.lift
        size = (max(1, width), max(1, height))
        from = at
        if around.value < 0.01 {
            glowX.jump(Float(at.x))
            glowY.jump(Float(at.y))
        }
        spread.jump(1.0)
        glow.to(1.0, LGTiming(response: 0.1, damping: 1.0))
        around.to(1.0, LGTiming(response: 0.1, damping: 1.0))
        move(at: at, reducedMotion: reducedMotion)
    }

    func move(at: CGPoint, reducedMotion: Bool = false) {
        guard let origin = from else { return }
        let insideX = lgClamp(Float(at.x), 0, size.w)
        let insideY = lgClamp(Float(at.y), 0, size.h)
        let dx = Float(at.x - origin.x)
        let dy = Float(at.y - origin.y)

        glowX.to(insideX)
        glowY.to(insideY)
        if hypot(dx, dy) > 50.0 {
            around.to(0.5, LGTiming(response: 0.5, damping: 1.0))
            spread.to(2.0)
        }
        if reducedMotion { return }

        let pull: (Float, Float) -> Float = { total, within in
            (abs(total) - (1.0 - self.give.inside) * abs(within)) / self.give.stiffness
        }
        let pullX = pull(dx, insideX - Float(origin.x))
        let pullY = pull(dy, insideY - Float(origin.y))
        let grown = 1.0 + lift / max(size.w, size.h)
        let sx: Float = dx > 0 ? 1 : (dx < 0 ? -1 : 0)
        let sy: Float = dy > 0 ? 1 : (dy < 0 ? -1 : 0)

        to(grown + pullX - pullY,
           grown + pullY - pullX,
           size.w * sx * pullX,
           size.h * sy * pullY,
           give.held)
    }

    func release() {
        from = nil
        to(1.0, 1.0, 0.0, 0.0, give.free)
        glow.to(0.0, LGTiming(response: 0.5, damping: 1.0))
        around.to(0.0, LGTiming(response: 0.5, damping: 1.0))
        spread.to(4.0)
    }

    var light: LGFingerLight? {
        if glow.value < 0.002 && around.value < 0.002 { return nil }
        return LGFingerLight(
            amount: give.glowAround * around.value,
            fill: give.glow * glow.value,
            x: glowX.value,
            y: glowY.value,
            radius: (min(160.0, 1.5 * min(size.w, size.h)) * 0.5) * spread.value
        )
    }

    override func step(_ dt: Float) -> Bool {
        let m0 = glow.step(dt, rest: 0.002)
        let m1 = around.step(dt, rest: 0.002)
        let m2 = spread.step(dt, rest: 0.002)
        let m3 = glowX.step(dt, rest: 0.002)
        let m4 = glowY.step(dt, rest: 0.002)
        return super.step(dt) || m0 || m1 || m2 || m3 || m4
    }
}

final class LGDrift: LGBend {
    private var lastAt: CGPoint?
    private var velocity: CGPoint?
    private var speeding: CGPoint = .zero
    private var still: Float = 0

    func reset() {
        lastAt = nil
        velocity = nil
        speeding = .zero
        still = 0
        scaleX.jump(1.0)
        scaleY.jump(1.0)
        x.jump(0.0)
        y.jump(0.0)
    }

    func follow(at: CGPoint, width: Float, height: Float, held: Bool, dt: Float, reducedMotion: Bool = false) {
        if reducedMotion { return }
        still += dt
        if still < 0.0033 { return }
        sample(at: at, dt: still)
        still = 0

        let t = lgClamp((min(width, height) - 37.0) / 33.0)
        let strength = lgMix(2000.0, 2500.0, t)
        let movement = lgMix(10.0, 100.0, t)
        let least = lgMix(0.9, 0.75, t)
        let most = lgMix(1.1, 1.15, t)

        let lowX = max(least, 1.0 - movement / max(width, 1.0))
        let highX = min(most, 1.0 + movement / max(width, 1.0))
        let lowY = max(least, 1.0 - movement / max(height, 1.0))
        let highY = min(most, 1.0 + movement / max(height, 1.0))

        let a = Float(speeding.x) / strength
        let b = Float(speeding.y) / strength
        let xx = lgSoftLimit(1.0 + a * (highX - 1.0), lowX, highX)
        let xy = lgSoftLimit(1.0 + a * (lowY - 1.0), lowY, highY)
        let yy = lgSoftLimit(1.0 + b * (highY - 1.0), lowY, highY)
        let yx = lgSoftLimit(1.0 + b * (lowX - 1.0), lowX, highX)

        let vel = velocity ?? .zero
        let wayX: Float = vel.x < 0 ? -1.0 : 1.0
        let wayY: Float = vel.y < 0 ? -1.0 : 1.0

        to(xx + yx - 1.0,
           xy + yy - 1.0,
           ((1.0 - xx) * width * wayX) * 0.5,
           ((1.0 - yy) * height * wayY) * 0.5,
           LGTiming(response: lgMix(0.444, 0.5, t),
                    damping: held ? lgMix(0.56, 0.9, t) : lgMix(0.56, 1.0, t)))
    }

    private func sample(at: CGPoint, dt: Float) {
        if dt > 0.05 || lastAt == nil {
            lastAt = at
            velocity = nil
            speeding = .zero
            return
        }
        let prev = lastAt!
        let cur = CGPoint(x: CGFloat(lgMix(Float(prev.x), Float(at.x), 0.3)),
                          y: CGFloat(lgMix(Float(prev.y), Float(at.y), 0.3)))
        lastAt = cur
        let raw = CGPoint(x: (cur.x - prev.x) / CGFloat(dt), y: (cur.y - prev.y) / CGFloat(dt))
        let before = velocity
        let newVel: CGPoint
        if let b = before {
            newVel = CGPoint(x: CGFloat(lgMix(Float(b.x), Float(raw.x), 0.3)),
                             y: CGFloat(lgMix(Float(b.y), Float(raw.y), 0.3)))
        } else {
            newVel = raw
        }
        velocity = newVel
        let change: (CGFloat, CGFloat) -> CGFloat = { now, then in (abs(now) - abs(then)) / CGFloat(dt) }
        let sp = CGPoint(x: change(newVel.x, before?.x ?? 0), y: change(newVel.y, before?.y ?? 0))
        speeding = CGPoint(x: CGFloat(lgMix(Float(speeding.x), Float(sp.x), 0.3)),
                           y: CGFloat(lgMix(Float(speeding.y), Float(sp.y), 0.3)))
    }
}

/// 1:1 spring.ts: How far something gives when pulled past its end, up to 12.
@inline(__always)
func lgBand(_ distance: Float, pull: Float = 1.0) -> Float {
    let s: Float = distance > 0 ? 1.0 : (distance < 0 ? -1.0 : 0.0)
    return s * 12.0 * pull * (1.0 - 1.0 / ((0.55 * abs(distance)) / 12.0 + 1.0))
}

/// 1:1 spring.ts: Bends a value that goes past its limits back towards them.
@inline(__always)
func lgSoft(_ value: Float, low: Float, high: Float) -> Float {
    let give = (high - low) / 3.0
    guard give > 1e-4 else { return lgClamp(value, low, high) }
    if value < low { return low + give * tanh((0.55 * (value - low)) / give) }
    if value > high { return high + give * tanh((0.55 * (value - high)) / give) }
    return value
}
