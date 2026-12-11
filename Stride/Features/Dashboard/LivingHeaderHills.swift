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
    /// Both are trainers with a coral sole, not skin tones (Jacob: "he has no shoes?").
    let farShoe: Color
    let shadow: Color
    /// Shorts and tights.
    let kit: Color

    static let day = RunnerStyle(
        body: hex(0x3d4285),
        shade: hex(0x262a5c),
        rim: hex(0x8b92e6),
        shoe: .white,
        farShoe: hex(0xc3c8de),
        shadow: hex(0x262a5c).opacity(0.22),
        kit: hex(0x1b1e3d)
    )
    static let night = RunnerStyle(
        body: hex(0xd9ddff),
        shade: hex(0x8f96c8),
        rim: .white,
        shoe: .white,
        farShoe: hex(0x9ea4cc),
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

extension LivingHeaderScene {
    /// A flat illustration's lit edge along a hill's crest (Jacob pointed at CARROT):
    /// white by day, a cool blue at night.
    func drawRim(of hill: HillCurve, in context: inout GraphicsContext, opacity: Double) {
        let tone: Color = sky.showsSun ? .white : Color(red: 0.59, green: 0.65, blue: 0.9)
        context.stroke(
            hill.crest.offsetBy(dx: 0, dy: 1.2),
            with: .color(tone.opacity(sky.showsSun ? opacity : opacity * 0.5)),
            style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
        )
    }
}
