import SwiftUI
import StrideCore

// MARK: - In place

extension LivingHeaderScene {
    /// A crossing spent on the hill (Jacob: "Run across the screen should not be required"):
    /// the runner sits, breathing, with a sip now and then, or stands and stretches, near the
    /// middle. A rest day sits all day (Jacob: "Can they not run at all and just sit
    /// with a subtle animation?"); otherwise the spell fades in and out at its ends.
    func drawInPlace(
        _ moment: RunnerMoment,
        elapsed: Double,
        lap: Double,
        on hill: HillCurve,
        in context: inout GraphicsContext
    ) {
        let still = RunnerStill(moment: moment, clock: time)
        // Clear of every scenery's props: past the far flag, before the bush (prairie barn: 0.3).
        let spot = hill.width * 0.46
        let figure = RunnerFigure(
            ground: CGPoint(x: spot, y: hill.y(atX: spot) + 3),
            stride: 0.25,
            outfit: sky.outfit,
            scale: 1.9,
            pose: RunnerPose(still: still, moment: moment)
        )
        if moment == .strength { drawMat(at: CGPoint(x: spot, y: hill.y(atX: spot) + 3), in: &context) }
        let stays = day == .rest || day == .strength || time == 0
        let fade = RunnerStill.opacity(elapsed: elapsed, lap: lap, stays: stays)
        context.drawLayer { layer in
            layer.opacity = fade * (sky.condition == .fog ? 0.55 : 1)
            figure.draw(in: &layer, style: sky.showsSun ? .day : .night)
        }
    }
}

extension LivingHeaderScene {
    /// The strength day's mat: a coral pad on the hill under the runner.
    func drawMat(at ground: CGPoint, in context: inout GraphicsContext) {
        let night = !sky.showsSun
        let edge = night ? Color(red: 0.54, green: 0.29, blue: 0.39) : Color(red: 0.94, green: 0.49, blue: 0.42)
        let top = night ? Color(red: 0.64, green: 0.36, blue: 0.47) : Color(red: 0.96, green: 0.6, blue: 0.53)
        let pad = CGRect(x: ground.x - 15, y: ground.y - 1.6, width: 34, height: 3.2)
        context.fill(Path(ellipseIn: pad.offsetBy(dx: 0, dy: 0.2).insetBy(dx: 0, dy: -0.6)), with: .color(edge))
        context.fill(Path(ellipseIn: pad), with: .color(top))
    }
}

/// The moment's weights on the runner's stride, each 0 to 1 (`RunnerMotion`).
struct RunnerPose {
    var sprint: Double = 0
    var kick: Double = 0
    var watch: Double = 0
    var wave: Double = 0
    var stand: Double = 0
    /// The stretch is a reach overhead rather than a quad stretch.
    var reachUp = false
    /// Seconds, for the wave's back and forth.
    var clock: Double = 0
    /// Sitting on the hill (in place), with a sip and the breath.
    var sit: Double = 0
    var sip: Double = 0
    var breath: Double = 0
    /// How far into a standing stretch: 1 for the moving moments' stretches.
    var ease: Double = 1
    /// Strength: squat, lunge and calf raise depths (`RunnerStill`).
    var squat: Double = 0
    var lunge: Double = 0
    var raise: Double = 0

    init() {}

    init(_ motion: RunnerMotion, moment: RunnerMoment, clock: Double) {
        sprint = motion.sprint
        kick = motion.kick
        watch = motion.watch
        wave = motion.wave
        stand = motion.stand
        reachUp = moment == .reachUp
        self.clock = clock
    }

    /// In place: sitting, or standing stretches easing in and out.
    init(still: RunnerStill, moment: RunnerMoment) {
        breath = still.breath
        if moment == .sit {
            sit = 1
            sip = still.sip
        } else if moment == .strength {
            // Standing with arms easy (no stretch), the routine on top.
            stand = 1
            ease = 0
            reachUp = true
            squat = still.squat
            lunge = still.lunge
            raise = still.raise
        } else {
            stand = 1
            ease = still.ease
            reachUp = still.reachUp
        }
    }
}
