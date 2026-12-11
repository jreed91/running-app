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
    /// The land behind the runner, from where they usually run.
    var scenery: HomeScenery = .hills
    /// Today's kind of day (which moments are likely), a forced `moment` (debug), and whether
    /// today's run is indoors (a treadmill in a lit gym on the hill, `drawIndoor`).
    var day: RunnerMoment.Day = .easy
    var moment: RunnerMoment?
    var indoor = false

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
            // Low enough that the glow (about 50pt) stays inside the scene: the canvas ends
            // at the title bar, and a sun 20pt down had its glow cut flat (Jacob, 2026-12-11).
            y: 56 + 26 * (1 - sin(.pi * sky.arc))
        )
    }

    private func drawSunOrMoon(in context: inout GraphicsContext, size: CGSize, palette: LivingHeaderPalette) {
        let center = bodyPoint(size: size)
        if sky.showsSun {
            // The glow breathes slowly, about every twelve seconds.
            let reach = 36 * (1 + 0.1 * sin(time * 0.5))
            let glow = palette.sun.opacity(0.4 + 0.08 * sin(time * 0.5))
            // Fills the whole sky, clear past the glow: in a small shape it showed a square edge.
            let fade = Gradient(colors: [glow, glow.opacity(0.45), glow.opacity(0)])
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .radialGradient(fade, center: center, startRadius: 0, endRadius: reach * 1.3)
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
        // A hazier back range, then the far hill with its props, then the near hill the
        // runner runs on, each with a lit rim (Jacob's CARROT recording, 2026-12-11).
        let ground = LivingHeaderGround(time: time, night: !sky.showsSun)
        let snowy = sky.condition == .snow
        let land = LivingHeaderScenery(
            kind: scenery, width: width, base: skyHeight, time: time, night: !sky.showsSun, snowy: snowy
        )
        let farTone = land.tint(palette.farHill)
        let nearTone = land.tint(palette.nearHill)
        if let back = land.backHill {
            context.fill(back.path(bottom: bottom), with: .color(palette.backHill))
            drawRim(of: back, in: &context, opacity: 0.35)
            if snowy { ground.drawSnowCap(on: back, depth: 3, in: &context) }
        } else {
            land.drawBack(in: &context, tone: land.tint(palette.backHill), skyMid: palette.sky[1], bottom: bottom)
        }
        let far = land.far
        context.fill(far.path(bottom: bottom), with: .color(farTone))
        drawRim(of: far, in: &context, opacity: 0.55)
        if snowy { ground.drawSnowCap(on: far, depth: 5, in: &context) }
        land.drawProps(on: far, tone: farTone, in: &context)
        let near = HillCurve(width: width, base: skyHeight, rise: -6, dip: -18, lift: 16)
        context.fill(near.path(bottom: bottom), with: .color(nearTone))
        drawRim(of: near, in: &context, opacity: 0.6)
        if snowy { ground.drawSnowCap(on: near, depth: 6, in: &context) }
        LivingHeaderProps(far: far, near: near, night: !sky.showsSun, snowy: snowy, scenery: scenery)
            .draw(in: &context, farTone: farTone, nearTone: nearTone)
        if sky.condition == .rain { ground.drawPuddles(on: near, sky: palette.sky[1], in: &context) }
        drawRunner(in: &context, along: near)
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

    /// The runner crosses the near hill (about 25 s, then a pause), dressed for the weather:
    /// headlamp at night, footprints in snow, faded in fog, a moment each crossing; still at `time` 0.
    private func drawRunner(in context: inout GraphicsContext, along hill: HillCurve) {
        if indoor && day != .rest && day != .strength { return drawIndoor(on: hill, in: &context) }
        let scale: CGFloat = 1.9
        let snow = sky.condition == .snow
        let cadence = snow ? 1.0 : 1.35
        let strideLength = RunnerFigure.strideLength(scale: scale) * (snow ? 0.8 : 1)
        let span = hill.width + 40
        let crossing = Double(span / strideLength) / cadence
        let lap = crossing + 20
        let elapsed = time == 0 ? crossing * 0.32 : time.truncatingRemainder(dividingBy: lap)
        let picked = moment ?? .pick(lap: Int(time / lap), day: day, snowy: snow)
        let chosen: RunnerMoment = time == 0 && day != .rest && day != .strength ? .run : picked
        if chosen.inPlace { return drawInPlace(chosen, elapsed: elapsed, lap: lap, on: hill, in: &context) }
        let motion = RunnerMotion(moment: chosen, elapsed: elapsed, crossing: crossing)
        guard motion.travel <= crossing else { return }
        let runnerX = -20 + span * CGFloat(motion.travel / crossing)
        let stride = time == 0 ? 0.15 : (motion.travel * cadence).truncatingRemainder(dividingBy: 1)
        if snow {
            drawFootprints(in: &context, along: hill, behind: runnerX)
        }
        let slope = (hill.y(atX: runnerX + 6) - hill.y(atX: runnerX - 6)) / 12 // lean into a climb
        let stanceX = runnerX + RunnerFigure.stanceOffset(stride: stride, scale: scale)
        let figure = RunnerFigure(
            ground: CGPoint(x: runnerX, y: hill.y(atX: stanceX) + 3),
            stride: stride,
            outfit: sky.outfit,
            scale: scale,
            leanExtra: min(max(-Double(slope) * 0.6, -0.12), 0.15),
            pose: RunnerPose(motion, moment: chosen, clock: time)
        )
        if !sky.showsSun {
            // The headlamp: a soft beam ahead of the runner.
            let lamp = figure.lamp
            var beam = Path()
            beam.move(to: lamp)
            beam.addLine(to: CGPoint(x: lamp.x + 54, y: lamp.y - 5))
            beam.addLine(to: CGPoint(x: lamp.x + 54, y: lamp.y + 18))
            beam.closeSubpath()
            context.fill(
                beam,
                with: .linearGradient(
                    Gradient(colors: [Color(red: 1, green: 0.93, blue: 0.67).opacity(0.7), .clear]),
                    startPoint: lamp,
                    endPoint: CGPoint(x: lamp.x + 52, y: lamp.y + 8)
                )
            )
        }
        if sky.condition == .rain, time > 0 {
            LivingHeaderGround(time: time, night: !sky.showsSun).drawSplash(
                runnerAt: runnerX,
                elapsed: motion.travel,
                gait: (cadence, strideLength),
                on: hill,
                in: &context
            )
        }
        context.drawLayer { layer in
            // Fog: the runner is half lost in it.
            if sky.condition == .fog { layer.opacity = 0.55 }
            figure.draw(in: &layer, style: sky.showsSun ? .day : .night)
        }
    }

    /// Snow: a line of footprints behind the runner, the oldest fading first.
    private func drawFootprints(in context: inout GraphicsContext, along hill: HillCurve, behind runnerX: CGFloat) {
        let steps = 10
        for step in 1...steps {
            let markX = runnerX - CGFloat(step) * 12
            guard markX > 0 else { break }
            let markY = hill.y(atX: markX) + 2 + (step.isMultiple(of: 2) ? 0.8 : -0.8)
            context.fill(
                Path(ellipseIn: CGRect(x: markX - 2, y: markY - 1, width: 4, height: 2)),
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
    let backHill: Color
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
            backHill = sky[1].mix(with: .black, by: 0.05)
            farHill = base.mix(with: .black, by: 0.35)
            nearHill = base.mix(with: .black, by: 0.6)
        } else {
            // Daylight: pale hills in the horizon's colour, the nearer one paler.
            let horizon = sky[2]
            backHill = horizon.mix(with: sky[1], by: 0.35).mix(with: .white, by: 0.12)
            farHill = horizon.mix(with: .white, by: 0.3)
            nearHill = horizon.mix(with: .white, by: 0.6)
        }
    }

    private static func hex(_ value: UInt32) -> Color { LivingHeaderScenery.hex(value) }
}
