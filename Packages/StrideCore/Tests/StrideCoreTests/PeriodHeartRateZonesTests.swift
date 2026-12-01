import Testing
import Foundation
@testable import StrideCore

struct PeriodHeartRateZonesTests {

    private let maxHR = 200.0   // % of max == bpm / 2

    private func run(
        _ samples: [Double]?,
        seconds: Double = 100,
        daysAgo: Double = 0,
        hk: String? = "hk",
        raw: Data? = nil
    ) -> PeriodHeartRateZones.Run {
        PeriodHeartRateZones.Run(
            id: UUID(),
            date: Date(timeIntervalSinceReferenceDate: 1_000_000 - daysAgo * 86_400),
            durationSeconds: seconds,
            healthKitWorkoutID: hk,
            samplesData: raw ?? samples.flatMap { try? JSONEncoder().encode($0) }
        )
    }

    @Test("Zones match decoding each run and aggregating, as the page did before")
    func matchesOldPath() {
        let a: [Double] = [120, 130, 150, 170, 185]
        let b: [Double] = [100, 145, 165]
        let result = PeriodHeartRateZones.zones(of: [run(a, seconds: 500), run(b, seconds: 300)], maxHR: maxHR)
        let expected = HeartRateZoneService.aggregate([
            HeartRateZoneService.timeInZones(bpmSamples: a, totalSeconds: 500, maxHR: maxHR),
            HeartRateZoneService.timeInZones(bpmSamples: b, totalSeconds: 300, maxHR: maxHR)
        ])
        #expect(result.slices == expected)
        #expect(result.peakBPM == 185)
    }

    @Test("Runs without samples, or with samples that don't decode, are skipped")
    func skipsRunsWithoutSamples() {
        let result = PeriodHeartRateZones.zones(
            of: [run(nil), run([]), run(nil, raw: Data("not json".utf8)), run([150], seconds: 60)],
            maxHR: maxHR
        )
        #expect(result.slices.reduce(0) { $0 + $1.seconds } == 60)
        #expect(result.peakBPM == 150)
    }

    @Test("No run with samples is empty, so the card says there's no data")
    func emptyWhenNoSamples() {
        #expect(PeriodHeartRateZones.zones(of: [run(nil), run([])], maxHR: maxHR) == .empty)
        #expect(PeriodHeartRateZones.zones(of: [], maxHR: maxHR) == .empty)
    }

    @Test("Backfill picks runs with a Health id and no samples, newest first, capped")
    func backfillCandidates() {
        let old = run(nil, daysAgo: 10, hk: "old")
        let new = run(nil, daysAgo: 1, hk: "new")
        let emptyArray = run([], daysAgo: 2, hk: "empty")
        let hasSamples = run([140], daysAgo: 0, hk: "has")
        let noHealth = run(nil, daysAgo: 0, hk: nil)
        let picked = PeriodHeartRateZones.backfillCandidates(
            [old, hasSamples, new, noHealth, emptyArray], limit: 2
        )
        #expect(picked.map(\.healthKitWorkoutID) == ["new", "empty"])
    }

    @Test("Backfill skips runs already asked this session")
    func backfillSkipsAttempted() {
        let a = run(nil, hk: "a")
        let b = run(nil, daysAgo: 1, hk: "b")
        let picked = PeriodHeartRateZones.backfillCandidates([a, b], alreadyAttempted: ["a"], limit: 25)
        #expect(picked.map(\.healthKitWorkoutID) == ["b"])
        #expect(PeriodHeartRateZones.backfillCandidates([a, b], limit: 0).isEmpty)
    }
}
