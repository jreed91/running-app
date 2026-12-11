import SwiftUI
import StrideCore

// MARK: - Hills

/// One hill's crest: a cubic curve across the scene, `lift` points above the ground line.
struct HillCurve {
    let width: CGFloat
    let base: CGFloat
    let rise: CGFloat
    let dip: CGFloat
    let lift: CGFloat

    private var start: CGPoint { CGPoint(x: 0, y: base - lift) }
    private var end: CGPoint { CGPoint(x: width, y: base - lift - rise) }
    private var control1: CGPoint { CGPoint(x: width * 0.3, y: base - lift - dip) }
    private var control2: CGPoint { CGPoint(x: width * 0.65, y: base - lift + dip * 0.6) }

    func path(bottom: CGFloat) -> Path {
        var path = Path()
        path.move(to: start)
        path.addCurve(to: end, control1: control1, control2: control2)
        path.addLine(to: CGPoint(x: width, y: bottom))
        path.addLine(to: CGPoint(x: 0, y: bottom))
        path.closeSubpath()
        return path
    }

    /// Just the crest line, for the hill's lit rim.
    var crest: Path {
        var path = Path()
        path.move(to: start)
        path.addCurve(to: end, control1: control1, control2: control2)
        return path
    }

    /// The crest's height at `target` (an x position): the curve runs left to right, so a short bisection on its
    /// parameter finds the point above `x`.
    func y(atX target: CGFloat) -> CGFloat {
        var low = 0.0, high = 1.0
        for _ in 0..<16 {
            let mid = (low + high) / 2
            if point(at: mid).x < target { low = mid } else { high = mid }
        }
        return point(at: (low + high) / 2).y
    }

    /// The crest at `progress` (0 to 1 along the curve), `raise` points above it.
    func point(at progress: Double, raise: CGFloat = 0) -> CGPoint {
        let along = min(max(progress, 0), 1)
        let rest = 1 - along
        let weights = (
            rest * rest * rest,
            3 * rest * rest * along,
            3 * rest * along * along,
            along * along * along
        )
        return CGPoint(
            x: weights.0 * start.x + weights.1 * control1.x + weights.2 * control2.x + weights.3 * end.x,
            y: weights.0 * start.y + weights.1 * control1.y + weights.2 * control2.y + weights.3 * end.y - raise
        )
    }
}

// MARK: - Runner

/// The runner's colours: flat illustration tones, the near side lit along its sun edge and
/// the far side a shade darker, with a coral top (Route Loop, HomeLayout "A little life").
struct RunnerStyle {
    let body: Color
    let shade: Color
    let rim: Color
    let shoe: Color
    /// The far foot's shoe: a shade darker, but still a shoe (Jacob: "he seems to only have 1 shoe").
    let farShoe: Color
    let shadow: Color
    /// Shorts and tights.
    let kit: Color

    static let day = RunnerStyle(
        body: hex(0x3d4285),
        shade: hex(0x262a5c),
        rim: hex(0x8b92e6),
        shoe: hex(0xffd2a6),
        farShoe: hex(0xd39a70),
        shadow: hex(0x262a5c).opacity(0.22),
        kit: hex(0x1b1e3d)
    )
    static let night = RunnerStyle(
        body: hex(0xd9ddff),
        shade: hex(0x8f96c8),
        rim: .white,
        shoe: .white,
        farShoe: hex(0xb9bfe6),
        shadow: .black.opacity(0.3),
        kit: hex(0x4a5090)
    )

    private static func hex(_ value: UInt32) -> Color {
        Color(
            red: Double((value >> 16) & 0xff) / 255,
            green: Double((value >> 8) & 0xff) / 255,
            blue: Double(value & 0xff) / 255
        )
    }
}

/// The header's runner, drawn like a flat illustration rather than a stick figure (Jacob:
/// "more realistic but still in an animation style"): real proportions and a real gait.
/// `stride` runs 0 to 1 through one full cycle of both legs. Each thigh swings about ±30°
/// with the knee driving forward and the heel kicking up behind; the lowest foot meets the
/// ground and there's a moment of flight between steps. About 24pt tall at `scale` 1.25.
/// The coral top, the sleeves, shorts or tights and what's on the head follow `outfit`.
/// Angles are radians from straight down, forward positive.
struct RunnerFigure {
    /// Where the runner meets the hill.
    let ground: CGPoint
    let stride: Double
    /// Dressed for the weather (`HomeSky.outfit`).
    var outfit = RunnerOutfit(sleeves: .short, tights: false, head: .headband, gloves: false, sunglasses: false)
    var scale: CGFloat = 1.25
    /// Extra forward lean, radians: a little into a climb, back on a descent.
    var leanExtra: Double = 0

