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
