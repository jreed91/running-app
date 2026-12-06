import Foundation
import SwiftData
import StrideCore

@Model
public final class RunWorkout {
    #Index<RunWorkout>([\.id], [\.date])

    public var id: UUID = UUID()
    public var date: Date = Date()
    public var distanceMeters: Double = 0
    public var durationSeconds: Double = 0
    public var averagePaceSecondsPerKm: Double = 0
    public var averageHeartRate: Double?
    public var maxHeartRate: Double?
    public var elevationGainMeters: Double?
    /// Mean cadence over the run, in steps per minute.
    ///
    /// The pedometer has reported cadence on every run since N20, but only to the live
    /// HUD — it was discarded at finish, so the coach could never say anything about form
    /// and no screen could show it after the fact (A5). Optional so the CloudKit schema
    /// stays additive and so a run recorded without a pedometer reading stays honestly
    /// blank rather than claiming zero.
    public var averageCadenceStepsPerMinute: Double?
    /// Raw-backed storage for `workoutType` to keep CloudKit fields primitive.
    public var workoutTypeRaw: String = WorkoutType.easy.rawValue
    /// Raw-backed storage for `workoutLocation` to keep CloudKit fields primitive.
    public var workoutLocationRaw: String = WorkoutLocation.outdoor.rawValue
    /// Distance unit the `splits` were bucketed in at record time. Runs recorded before
    /// unit-aware bucketing (and every legacy CloudKit record) default to `metric`, so
    /// their kilometre buckets keep reading honestly as "km" (A1).
    public var splitUnitRaw: String = UnitPreference.metric.rawValue
    /// Absorbs the old CloudKit `workoutType` field so migration can recover it.
    @Attribute(originalName: "workoutType")
    public var workoutTypeLegacy: String? = nil
    /// Absorbs the old CloudKit `workoutLocation` field so migration can recover it.
    @Attribute(originalName: "workoutLocation")
    public var workoutLocationLegacy: String? = nil
    public var notes: String?

    /// HealthKit workout UUID string, set after syncing.
    public var healthKitWorkoutID: String?

    /// JSON-encoded `[Split]`.
    public var splitsData: Data?

    /// JSON-encoded `[Lap]` — the laps the runner marked by hand during the run (A2).
    /// `nil` for the runs that were never lapped, which is most of them.
    public var lapsData: Data?

    /// JSON-encoded `[Double]` of raw heart-rate bpm samples captured during the run
    /// (app-recorded) or fetched from HealthKit. Backs the time-in-zone breakdown (A6).
    public var heartRateSamplesData: Data?

    /// JSON-encoded `[Coordinate]`.
    public var routeData: Data?

    /// JSON-encoded `[SplitBucketing.DistancePoint]` — the run's cumulative distance
    /// readings, with altitude where the source had it.
    ///
    /// `splits` is closed on whole kilometre/mile boundaries, so a one-mile run has exactly
    /// one of them and its pace and heart-rate charts drew a single marker (N34). The series
    /// is the same data those splits were bucketed from, kept so the charts can re-bucket a
    /// short run at a finer resolution. Optional, and `nil` for every run recorded or
    /// imported before this: those still chart their stored splits.
    public var distanceSeriesData: Data?

    /// Back-reference to the ``ScheduledWorkout`` this run fulfilled, if any.
    /// The inverse is declared on ``ScheduledWorkout/completedWorkout``; SwiftData infers it here.
    public var scheduledWorkout: ScheduledWorkout?

    /// Primitive backup of the linked scheduled workout's ID. CloudKit syncs scalar UUIDs
    /// more reliably than relationship references when records arrive out of order during a
    /// restore. Used by ``ProfileRestoreDeduplicator/repairRelationships(in:)`` to re-stitch
    /// the relationship after reinstall.
    public var linkedScheduledWorkoutID: UUID?

    /// The plan session a run recorded in Stride on the Watch says it was (Watch runs,
    /// PR 5), read from the workout's Health metadata on import so the run links to that
    /// exact session rather than to whatever the plan has on its day. Not stored: it only
    /// lives through the import pass that links the run, and the link itself is
    /// `scheduledWorkout` and `linkedScheduledWorkoutID`.
    @Transient public var namedSessionID: UUID? = nil

    /// The `Shoe` this run was run in, by ID rather than relationship for the same
    /// out-of-order-sync reason as `linkedScheduledWorkoutID`. `nil` for every run from
    /// before shoe tracking and every run the runner has not put a pair on.
    public var shoeID: UUID?

    /// JSON-encoded ``WorkoutWeather``.
    public var weatherData: Data?

    /// JSON-encoded ``AICoachInsight`` cached after first load.
    public var cachedAIInsightData: Data?

