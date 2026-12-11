import SwiftUI
import StrideCore

// MARK: - Scenery

/// The land behind the living header's runner, from where they usually run (HomeLayout
/// "Scenery", Jacob 2026-12-11: "I'm in Iowa so it's a prairie. If I was in Colorado there's
/// mountains"). It draws the back layer, shapes the far hill and adds each place's props.
/// The near hill the runner is on stays the same everywhere. Our own flat shapes.
struct LivingHeaderScenery {
    let kind: HomeScenery
    let width: CGFloat
    /// The ground line: the bottom of the sky.
    let base: CGFloat
    /// 0 when the scene is still.
    let time: TimeInterval
    let night: Bool
    /// Snowing: the snowline comes down the mountains.
    var snowy = false

    /// Mountain peaks and mesa tops: where across (0 to 1) and how high above the ground.
    private static let peaks: [CGPoint] = [
        CGPoint(x: 0, y: 40), CGPoint(x: 0.1, y: 78), CGPoint(x: 0.18, y: 56), CGPoint(x: 0.3, y: 96),
        CGPoint(x: 0.4, y: 62), CGPoint(x: 0.52, y: 84), CGPoint(x: 0.6, y: 58), CGPoint(x: 0.72, y: 104),
        CGPoint(x: 0.84, y: 64), CGPoint(x: 0.93, y: 86), CGPoint(x: 1, y: 60)
    ]
    private static let mesas: [CGPoint] = [
        CGPoint(x: 0, y: 40), CGPoint(x: 0.06, y: 40), CGPoint(x: 0.09, y: 66), CGPoint(x: 0.3, y: 66),
        CGPoint(x: 0.34, y: 42), CGPoint(x: 0.55, y: 42), CGPoint(x: 0.58, y: 58), CGPoint(x: 0.7, y: 58),
        CGPoint(x: 0.73, y: 40), CGPoint(x: 1, y: 40)
    ]

    /// The far hill: flatter on the prairie, the coast and in the desert.
    var far: HillCurve {
        switch kind {
        case .prairie: HillCurve(width: width, base: base, rise: 3, dip: 6, lift: 28)
        case .coast: HillCurve(width: width, base: base, rise: 6, dip: 14, lift: 26)
        case .desert: HillCurve(width: width, base: base, rise: 4, dip: 12, lift: 30)
        default: HillCurve(width: width, base: base, rise: 8, dip: 26, lift: 34)
        }
    }

    /// The rolling back hill, for hills only; the others draw their own back.
    var backHill: HillCurve? {
        kind == .hills ? HillCurve(width: width, base: base, rise: -10, dip: 12, lift: 52) : nil
    }

    /// A hill tone moved toward the place's colour: golden grass, blue-grey rock, sand.
    func tint(_ tone: Color) -> Color {
        let colour: Color
        switch kind {
        case .hills: return tone
        case .prairie: colour = Self.hex(0xc8b96a)
        case .mountains: colour = Self.hex(0x7f93ad)
        case .desert: colour = Self.hex(0xd99a5e)
        case .coast: colour = Self.hex(0xe3cf9c)
        case .forest: colour = Self.hex(0x6f9a6a)
        }
        return tone.mix(with: colour, by: night ? 0.12 : 0.35)
    }

    // MARK: Back layer

    /// The crest of the back layer, left to right, for every kind but hills.
    private var backCrest: [CGPoint] {
        switch kind {
        case .hills: return []
        case .mountains: return Self.peaks.map { CGPoint(x: $0.x * width, y: base - 28 - $0.y * 0.7) }
        case .desert: return Self.mesas.map { CGPoint(x: $0.x * width, y: base - $0.y) }
        case .coast: return [CGPoint(x: 0, y: base - 44), CGPoint(x: width, y: base - 44)]
        case .prairie: return wave(lift: 40, swing: 3, waves: 2)
        case .forest: return wave(lift: 52, swing: 8, waves: 4)
        }
    }

    private func wave(lift: CGFloat, swing: CGFloat, waves: Double) -> [CGPoint] {
        (0...24).map { step in
            let along = Double(step) / 24
            return CGPoint(x: along * width, y: base - lift - swing * sin(along * waves + 1))
        }
    }

