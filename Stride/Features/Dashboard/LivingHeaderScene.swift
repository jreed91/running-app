import SwiftUI

// MARK: - Scene

/// The painted sky: gradient, sun or moon, stars, weather and hills, in one `Canvas` so
/// the moving parts are one layer. `time` is 0 when the scene is still. The bottom
/// `ground` points are the page's own background, where the week strip and the fixed cards
/// sit; weather and stars stay above it.
struct LivingHeaderScene: View {
    let sky: HomeSky
    let time: TimeInterval
    let ground: CGFloat

    var body: some View {
        Canvas { context, size in
            let palette = LivingHeaderPalette(phase: sky.phase)
            let rect = CGRect(origin: .zero, size: size)
            context.fill(
                Path(rect),
                with: .linearGradient(
                    Gradient(colors: palette.sky),
                    startPoint: .zero,
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
            // Everything above the ground band.
            let skySize = CGSize(width: size.width, height: max(size.height - ground, 1))
            if sky.showsStars { drawStars(in: &context, size: skySize) }
            drawSunOrMoon(in: &context, size: skySize, palette: palette)
            switch sky.condition {
            case .clear:
                if sky.showsSun { drawWisps(in: &context, size: skySize, palette: palette) }
            case .cloudy: drawClouds(in: &context, size: skySize, palette: palette, count: 3)
            case .fog: drawFog(in: &context, size: skySize)
            case .rain:
                drawClouds(in: &context, size: skySize, palette: palette, count: 3)
                drawRain(in: &context, size: skySize)
            case .snow:
                drawClouds(in: &context, size: skySize, palette: palette, count: 2)
                drawSnow(in: &context, size: skySize)
            }
            drawHills(in: &context, size: size, skyHeight: skySize.height, palette: palette)
        }
    }

    /// Where the sun or the moon is: a small arc in the trailing column, above today's
    /// loop, so it never crosses the greeting on the leading side (2026-12-11: the moon
    /// sat on the eyebrow text). Low at the ends of its arc, high in the middle.
    private func bodyPoint(size: CGSize) -> CGPoint {
        CGPoint(
            x: size.width - 108 + 84 * sky.arc,
            y: 20 + 30 * (1 - sin(.pi * sky.arc))
        )
    }

    private func drawSunOrMoon(in context: inout GraphicsContext, size: CGSize, palette: LivingHeaderPalette) {
        let center = bodyPoint(size: size)
        if sky.showsSun {
            // The glow breathes slowly, about every twelve seconds.
            let reach = 36 * (1 + 0.1 * sin(time * 0.5))
            let glow = CGRect(x: center.x - reach, y: center.y - reach, width: reach * 2, height: reach * 2)
            context.fill(
                Path(ellipseIn: glow),
                with: .radialGradient(
                    Gradient(colors: [palette.sun.opacity(0.4 + 0.08 * sin(time * 0.5)), palette.sun.opacity(0)]),
                    center: center,
                    startRadius: 8,
                    endRadius: reach
                )
            )
            let disc = CGRect(x: center.x - 13, y: center.y - 13, width: 26, height: 26)
            context.fill(Path(ellipseIn: disc), with: .color(palette.sun))
        } else {
            // A crescent: a disc with a second, offset disc cut out of it.
            context.drawLayer { layer in
                layer.fill(
                    Path(ellipseIn: CGRect(x: center.x - 11, y: center.y - 11, width: 22, height: 22)),
                    with: .color(Color(red: 0.95, green: 0.92, blue: 0.85))
                )
                layer.blendMode = .destinationOut
                layer.fill(
                    Path(ellipseIn: CGRect(x: center.x - 6, y: center.y - 15, width: 22, height: 22)),
                    with: .color(.black)
                )
            }
        }
    }

    private func drawStars(in context: inout GraphicsContext, size: CGSize) {
        for index in 0..<26 {
            let seed = Double(index)
            let posX = Self.fraction(seed * 12.9898) * size.width
            let posY = Self.fraction(seed * 78.233) * size.height * 0.6
            let twinkle = 0.45 + 0.55 * abs(sin(time * 0.6 + seed * 1.7))
            let radius = 0.6 + Self.fraction(seed * 3.1) * 0.9
            context.fill(
                Path(ellipseIn: CGRect(x: posX - radius, y: posY - radius, width: radius * 2, height: radius * 2)),
                with: .color(.white.opacity(twinkle))
            )
        }
    }

    /// Clouds drift from left to right at a few points a second.
    private func drawClouds(
        in context: inout GraphicsContext,
        size: CGSize,
        palette: LivingHeaderPalette,
        count: Int
    ) {
        let span = size.width + 140
        for index in 0..<count {
            let seed = Double(index)
            let speed = 4 + seed * 1.5
            let start = Self.fraction(seed * 4.7) * span
            let posX = (start + time * speed).truncatingRemainder(dividingBy: span) - 70
            let posY = size.height * (0.16 + 0.14 * seed)
            let scale = 0.8 + 0.25 * seed
            var cloud = Path()
            cloud.addEllipse(in: CGRect(x: posX, y: posY, width: 60 * scale, height: 20 * scale))
            cloud.addEllipse(in: CGRect(
                x: posX + 12 * scale, y: posY - 10 * scale, width: 30 * scale, height: 24 * scale
            ))
            cloud.addEllipse(in: CGRect(
                x: posX + 28 * scale, y: posY - 6 * scale, width: 24 * scale, height: 20 * scale
            ))
            context.fill(cloud, with: .color(palette.cloud))
        }
    }

    /// A clear sky still moves: two soft, feathered streaks of high cloud drift across
    /// slowly, high in the sky (a hard-edged bar there read as a scroll bar).
    private func drawWisps(in context: inout GraphicsContext, size: CGSize, palette: LivingHeaderPalette) {
        let span = size.width + 240
        for index in 0..<2 {
            let seed = Double(index)
            let start = Self.fraction(seed * 7.3 + 1) * span
            let posX = (start + time * (2.5 + seed)).truncatingRemainder(dividingBy: span) - 120
            let posY = size.height * (0.12 + 0.1 * seed)
            let length = 120 - 30 * seed
            context.drawLayer { layer in
                layer.addFilter(.blur(radius: 3))
                for puff in 0..<4 {
                    let step = Double(puff)
                    let rect = CGRect(
                        x: posX + step * length / 5,
                        y: posY + sin(step * 1.7 + seed) * 2,
                        width: length / 2.4,
                        height: 6 - step * 0.6
                    )
                    layer.fill(Path(ellipseIn: rect), with: .color(palette.cloud.opacity(0.22)))
                }
            }
        }
    }

    private func drawRain(in context: inout GraphicsContext, size: CGSize) {
        var streaks = Path()
        for index in 0..<42 {
            let seed = Double(index)
            let posX = Self.fraction(seed * 9.31) * (size.width + 20)
            let posY = (Self.fraction(seed * 5.17) * size.height + time * 140)
                .truncatingRemainder(dividingBy: size.height)
            streaks.move(to: CGPoint(x: posX, y: posY))
            streaks.addLine(to: CGPoint(x: posX - 3, y: posY + 9))
        }
        context.stroke(streaks, with: .color(.white.opacity(0.4)), style: StrokeStyle(lineWidth: 1, lineCap: .round))
    }

    private func drawSnow(in context: inout GraphicsContext, size: CGSize) {
        for index in 0..<30 {
            let seed = Double(index)
            let posY = (Self.fraction(seed * 5.17) * size.height + time * 18)
                .truncatingRemainder(dividingBy: size.height)
            let posX = Self.fraction(seed * 9.31) * size.width + 6 * sin(time * 0.8 + seed)
            context.fill(
                Path(ellipseIn: CGRect(x: posX - 1.5, y: posY - 1.5, width: 3, height: 3)),
                with: .color(.white.opacity(0.8))
            )
        }
    }

    private func drawFog(in context: inout GraphicsContext, size: CGSize) {
        for index in 0..<2 {
            let seed = Double(index)
            let posY = size.height * (0.38 + 0.16 * seed)
            let drift = 10 * sin(time * 0.15 + seed * 2)
            let band = CGRect(x: -20 + drift, y: posY, width: size.width + 40, height: 18)
            context.fill(
                Path(roundedRect: band, cornerSize: CGSize(width: 9, height: 9)),
                with: .color(.white.opacity(0.18))
            )
        }
    }

    /// Two hills in tones of the sky (dark at night, pale while the sun is up), then the
    /// page itself rising over them in a gentle curve: the ground under the week strip and
    /// the fixed cards is Home's own background, so the scene falls into the rest of the
    /// screen (Jacob, 2026-12-11).
    private func drawHills(
        in context: inout GraphicsContext,
        size: CGSize,
        skyHeight: CGFloat,
        palette: LivingHeaderPalette
    ) {
        let width = size.width
        let bottom = size.height
        let far = HillCurve(width: width, base: skyHeight, rise: 8, dip: 26, lift: 34)
        context.fill(far.path(bottom: bottom), with: .color(palette.farHill))
        drawRim(of: far, in: &context, opacity: 0.55)
        drawRunner(in: &context, along: far)
        let near = HillCurve(width: width, base: skyHeight, rise: -6, dip: -18, lift: 16)
        context.fill(near.path(bottom: bottom), with: .color(palette.nearHill))
        drawRim(of: near, in: &context, opacity: 0.6)
        // The page: rises from the left, settles flat by the week strip.
        var page = Path()
        page.move(to: CGPoint(x: 0, y: skyHeight + 2))
        page.addCurve(
            to: CGPoint(x: width, y: skyHeight - 4),
            control1: CGPoint(x: width * 0.4, y: skyHeight - 16),
            control2: CGPoint(x: width * 0.7, y: skyHeight + 6)
        )
        page.addLine(to: CGPoint(x: width, y: bottom))
        page.addLine(to: CGPoint(x: 0, y: bottom))
        page.closeSubpath()
        context.fill(page, with: .color(.surfacePrimary))
    }

    /// A flat illustration's lit edge along a hill's crest (Jacob pointed at CARROT):
    /// white by day, a cool blue at night.
    private func drawRim(of hill: HillCurve, in context: inout GraphicsContext, opacity: Double) {
        let tone: Color = sky.showsSun ? .white : Color(red: 0.59, green: 0.65, blue: 0.9)
        context.stroke(
            hill.crest.offsetBy(dx: 0, dy: 1.2),
            with: .color(tone.opacity(sky.showsSun ? opacity : opacity * 0.5)),
            style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
        )
    }

    /// The running theme: now and then an illustrated runner runs the far hill's rim left to
    /// right (about 25 seconds across, then a pause off screen). No drawn trail (Jacob: "I
    /// don't like the dotted line"). At night the runner wears a headlamp; they're dressed
    /// for the weather (`HomeSky.outfit`); in snow they slow down and leave footprints; in
    /// fog they fade. Still under Reduce Motion and Low Power, where `time` is 0 and the
    /// runner stands mid-stride near the start.
    private func drawRunner(in context: inout GraphicsContext, along hill: HillCurve) {
        // The weather sets the pace: snow slows the runner to a careful jog.
        let crossing = sky.condition == .snow ? 38.0 : 25.0
        let lap = crossing + 15
        let progress = time == 0 ? 0.08 : (time.truncatingRemainder(dividingBy: lap)) / crossing
        guard progress <= 1.04 else { return }
        let cadence = sky.condition == .snow ? 0.85 : 1.3
        let stride = time == 0 ? 0.15 : (time * cadence).truncatingRemainder(dividingBy: 1)
        if sky.condition == .snow {
            drawFootprints(in: &context, along: hill, behind: progress)
        }
        let figure = RunnerFigure(ground: hill.point(at: progress, raise: -1.5), stride: stride, outfit: sky.outfit)
        if !sky.showsSun {
            // The headlamp: a soft beam ahead of the runner.
            let lamp = figure.lamp
            var beam = Path()
            beam.move(to: lamp)
            beam.addLine(to: CGPoint(x: lamp.x + 36, y: lamp.y - 3))
            beam.addLine(to: CGPoint(x: lamp.x + 36, y: lamp.y + 12))
            beam.closeSubpath()
            context.fill(
                beam,
                with: .linearGradient(
                    Gradient(colors: [Color(red: 1, green: 0.93, blue: 0.67).opacity(0.7), .clear]),
                    startPoint: lamp,
                    endPoint: CGPoint(x: lamp.x + 34, y: lamp.y + 6)
                )
            )
        }
        context.drawLayer { layer in
            // Fog: the runner is half lost in it.
            if sky.condition == .fog { layer.opacity = 0.55 }
            figure.draw(in: &layer, style: sky.showsSun ? .day : .night)
        }
    }

    /// Snow: a line of footprints behind the runner, the oldest fading first.
    private func drawFootprints(in context: inout GraphicsContext, along hill: HillCurve, behind progress: Double) {
        let steps = 10
        for step in 1...steps {
            let back = progress - Double(step) * 0.018
            guard back > 0 else { break }
            var mark = hill.point(at: back, raise: 2)
            mark.y += step.isMultiple(of: 2) ? 0.8 : -0.8
            context.fill(
                Path(ellipseIn: CGRect(x: mark.x - 1.2, y: mark.y - 0.8, width: 2.4, height: 1.6)),
                with: .color(.white.opacity(0.7 * (1 - Double(step) / Double(steps + 1))))
            )
        }
    }

    /// The top of the sky's gradient, to fill above the scene up behind the title bar.
    static func skyTop(_ sky: HomeSky) -> Color {
        LivingHeaderPalette(phase: sky.phase).sky[0]
    }

    /// A steady pseudo-random 0..<1 for a seed, so stars and drops keep their places.
    private static func fraction(_ seed: Double) -> Double {
        let value = sin(seed) * 43_758.5453
        return value - value.rounded(.down)
    }
}

// MARK: - Palette

/// The design system's sky gradients ("Living header"): dawn (also dusk), day and night,
/// with the sun, the clouds and the hills toned to match.
private struct LivingHeaderPalette {
    let sky: [Color]
    let sun: Color
    let cloud: Color
    let farHill: Color
    let nearHill: Color

    init(phase: HomeSky.Phase) {
        switch phase {
        case .dawn, .dusk:
            sky = [Self.hex(0x28406b), Self.hex(0xc76f4a), Self.hex(0xf2a65a)]
            sun = Self.hex(0xffd08a)
            cloud = .white.opacity(0.55)
        case .day:
            sky = [Self.hex(0x3b6ea8), Self.hex(0x7fa6c9), Self.hex(0xf3c98b)]
            sun = Self.hex(0xffe3a3)
            cloud = .white.opacity(0.8)
        case .night:
            sky = [Self.hex(0x0c1220), Self.hex(0x18223a), Self.hex(0x2a3350)]
            sun = Self.hex(0xffe3a3)
            cloud = .white.opacity(0.18)
        }
        if phase == .night {
            let base = sky[0]
            farHill = base.mix(with: .black, by: 0.35)
            nearHill = base.mix(with: .black, by: 0.6)
        } else {
            // Daylight: pale hills in the horizon's colour, the nearer one paler.
            let horizon = sky[2]
            farHill = horizon.mix(with: .white, by: 0.3)
            nearHill = horizon.mix(with: .white, by: 0.6)
        }
    }

    private static func hex(_ value: UInt32) -> Color {
        Color(
            red: Double((value >> 16) & 0xff) / 255,
            green: Double((value >> 8) & 0xff) / 255,
            blue: Double(value & 0xff) / 255
        )
    }
}