    /// Raw-backed storage for the runner's thumbs-up/down on the cached insight (N22).
    /// Optional so the CloudKit schema stays additive for existing records.
    public var aiCoachReactionRaw: String?

    /// Raw-backed storage for the runner's "how did that feel?" rating (`RunFeel`).
    /// Optional so the CloudKit schema stays additive, and so every run recorded or
    /// imported before the question existed reads as unrated rather than as a guess.
    public var feelRaw: Int?

    /// The name of the runner's own workout this run followed ("6 × 800 m"), copied at
    /// the start so renaming or deleting the workout later leaves the run's title alone
    /// (Custom workouts, PR 3). `nil` for every other run.
    public var customWorkoutName: String?

    /// The ``SavedWorkout`` this run followed, by ID rather than relationship: the library
    /// entry can be deleted and the run kept, and CloudKit can deliver either first.
    public var customWorkoutID: UUID?

    // MARK: Computed helpers (not persisted)

    /// What lists and the run's own screen call it: the custom workout's name when it
    /// followed one, else the session type ("Tempo").
    public var displayTitle: String {
        if let name = customWorkoutName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        return (scheduledWorkout?.workoutType ?? workoutType).localizedName
    }

    public var splits: [Split] {
        get { splitsData?.decode([Split].self) ?? [] }
        set { splitsData = .encoded(newValue, keeping: splitsData) }
    }

    /// The laps the runner marked during this run, in order. Empty for an unlapped run.
    public var laps: [Lap] {
        get { lapsData?.decode([Lap].self) ?? [] }
        set { lapsData = newValue.isEmpty ? nil : .encoded(newValue, keeping: lapsData) }
    }

    public var routeCoordinates: [Coordinate] {
        get { routeData?.decode([Coordinate].self) ?? [] }
        set { routeData = .encoded(newValue, keeping: routeData) }
    }

    /// Whether the run stores a route, without decoding it (see
    /// `Data.holdsJSONArrayElements`). For the "is there one?" questions — a backfill
    /// check, a toolbar item — that run on every open of a run.
    public var hasStoredRoute: Bool { Data.holdsJSONArrayElements(routeData) }

    /// Whether the run stores a distance series, without decoding it.
    public var hasStoredDistanceSeries: Bool { Data.holdsJSONArrayElements(distanceSeriesData) }

    /// The run's cumulative distance readings, empty when it was recorded before the series
    /// was persisted. `SplitChartSeries` re-buckets these for the split charts (N34).
    public var distanceSeries: [SplitBucketing.DistancePoint] {
        get { distanceSeriesData?.decode([SplitBucketing.DistancePoint].self) ?? [] }
        set { distanceSeriesData = newValue.isEmpty ? nil : .encoded(newValue, keeping: distanceSeriesData) }
    }

    /// Raw heart-rate bpm samples for this run (empty if none captured/available).
    public var heartRateSamples: [Double] {
        get { heartRateSamplesData?.decode([Double].self) ?? [] }
        set { heartRateSamplesData = newValue.isEmpty ? nil : .encoded(newValue, keeping: heartRateSamplesData) }
    }

    public var weather: WorkoutWeather? {
        get { weatherData?.decode(WorkoutWeather.self) }
        set { weatherData = newValue.flatMap { .encoded($0, keeping: weatherData) } }
    }

    public var cachedAIInsight: AICoachInsight? {
        get { cachedAIInsightData?.decode(AICoachInsight.self) }
        set { cachedAIInsightData = newValue.flatMap { .encoded($0, keeping: cachedAIInsightData) } }
    }

    /// The runner's rating of this run's coach insight, if they gave one (N22).
    public var aiCoachReaction: AICoachReaction? {
        get { aiCoachReactionRaw.flatMap(AICoachReaction.init(rawValue:)) }
        set { aiCoachReactionRaw = newValue?.rawValue }
    }

    /// How the runner said this run felt, if they answered.
    public var feel: RunFeel? {
        get { feelRaw.flatMap(RunFeel.init(rawValue:)) }
        set { feelRaw = newValue?.rawValue }
    }

    public var workoutType: WorkoutType {
        get { WorkoutType(rawValue: workoutTypeRaw) ?? .easy }
        set { workoutTypeRaw = newValue.rawValue }
    }

    public var workoutLocation: WorkoutLocation {
        get { WorkoutLocation(rawValue: workoutLocationRaw) ?? .outdoor }
        set { workoutLocationRaw = newValue.rawValue }
    }

    /// The distance unit each entry in `splits` represents (one bucket per km or per mile).
    public var splitUnit: UnitPreference {
        get { UnitPreference(rawValue: splitUnitRaw) ?? .metric }
        set { splitUnitRaw = newValue.rawValue }
    }

