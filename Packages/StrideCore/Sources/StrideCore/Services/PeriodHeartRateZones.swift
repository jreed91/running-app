import Foundation

// MARK: - PeriodHeartRateZones

/// Time in heart-rate zones over a set of runs, and which of them still need their
/// samples from Health: the two things Progress reads every run's heart-rate samples for.
///
/// Both used to run on the main actor against the page's own `RunWorkout`s. The page
/// fetches runs with their numbers only, so touching a run's samples there faulted in
/// that run's whole row (route, splits, distance series, samples) one run at a time,
/// and the backfill check decoded every run's samples as well. That happened before the
/// first paint on every cold launch. These work on plain values instead, so the reads
/// and the decoding can happen on a background context.
public enum PeriodHeartRateZones {

    /// One run as the zone card needs it: read off a background context.
    public struct Run: Sendable, Equatable {
        public let id: UUID
        public let date: Date
        public let durationSeconds: Double
        public let healthKitWorkoutID: String?
        /// JSON-encoded `[Double]` of bpm samples, as `RunWorkout.heartRateSamplesData`.
        public let samplesData: Data?

        public init(
            id: UUID,
            date: Date,
            durationSeconds: Double,
            healthKitWorkoutID: String?,
            samplesData: Data?
        ) {
            self.id = id
            self.date = date
            self.durationSeconds = durationSeconds
            self.healthKitWorkoutID = healthKitWorkoutID
            self.samplesData = samplesData
        }

        /// The decoded samples, empty when there are none or they don't decode: the same
        /// reading as `RunWorkout.heartRateSamples`.
        public var samples: [Double] {
            guard let samplesData, let samples = try? JSONDecoder().decode([Double].self, from: samplesData) else {
                return []
            }
            return samples
        }
    }

    /// What the zone card draws.
    public struct Result: Sendable, Equatable {
        /// One slice per zone, in order, or empty when no run had samples.
        public let slices: [HRZoneSlice]
        /// The highest sample among the runs, so the card can say when the runner went
        /// past the max HR the zones are built on.
        public let peakBPM: Double?

        public init(slices: [HRZoneSlice], peakBPM: Double?) {
            self.slices = slices
            self.peakBPM = peakBPM
        }

        public static let empty = Result(slices: [], peakBPM: nil)
    }

    /// Time in each zone summed over `runs`, each run's duration spread over its samples.
    public static func zones(of runs: [Run], maxHR: Double) -> Result {
        var peak: Double?
        let perRun = runs.compactMap { run -> [HRZoneSlice]? in
            let samples = run.samples
            guard !samples.isEmpty else { return nil }
            if let runPeak = samples.max() { peak = max(peak ?? 0, runPeak) }
            return HeartRateZoneService.timeInZones(
                bpmSamples: samples, totalSeconds: run.durationSeconds, maxHR: maxHR
            )
        }
        guard !perRun.isEmpty else { return .empty }
        return Result(slices: HeartRateZoneService.aggregate(perRun), peakBPM: peak)
    }

    /// The runs that could gain samples from Health: none stored, a Health workout to ask,
    /// and not asked already this session. Newest first, at most `limit`. The same rule
    /// as `HeartRateBackfill.runsNeedingSamples`, on plain values.
    public static func backfillCandidates(
        _ runs: [Run],
        alreadyAttempted: Set<String> = [],
        limit: Int
    ) -> [Run] {
        guard limit > 0 else { return [] }
        return Array(runs
            .filter { run in
                guard let id = run.healthKitWorkoutID, !alreadyAttempted.contains(id) else { return false }
                return run.samples.isEmpty
            }
            .sorted { $0.date > $1.date }
            .prefix(limit))
    }
}
