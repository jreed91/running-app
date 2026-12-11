import SwiftUI
import StrideCore

// MARK: - In place

extension LivingHeaderScene {
    /// A crossing spent on the hill (Jacob: "Run across the screen should not be required"):
    /// the runner sits, breathing, with a sip now and then, or stands and stretches, a third of
    /// the way across. A rest day sits all day (Jacob: "Can they not run at all and just sit
    /// with a subtle animation?"); otherwise the spell fades in and out at its ends.
    func drawInPlace(
        _ moment: RunnerMoment,
        elapsed: Double,
        lap: Double,
        on hill: HillCurve,
        in context: inout GraphicsContext
    ) {
        let still = RunnerStill(moment: moment, clock: time)
        let spot = hill.width * 0.3
        let figure = RunnerFigure(
            ground: CGPoint(x: spot, y: hill.y(atX: spot) + 3),
            stride: 0.25,
            outfit: sky.outfit,
            scale: 1.9,
            pose: RunnerPose(still: still, moment: moment)
        )
        let stays = day == .rest || time == 0
        let fade = RunnerStill.opacity(elapsed: elapsed, lap: lap, stays: stays)
        context.drawLayer { layer in
            layer.opacity = fade * (sky.condition == .fog ? 0.55 : 1)
            figure.draw(in: &layer, style: sky.showsSun ? .day : .night)
        }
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
        } else {
            stand = 1
            ease = still.ease
            reachUp = still.reachUp
        }
    }
}
