import Foundation

// MARK: - Runner moments

/// What the living header's runner does on one run across the scene (HomeLayout "Runner
/// moments", Jacob 2026-12-11: "more random animations for the runner, like sprinting or
/// stretching. Make them subtle but all the physics are accurate", "correlated with the
/// workout for the day"). Each crossing picks one, seeded by which crossing it is, so the
/// scene stays a pure function of time.
public enum RunnerMoment: String, CaseIterable, Sendable {
    case run, strideOut, kicks, watch, wave, quadStretch, reachUp
    /// In place, the whole crossing (Jacob: "Run across the screen should not be required"):
    /// sitting on the hill, or standing stretches one after another.
    case sit, stretch
    /// A strength day (Jacob: "Strength training?"): squats, lunges and calf raises on a mat.
    case strength

    /// The kind of day, for which moments are likely.
    public enum Day: Sendable {
        case speed, tempo, easy, rest, strength, done

        /// The day for today's session: nil (nothing planned) counts as easy.
        public init(workout: WorkoutType?, done: Bool) {
            if done {
                self = .done
                return
            }
            switch workout {
            case .interval, .race: self = .speed
            case .tempo: self = .tempo
            case .rest: self = .rest
            case .strength: self = .strength
            default: self = .easy
            }
        }

        /// A moment repeated in the list is likelier.
        var moments: [RunnerMoment] {
            switch self {
            case .speed: [.strideOut, .strideOut, .kicks, .kicks, .watch, .run, .stretch]
            case .tempo: [.strideOut, .watch, .watch, .kicks, .run, .wave, .stretch]
            case .easy: [.run, .run, .wave, .watch, .reachUp, .strideOut, .sit, .stretch]
            // A rest day doesn't run at all (Jacob: "Can they not run at all and just sit with a
            // subtle animation?").
            case .rest: [.sit]
            case .strength: [.strength]
            case .done: [.sit, .sit, .stretch, .quadStretch, .reachUp, .wave]
            }
        }
    }

    /// The moment for crossing number `lap`. Snow means a careful run: no surges or drills.
    public static func pick(lap: Int, day: Day, snowy: Bool) -> RunnerMoment {
        let seed = sin(Double(lap) * 12.9898 + 4.1) * 43_758.5453
        let fraction = abs(seed - seed.rounded(.towardZero))
        let list = day.moments
        let moment = list[min(Int(fraction * Double(list.count)), list.count - 1)]
        if snowy, moment == .strideOut || moment == .kicks { return .run }
        return moment
    }

    /// Whether the runner stops for this moment.
    public var stops: Bool { self == .quadStretch || self == .reachUp }

    /// Whether the crossing is spent in one place rather than running across.
    public var inPlace: Bool { self == .sit || self == .stretch || self == .strength }
}

// MARK: - Motion

/// How a moment moves the runner, `elapsed` seconds into a crossing whose plain run takes
/// `crossing` seconds. Speed changes go through the cadence only: the stride length is the
/// figure's own, so position and stride phase both integrate one cadence curve and the stance
/// foot never skates. `travel` is that integral in plain-run seconds (cadence × travel is the
/// stride count, stride length × that is the distance).
public struct RunnerMotion: Equatable, Sendable {
    /// Plain-run seconds covered: equals `elapsed` on a plain run.
    public var travel: Double = 0
    /// Cadence as a share of the plain run's: 1 running, 0 stopped.
    public var pace: Double = 1
    public var sprint: Double = 0
    public var kick: Double = 0
    public var watch: Double = 0
    public var wave: Double = 0
    /// Standing still in the moment's stretch.
    public var stand: Double = 0

    /// A smoothstep ramp up over `ramp`, held for `hold`, down over `ramp`: its value and its
    /// integral since `start`, both exact.
    static func bump(at time: Double, start: Double, ramp: Double, hold: Double) -> (value: Double, area: Double) {
        func step(_ unit: Double) -> Double { unit <= 0 ? 0 : unit >= 1 ? 1 : unit * unit * (3 - 2 * unit) }
        func stepArea(_ unit: Double) -> Double {
            let clamped = min(max(unit, 0), 1)
            return pow(clamped, 3) - pow(clamped, 4) / 2
        }
        let since = time - start
        if since <= 0 { return (0, 0) }
        if since < ramp { return (step(since / ramp), ramp * stepArea(since / ramp)) }
        if since < ramp + hold { return (1, ramp / 2 + since - ramp) }
        let down = since - ramp - hold
        if down < ramp { return (1 - step(down / ramp), ramp / 2 + hold + down - ramp * stepArea(down / ramp)) }
        return (0, ramp + hold)
    }

