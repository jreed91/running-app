import Foundation
import Testing
@testable import StrideCore

// MARK: - Watch run relay (runs reach the phone through iCloud)

struct WatchRunRelayTests {

    private func sampleRelay(
        id: String = "A1",
        start: Date = Date(timeIntervalSince1970: 1_700_000_000)
    ) -> WatchRunRelay {
        WatchRunRelay(
            healthKitWorkoutID: id,
            startDate: start,
            durationSeconds: 1_800,
            distanceMeters: 6_000,
            averageHeartRate: 150,
            maxHeartRate: 172,
            heartRateSamples: [140, 150, 160],
            distanceSeries: [
                .init(elapsedSeconds: 0, cumulativeMeters: 0),
                .init(elapsedSeconds: 1_800, cumulativeMeters: 6_000)
            ],
            route: [Coordinate(latitude: 51.5, longitude: -0.12, altitude: 20)],
            sessionID: UUID(uuidString: "11111111-2222-3333-4444-555555555555")
        )
    }

    @Test("A relay survives encoding")
    func roundTrip() throws {
        let relay = sampleRelay()
        let decoded = WatchRunRelay.decode(try relay.encoded())
        #expect(decoded == relay)
    }

    @Test("A relay from a newer Watch app is not read")
    func newerVersionIsSkipped() throws {
        var relay = sampleRelay()
        relay.version = WatchRunRelay.currentVersion + 1
        #expect(WatchRunRelay.decode(try relay.encoded()) == nil)
        #expect(WatchRunRelay.decode(Data("not json".utf8)) == nil)
    }

    @Test("The recorder keeps one reading per interval and none while paused")
    func recorderThins() {
        var recorder = WatchRunRelayRecorder()
        for second in 0...20 {
            recorder.record(WatchRunMetrics(
                elapsedSeconds: Double(second),
                distanceMeters: Double(second) * 3,
                heartRateBPM: 140 + Double(second)
            ))
        }
        // 0, 5, 10, 15, 20
        #expect(recorder.heartRateSamples == [140, 145, 150, 155, 160])
        #expect(recorder.distanceSeries.map(\.elapsedSeconds) == [0, 5, 10, 15, 20])

        // A pause: elapsed time stands still, so repeated readings add nothing.
        for _ in 0..<10 {
            recorder.record(WatchRunMetrics(elapsedSeconds: 20, distanceMeters: 60, heartRateBPM: 120))
        }
        #expect(recorder.heartRateSamples.count == 5)
        #expect(recorder.distanceSeries.count == 5)
    }

    @Test("The recorder never lets distance run backwards and skips missing heart rate")
    func recorderMonotonic() {
        var recorder = WatchRunRelayRecorder()
        recorder.record(WatchRunMetrics(elapsedSeconds: 0, distanceMeters: 100))
        recorder.record(WatchRunMetrics(elapsedSeconds: 5, distanceMeters: 90))
        #expect(recorder.distanceSeries.map(\.cumulativeMeters) == [100, 100])
        #expect(recorder.heartRateSamples.isEmpty)
    }

    @Test("The finished relay ends on the final reading and averages heart rate")
    func relayFromRecorder() {
        var recorder = WatchRunRelayRecorder()
        recorder.record(WatchRunMetrics(elapsedSeconds: 0, distanceMeters: 0, heartRateBPM: 140))
        recorder.record(WatchRunMetrics(elapsedSeconds: 5, distanceMeters: 15, heartRateBPM: 160))
        recorder.record(route: [Coordinate(latitude: 1, longitude: 2)])
        let session = UUID()
        let relay = recorder.relay(
            healthKitWorkoutID: "HK",
            startDate: Date(timeIntervalSince1970: 0),
            final: WatchRunMetrics(elapsedSeconds: 7, distanceMeters: 21),
            sessionID: session
        )
        #expect(relay.durationSeconds == 7)
        #expect(relay.distanceMeters == 21)
        #expect(relay.averageHeartRate == 150)
        #expect(relay.maxHeartRate == 160)
        #expect(relay.distanceSeries.last == SplitBucketing.DistancePoint(elapsedSeconds: 7, cumulativeMeters: 21))
        #expect(relay.route.count == 1)
        #expect(relay.sessionID == session)
    }

    @Test("The outbox keeps relays until they are removed, oldest first")
    func outbox() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("relay-outbox-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let outbox = WatchRunRelayOutbox(directory: directory)
        #expect(outbox.pending().isEmpty)

        try outbox.save(sampleRelay(id: "late", start: Date(timeIntervalSince1970: 2_000)))
        try outbox.save(sampleRelay(id: "early", start: Date(timeIntervalSince1970: 1_000)))
        // Saving the same run again replaces it.
        try outbox.save(sampleRelay(id: "early", start: Date(timeIntervalSince1970: 1_000)))
        // A broken file is dropped rather than retried forever.
        try Data("junk".utf8).write(to: directory.appendingPathComponent("broken.json"))

        #expect(outbox.pending().map(\.relay.healthKitWorkoutID) == ["early", "late"])
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("broken.json").path))

        outbox.remove("early")
        #expect(outbox.pending().map(\.relay.healthKitWorkoutID) == ["late"])
    }

    @Test("The ledger waits only for stored, undeleted, recent runs")
    func ledger() {
        let now = Date(timeIntervalSince1970: 10_000_000)
        var ledger = WatchRunRelayLedger()
        ledger.add("kept", at: now)
        ledger.add("deleted", at: now)
        ledger.add("gone", at: now)
        ledger.add("old", at: now.addingTimeInterval(-15 * 86_400))

        let awaiting = ledger.awaitingHealthCopy(stored: ["kept", "deleted", "old"], tombstoned: ["deleted"])
        #expect(awaiting == ["kept", "old"])

        ledger.prune(now: now, keeping: ["kept", "deleted", "old"])
        #expect(ledger.ids == ["kept", "deleted"])

        ledger.remove("kept")
        #expect(ledger.ids == ["deleted"])
    }

    @Test("The ledger is saved and read back")
    func ledgerPersistence() throws {
        let defaults = try #require(UserDefaults(suiteName: "relay-ledger-\(UUID().uuidString)"))
        var ledger = WatchRunRelayLedger()
        ledger.add("A", at: Date(timeIntervalSince1970: 100))
        ledger.save(to: defaults)
        #expect(WatchRunRelayLedger.load(from: defaults) == ledger)
    }
}
