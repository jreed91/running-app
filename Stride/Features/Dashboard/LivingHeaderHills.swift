import SwiftUI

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

/// The header's runner, drawn by hand rather than from an icon: a head, a torso leaning into
/// the run, and arms and legs that swing through a stride (`phase` in radians). About 18pt
/// tall, round caps and joins, so it reads as a little ink drawing on the hill.
struct RunnerFigure {
    /// Where the feet meet the trail.
    let feet: CGPoint
    let phase: Double

    private var hip: CGPoint { CGPoint(x: feet.x, y: feet.y - 8) }
    private var shoulder: CGPoint { CGPoint(x: feet.x + 2.2, y: feet.y - 14) }
    private var head: CGPoint { CGPoint(x: feet.x + 3.4, y: feet.y - 17.2) }

    /// A limb from `root`, swinging by `swing` radians around straight down, bent at the
    /// middle joint by `bend`.
    private func limb(from root: CGPoint, length: CGFloat, swing: Double, bend: Double) -> [CGPoint] {
        let upper = CGPoint(x: root.x + length * sin(swing), y: root.y + length * cos(swing))
        let lower = CGPoint(x: upper.x + length * sin(swing + bend), y: upper.y + length * cos(swing + bend))
        return [root, upper, lower]
    }

    func draw(in context: inout GraphicsContext, color: Color) {
        let swing = sin(phase)
        var body = Path()
        // Legs: one forward while the other pushes back; the back knee folds more.
        for side in [1.0, -1.0] {
            let stride = swing * side
            body.addLines(limb(from: hip, length: 4.4, swing: -0.75 * stride, bend: -(0.7 + 0.5 * stride)))
        }
        // Torso, leaning forward.
        body.move(to: hip)
        body.addLine(to: shoulder)
        // Arms swing against the legs, elbows bent.
        for side in [1.0, -1.0] {
            body.addLines(limb(from: shoulder, length: 3.4, swing: 0.8 * swing * side, bend: 1.4))
        }
        context.stroke(
            body,
            with: .color(color),
            style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
        )
        let headRect = CGRect(x: head.x - 2.1, y: head.y - 2.1, width: 4.2, height: 4.2)
        context.fill(Path(ellipseIn: headRect), with: .color(color))
    }

    /// Rain: a coral cap with a brim.
    func drawCap(in context: inout GraphicsContext) {
        var cap = Path()
        cap.addEllipse(in: CGRect(x: head.x - 2.3, y: head.y - 2.8, width: 4.6, height: 2.8))
        cap.addRoundedRect(
            in: CGRect(x: head.x + 1, y: head.y - 1.4, width: 3.2, height: 1.1),
            cornerSize: CGSize(width: 0.5, height: 0.5)
        )
        context.fill(cap, with: .color(.brand))
    }
}