    /// A walk imported from Apple Health rather than a run (`WorkoutType.walk`).
    ///
    /// Walks share this model because they are the same shape of thing — a distance, a
    /// duration, a route, splits, heart rate — and so get the history row, the map, and
    /// the split charts for free. What they must not share is the training maths; see
    /// ``Swift/Sequence/runsOnly``.
    public var isWalk: Bool { workoutType == .walk }

    /// A ride, swim, row or other cardio session imported from Apple Health (B8).
    ///
    /// Shares the model for the same reason a walk does — duration, heart rate, route —
    /// and completes a plan's cross-training day through the same `completedWorkout`
    /// link a run uses. It has no running pace, and it is never running history.
    public var isCrossTraining: Bool { workoutType == .crossTraining }

    /// Whether this is a run rather than an imported walk or cross-training session:
    /// the question the run summary asks before offering coaching, pace analysis or a
    /// link to a planned run.
    public var countsAsRunning: Bool { workoutType.countsAsRunning }

    public init(
        date: Date = Date(),
        distanceMeters: Double,
        durationSeconds: Double,
        workoutType: WorkoutType = .easy,
        workoutLocation: WorkoutLocation = .outdoor
    ) {
        self.id = UUID()
        self.date = date
        self.distanceMeters = distanceMeters
        self.durationSeconds = durationSeconds
        self.averagePaceSecondsPerKm = distanceMeters > 0
            ? (durationSeconds / distanceMeters * 1_000)
            : 0
        self.workoutType = workoutType
        self.workoutLocation = workoutLocation
    }
}

// MARK: - Running history

extension Sequence where Element == RunWorkout {

    /// The runs, with imported walks and cross-training sessions dropped.
    ///
    /// `RunWorkout` is the app's record of "a thing you covered a distance doing", and
    /// since walk import (N38) that includes walks. Every aggregate that means *running*
    /// — weekly volume, average pace, VDOT and the fitness trend, personal records, the
    /// streak, the coach's read on recent load, the widgets' week — has to say so, or a
    /// 40-minute stroll lands in the same average as a tempo run and quietly moves a
    /// number the runner trusts.
    ///
    /// The rule for a call site: if the answer is about **training**, ask for `runsOnly`.
    /// If it is about **what happened** — the History list, a deletion, the HealthKit
    /// dedup set — take everything.
    public var runsOnly: [RunWorkout] { filter { $0.workoutType.countsAsRunning } }

    /// The imported walks, for the rare caller that wants only them.
    public var walksOnly: [RunWorkout] { filter { $0.isWalk } }
}

extension RunWorkout {

    /// A fetch that returns runs and leaves imported walks (N38) and cross-training
    /// sessions (B8) in the store.
    ///
    /// The store-level counterpart to ``Swift/Sequence/runsOnly``, and the form to reach
    /// for whenever a fetch is *bounded* — `fetchLimit`, or a `@Query` the view pages
    /// through. Filtering those in memory afterwards silently shortens the page: ask for
    /// the newest 60 and get 41 once the runner has walked, which is a different bug in
    /// every screen it happens on.
    public static func runsOnlyDescriptor(
        sortBy: [SortDescriptor<RunWorkout>] = [SortDescriptor(\.date, order: .reverse)],
        fetchLimit: Int? = nil
    ) -> FetchDescriptor<RunWorkout> {
        let walkRaw = WorkoutType.walk.rawValue
        let crossTrainingRaw = WorkoutType.crossTraining.rawValue
        var descriptor = FetchDescriptor<RunWorkout>(
            predicate: #Predicate { $0.workoutTypeRaw != walkRaw && $0.workoutTypeRaw != crossTrainingRaw },
            sortBy: sortBy
        )
        descriptor.fetchLimit = fetchLimit
        return descriptor
    }

    /// ``runsOnlyDescriptor(sortBy:fetchLimit:)`` for the runs that started before `date`,
    /// newest first: the runner's history as it stood at a past run, for a read of that run.
    public static func runsOnlyDescriptor(before date: Date, fetchLimit: Int? = nil) -> FetchDescriptor<RunWorkout> {
        let cutoff = date
        let walkRaw = WorkoutType.walk.rawValue
        let crossTrainingRaw = WorkoutType.crossTraining.rawValue
        var descriptor = FetchDescriptor<RunWorkout>(
            predicate: #Predicate {
                $0.date < cutoff
                    && $0.workoutTypeRaw != walkRaw
                    && $0.workoutTypeRaw != crossTrainingRaw
            },
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        descriptor.fetchLimit = fetchLimit
        return descriptor
    }

