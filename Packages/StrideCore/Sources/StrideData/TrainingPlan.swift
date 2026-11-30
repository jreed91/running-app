import Foundation
import SwiftData
import StrideCore

@Model
public final class TrainingPlan {
    #Index<TrainingPlan>([\.id], [\.createdAt], [\.isActive], [\.startDate])

    public var id: UUID = UUID()
    /// Raw-backed storage for `targetRace` to keep CloudKit fields primitive.
    public var targetRaceRaw: String = RaceType.fiveK.rawValue
    /// Absorbs the old CloudKit `targetRace` field so migration can recover it.
    @Attribute(originalName: "targetRace")
    public var targetRaceLegacy: String? = nil
    public var goalTimeSeconds: Double = 0
    /// User-defined goal distance in meters when `targetRace == .custom`; nil otherwise.
    public var customDistanceMeters: Double?
    public var raceName: String?
    public var raceDate: Date?
    /// Raw-backed storage for `planKind` to keep CloudKit fields primitive. Defaulted so a
    /// plan synced from a client that predates pregnancy plans reads back as `.standard`.
    public var planKindRaw: String = PlanKind.standard.rawValue
    /// Estimated due date, set only on a `.pregnancy` plan. It is this plan's clock the way
    /// `raceDate` is a race plan's: every weekly prescription is indexed by the gestational
    /// age it implies. Deliberately not folded into `raceDate` — a due date is an estimate to
    /// train around, not a date to peak on.
    public var dueDate: Date?
    public var startDate: Date = Date()
    public var endDate: Date = Date()
    public var isActive: Bool = false
    public var createdAt: Date = Date()

    @Relationship(deleteRule: .cascade, inverse: \TrainingWeek.plan)
    public var weeks: [TrainingWeek]? = []

    // MARK: Computed

    public var totalWeeks: Int { (weeks ?? []).count }

    public var currentWeek: TrainingWeek? {
        // Compare on day boundaries. `endDate` is stored as the last day at 00:00
        // (see `TrainingWeek.init`), so a raw `endDate >= now` comparison excludes the
        // entire final day of every week — most visibly Sunday, the long-run day.
        let today = Date().startOfDay
        return (weeks ?? []).first {
            $0.startDate.startOfDay <= today && $0.endDate.startOfDay >= today
        }
    }

    /// 0.0 – 1.0 based on completed non-rest workouts.
    public var progress: Double {
        let allWeeks = weeks ?? []
        guard !allWeeks.isEmpty else { return 0 }
        let completed = allWeeks.filter(\.isCompleted).count
        return Double(completed) / Double(allWeeks.count)
    }

    /// True when at least one non-rest workout in this plan was completed. Such plans
    /// carry real history (the "Past Plans" list, `PlanSummaryCard`) and must be preserved
    /// — deactivated, not deleted — when a new plan supersedes them.
    public var hasLoggedProgress: Bool {
        (weeks ?? []).contains { week in
            (week.workouts ?? []).contains { $0.isCompleted && $0.workoutType != .rest }
        }
    }

    public init(
        targetRace: RaceType,
        goalTimeSeconds: Double,
        customDistanceMeters: Double? = nil,
        raceName: String? = nil,
        raceDate: Date? = nil,
        startDate: Date,
        endDate: Date
    ) {
        self.id = UUID()
        self.targetRaceRaw = targetRace.rawValue
        self.goalTimeSeconds = goalTimeSeconds
        self.customDistanceMeters = customDistanceMeters
        self.raceName = raceName
        self.raceDate = raceDate
        self.startDate = startDate
        self.endDate = endDate
        self.isActive = true
        self.createdAt = Date()
    }

    public var targetRace: RaceType {
        get { RaceType(rawValue: targetRaceRaw) ?? .fiveK }
        set { targetRaceRaw = newValue.rawValue }
    }

    public var planKind: PlanKind {
        get { PlanKind(rawValue: planKindRaw) ?? .standard }
        set { planKindRaw = newValue.rawValue }
    }

    /// True for plans built by ``PregnancyPlanService``.
    ///
    /// The guards that keep VDOT machinery off such a plan ask the wider questions instead:
    /// ``prescribesByTime`` (`TrainingPlanService.refreshPaces`, `AdaptableWorkoutSelector`,
    /// the heat advisory) and ``PlanKind/hasGoalRace`` (anything that offers a race), so they
    /// cover Start Running plans too. Ask this one only for what is about the pregnancy
    /// itself. See `docs/PREGNANCY_RUNNING_EVIDENCE.md`.
    public var isPregnancyPlan: Bool { planKind == .pregnancy }

    /// True for plans built by ``StartRunningPlanService``.
    public var isStartRunningPlan: Bool { planKind == .startRunning }

    /// See ``PlanKind/prescribesByTime``: the question the pace refresh, Smart Adapt, the
    /// coach and the heat sheet ask before touching a session.
    public var prescribesByTime: Bool { planKind.prescribesByTime }

    /// The plan's name as a runner reads it: the race's own name when one was given,
    /// otherwise what the plan is. A pregnancy or Start Running plan carries
    /// `.maintainFitness` only because it has no race, so it is named by its kind.
    public var displayTitle: String {
        if let name = raceName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        return planKind == .standard ? targetRace.localizedName : planKind.localizedName
    }

    /// Gestational age on `date` for a pregnancy plan; nil for every other kind.
    public func gestationalAge(on date: Date = Date()) -> GestationalAge? {
        guard isPregnancyPlan, let dueDate else { return nil }
        return GestationalAge.on(date, dueDate: dueDate)
    }

    /// The goal race distance in meters, honoring a user-defined custom distance.
    public var effectiveRaceDistanceMeters: Double {
        if targetRace.usesCustomDistance, let custom = customDistanceMeters, custom > 0 {
            return custom
        }
        return targetRace.distanceMeters
    }
}
