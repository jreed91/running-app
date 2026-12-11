import SwiftUI
import StrideCore

// MARK: - Indoors

extension LivingHeaderScene {
    /// Today's run is set to Indoor (Jacob: "what if I'm running indoors"): the sky and weather
    /// stay outside and the runner is on a treadmill in a small lit gym on the near hill, seen
    /// through its window. The belt carries the stance foot back one stride length per stride,
    /// as fast as the hips travel outdoors, so the feet stay planted on it. After the run the
    /// belt stops and the runner sits on the deck with a drink. Indoor kit is a tee whatever the
    /// weather. Still under Reduce Motion and Low Power (`time` 0).
    func drawIndoor(on hill: HillCurve, in context: inout GraphicsContext) {
        let night = !sky.showsSun
        let centre = hill.width * 0.3
        let width: CGFloat = 104
        let height: CGFloat = 60
        let left = centre - width / 2
        let edges = [hill.y(atX: left), hill.y(atX: left + width), hill.y(atX: centre)]
        let top = (edges.min() ?? 0) + 4 - height
        let footing = (edges.max() ?? 0) + 6
        if night { drawWindowGlow(centre: centre, footing: footing, in: &context) }
        context.fill(
            Path(CGRect(x: left, y: top, width: width, height: footing - top)),
            with: .color(night ? Self.wallNight : Self.wallDay)
        )
        drawRoof(left: left, top: top, width: width, night: night, in: &context)
        let window = CGRect(x: left + 9, y: top + 8, width: width - 18, height: height - 16)
        context.drawLayer { room in
            room.clip(to: Path(window))
            drawRoom(window, night: night, in: &room)
        }
        // Glass: a soft sheen, then the frame and the sill.
        var sheen = Path()
        sheen.move(to: CGPoint(x: window.minX + window.width * 0.55, y: window.minY))
        sheen.addLine(to: CGPoint(x: window.minX + window.width * 0.7, y: window.minY))
        sheen.addLine(to: CGPoint(x: window.minX + window.width * 0.45, y: window.maxY))
        sheen.addLine(to: CGPoint(x: window.minX + window.width * 0.3, y: window.maxY))
        context.fill(sheen, with: .color(.white.opacity(0.14)))
        let trim = night ? Color(red: 0.36, green: 0.38, blue: 0.53) : Color(red: 0.98, green: 0.96, blue: 0.93)
        context.stroke(Path(window), with: .color(trim), lineWidth: 2.5)
        let sill = CGRect(x: window.minX - 3, y: window.maxY + 1, width: window.width + 6, height: 3)
        context.fill(Path(sill), with: .color(trim))
    }

    private func drawWindowGlow(centre: CGFloat, footing: CGFloat, in context: inout GraphicsContext) {
        let glow = Path(ellipseIn: CGRect(x: centre - 70, y: footing - 12, width: 140, height: 32))
        context.fill(
            glow,
            with: .radialGradient(
                Gradient(colors: [Color(red: 1, green: 0.84, blue: 0.55).opacity(0.35), .clear]),
                center: CGPoint(x: centre, y: footing + 4),
                startRadius: 4,
                endRadius: 70
            )
        )
    }

    private func drawRoof(
        left: CGFloat,
        top: CGFloat,
        width: CGFloat,
        night: Bool,
        in context: inout GraphicsContext
    ) {
        var roof = Path()
        roof.move(to: CGPoint(x: left - 7, y: top + 1))
        roof.addLine(to: CGPoint(x: left + 14, y: top - 17))
        roof.addLine(to: CGPoint(x: left + width - 14, y: top - 17))
        roof.addLine(to: CGPoint(x: left + width + 7, y: top + 1))
        roof.closeSubpath()
        context.fill(roof, with: .color(night ? Self.roofNight : Self.roofDay))
        guard sky.condition == .snow else { return }
        var cap = Path()
        cap.move(to: CGPoint(x: left - 6, y: top - 1))
        cap.addLine(to: CGPoint(x: left + 14, y: top - 18))
        cap.addLine(to: CGPoint(x: left + width - 14, y: top - 18))
        cap.addLine(to: CGPoint(x: left + width + 6, y: top - 1))
        cap.addLine(to: CGPoint(x: left + width - 14, y: top - 14))
        cap.addLine(to: CGPoint(x: left + 14, y: top - 14))
        cap.closeSubpath()
        context.fill(cap, with: .color(.white))
    }