    /// The back layer: the sea on the coast, else the land in `tone`, with its lit edge,
    /// snow on the high peaks, glints on the sea and pines on the forest ridge.
    func drawBack(in context: inout GraphicsContext, tone: Color, skyMid: Color, bottom: CGFloat) {
        let crest = backCrest
        guard let first = crest.first, let last = crest.last else { return }
        var line = Path()
        line.move(to: first)
        for point in crest.dropFirst() { line.addLine(to: point) }
        var land = line
        land.addLine(to: CGPoint(x: last.x, y: bottom))
        land.addLine(to: CGPoint(x: first.x, y: bottom))
        land.closeSubpath()
        let fill: Color
        switch kind {
        case .coast:
            fill = night ? Self.hex(0x1d2a4a) : skyMid.mix(with: Self.hex(0x3f7fae), by: 0.6).mix(with: .white, by: 0.1)
        // Blue-grey rock, dark enough for the snow to show (Jacob: "Mountain snow looks off").
        case .mountains: fill = night ? Self.hex(0x2e3758) : skyMid.mix(with: Self.hex(0x7487a8), by: 0.75)
        default: fill = tone
        }
        context.fill(land, with: .color(fill))
        let rim: Color = night ? Color(red: 0.59, green: 0.65, blue: 0.9).opacity(0.18) : .white.opacity(0.35)
        context.stroke(
            line.offsetBy(dx: 0, dy: 1.2), with: .color(rim), style: StrokeStyle(lineWidth: 2.5, lineJoin: .round)
        )
        switch kind {
        case .mountains: drawSnow(on: land, in: &context)
        case .coast: drawGlints(at: first.y, in: &context)
        case .forest:
            let pine = fill.mix(with: night ? .black : Self.hex(0x2f4a3a), by: night ? 0.2 : 0.22)
            for across in stride(from: CGFloat(-4), to: width + 8, by: 8) {
                let height = 12 + CGFloat(Int(across * 7) % 9)
                let foot = CGPoint(x: across, y: base - 48 - 8 * sin(across / width * 4 + 1))
                drawPine(at: foot, height: height, tone: pine, in: &context)
            }
        default: break
        }
    }

    /// Snow above a ragged snowline, clipped to the range so it follows every slope.
    /// Mountains keep it all year; it comes lower while it snows.
    private func drawSnow(on range: Path, in context: inout GraphicsContext) {
        let line = base - 28 - 0.7 * (snowy ? 52 : 74)
        var snow = Path()
        snow.move(to: CGPoint(x: 0, y: 0))
        for step in 0...Int(width / 4) {
            let across = CGFloat(step) * 4
            let ragged = CGFloat([5, 1, 3][step % 3])
            snow.addLine(to: CGPoint(x: across, y: line + ragged + 3 * sin(across * 0.07)))
        }
        snow.addLine(to: CGPoint(x: width, y: 0))
        snow.closeSubpath()
        let tone: Color = night ? Color(red: 0.8, green: 0.83, blue: 0.93).opacity(0.6) : .white
        context.drawLayer { layer in
            layer.clip(to: range)
            layer.fill(snow, with: .color(tone))
        }
    }

