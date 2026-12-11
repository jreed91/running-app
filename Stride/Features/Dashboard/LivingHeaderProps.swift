import SwiftUI
import StrideCore

/// The living header's props, our own and on the running theme (Jacob's CARROT recording,
/// 2026-12-11, asked for a fuller scene; CARROT's own art isn't copied): three rounded
/// bushes, a coral route flag and a small trail marker on the far hill, and grass tufts with
/// little specks on the near hill. Fixed places, so nothing jitters between frames.
struct LivingHeaderProps {
    let far: HillCurve
    let near: HillCurve
    let night: Bool
    /// Snow lying on the bushes.
    var snowy = false
    /// Bushes are the rolling hills' own; places with a landmark leave out the flag and marker.
    var scenery: HomeScenery = .hills

    /// Where along the far hill (0 to 1) each bush stands, and its size.
    private static let bushes: [(at: Double, size: CGFloat)] = [(0.1, 7), (0.56, 5), (0.88, 8)]
    private static let tufts: [Double] = [0.07, 0.24, 0.47, 0.66, 0.93]
    /// Specks on the near hill: where, how far below its crest, and whether a dash or a dot.
    private struct Speck {
        let at: Double
        let depth: CGFloat
        let dash: Bool
    }

    private static let specks: [Speck] = [
        Speck(at: 0.15, depth: 9, dash: false),
        Speck(at: 0.31, depth: 5, dash: true),
        Speck(at: 0.52, depth: 11, dash: false),
        Speck(at: 0.7, depth: 6, dash: true),
        Speck(at: 0.83, depth: 10, dash: false),
        Speck(at: 0.97, depth: 7, dash: true)
    ]

    private static let nightRim = Color(red: 0.59, green: 0.65, blue: 0.9)
    private var lit: Color { night ? Self.nightRim.opacity(0.35) : .white.opacity(0.7) }
    private var post: Color {
        night ? Color(red: 0.56, green: 0.59, blue: 0.78) : Color(red: 0.36, green: 0.37, blue: 0.56)
    }

    func draw(in context: inout GraphicsContext, farTone: Color, nearTone: Color) {
        let shade = night ? Color.black : Color(red: 0.35, green: 0.29, blue: 0.42)
        if scenery == .hills { drawBushes(in: &context, tone: farTone.mix(with: shade, by: night ? 0.25 : 0.16)) }
        if [.hills, .mountains, .forest].contains(scenery) {
            drawFlag(in: &context)
            drawMarker(in: &context)
        }
        drawTufts(in: &context)
        drawSpecks(in: &context, tone: nearTone.mix(with: shade, by: night ? 0.3 : 0.12))
    }

