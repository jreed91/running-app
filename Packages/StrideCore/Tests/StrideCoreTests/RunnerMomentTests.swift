import Testing
@testable import StrideCore

struct RunnerMomentTests {
    @Test func plainRunTravelsWithTime() {
        let motion = RunnerMotion(moment: .run, elapsed: 7, crossing: 20)
        #expect(motion.travel == 7)
        #expect(motion.pace == 1)
    }

    /// Planted feet: travel must be the integral of pace, so a numeric sum of pace matches.
    @Test(arguments: RunnerMoment.allCases)
    func travelIsTheIntegralOfPace(moment: RunnerMoment) {
        let crossing = 20.0, step = 0.001
        var sum = 0.0
        var time = 0.0
        while time < crossing + RunnerMotion.longestPause {
            let here = RunnerMotion(moment: moment, elapsed: time, crossing: crossing)
            #expect(abs(here.travel - sum) < 0.01, "\(moment) at \(time)")
            sum += here.pace * step
            time += step * 50
            // Sum the rest of this window finely.
            for inner in 1..<50 {
                let earlier = time - step * Double(50 - inner)
                sum += RunnerMotion(moment: moment, elapsed: earlier, crossing: crossing).pace * step
            }
        }
    }

    @Test func stretchesStopBeforeStanding() {
        for moment in [RunnerMoment.quadStretch, .reachUp] {
            var time = 0.0
            while time < 30 {
                let motion = RunnerMotion(moment: moment, elapsed: time, crossing: 20)
                if motion.stand > 0 { #expect(motion.pace < 1e-9, "\(moment) moves while stretching at \(time)") }
                #expect(motion.pace >= -1e-9)
                time += 0.01
            }
            #expect(RunnerMotion(moment: moment, elapsed: 13.5, crossing: 20).stand == 1)
        }
    }

    @Test func surgeIsQuickerAndSettles() {
        let peak = RunnerMotion(moment: .strideOut, elapsed: 8, crossing: 20)
        #expect(abs(peak.pace - 1.25) < 1e-9)
        #expect(peak.sprint == 1)
        #expect(RunnerMotion(moment: .strideOut, elapsed: 15, crossing: 20).pace == 1)
    }

    @Test func daysLeanTowardTheirMoments() {
        let restMoments = (0..<200).map { RunnerMoment.pick(lap: $0, day: .rest, snowy: false) }
        #expect(restMoments.allSatisfy { $0 == .sit })
        let speed = (0..<200).map { RunnerMoment.pick(lap: $0, day: .speed, snowy: false) }
        #expect(speed.filter { $0 == .strideOut || $0 == .kicks }.count > 100)
        let snow = (0..<200).map { RunnerMoment.pick(lap: $0, day: .speed, snowy: true) }
        #expect(!snow.contains(.strideOut) && !snow.contains(.kicks))
    }

    @Test func dayFollowsTheWorkout() {
        #expect(RunnerMoment.Day(workout: .interval, done: false) == .speed)
        #expect(RunnerMoment.Day(workout: .tempo, done: false) == .tempo)
        #expect(RunnerMoment.Day(workout: .rest, done: false) == .rest)
        #expect(RunnerMoment.Day(workout: .strength, done: false) == .strength)
        #expect(RunnerMoment.Day(workout: .strength, done: true) == .done)
        #expect(RunnerMoment.Day(workout: nil, done: false) == .easy)
        #expect(RunnerMoment.Day(workout: .interval, done: true) == .done)
    }

    @Test func strengthDayDoesTheRoutineInPlace() {
        let moments = (0..<200).map { RunnerMoment.pick(lap: $0, day: .strength, snowy: false) }
        #expect(moments.allSatisfy { $0 == .strength })
        #expect(RunnerMoment.strength.inPlace)
        // Bottom of the first squat, the second lunge, the third calf raise, then a breath.
        #expect(abs(RunnerStill(moment: .strength, clock: 24 + 1.25).squat - 1) < 1e-9)
        #expect(abs(RunnerStill(moment: .strength, clock: 24 + 12.5).lunge - 1) < 1e-9)
        #expect(abs(RunnerStill(moment: .strength, clock: 24 + 20.5).raise - 1) < 1e-9)
        let breather = RunnerStill(moment: .strength, clock: 24 + 23)
        #expect(breather.squat == 0 && breather.lunge == 0 && breather.raise == 0)
        // Every rep starts and ends standing.
        for edge in [7.5, 17.0, 22.0] {
            let still = RunnerStill(moment: .strength, clock: 24 + edge - 1e-6)
            #expect(still.squat + still.lunge + still.raise < 1e-6)
        }
        // Still: held halfway into a squat.
        #expect(RunnerStill(moment: .strength, clock: 0).squat == 0.6)
    }

    @Test func inPlaceBreathesSipsAndStretches() {
        #expect(RunnerStill(moment: .sit, clock: 0) == RunnerStill(moment: .run, clock: 0))
        #expect(RunnerStill(moment: .sit, clock: 22 * 3 + 11).sip == 1)
        #expect(RunnerStill(moment: .sit, clock: 22 * 3 + 2).sip == 0)
        #expect(RunnerStill(moment: .stretch, clock: 22 * 3 + 5).ease == 1)
        #expect(RunnerStill(moment: .stretch, clock: 22 * 3 + 16).reachUp)
        #expect(RunnerStill.opacity(elapsed: 0.4, lap: 40, stays: false) == 0.5)
        #expect(RunnerStill.opacity(elapsed: 0.4, lap: 40, stays: true) == 1)
        #expect(RunnerMoment.sit.inPlace && !RunnerMoment.wave.inPlace)
    }
}
