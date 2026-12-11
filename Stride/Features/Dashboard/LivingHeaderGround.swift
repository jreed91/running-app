import SwiftUI

/// Weather on the living header's ground (Jacob, 2026-12-11: "Can the rain make puddles and
/// snow make snow on the ground?"). Rain lies in three puddles on the near hill, ringed by
/// landing drops, and the runner splashes through them; snow settles on every hill as a wavy
/// cap. Everything is worked out from `time`, so the `Canvas` keeps no state: ripples repeat
/// on a fixed beat and splashes follow the runner's footstrikes. With `time` 0 (Reduce Motion,
/// Low Power) the puddles and snow still show, still.
struct LivingHeaderGround {
    let time: TimeInterval
    let night: Bool

    /// Where along the near hill's width each puddle lies, and how wide it is.
    private static let puddles: [(at: CGFloat, width: CGFloat)] = [(0.2, 22), (0.58, 16), (0.86, 26)]
    static let snowDay = Color.white
    static let snowNight = Color(red: 0.66, green: 0.7, blue: 0.83)

    private var snow: Color { night ? Self.snowNight : Self.snowDay }

    // MARK: Snow

    /// A wavy cap of snow `depth` deep along a hill's crest.
    func drawSnowCap(on hill: HillCurve, depth: CGFloat, in context: inout GraphicsContext) {
        let samples = 48
        let crest = (0...samples).map { hill.point(at: Double($0) / Double(samples)) }
        var cap = Path()
        cap.move(to: CGPoint(x: crest[0].x, y: crest[0].y - 0.5))
        for point in crest.dropFirst() { cap.addLine(to: CGPoint(x: point.x, y: point.y - 0.5)) }
        for point in crest.reversed() {
            let wave = 0.65 + 0.35 * sin(point.x / 11) + 0.2 * sin(point.x / 4.3)
            cap.addLine(to: CGPoint(x: point.x, y: point.y + depth * wave))
        }
        cap.closeSubpath()
        context.fill(cap, with: .color(snow))
    }

    // MARK: Rain

    private func puddleRect(_ puddle: (at: CGFloat, width: CGFloat), on hill: HillCurve) -> CGRect {
        let centerX = hill.width * puddle.at
        let centerY = hill.y(atX: centerX) + 6
        return CGRect(x: centerX - puddle.width, y: centerY - 2.6, width: puddle.width * 2, height: 5.2)
    }

    /// Three puddles on the near hill: the sky's middle colour mixed with white by day, a
    /// deep blue at night, a lit glint, and rings where drops land (three slots a puddle,
    /// each on its own one-second beat at a place picked from the beat's number).
    func drawPuddles(on hill: HillCurve, sky: Color, in context: inout GraphicsContext) {
        let water = night ? Color(red: 0.27, green: 0.33, blue: 0.51).opacity(0.85) : sky.mix(with: .white, by: 0.45)
        let glint = night ? Color(red: 0.59, green: 0.65, blue: 0.9).opacity(0.45) : .white.opacity(0.8)
        for (index, puddle) in Self.puddles.enumerated() {
            let rect = puddleRect(puddle, on: hill)
            let shape = Path(ellipseIn: rect)
            context.fill(shape, with: .color(water))
            var shine = Path()
            shine.addArc(
                center: CGPoint(x: rect.midX, y: rect.midY - 0.4),
                radius: 1,
                startAngle: .radians(1.1 * .pi),
                endAngle: .radians(1.6 * .pi),
                clockwise: false
            )
            let squash = CGAffineTransform(translationX: rect.midX, y: rect.midY - 0.4)
                .scaledBy(x: rect.width * 0.35, y: rect.height * 0.3)
                .translatedBy(x: -rect.midX, y: -(rect.midY - 0.4))
            context.stroke(shine.applying(squash), with: .color(glint), lineWidth: 1.2)
            guard time > 0 else { continue }
            context.drawLayer { layer in
                layer.clip(to: shape)
                for slot in 0..<3 {
                    let beat = time + Double(slot) / 3 + Double(index) * 0.37
                    let age = beat.truncatingRemainder(dividingBy: 1)
                    let seed = (beat - age) * 12.9898 + Double(index * 7 + slot)
                    let ringX = rect.midX + (Self.fraction(seed) - 0.5) * rect.width * 0.6
                    let radius = CGFloat(age) * (4 + 4 * Self.fraction(seed + 1))
                    let ring = CGRect(
                        x: ringX - radius, y: rect.midY - radius * 0.3, width: radius * 2, height: radius * 0.6
                    )
                    layer.stroke(Path(ellipseIn: ring), with: .color(.white.opacity(0.7 * (1 - age))), lineWidth: 0.9)
                }
            }
        }
    }

    /// Whether `position` (an x on the near hill) is in a puddle.
    func isPuddle(atX position: CGFloat, on hill: HillCurve) -> Bool {
        Self.puddles.contains { abs(position - hill.width * $0.at) < $0.width }
    }

    /// The runner's last footstrike (two a stride): if it landed in a puddle, its splash.
    func drawSplash(
        runnerAt runnerX: CGFloat,
        elapsed: TimeInterval,
        gait: (cadence: Double, strideLength: CGFloat),
        on hill: HillCurve,
        in context: inout GraphicsContext
    ) {
        let (cadence, strideLength) = gait
        let strikes = elapsed * cadence * 2
        let sinceStrike = (strikes - strikes.rounded(.down)) / (cadence * 2)
        // The body has moved on half a stride per step since the foot came down.
        let strikeX = runnerX - strideLength / 2 * CGFloat(sinceStrike * cadence * 2)
        guard isPuddle(atX: strikeX, on: hill) else { return }
        drawSplash(
            at: CGPoint(x: strikeX, y: hill.y(atX: strikeX) + 3),
            sinceStrike: sinceStrike,
            strike: strikes.rounded(.down),
            in: &context
        )
    }

    /// A splash where the runner's foot struck a puddle `sinceStrike` seconds ago: seven
    /// droplets thrown up and falling back over about half a second.
    private func drawSplash(
        at foot: CGPoint,
        sinceStrike: TimeInterval,
        strike: Double,
        in context: inout GraphicsContext
    ) {
        guard sinceStrike < 0.6 else { return }
        let fade = min(1, (0.6 - sinceStrike) * 3)
        let drop = night ? Color(red: 0.67, green: 0.73, blue: 0.92) : .white
        let elapsed = CGFloat(sinceStrike)
        for index in 0..<7 {
            let seed = strike * 3.7 + Double(index)
            let speedX = (Self.fraction(seed) - 0.5) * 50
            let speedY = -50 - Self.fraction(seed + 0.5) * 45
            let point = CGPoint(
                x: foot.x + speedX * elapsed,
                y: foot.y - 1 + speedY * elapsed + 130 * elapsed * elapsed
            )
            let size: CGFloat = 1.3
            context.fill(
                Path(ellipseIn: CGRect(x: point.x - size, y: point.y - size, width: size * 2, height: size * 2)),
                with: .color(drop.opacity(0.9 * fade))
            )
        }
    }

    /// A steady pseudo-random 0..<1 for a seed.
    private static func fraction(_ seed: Double) -> CGFloat {
        let value = sin(seed) * 43_758.5453
        return CGFloat(value - value.rounded(.down))
    }
}