    /// The seconds a stopping moment adds to a crossing, at most.
    public static let longestPause = 7.2

    public init(moment: RunnerMoment, elapsed: Double, crossing: Double) {
        var change = 0.0
        func apply(start: Double, ramp: Double, hold: Double, cadence: Double) -> Double {
            let bump = Self.bump(at: elapsed, start: start, ramp: ramp, hold: hold)
            change += cadence * bump.area
            pace += cadence * bump.value
            return bump.value
        }
        switch moment {
        case .run, .sit, .stretch, .strength: break
        case .strideOut: sprint = apply(start: 0.3 * crossing, ramp: 1.2, hold: 2.4, cadence: 0.25)
        case .kicks: kick = apply(start: 0.3 * crossing, ramp: 0.8, hold: 3, cadence: -0.12)
        case .watch: watch = apply(start: 0.4 * crossing, ramp: 0.45, hold: 1.4, cadence: 0)
        case .wave: wave = apply(start: 0.45 * crossing, ramp: 0.4, hold: 1.6, cadence: 0)
        case .quadStretch, .reachUp:
            // Slow to a stop a little past halfway, hold the stretch, set off again. The pose
            // eases in once the runner is still and out before they move.
            let ramp = 1.6
            let hold = moment == .quadStretch ? 5.5 : 3.5
            let start = 0.55 * crossing - ramp / 2
            _ = apply(start: start, ramp: ramp, hold: hold, cadence: -1)
            stand = Self.bump(at: elapsed, start: start + ramp, ramp: 0.7, hold: hold - 1.4).value
        }
        travel = elapsed + change
    }
}

// MARK: - In place

/// The subtle life of an in-place moment at `clock` seconds: slow breathing, and either a sip
/// of water every 22 seconds (sitting) or a stretch easing in and out, a quad stretch then a
/// reach overhead (standing). All 0 (and the stretch fully in) when the scene is still.
public struct RunnerStill: Equatable, Sendable {
    public var breath: Double = 0
    public var sip: Double = 0
    /// How far into the stretch, 0 standing easy to 1 fully stretched.
    public var ease: Double = 1
    public var reachUp = false
    /// Strength: how deep into a squat, a lunge or a calf raise, each 0 to 1.
    public var squat: Double = 0
    public var lunge: Double = 0
    public var raise: Double = 0

    public init(moment: RunnerMoment, clock: Double) {
        guard clock > 0 else {
            if moment == .strength { squat = 0.6 }
            return
        }
        breath = sin(clock * 1.3)
        let cycle = clock.truncatingRemainder(dividingBy: 22)
        switch moment {
        case .sit: sip = RunnerMotion.bump(at: cycle, start: 9, ramp: 1.1, hold: 2.2).value
        case .stretch:
            reachUp = cycle >= 11
            let within = cycle.truncatingRemainder(dividingBy: 11)
            ease = RunnerMotion.bump(at: within, start: 1, ramp: 0.9, hold: 7.2).value
        case .strength: setRoutine(at: clock.truncatingRemainder(dividingBy: 24))
        default: break
        }
    }

    /// Three squats, three lunges, four calf raises, a breath: 24 seconds. Each rep eases down
    /// and back up (a cosine), so every rep starts and ends standing.
    private mutating func setRoutine(at cycle: Double) {
        func rep(_ time: Double, every length: Double) -> Double { (1 - cos(2 * .pi * time / length)) / 2 }
        if cycle < 7.5 {
            squat = rep(cycle, every: 2.5)
        } else if cycle >= 8, cycle < 17 {
            lunge = rep(cycle - 8, every: 3)
        } else if cycle >= 18, cycle < 22 {
            raise = rep(cycle - 18, every: 1)
        }
    }

    /// The fade at the ends of an in-place spell `elapsed` into a `lap`, so the runner doesn't
    /// pop in mid-pose. A rest day's sitter stays.
    public static func opacity(elapsed: Double, lap: Double, stays: Bool) -> Double {
        stays ? 1 : max(0, min(1, elapsed / 0.8, (lap - elapsed) / 0.8))
    }
}
