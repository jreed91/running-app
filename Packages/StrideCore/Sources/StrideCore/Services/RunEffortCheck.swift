import Foundation

/// Whether an easy or long run's heart rate says it was run too hard: the one effort read
/// every coach feature takes from the same rule, so the run's coach page and Home's
/// coach tip can't call the same run "too hard" and "easy done right".
///
/// The rule the run read already used for its focus item: an easy or long run with at
/// least ``hardShareThreshold`` of its recorded time in Z4–Z5. Zones from a max heart rate
/// estimated from age can sit well under a fit runner's real max and put an easy run "at
/// a hard effort", so those report the share but are not called too hard.
public struct RunEffortCheck: Sendable, Equatable {

    /// Share of time in Z4–Z5 from which an easy or long run counts as run hard.
    public static let hardShareThreshold = 0.20

    /// Whole percent of recorded time at a hard effort or harder (Z4–Z5).
    public let hardEffortPercent: Int
    /// The zones come from a max heart rate estimated from age, not one the runner set.
    public let maxHRIsEstimated: Bool

    public init(hardEffortPercent: Int, maxHRIsEstimated: Bool) {
        self.hardEffortPercent = hardEffortPercent
        self.maxHRIsEstimated = maxHRIsEstimated
    }

    /// The check for a run of `type` with these zones, or nil when there is nothing to
    /// say: not an easy or long run, no zone data, or under the threshold.
    public static func check(
        type: WorkoutType,
        zones: [HRZoneSlice],
        maxHRIsEstimated: Bool
    ) -> RunEffortCheck? {
        guard type == .easy || type == .longRun,
              let share = CoachRunBreakdown.hardEffortShare(zones),
              share >= hardShareThreshold else { return nil }
        return RunEffortCheck(
            hardEffortPercent: Int((share * 100).rounded()),
            maxHRIsEstimated: maxHRIsEstimated
        )
    }

    /// The run was too hard for its type: the share is over the line and the zones are
    /// the runner's own.
    public var ranTooHard: Bool { !maxHRIsEstimated }
}
