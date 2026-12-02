import Foundation
import SwiftData

/// Every session but walks, numbers only, fetched once by the Progress page and handed
/// to its cards.
///
/// Each card used to run its own all-time `@Query`: the page, best efforts, fitness &
/// freshness, the running-days grid and the heatmap card, so opening Progress fetched the
/// whole history five times on the main thread, and every save fetched it five times
/// again. Now the page fetches once and the cards read from here.
///
/// Compared by `version` alone, so a card wrapped in `.equatable()` is skipped on a pass
/// of the page that changed none of its data. The version changes when a run is added or
/// removed, or when anything is saved (see `ProgressRunLists`).
struct ProgressRuns: Equatable {
    let version: Int
    /// Every non-walk session, oldest first: runs and cross-training. Load is load, so
    /// fitness & freshness counts all of it.
    let all: [RunWorkout]
    /// The runs among them: what every other Progress figure counts.
    let runs: [RunWorkout]

    nonisolated static func == (lhs: ProgressRuns, rhs: ProgressRuns) -> Bool {
        lhs.version == rhs.version
    }

    /// The page's one fetch: every session but walks, numbers only, oldest first.
    static var descriptor: FetchDescriptor<RunWorkout> {
        let walkRaw = WorkoutType.walk.rawValue
        return RunWorkout.summary(FetchDescriptor<RunWorkout>(
            predicate: #Predicate { $0.workoutTypeRaw != walkRaw },
            sortBy: [SortDescriptor(\RunWorkout.date)]
        ))
    }
}

/// The Progress page's run lists, kept between passes of its `body` and worked out again
/// only when the data or the filter they depend on changes.
///
/// They were computed properties read by about ten cards and keys, so each pass filtered
/// the whole history about ten times, every value read through SwiftData, and opening
/// the page takes several passes. #558 brought that to once per pass; this keeps each
/// list until it can have changed.
///
/// What counts as a change: a run added or removed (the fetch's objects), or any save of
/// the store, which the page counts. A run edited on another device and merged in by
/// CloudKit without a local save keeps its old numbers here until the next save, filter
/// change or launch.
///
/// Held in `@State` and never observed, so filling it in during `body` is not a state
/// change.
@MainActor
final class ProgressRunLists {
    private struct Slot<Key: Equatable, Value> {
        var key: Key?
        var value: Value?

        mutating func get(_ key: Key, _ make: () -> Value) -> Value {
            if let value, self.key == key { return value }
            let made = make()
            self.key = key
            value = made
            return made
        }
    }

    private struct TypedKey: Equatable {
        let version: Int
        let runType: ProgressFilter.RunType
    }

    private struct FilteredKey: Equatable {
        let typed: TypedKey
        let days: Int?
    }

    private struct ScopedKey: Equatable {
        let filtered: FilteredKey
        let drill: DateInterval?
    }

    private var pass: ProgressRuns?
    private var pageSlot = Slot<Int, ProgressRuns>()
    private var typedSlot = Slot<TypedKey, [RunWorkout]>()
    private var filteredSlot = Slot<FilteredKey, [RunWorkout]>()
    private var scopedSlot = Slot<ScopedKey, [RunWorkout]>()
    private var volumeSlot = Slot<TypedKey, [VolumeExplorer.Run]>()

    /// Called first in each pass of the page's `body`: the version is worked out again
    /// once per pass.
    func beginPass() {
        pass = nil
    }

    /// The page's runs for this pass. Working out the version reads no model values:
    /// object identities and the save count only.
    func page(_ workouts: [RunWorkout], saves: Int) -> ProgressRuns {
        if let pass { return pass }
        var hasher = Hasher()
        hasher.combine(saves)
        hasher.combine(workouts.count)
        for workout in workouts {
            hasher.combine(ObjectIdentifier(workout))
        }
        let version = hasher.finalize()
        let runs = pageSlot.get(version) {
            ProgressTimings.measure("Progress run lists") {
                ProgressRuns(version: version, all: workouts, runs: workouts.filter(\.countsAsRunning))
            }
        }
        pass = runs
        return runs
    }

    /// The runs of the picked type, the whole history.
    func typed(_ runs: ProgressRuns, runType: ProgressFilter.RunType) -> [RunWorkout] {
        typedSlot.get(TypedKey(version: runs.version, runType: runType)) {
            runs.runs.filter { runType.includes($0.workoutType.progressRunKind) }
        }
    }

    /// The typed runs in the picked period.
    func filtered(_ runs: ProgressRuns, runType: ProgressFilter.RunType, days: Int?) -> [RunWorkout] {
        let key = FilteredKey(typed: TypedKey(version: runs.version, runType: runType), days: days)
        return filteredSlot.get(key) {
            let typed = typed(runs, runType: runType)
            return days.map { ProgressPeriodStats.runs(in: typed, withinDays: $0) } ?? typed
        }
    }

    /// The filtered runs narrowed to the drill-in.
    func scoped(
        _ runs: ProgressRuns,
        runType: ProgressFilter.RunType,
        days: Int?,
        drill: DateInterval?
    ) -> [RunWorkout] {
        let filteredKey = FilteredKey(typed: TypedKey(version: runs.version, runType: runType), days: days)
        return scopedSlot.get(ScopedKey(filtered: filteredKey, drill: drill)) {
            let filtered = filtered(runs, runType: runType, days: days)
            return drill == nil ? filtered : filtered.filter { ProgressFilter.contains(drill, $0.date) }
        }
    }

    /// The typed runs as plain values, for the hero totals and the main chart, which
    /// bucket and total the whole history on every pass.
    func volumeRuns(_ runs: ProgressRuns, runType: ProgressFilter.RunType) -> [VolumeExplorer.Run] {
        volumeSlot.get(TypedKey(version: runs.version, runType: runType)) {
            typed(runs, runType: runType).map {
                VolumeExplorer.Run(
                    id: $0.id,
                    date: $0.date,
                    meters: $0.distanceMeters,
                    seconds: $0.durationSeconds,
                    climbMeters: $0.elevationGainMeters
                )
            }
        }
    }
}