    /// ``runsOnlyDescriptor(sortBy:fetchLimit:)`` for the runs on or after `date`, newest
    /// first: a window by date rather than by count, for screens whose reads are all
    /// "the last N weeks". A count limit would cut a heavy-mileage runner's window short
    /// without saying so.
    public static func runsOnlyDescriptor(since date: Date) -> FetchDescriptor<RunWorkout> {
        let start = date
        let walkRaw = WorkoutType.walk.rawValue
        let crossTrainingRaw = WorkoutType.crossTraining.rawValue
        return FetchDescriptor<RunWorkout>(
            predicate: #Predicate {
                $0.date >= start
                    && $0.workoutTypeRaw != walkRaw
                    && $0.workoutTypeRaw != crossTrainingRaw
            },
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
    }

    /// Every stored workout with only its two identities loaded: the local `id` and the
    /// HealthKit id, plus the start, length and type the same-time dedup compares
    /// (`WorkoutSyncService.splittingSameTimeCopies`). For the dedup checks that compare
    /// against every workout ever stored.
    ///
    /// A plain fetch reads each workout's route, splits, distance series and samples along
    /// with it, because none of those blobs is external storage, so the import dedup was
    /// reading the whole history's routes to compare two strings (P3). Any other property
    /// read off a result still works: SwiftData faults it in.
    public static var identityDescriptor: FetchDescriptor<RunWorkout> {
        var descriptor = FetchDescriptor<RunWorkout>()
        descriptor.propertiesToFetch = [\.id, \.healthKitWorkoutID, \.date, \.durationSeconds, \.workoutTypeRaw]
        return descriptor
    }

    /// Every stored column except the JSON blobs: route, splits, laps, heart-rate
    /// samples, distance series, weather and the cached AI insight.
    ///
    /// None of those blobs is external storage, so a plain fetch of every run reads every
    /// route and sample series with it. With a few weeks of runs nobody noticed; after an
    /// import of five years, each screen that listed every run (Progress, Achievements,
    /// the year recap, fitness & freshness, the running-days grid) read hundreds of
    /// megabytes on every refresh, and the whole app slowed down. Those screens only read
    /// the numbers. A blob read off a result still works: SwiftData faults it in for that
    /// one run, which is right for the few runs a screen opens up (the drilled-in week's
    /// heart-rate zones, the heatmap's routes after a tap).
    ///
    /// Computed rather than stored: an array of key paths isn't `Sendable`, so a stored
    /// static of it fails Swift 6's concurrency check.
    public static var summaryProperties: [PartialKeyPath<RunWorkout>] { [
        \.id, \.date, \.distanceMeters, \.durationSeconds, \.averagePaceSecondsPerKm,
        \.averageHeartRate, \.maxHeartRate, \.elevationGainMeters, \.averageCadenceStepsPerMinute,
        \.workoutTypeRaw, \.workoutLocationRaw, \.splitUnitRaw, \.notes, \.healthKitWorkoutID,
        \.linkedScheduledWorkoutID, \.shoeID, \.aiCoachReactionRaw, \.feelRaw, \.customWorkoutName,
    ] }

    /// `descriptor` with only ``summaryProperties`` loaded.
    public static func summary(_ descriptor: FetchDescriptor<RunWorkout>) -> FetchDescriptor<RunWorkout> {
        var descriptor = descriptor
        descriptor.propertiesToFetch = summaryProperties
        return descriptor
    }

    /// Every stored column except the three blobs that grow with a run's length: the
    /// route, the heart-rate samples and the distance series. A long run's three come to
    /// hundreds of kilobytes; everything left (splits, laps, weather, the cached coach
    /// read) is a few kilobytes at most.
    ///
    /// For bounded fetches whose readers want more than ``summaryProperties`` — the
    /// coach's prompt reads splits, Home's heat card reads weather — but never draw a
    /// route or bucket samples. A plain fetch of the newest 50 runs read all 50 routes and
    /// sample series, on the main thread, on every open of a run. Reading one of the three
    /// off a result still works: SwiftData faults that run's row in.
    public static var lightProperties: [PartialKeyPath<RunWorkout>] {
        summaryProperties + [
            \.splitsData, \.lapsData, \.weatherData, \.cachedAIInsightData,
            \.customWorkoutID, \.workoutTypeLegacy, \.workoutLocationLegacy
        ]
    }

    /// `descriptor` with only ``lightProperties`` loaded.
    public static func light(_ descriptor: FetchDescriptor<RunWorkout>) -> FetchDescriptor<RunWorkout> {
        var descriptor = descriptor
        descriptor.propertiesToFetch = lightProperties
        return descriptor
    }

    /// Runs only, oldest first, numbers only: for the screens that chart every run.
    public static var allRunsSummaryDescriptor: FetchDescriptor<RunWorkout> {
        summary(runsOnlyDescriptor(sortBy: [SortDescriptor(\.date)]))
    }

}
