import Foundation
import SwiftData

/// Reads the runs' heart-rate samples for Progress's zone card and its Health backfill,
/// off the main actor, in its own context.
///
/// Progress fetches runs with their numbers only (`RunWorkout.allRunsSummaryDescriptor`).
/// Reading a run's samples off one of those faults in its whole row, route and distance
/// series included, one run at a time; the page did that on the main actor for every
/// run in the period on each cold launch (the zone card's task id read each run's
/// samples, and the backfill check decoded them), so the tab hung before its first
/// paint. Here only the samples column is read, a chunk of runs at a time, each chunk
/// in a context of its own so its blobs are let go when it's done.
@ModelActor
actor HeartRateZoneReader {
    /// Runs read at once. A run's samples are a few tens of kilobytes of JSON.
    private static let chunkSize = 100

    /// Time in zones over the runs named.
    func zones(of ids: [UUID], maxHR: Double) -> PeriodHeartRateZones.Result {
        var slices: [[HRZoneSlice]] = []
        var peak: Double?
        forEachChunk(of: ids) { runs in
            let result = PeriodHeartRateZones.zones(of: runs, maxHR: maxHR)
            if !result.slices.isEmpty { slices.append(result.slices) }
            if let chunkPeak = result.peakBPM { peak = max(peak ?? 0, chunkPeak) }
        }
        guard !slices.isEmpty else { return .empty }
        return PeriodHeartRateZones.Result(slices: HeartRateZoneService.aggregate(slices), peakBPM: peak)
    }

    /// The runs among `ids` that could gain samples from Health, newest first: see
    /// ``PeriodHeartRateZones/backfillCandidates(_:alreadyAttempted:limit:)``.
    func backfillCandidates(
        among ids: [UUID],
        alreadyAttempted: Set<String>,
        limit: Int
    ) -> [PeriodHeartRateZones.Run] {
        var candidates: [PeriodHeartRateZones.Run] = []
        forEachChunk(of: ids) { runs in
            candidates += PeriodHeartRateZones.backfillCandidates(
                runs, alreadyAttempted: alreadyAttempted, limit: limit
            )
        }
        return PeriodHeartRateZones.backfillCandidates(candidates, limit: limit)
    }

    private func forEachChunk(of ids: [UUID], _ body: ([PeriodHeartRateZones.Run]) -> Void) {
        var start = 0
        while start < ids.count, !Task.isCancelled {
            let chunk = Array(ids[start..<min(start + Self.chunkSize, ids.count)])
            start += Self.chunkSize
            var descriptor = FetchDescriptor<RunWorkout>(predicate: #Predicate { chunk.contains($0.id) })
            descriptor.propertiesToFetch = [
                \.id, \.date, \.durationSeconds, \.healthKitWorkoutID, \.heartRateSamplesData
            ]
            let context = ModelContext(modelContainer)
            let runs = (try? context.fetch(descriptor)) ?? []
            body(runs.map {
                PeriodHeartRateZones.Run(
                    id: $0.id,
                    date: $0.date,
                    durationSeconds: $0.durationSeconds,
                    healthKitWorkoutID: $0.healthKitWorkoutID,
                    samplesData: $0.heartRateSamplesData
                )
            })
        }
    }
}

extension HeartRateZoneReader {
    /// A reader on a background executor: one made on the main thread runs there.
    static func make(for container: ModelContainer) async -> HeartRateZoneReader {
        await Task.detached { HeartRateZoneReader(modelContainer: container) }.value
    }
}