    private static let thigh: CGFloat = 6.4, shin: CGFloat = 6.3, foot: CGFloat = 2.4
    private static let torso: CGFloat = 8, upperArm: CGFloat = 4.2, forearm: CGFloat = 3.9
    private static let headRadius: CGFloat = 2.3
    private static let lean = 0.2

    /// The ankle, relative to the hip, for a leg `cycle` of the way through its stride, at 1×.
    private static func ankle(cycle: Double) -> CGPoint {
        let figure = RunnerFigure(ground: .zero, stride: 0, scale: 1)
        return figure.leg(from: .zero, cycle: cycle)[2]
    }

    /// How far the body travels in one stride (two steps) with the stance foot planted: the
    /// distance each stance foot sweeps back under the hip, summed over a cycle (about 25pt
    /// at 1×). Moving the runner by exactly this per stride stops the feet skating.
    private static let unitStrideLength: CGFloat = {
        let samples = 400
        var length: CGFloat = 0
        var previous: (near: Bool, x: CGFloat)?
        for index in 0...samples {
            let cycle = Double(index) / Double(samples)
            let near = ankle(cycle: cycle), far = ankle(cycle: cycle + 0.5)
            let nearStance = near.y >= far.y
            let footX = nearStance ? near.x : far.x
            if let previous, previous.near == nearStance { length += max(0, previous.x - footX) }
            previous = (nearStance, footX)
        }
        return length
    }()

    static func strideLength(scale: CGFloat) -> CGFloat { unitStrideLength * scale }

    /// Where the stance foot is, ahead of (+) or behind (-) the hip, so the step lands on the
    /// hill under the foot rather than under the hip.
    static func stanceOffset(stride: Double, scale: CGFloat) -> CGFloat {
        let near = ankle(cycle: stride), far = ankle(cycle: stride + 0.5)
        return (near.y >= far.y ? near.x : far.x) * scale
    }

    /// One side's limb: its joints, its colours, and whether it catches the light.
    private struct Side {
        let skin: Color
        let kit: Color
        let sleeve: Color
        let shoe: Color
        let rim: Color?
    }

    private func offset(_ point: CGPoint, _ angle: Double, _ length: CGFloat) -> CGPoint {
        CGPoint(x: point.x + sin(angle) * length * scale, y: point.y + cos(angle) * length * scale)
    }

    private func between(_ from: CGPoint, _ toward: CGPoint, _ share: CGFloat) -> CGPoint {
        CGPoint(x: from.x + (toward.x - from.x) * share, y: from.y + (toward.y - from.y) * share)
    }