    /// The lit room: the treadmill (the runner faces right, the console at the front) and the
    /// runner on it, or sitting on the deck once today's run is done.
    private func drawRoom(_ window: CGRect, night: Bool, in context: inout GraphicsContext) {
        let warm = night
            ? [Color(red: 1, green: 0.89, blue: 0.64), Color(red: 0.96, green: 0.75, blue: 0.43)]
            : [Color(red: 1, green: 0.97, blue: 0.92), Color(red: 0.95, green: 0.9, blue: 0.81)]
        context.fill(
            Path(window),
            with: .linearGradient(
                Gradient(colors: warm),
                startPoint: CGPoint(x: 0, y: window.minY),
                endPoint: CGPoint(x: 0, y: window.maxY)
            )
        )
        let done = day == .done
        let scale: CGFloat = 1.3
        let cadence = 1.35
        let deck = window.maxY - 7
        let back = window.minX + 10
        let front = window.maxX - 20
        // The belt's marks run backwards at the runner's speed: stride length times cadence.
        let belt = done ? 0 : CGFloat(time * cadence) * RunnerFigure.strideLength(scale: scale)
        drawTreadmill(along: back...front, deck: deck, belt: belt, running: !done, in: &context)
        let spot = (back + front) / 2 - 4
        let figure: RunnerFigure
        if done {
            figure = RunnerFigure(
                ground: CGPoint(x: spot - 2, y: deck),
                stride: 0,
                outfit: sky.christmas ? Self.indoorKit.wearing(.santa) : Self.indoorKit,
                scale: scale,
                pose: RunnerPose(still: RunnerStill(moment: .sit, clock: time), moment: .sit)
            )
        } else {
            figure = RunnerFigure(
                ground: CGPoint(x: spot, y: deck),
                stride: time == 0 ? 0.15 : (time * cadence).truncatingRemainder(dividingBy: 1),
                outfit: sky.christmas ? Self.indoorKit.wearing(.santa) : Self.indoorKit,
                scale: scale,
                leanExtra: 0.03,
                pose: RunnerPose()
            )
        }
        figure.draw(in: &context, style: night ? .night : .day)
    }

    /// Deck (from `deckSpan`'s back to front), belt marks moved `belt` points backwards, the upright, the rail and the console
    /// (its screen lit while the belt runs).
    private func drawTreadmill(
        along deckSpan: ClosedRange<CGFloat>,
        deck: CGFloat,
        belt: CGFloat,
        running: Bool,
        in context: inout GraphicsContext
    ) {
        let back = deckSpan.lowerBound, front = deckSpan.upperBound
        let frame = Color(red: 0.23, green: 0.24, blue: 0.3)
        context.fill(Path(CGRect(x: back - 2, y: deck, width: front - back + 6, height: 4)), with: .color(frame))
        context.fill(Path(CGRect(x: back, y: deck + 4, width: 3, height: 10)), with: .color(frame))
        context.fill(Path(CGRect(x: front, y: deck + 4, width: 3, height: 10)), with: .color(frame))
        let offset = belt.truncatingRemainder(dividingBy: 7)
        var mark = back - offset
        while mark < front - 2 {
            if mark > back {
                let dash = CGRect(x: mark, y: deck + 1, width: 2.5, height: 1)
                context.fill(Path(dash), with: .color(.white.opacity(0.35)))
            }
            mark += 7
        }
        var upright = Path()
        upright.move(to: CGPoint(x: front + 1, y: deck))
        upright.addLine(to: CGPoint(x: front + 7, y: deck - 27))
        upright.move(to: CGPoint(x: front + 6, y: deck - 22))
        upright.addLine(to: CGPoint(x: front - 8, y: deck - 20))
        context.stroke(upright, with: .color(frame), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        context.fill(Path(CGRect(x: front + 2, y: deck - 33, width: 10, height: 6)), with: .color(frame))
        let screen = !running ? Color(red: 0.6, green: 0.64, blue: 0.72) : Color(red: 0.49, green: 0.88, blue: 0.63)
        context.fill(Path(CGRect(x: front + 4, y: deck - 31.5, width: 6, height: 2)), with: .color(screen))
    }

    private static let roofDay = Color(red: 0.71, green: 0.34, blue: 0.25)
    private static let roofNight = Color(red: 0.17, green: 0.18, blue: 0.28)
    private static let wallDay = Color(red: 0.94, green: 0.89, blue: 0.81)
    private static let wallNight = Color(red: 0.27, green: 0.29, blue: 0.42)

    /// A tee and a headband, whatever it's doing outside.
    static var indoorKit: RunnerOutfit {
        RunnerOutfit(sleeves: .short, tights: false, head: .headband, gloves: false, sunglasses: false)
    }
}