    private func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    private func drawBushes(in context: inout GraphicsContext, tone: Color) {
        for bush in Self.bushes {
            var foot = far.point(at: bush.at)
            foot.y += 3
            let size = bush.size
            let top = CGPoint(x: foot.x, y: foot.y - size * 0.45)
            var shape = circle(CGPoint(x: foot.x - size * 0.7, y: foot.y), size * 0.7)
            shape.addPath(circle(CGPoint(x: foot.x + size * 0.6, y: foot.y + 0.5), size * 0.75))
            shape.addPath(circle(top, size))
            context.fill(shape, with: .color(tone))
            var edge = Path()
            edge.addArc(
                center: top,
                radius: size * 0.72,
                startAngle: .radians(-0.8 * .pi),
                endAngle: .radians(-0.35 * .pi),
                clockwise: false
            )
            context.stroke(edge, with: .color(lit), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            if snowy { drawSnowTop(on: foot, size: size, in: &context) }
        }
    }

    /// Snow on a bush: two flattened half-domes on its top.
    private func drawSnowTop(on foot: CGPoint, size: CGFloat, in context: inout GraphicsContext) {
        var snow = Path()
        let caps = [CGRect(x: 0, y: 1.1, width: 0.9, height: 0.42), CGRect(x: -0.75, y: 0.45, width: 0.5, height: 0.28)]
        for cap in caps {
            var dome = Path()
            dome.addArc(center: .zero, radius: 1, startAngle: .radians(.pi), endAngle: .radians(0), clockwise: false)
            dome.closeSubpath()
            // Each cap: its offset from the bush's foot (x across, y up) and its half-size.
            let place = CGAffineTransform(translationX: foot.x + cap.minX * size, y: foot.y - cap.minY * size)
                .scaledBy(x: cap.width * size, y: cap.height * size)
            snow.addPath(dome.applying(place))
        }
        context.fill(snow, with: .color(night ? LivingHeaderGround.snowNight : LivingHeaderGround.snowDay))
    }

    private func drawFlag(in context: inout GraphicsContext) {
        var foot = far.point(at: 0.36)
        foot.y += 2
        var pole = Path()
        pole.move(to: foot)
        pole.addLine(to: CGPoint(x: foot.x, y: foot.y - 17))
        context.stroke(pole, with: .color(post), lineWidth: 1.6)
        var pennant = Path()
        pennant.move(to: CGPoint(x: foot.x, y: foot.y - 17))
        pennant.addQuadCurve(
            to: CGPoint(x: foot.x + 10, y: foot.y - 13.5),
            control: CGPoint(x: foot.x + 6, y: foot.y - 16)
        )
        pennant.addLine(to: CGPoint(x: foot.x, y: foot.y - 10))
        pennant.closeSubpath()
        context.fill(pennant, with: .color(.brand))
    }

    private func drawMarker(in context: inout GraphicsContext) {
        var foot = far.point(at: 0.75)
        foot.y += 2
        context.fill(Path(CGRect(x: foot.x - 1, y: foot.y - 11, width: 2, height: 11)), with: .color(post))
        let sign = CGRect(x: foot.x - 7, y: foot.y - 19, width: 14, height: 9)
        let face = night ? Color(red: 0.23, green: 0.25, blue: 0.4) : Color.white
        context.fill(Path(roundedRect: sign, cornerRadius: AppRadius.micro), with: .color(face))
        // A coral chevron: the route goes this way.
        var chevron = Path()
        chevron.move(to: CGPoint(x: sign.midX - 2, y: sign.minY + 2.2))
        chevron.addLine(to: CGPoint(x: sign.midX + 1.8, y: sign.midY))
        chevron.addLine(to: CGPoint(x: sign.midX - 2, y: sign.maxY - 2.2))
        let stroke = StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
        context.stroke(chevron, with: .color(.brand), style: stroke)
    }

    private func drawTufts(in context: inout GraphicsContext) {
        var blades = Path()
        for spot in Self.tufts {
            var root = near.point(at: spot)
            root.y += 4
            blades.move(to: CGPoint(x: root.x - 3, y: root.y))
            blades.addQuadCurve(
                to: CGPoint(x: root.x - 6, y: root.y - 6),
                control: CGPoint(x: root.x - 4, y: root.y - 4)
            )
            blades.move(to: root)
            blades.addLine(to: CGPoint(x: root.x, y: root.y - 7))
            blades.move(to: CGPoint(x: root.x + 3, y: root.y))
            blades.addQuadCurve(
                to: CGPoint(x: root.x + 6, y: root.y - 5.5),
                control: CGPoint(x: root.x + 4, y: root.y - 4)
            )
        }
        let tone = night ? Self.nightRim.opacity(0.25) : .white.opacity(0.6)
        context.stroke(blades, with: .color(tone), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
    }

    private func drawSpecks(in context: inout GraphicsContext, tone: Color) {
        for speck in Self.specks {
            var spot = near.point(at: speck.at)
            spot.y += speck.depth
            if speck.dash {
                var dash = Path()
                dash.move(to: CGPoint(x: spot.x - 5, y: spot.y))
                dash.addLine(to: CGPoint(x: spot.x + 5, y: spot.y))
                context.stroke(dash, with: .color(tone), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
            } else {
                context.fill(circle(spot, 1.6), with: .color(tone))
            }
        }
    }
}