    /// A point `dx`, `dy` (in figure units) from the head's centre.
    private func nearHead(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint {
        CGPoint(x: head.x + dx * scale, y: head.y + dy * scale)
    }

    /// Hip, knee, ankle and toe for a leg `cycle` of the way through its stride.
    private func leg(from hip: CGPoint, cycle: Double) -> [CGPoint] {
        let turn = 2 * Double.pi
        let thighAngle = 0.1 + 0.55 * cos(turn * cycle)
        let swingFold = pow(max(0, sin(turn * (cycle - 0.5))), 1.4)
        let kneeBend = 0.3 + 0.25 * max(0, sin(turn * cycle)) + 1.55 * swingFold
        let shinAngle = thighAngle - kneeBend
        let toeAngle = shinAngle + 1.45 + 0.35 * max(0, sin(turn * (cycle - 0.55)))
        let knee = offset(hip, thighAngle, Self.thigh)
        let ankle = offset(knee, shinAngle, Self.shin)
        return [hip, knee, ankle, offset(ankle, toeAngle, Self.foot)]
    }

    /// 0 at a foot strike, 1 at the top of the flight between steps.
    private var flight: Double { max(0, cos(2 * Double.pi * 2 * (stride - 0.12))) }

    private var hip: CGPoint {
        let near = leg(from: .zero, cycle: stride)
        let far = leg(from: .zero, cycle: stride + 0.5)
        let lowest = max(near[2].y, near[3].y, far[2].y, far[3].y)
        return CGPoint(x: ground.x, y: ground.y - lowest - 1.2 * scale * flight)
    }

    private var up: Double { Double.pi - Self.lean - leanExtra }
    private var shoulder: CGPoint { offset(hip, up, Self.torso) }
    private var head: CGPoint { offset(offset(shoulder, up - 0.1, 1.2), up - 0.15, Self.headRadius * 0.9) }

    /// The headlamp sits at the brow.
    var lamp: CGPoint { nearHead(2, 0) }

    private func arm(cycle: Double) -> [CGPoint] {
        let swing = -0.75 * cos(2 * Double.pi * cycle) + 0.05
        let elbow = offset(shoulder, swing, Self.upperArm)
        return [shoulder, elbow, offset(elbow, swing + 1.75, Self.forearm)]
    }

    private func line(_ points: [CGPoint], _ width: CGFloat, _ color: Color, in context: inout GraphicsContext) {
        var path = Path()
        path.addLines(points)
        let style = StrokeStyle(lineWidth: width * scale, lineCap: .round, lineJoin: .round)
        context.stroke(path, with: .color(color), style: style)
    }

    /// A thin lighter stroke nudged toward the sun: the lit edge of a limb.
    private func rim(_ points: [CGPoint], _ width: CGFloat, _ color: Color, in context: inout GraphicsContext) {
        let nudge = 0.45 * scale
        line(points.map { CGPoint(x: $0.x + nudge, y: $0.y - nudge) }, width * 0.35, color, in: &context)
    }

    private func dot(_ center: CGPoint, _ radius: CGFloat, _ color: Color, in context: inout GraphicsContext) {
        let size = radius * scale
        let rect = CGRect(x: center.x - size, y: center.y - size, width: size * 2, height: size * 2)
        context.fill(Path(ellipseIn: rect), with: .color(color))
    }

    /// A brim: a flat ellipse starting `dx`, `dy` from the head's centre.
    private func brim(_ dx: CGFloat, _ dy: CGFloat, width: CGFloat, height: CGFloat) -> Path {
        let corner = nearHead(dx, dy)
        return Path(ellipseIn: CGRect(x: corner.x, y: corner.y, width: width * scale, height: height * scale))
    }

    private func drawLeg(_ joints: [CGPoint], _ side: Side, in context: inout GraphicsContext) {
        line([joints[0], joints[1]], 2.9, side.skin, in: &context)
        line([joints[1], joints[2]], 2.1, side.skin, in: &context)
        // Tights run to the ankle; shorts stop above the knee.
        if outfit.tights {
            line([joints[0], joints[1], joints[2]], 2.3, side.kit, in: &context)
        } else {
            line([joints[0], between(joints[0], joints[1], 0.55)], 3.2, side.kit, in: &context)
        }
        if let lit = side.rim {
            rim([joints[0], joints[1]], 2.9, lit, in: &context)
            rim([joints[1], joints[2]], 2.1, lit, in: &context)
        }
        line([joints[2], joints[3]], 2.6, side.shoe, in: &context)
    }

    private func drawArm(_ joints: [CGPoint], _ side: Side, in context: inout GraphicsContext) {
        line(joints, 1.7, side.skin, in: &context)
        switch outfit.sleeves {
        case .long: line(joints, 1.9, side.sleeve, in: &context)
        case .short: line([joints[0], between(joints[0], joints[1], 0.5)], 2.1, side.sleeve, in: &context)
        case .none: break
        }
        if let lit = side.rim { rim(joints, 1.7, lit, in: &context) }
        if outfit.gloves { dot(joints[2], 1.1, .brandGlow, in: &context) }
    }

    func draw(in context: inout GraphicsContext, style: RunnerStyle) {
        let hip = hip
        // A soft shadow on the ground, smaller in flight.
        let shadowWidth = (5.5 - 1.5 * flight) * scale
        let shadow = CGRect(
            x: ground.x + scale - shadowWidth,
            y: ground.y - 0.5 * scale,
            width: shadowWidth * 2,
            height: 2.2 * scale
        )
        context.fill(Path(ellipseIn: shadow), with: .color(style.shadow))
        // The far side first, a shade darker.
        let shadedTop = Color.brand.mix(with: .black, by: 0.18)
        let farKit = style.kit.mix(with: .black, by: 0.25)
        let far = Side(skin: style.shade, kit: farKit, sleeve: shadedTop, shoe: style.farShoe, rim: nil)
        let near = Side(skin: style.body, kit: style.kit, sleeve: .brand, shoe: style.shoe, rim: style.rim)
        drawArm(arm(cycle: stride + 0.5), far, in: &context)
        drawLeg(leg(from: hip, cycle: stride + 0.5), far, in: &context)
        // The waistband, then the coral top with its shaded back and lit front.
        line([hip, offset(hip, up, 2.2)], 3.6, style.kit, in: &context)
        let waist = offset(hip, up, 1.8)
        line([waist, shoulder], 3.8, .brand, in: &context)
        let back = [waist, shoulder].map { CGPoint(x: $0.x - 0.7 * scale, y: $0.y + 0.2 * scale) }
        line(back, 1.2, shadedTop, in: &context)
        let front = [offset(hip, up, 2.2), offset(shoulder, up, -0.4)]
        line(front.map { CGPoint(x: $0.x + 0.9 * scale, y: $0.y - 0.3 * scale) }, 1.1, .brandGlow, in: &context)
        drawLeg(leg(from: hip, cycle: stride), near, in: &context)
        drawHead(in: &context, style: style)
        drawArm(arm(cycle: stride), near, in: &context)
    }

    private func drawHead(in context: inout GraphicsContext, style: RunnerStyle) {
        let radius = Self.headRadius * scale
        line([shoulder, offset(shoulder, up - 0.1, 1.2)], 1.5, style.body, in: &context)
        dot(head, Self.headRadius, style.body, in: &context)
        var crown = Path()
        crown.move(to: head)
        crown.addArc(
            center: head,
            radius: radius,
            startAngle: .radians(0.85 * .pi),
            endAngle: .radians(1.75 * .pi),
            clockwise: false
        )
        crown.closeSubpath()
        context.fill(crown, with: .color(style.shade))
        var lit = Path()
        lit.addArc(
            center: head,
            radius: radius * 0.78,
            startAngle: .radians(-0.45 * .pi),
            endAngle: .radians(0.1 * .pi),
            clockwise: false
        )
        context.stroke(lit, with: .color(style.rim), lineWidth: 0.7 * scale)
        if outfit.sunglasses {
            line([nearHead(0.4, -0.2), nearHead(2.3, -0.1)], 0.9, style.kit, in: &context)
        }
        drawHeadwear(in: &context)
    }

    private func drawHeadwear(in context: inout GraphicsContext) {
        switch outfit.head {
        case .cap:
            // Rain: a coral cap with a brim.
            context.fill(dome(width: 2.55, height: 1.8, lift: 0.7), with: .color(.brand))
            context.fill(brim(0.6, -1.45, width: 3.6, height: 1.2), with: .color(.brand))
        case .beanie:
            // Cold: a coral beanie with a pom-pom.
            context.fill(dome(width: 2.5, height: 2.4, lift: 0.4), with: .color(.brand))
            line([nearHead(-2.4, -0.5), nearHead(2.4, -0.5)], 1, .brandGlow, in: &context)
            dot(nearHead(-0.6, -3.2), 0.9, .brandGlow, in: &context)
        case .visor:
            // Hot: a visor, band and brim, no crown.
            line([nearHead(-2.2, -1), nearHead(2.2, -1.2)], 0.9, .brandGlow, in: &context)
            context.fill(brim(0.8, -1.7, width: 3.4, height: 1.1), with: .color(.brandGlow))
        case .headband:
            line([nearHead(-2.2, -0.9), nearHead(2.2, -1.1)], 0.9, .brandGlow, in: &context)
        }
    }

    /// The top half of an ellipse over the head, for a cap or a beanie.
    private func dome(width: CGFloat, height: CGFloat, lift: CGFloat) -> Path {
        var dome = Path()
        dome.addArc(center: .zero, radius: 1, startAngle: .radians(.pi), endAngle: .radians(0), clockwise: false)
        dome.closeSubpath()
        let place = CGAffineTransform(translationX: head.x - 0.1 * scale, y: head.y - lift * scale)
        return dome.applying(place.scaledBy(x: width * scale, y: height * scale))
    }
}