    /// Short light dashes drifting on the sea, alternate ones each way.
    private func drawGlints(at top: CGFloat, in context: inout GraphicsContext) {
        let tone: Color = night ? Color(red: 0.67, green: 0.73, blue: 0.92).opacity(0.35) : .white.opacity(0.75)
        let span = width + 40
        var glints = Path()
        for index in 0..<9 {
            let drift = time * 6 * (index.isMultiple(of: 2) ? -1 : 1)
            let raw = (Double(index * 53) + drift).truncatingRemainder(dividingBy: span)
            let left = (raw < 0 ? raw + span : raw) - 20
            let row = top + 5 + CGFloat(index % 3) * 5
            glints.move(to: CGPoint(x: left, y: row))
            glints.addLine(to: CGPoint(x: left + 8 + CGFloat(index % 3) * 3, y: row))
        }
        context.stroke(glints, with: .color(tone), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
    }

    // MARK: Props

    /// The place's props on the far hill, toned a shade darker than it.
    func drawProps(on far: HillCurve, tone: Color, in context: inout GraphicsContext) {
        let dark = tone.mix(with: night ? .black : Self.hex(0x3d3550), by: 0.3)
        let foot = { (along: Double) -> CGPoint in
            var point = far.point(at: along)
            point.y += 3
            return point
        }
        switch kind {
        case .hills: break
        case .prairie:
            drawBarn(at: foot(0.3), in: &context)
            let blade: Color = night ? Self.hex(0xa9b0cc) : .white
            drawTurbine(at: foot(0.64), height: 30, phase: 0, tone: blade, in: &context)
            drawTurbine(at: foot(0.86), height: 24, phase: 1.3, tone: blade, in: &context)
        case .mountains, .forest:
            for tree in pines { drawPine(at: foot(tree.x), height: tree.y, tone: dark, in: &context) }
        case .desert:
            for (along, height) in [(0.14, 16.0), (0.47, 12.0), (0.82, 18.0)] {
                drawCactus(at: foot(along), height: height, tone: dark, in: &context)
            }
        case .coast:
            drawLighthouse(at: foot(0.8), in: &context)
            for along in [0.12, 0.2, 0.44, 0.6] { drawDuneGrass(at: foot(along), tone: dark, in: &context) }
        }
    }

    /// Pines along the far hill: where (x, 0 to 1) and how tall (y). The forest's stay
    /// clear of the route flag and the trail marker.
    private var pines: [CGPoint] {
        if kind == .mountains {
            return [
                CGPoint(x: 0.06, y: 14), CGPoint(x: 0.12, y: 11), CGPoint(x: 0.46, y: 13),
                CGPoint(x: 0.5, y: 10), CGPoint(x: 0.9, y: 15), CGPoint(x: 0.95, y: 11)
            ]
        }
        return (0..<20).compactMap { step in
            let along = 0.02 + Double(step) * 0.05
            if abs(along - 0.36) < 0.03 || abs(along - 0.75) < 0.04 { return nil }
            return CGPoint(x: along, y: 13 + CGFloat(step * 5 % 7))
        }
    }

    private func drawPine(at foot: CGPoint, height: CGFloat, tone: Color, in context: inout GraphicsContext) {
        var tree = Path()
        tree.move(to: CGPoint(x: foot.x, y: foot.y - height))
        tree.addLine(to: CGPoint(x: foot.x + height * 0.32, y: foot.y - height * 0.45))
        tree.addLine(to: CGPoint(x: foot.x + height * 0.18, y: foot.y - height * 0.45))
        tree.addLine(to: CGPoint(x: foot.x + height * 0.4, y: foot.y))
        tree.addLine(to: CGPoint(x: foot.x - height * 0.4, y: foot.y))
        tree.addLine(to: CGPoint(x: foot.x - height * 0.18, y: foot.y - height * 0.45))
        tree.addLine(to: CGPoint(x: foot.x - height * 0.32, y: foot.y - height * 0.45))
        tree.closeSubpath()
        context.fill(tree, with: .color(tone))
    }

    /// A red barn with a white door, and a silo beside it.
    private func drawBarn(at foot: CGPoint, in context: inout GraphicsContext) {
        var barn = Path()
        barn.move(to: CGPoint(x: foot.x - 9, y: foot.y))
        barn.addLine(to: CGPoint(x: foot.x - 9, y: foot.y - 9))
        barn.addLine(to: CGPoint(x: foot.x, y: foot.y - 15))
        barn.addLine(to: CGPoint(x: foot.x + 9, y: foot.y - 9))
        barn.addLine(to: CGPoint(x: foot.x + 9, y: foot.y))
        barn.closeSubpath()
        context.fill(barn, with: .color(night ? Self.hex(0x6b3a3a) : Self.hex(0xb9473a)))
        context.fill(
            Path(CGRect(x: foot.x - 2.5, y: foot.y - 6, width: 5, height: 6)),
            with: .color(night ? Self.hex(0x2a2033) : .white)
        )
        var silo = Path(CGRect(x: foot.x + 11, y: foot.y - 15, width: 6, height: 15))
        silo.addPath(Path(ellipseIn: CGRect(x: foot.x + 11, y: foot.y - 18, width: 6, height: 6)))
        context.fill(silo, with: .color(night ? Self.hex(0x8a8fa8) : Self.hex(0xcfd3da)))
    }

    /// A wind turbine whose three blades turn slowly; still when the scene is.
    private func drawTurbine(
        at foot: CGPoint, height: CGFloat, phase: Double, tone: Color, in context: inout GraphicsContext
    ) {
        let hub = CGPoint(x: foot.x, y: foot.y - height)
        var tower = Path()
        tower.move(to: foot)
        tower.addLine(to: hub)
        context.stroke(tower, with: .color(tone), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        let turn = time == 0 ? 0.4 + phase : time * 1.4 + phase
        var blades = Path()
        for blade in 0..<3 {
            let angle = turn + Double(blade) * 2 * .pi / 3
            blades.move(to: hub)
            blades.addLine(to: CGPoint(x: hub.x + cos(angle) * height * 0.55, y: hub.y + sin(angle) * height * 0.55))
        }
        context.stroke(blades, with: .color(tone), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        let cap = CGRect(x: hub.x - 1.6, y: hub.y - 1.6, width: 3.2, height: 3.2)
        context.fill(Path(ellipseIn: cap), with: .color(tone))
    }

    private func drawCactus(at foot: CGPoint, height: CGFloat, tone: Color, in context: inout GraphicsContext) {
        var cactus = Path()
        cactus.move(to: foot)
        cactus.addLine(to: CGPoint(x: foot.x, y: foot.y - height))
        cactus.move(to: CGPoint(x: foot.x, y: foot.y - height * 0.45))
        cactus.addLine(to: CGPoint(x: foot.x - 4, y: foot.y - height * 0.45))
        cactus.addLine(to: CGPoint(x: foot.x - 4, y: foot.y - height * 0.75))
        cactus.move(to: CGPoint(x: foot.x, y: foot.y - height * 0.6))
        cactus.addLine(to: CGPoint(x: foot.x + 4, y: foot.y - height * 0.6))
        cactus.addLine(to: CGPoint(x: foot.x + 4, y: foot.y - height * 0.9))
        let style = StrokeStyle(lineWidth: 3.6, lineCap: .round, lineJoin: .round)
        context.stroke(cactus, with: .color(tone), style: style)
    }

    /// A white lighthouse with coral bands; at night its lamp is lit and its beam sweeps.
    private func drawLighthouse(at foot: CGPoint, in context: inout GraphicsContext) {
        var tower = Path()
        tower.move(to: CGPoint(x: foot.x - 4.5, y: foot.y))
        tower.addLine(to: CGPoint(x: foot.x - 3, y: foot.y - 24))
        tower.addLine(to: CGPoint(x: foot.x + 3, y: foot.y - 24))
        tower.addLine(to: CGPoint(x: foot.x + 4.5, y: foot.y))
        tower.closeSubpath()
        context.fill(tower, with: .color(.white))
        var bands = Path(CGRect(x: foot.x - 3.9, y: foot.y - 9, width: 7.8, height: 4))
        bands.addRect(CGRect(x: foot.x - 3.3, y: foot.y - 18, width: 6.6, height: 4))
        context.fill(bands, with: .color(Self.hex(0xff7438)))
        let lamp: Color = night ? Self.hex(0xffe9a8) : Self.hex(0x3d4285)
        context.fill(Path(CGRect(x: foot.x - 2.5, y: foot.y - 28, width: 5, height: 4)), with: .color(lamp))
        var roof = Path()
        roof.move(to: CGPoint(x: foot.x - 3.5, y: foot.y - 28))
        roof.addLine(to: CGPoint(x: foot.x, y: foot.y - 31))
        roof.addLine(to: CGPoint(x: foot.x + 3.5, y: foot.y - 28))
        roof.closeSubpath()
        context.fill(roof, with: .color(Self.hex(0x3d4285)))
        guard night else { return }
        let sweep = time == 0 ? 0.6 : sin(time * 0.8)
        let lampPoint = CGPoint(x: foot.x, y: foot.y - 26)
        var beam = Path()
        beam.move(to: lampPoint)
        beam.addLine(to: CGPoint(x: foot.x + 70 * sweep, y: foot.y - 34))
        beam.addLine(to: CGPoint(x: foot.x + 70 * sweep, y: foot.y - 20))
        beam.closeSubpath()
        let glow = Self.hex(0xffe9a8)
        context.fill(beam, with: .linearGradient(
            Gradient(colors: [glow.opacity(0.55), glow.opacity(0)]),
            startPoint: lampPoint,
            endPoint: CGPoint(x: foot.x + 60 * sweep, y: foot.y - 30)
        ))
    }

    private func drawDuneGrass(at foot: CGPoint, tone: Color, in context: inout GraphicsContext) {
        var grass = Path()
        grass.move(to: foot)
        grass.addQuadCurve(to: CGPoint(x: foot.x - 5, y: foot.y - 9), control: CGPoint(x: foot.x - 2, y: foot.y - 6))
        grass.move(to: foot)
        grass.addLine(to: CGPoint(x: foot.x + 1, y: foot.y - 10))
        grass.move(to: foot)
        grass.addQuadCurve(to: CGPoint(x: foot.x + 6, y: foot.y - 8), control: CGPoint(x: foot.x + 3, y: foot.y - 6))
        context.stroke(grass, with: .color(tone), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
    }

    static func hex(_ value: UInt32) -> Color {
        Color(
            red: Double((value >> 16) & 0xff) / 255,
            green: Double((value >> 8) & 0xff) / 255,
            blue: Double(value & 0xff) / 255
        )
    }
}
