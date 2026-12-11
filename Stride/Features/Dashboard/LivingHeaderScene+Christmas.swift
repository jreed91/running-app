import SwiftUI
import StrideCore

// MARK: - Christmas

extension LivingHeaderScene {
    /// Christmas Eve and Day (Jacob, 2026-12-11: "one more special surprise for Christmas"):
    /// every 45 seconds a sleigh and three reindeer gallop across the sky, low over the hills
    /// and under the greeting, leaving a few twinkling sparkles. Moonlit cream at night, a soft
    /// plum silhouette by day. Not when the scene is still (`time` 0); the hat stays then.
    func drawSleigh(in context: inout GraphicsContext, width: CGFloat, skyHeight: CGFloat) {
        let cycle = time.truncatingRemainder(dividingBy: 45)
        let duration = 9.0
        guard time > 0, cycle < duration else { return }
        let progress = cycle / duration
        let origin = CGPoint(
            x: -90 + (width + 180) * CGFloat(progress),
            y: skyHeight - 84 + 6 * CGFloat(sin(progress * .pi * 1.6))
        )
        let night = !sky.showsSun
        let ink = night ? Self.moonlit : Self.plum
        drawSparkles(behind: origin, progress: progress, ink: ink, night: night, in: &context)
        drawSleighBody(at: origin, ink: ink, in: &context)
        for index in 0..<3 {
            let body = CGPoint(x: origin.x + 6 + CGFloat(index) * 11, y: origin.y - 1)
            drawReindeer(at: body, index: index, ink: ink, in: &context)
        }
        var reins = Path()
        reins.move(to: CGPoint(x: origin.x - 6, y: origin.y))
        reins.addLine(to: CGPoint(x: origin.x + 4, y: origin.y - 1))
        context.stroke(reins, with: .color(ink), lineWidth: 0.6)
    }

    private static let moonlit = Color(red: 0.96, green: 0.91, blue: 0.75).opacity(0.9)
    private static let plum = Color(red: 0.24, green: 0.21, blue: 0.31).opacity(0.55)

    private func drawSparkles(
        behind origin: CGPoint,
        progress: Double,
        ink: Color,
        night: Bool,
        in context: inout GraphicsContext
    ) {
        for index in 0..<8 {
            let fade = (1 - Double(index) / 8) * (night ? 0.8 : 0.5)
            let twinkle = 0.5 + 0.5 * sin(time * 9 + Double(index))
            let centre = CGPoint(
                x: origin.x - 28 - CGFloat(index) * 7,
                y: origin.y + 3 + 2 * CGFloat(sin((progress * 9 - Double(index)) * 0.9))
            )
            let spark = CGRect(x: centre.x - 0.9, y: centre.y - 0.9, width: 1.8, height: 1.8)
            context.fill(Path(ellipseIn: spark), with: .color(ink.opacity(fade * twinkle)))
        }
    }

    /// A curled runner, the box and Santa (a body and a head).
    private func drawSleighBody(at origin: CGPoint, ink: Color, in context: inout GraphicsContext) {
        func point(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint { CGPoint(x: origin.x + dx, y: origin.y + dy) }
        var runner = Path()
        runner.move(to: point(-22, 6))
        runner.addLine(to: point(-6, 6))
        runner.addQuadCurve(to: point(-2, 3), control: point(-2, 6))
        context.stroke(runner, with: .color(ink), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
        var box = Path()
        box.move(to: point(-21, 4))
        box.addLines([point(-20, -1), point(-8, -1)])
        box.addQuadCurve(to: point(-5, 4), control: point(-6, 2))
        box.closeSubpath()
        box.addEllipse(in: CGRect(x: origin.x - 16.4, y: origin.y - 5.4, width: 4.8, height: 4.8))
        box.addEllipse(in: CGRect(x: origin.x - 14.9, y: origin.y - 7.6, width: 2.8, height: 2.8))
        context.fill(box, with: .color(ink))
    }

    /// A galloping reindeer: body, neck, head, antlers, and two legs swinging together.
    private func drawReindeer(at body: CGPoint, index: Int, ink: Color, in context: inout GraphicsContext) {
        let centre = CGPoint(x: body.x, y: body.y + CGFloat(sin(time * 10 + Double(index))))
        let gallop = CGFloat(sin(time * 10 + Double(index) * 1.3))
        func point(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint { CGPoint(x: centre.x + dx, y: centre.y + dy) }
        var solid = Path(ellipseIn: CGRect(x: centre.x - 4, y: centre.y - 1.7, width: 8, height: 3.4))
        solid.addEllipse(in: CGRect(x: centre.x + 4.5, y: centre.y - 4.9, width: 2.2, height: 2.2))
        context.fill(solid, with: .color(ink))
        var limbs = Path()
        limbs.move(to: point(3, -0.5))
        limbs.addLine(to: point(5, -3.5))
        limbs.move(to: point(-2.5, 1))
        limbs.addLine(to: point(-2.5 - 2 * gallop, 4.5))
        limbs.move(to: point(2.5, 1))
        limbs.addLine(to: point(2.5 + 2 * gallop, 4.5))
        context.stroke(limbs, with: .color(ink), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
        var antlers = Path()
        antlers.move(to: point(5, -4.6))
        antlers.addLine(to: point(4, -7))
        antlers.move(to: point(4.5, -6))
        antlers.addLine(to: point(6, -7))
        context.stroke(antlers, with: .color(ink), style: StrokeStyle(lineWidth: 0.8, lineCap: .round))
    }
}
