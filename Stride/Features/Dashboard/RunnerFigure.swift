import SwiftUI
import StrideCore

// MARK: - Runner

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
    /// What the moment adds to the stride (`RunnerMoment`): a surge, a drill, a glance, a wave
    /// or a stretch.
    var pose = RunnerPose()

    private static let thigh: CGFloat = 6.4, shin: CGFloat = 6.3, foot: CGFloat = 2.4
    private static let torso: CGFloat = 8, upperArm: CGFloat = 4.2, forearm: CGFloat = 3.9
    private static let headRadius: CGFloat = 2.3
    private static let lean = 0.2

    /// The ankle, relative to the hip, for a leg `cycle` of the way through its stride, at 1×.
    private static func ankle(cycle: Double) -> CGPoint {
        let figure = RunnerFigure(ground: .zero, stride: 0, scale: 1)
        return figure.leg(from: .zero, cycle: cycle, near: true)[2]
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
    /// hill under the foot rather than under the hip. The weight passes from foot to foot
    /// over the moment both are down, rather than all at once: on a slope a hard switch
    /// dropped the runner by a step's rise in one frame (Jacob: "more fluid").
    static func stanceOffset(stride: Double, scale: CGFloat) -> CGFloat {
        let near = ankle(cycle: stride), far = ankle(cycle: stride + 0.5)
        let nearShare = 1 / (1 + exp(-Double(near.y - far.y) / 0.6))
        return (near.x * CGFloat(nearShare) + far.x * CGFloat(1 - nearShare)) * scale
    }

    /// `max(0, value)` without the corner at 0, so a joint eases out of a pause instead of
    /// starting with a jerk. Same peak of 1 for a sine.
    private static func soft(_ value: Double) -> Double { pow(max(0, value), 1.6) }

    /// One side's limb: its joints, its colours, and whether it catches the light.
    private struct Side {
        let skin: Color
        let kit: Color
        let sleeve: Color
        let shoe: Color
        let sole: Color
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

    /// Hip, knee, ankle and toe for a leg `cycle` of the way through its stride. Butt kicks
    /// fold the swing leg higher (the stance leg is untouched, so the step is the same); a
    /// stop eases the legs to standing, the near heel up to the glute for a quad stretch.
    private func leg(from hip: CGPoint, cycle: Double, near: Bool) -> [CGPoint] {
        let turn = 2 * Double.pi
        var thighAngle = 0.1 + 0.55 * cos(turn * cycle)
        let swingFold = pow(max(0, sin(turn * (cycle - 0.5))), 1.4)
        let kneeBend = 0.3 + 0.25 * Self.soft(sin(turn * cycle)) + 1.55 * (1 + 0.45 * pose.kick) * swingFold
        var shinAngle = thighAngle - kneeBend
        var toeAngle = shinAngle + 1.45 + 0.35 * Self.soft(sin(turn * (cycle - 0.55)))
        if pose.stand > 0 {
            // Standing, the near heel easing up to the glute for a quad stretch.
            let fold = near && !pose.reachUp ? pose.ease : 0
            let weight = pose.stand
            thighAngle += (mix(near ? 0.05 : 0.02, -0.25, fold) - thighAngle) * weight
            shinAngle += (mix(0, -3.0, fold) - shinAngle) * weight
            toeAngle += (mix(1.52, -1.6, fold) - toeAngle) * weight
        }
        if pose.sit > 0 {
            // Sitting on the hill: knees up, feet flat, the far leg a little lower.
            thighAngle += ((near ? 2.25 : 2.0) - thighAngle) * pose.sit
            shinAngle += ((near ? 0.12 : 0.35) - shinAngle) * pose.sit
            toeAngle += (1.6 - toeAngle) * pose.sit
        }
        if pose.squat > 0 || pose.lunge > 0 || pose.raise > 0 {
            strength(&thighAngle, &shinAngle, &toeAngle, near: near)
        }
        let knee = offset(hip, thighAngle, Self.thigh)
        let ankle = offset(knee, shinAngle, Self.shin)
        return [hip, knee, ankle, offset(ankle, toeAngle, Self.foot)]
    }

    /// Strength (in place): a squat (both knees forward, heels down), a lunge (near leg forward,
    /// the far knee down behind on its toes) and a calf raise (onto the toes). The hip height
    /// follows from the feet staying on the ground (`hip`).
    private func strength(_ thigh: inout Double, _ shin: inout Double, _ toe: inout Double, near: Bool) {
        thigh = mix(mix(thigh, near ? 1.3 : 1.2, pose.squat), near ? 1.05 : -0.45, pose.lunge)
        shin = mix(mix(shin, near ? -0.5 : -0.42, pose.squat), near ? -0.05 : -1.55, pose.lunge)
        toe = mix(mix(mix(toe, 1.57, pose.squat), near ? 1.57 : 0.35, pose.lunge), 1.05, pose.raise)
    }

    /// 0 at a foot strike, 1 at the top of the flight between steps. Squared so the body
    /// settles into each landing and lifts out of it, with no bounce at the strike.
    private var flight: Double {
        pow(max(0, cos(2 * Double.pi * 2 * (stride - 0.12))), 2) * (1 - pose.stand) * (1 - pose.sit)
    }

    private func mix(_ from: Double, _ toward: Double, _ share: Double) -> Double { from + (toward - from) * share }

    private var hip: CGPoint {
        let near = leg(from: .zero, cycle: stride, near: true)
        let far = leg(from: .zero, cycle: stride + 0.5, near: false)
        // The lowest foot point, blended near the top so the hip doesn't jolt as the
        // weight passes from heel to toe or from foot to foot.
        let points = [near[2].y, near[3].y, far[2].y, far[3].y]
        let top = points.max() ?? 0, softness = 0.3 * scale
        let blend = points.reduce(0) { $0 + exp(Double(($1 - top) / softness)) }
        let lowest = top + softness * CGFloat(log(blend) - log(2.0))
        let standing = ground.y - lowest - 1.2 * scale * flight
        // Sitting, the seat rests on the hill.
        return CGPoint(x: ground.x, y: standing + (ground.y - 1.2 * scale - standing) * pose.sit)
    }

    /// A surge leans in a little more; standing still is upright, a reach leans back a touch.
    private var up: Double {
        let running = Self.lean + leanExtra + 0.08 * pose.sprint
        let still = pose.reachUp ? -0.04 : 0.04
        // A squat leans well forward over the feet; a lunge stays nearly upright.
        let upright = running + (still - running) * pose.stand + 0.42 * pose.squat + 0.04 * pose.lunge
        // Sitting leans back on the far hand, breathing.
        return Double.pi - mix(upright, -0.32 + 0.035 * pose.breath, pose.sit)
    }
    private var shoulder: CGPoint { offset(hip, up, Self.torso) }
    private var head: CGPoint { offset(offset(shoulder, up - 0.1, 1.2), up - 0.15, Self.headRadius * 0.9) }

    /// The headlamp sits at the brow.
    var lamp: CGPoint { nearHead(2, 0) }

    /// The arm through the stride, driven harder in a surge, then eased toward the moment's
    /// pose: a hand on the ankle (quad stretch), up overhead (reach), the wrist up in front of
    /// the chest (watch) or a wave.
    private func arm(cycle: Double, near: Bool) -> [CGPoint] {
        let swing = -0.75 * cos(2 * Double.pi * cycle) * (1 + 0.35 * pose.sprint) + 0.05
        let elbow = offset(shoulder, swing, Self.upperArm)
        var joints = [shoulder, elbow, offset(elbow, swing + 1.75 + 0.2 * pose.sprint, Self.forearm)]
        if pose.stand > 0 {
            var target: [CGPoint]
            if pose.reachUp {
                target = bent(Double.pi - 0.12 - (near ? 0 : 0.1), Double.pi - 0.05)
            } else if near {
                target = reach(toward: leg(from: hip, cycle: stride, near: true)[2])
            } else {
                target = bent(0.9, 1.3)
            }
            target = blend(bent(0.12, 0.3), target, pose.ease)
            joints = blend(joints, target, pose.stand)
        }
        if pose.squat > 0 {
            // Both arms reach forward to balance the squat.
            let upper = 1.5 - 0.4 * pose.squat + (near ? 0 : 0.08)
            joints = blend(joints, bent(upper, 1.75 - 0.4 * pose.squat), pose.squat)
        }
        if pose.sit > 0 {
            // The near forearm on the knee, the far hand propped behind; a sip now and then.
            joints = blend(joints, near ? bent(0.55, 1.45) : bent(-0.5, -0.2), pose.sit)
            if near, pose.sip > 0 { joints = blend(joints, bent(0.3, 2.75), pose.sip) }
        }
        if near, pose.watch > 0 { joints = blend(joints, bent(0.55, 2.95), pose.watch) }
        if near, pose.wave > 0 {
            joints = blend(joints, bent(Double.pi - 0.7, Double.pi - 0.2 + 0.35 * sin(pose.clock * 9)), pose.wave)
        }
        return joints
    }

    /// An arm with its upper arm and forearm at these angles.
    private func bent(_ upper: Double, _ lower: Double) -> [CGPoint] {
        let elbow = offset(shoulder, upper, Self.upperArm)
        return [shoulder, elbow, offset(elbow, lower, Self.forearm)]
    }

    /// The arm reaching for `target`, the elbow bending back: a two-bone reach.
    private func reach(toward target: CGPoint) -> [CGPoint] {
        let upper = Self.upperArm * scale, lower = Self.forearm * scale
        let deltaX = target.x - shoulder.x, deltaY = target.y - shoulder.y
        let distance = min(max(hypot(deltaX, deltaY), 0.01), (upper + lower) * 0.999)
        let cosine = (upper * upper + distance * distance - lower * lower) / (2 * upper * distance)
        let toward = atan2(Double(deltaX), Double(deltaY))
        let elbow = offset(shoulder, toward - acos(Double(min(max(cosine, -1), 1))), Self.upperArm)
        let hand = offset(elbow, atan2(Double(target.x - elbow.x), Double(target.y - elbow.y)), Self.forearm)
        return [shoulder, elbow, hand]
    }

    private func blend(_ from: [CGPoint], _ toward: [CGPoint], _ share: Double) -> [CGPoint] {
        zip(from, toward).map { between($0, $1, CGFloat(share)) }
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
        let sole = [joints[2], joints[3]].map { CGPoint(x: $0.x, y: $0.y + 0.9 * scale) }
        line(sole, 0.8, side.sole, in: &context)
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
        let far = Side(
            skin: style.shade, kit: farKit, sleeve: shadedTop, shoe: style.farShoe, sole: shadedTop, rim: nil
        )
        let near = Side(
            skin: style.body, kit: style.kit, sleeve: .brand, shoe: style.shoe, sole: .brand, rim: style.rim
        )
        drawArm(arm(cycle: stride + 0.5, near: false), far, in: &context)
        drawLeg(leg(from: hip, cycle: stride + 0.5, near: false), far, in: &context)
        // The waistband, then the coral top with its shaded back and lit front.
        line([hip, offset(hip, up, 2.2)], 3.6, style.kit, in: &context)
        let waist = offset(hip, up, 1.8)
        line([waist, shoulder], 3.8, .brand, in: &context)
        let back = [waist, shoulder].map { CGPoint(x: $0.x - 0.7 * scale, y: $0.y + 0.2 * scale) }
        line(back, 1.2, shadedTop, in: &context)
        let front = [offset(hip, up, 2.2), offset(shoulder, up, -0.4)]
        line(front.map { CGPoint(x: $0.x + 0.9 * scale, y: $0.y - 0.3 * scale) }, 1.1, .brandGlow, in: &context)
        drawLeg(leg(from: hip, cycle: stride, near: true), near, in: &context)
        drawHead(in: &context, style: style)
        let nearArm = arm(cycle: stride, near: true)
        drawArm(nearArm, near, in: &context)
        if pose.sit > 0 { drawBottle(at: nearArm[2], in: &context) }
    }

    /// A water bottle in the near hand while sitting, tipped up for a sip.
    private func drawBottle(at hand: CGPoint, in context: inout GraphicsContext) {
        let tilt = 0.2 + 2.1 * pose.sip
        let place = CGAffineTransform(translationX: hand.x, y: hand.y).rotated(by: -tilt)
        let body = Path(CGRect(x: -0.9 * scale, y: -3.2 * scale, width: 1.8 * scale, height: 3.6 * scale))
        let cap = Path(CGRect(x: -0.6 * scale, y: -3.9 * scale, width: 1.2 * scale, height: 0.8 * scale))
        context.fill(body.applying(place), with: .color(Color(red: 0.31, green: 0.64, blue: 0.88)))
        context.fill(cap.applying(place), with: .color(.white))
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
        case .santa:
            // Christmas: red, a white band, the tip flopping back to a white pom-pom.
            var hat = Path()
            hat.move(to: nearHead(-2.4, -0.6))
            hat.addQuadCurve(to: nearHead(0.2, -4.2), control: nearHead(1.7, -4.2))
            hat.addQuadCurve(to: nearHead(-3.4, -3.1), control: nearHead(-2.4, -4.3))
            hat.addLines([nearHead(-1.8, -2), nearHead(2.3, -0.8)])
            context.fill(hat, with: .color(Color(red: 0.82, green: 0.23, blue: 0.23)))
            line([nearHead(-2.5, -0.6), nearHead(2.4, -0.8)], 1.3, .white, in: &context)
            dot(nearHead(-3.5, -3), 0.9, .white, in: &context)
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
