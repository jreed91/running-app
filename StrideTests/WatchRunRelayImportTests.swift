import Foundation
import SwiftData
import Testing
@testable import Stride

// MARK: - Test double

/// Hands back the relays a test sets, and records what the service cleared.
final class FakeWatchRunRelaySource: WatchRunRelaySource, @unchecked Sendable {
    private let lock = NSLock()
    private var _relays: [WatchRunRelay] = []
    private var _deleted: [String] = []

    var relays: [WatchRunRelay] {
        get { lock.withLock { _relays } }
        set { lock.withLock { _relays = newValue } }
    }
    var deleted: [String] { lock.withLock { _deleted } }

    func fetchRelays() async throws -> [WatchRunRelay] { relays }

    func delete(healthKitWorkoutIDs: [String]) async {
        lock.withLock {
            _deleted += healthKitWorkoutIDs
            _relays.removeAll { healthKitWorkoutIDs.contains($0.healthKitWorkoutID) }
        }
    }
}

// MARK: - Tests

/// Runs the Watch sends through iCloud when the phone isn't nearby (`WatchRunRelay`).
/// Serialized: the ledger lives in `UserDefaults.standard`.
@MainActor
@Suite(.serialized)
struct WatchRunRelayImportTests {

    private func makeService(
        mock: MockHealthKitRepository,
        source: FakeWatchRunRelaySource
    ) -> (WorkoutSyncService, ModelContext) {
        UserDefaults.standard.removeObject(forKey: WatchRunRelayLedger.defaultsKey)
        let context = TestStore.makeContext()
        let service = WorkoutSyncService(
            healthKitRepository: mock,
            notificationService: NotificationService.shared,
            weatherService: WeatherService(),
            context: context,
            relaySource: source
        )
        return (service, context)
    }

    private func cleanUp() {
        UserDefaults.standard.removeObject(forKey: WatchRunRelayLedger.defaultsKey)
        UserDefaults.standard.removeObject(forKey: "pendingReviewWorkoutID")
    }

    private func relay(id: String = UUID().uuidString, session: UUID? = nil) -> WatchRunRelay {
        WatchRunRelay(
            healthKitWorkoutID: id,
            startDate: Date().addingTimeInterval(-3_600),
            durationSeconds: 1_800,
            distanceMeters: 6_000,
            averageHeartRate: 150,
            maxHeartRate: 170,
            heartRateSamples: Array(repeating: 150, count: 360),
            distanceSeries: (0...360).map { step in
                .init(elapsedSeconds: Double(step) * 5, cumulativeMeters: Double(step) * 5 * 6_000 / 1_800)
            },
            route: [Coordinate(latitude: 51.5, longitude: -0.12)],
            sessionID: session
        )
    }

    @Test("A run from iCloud is imported once, cleared from iCloud and noted in the ledger")
    func importsRelay() async throws {
        let mock = MockHealthKitRepository()
        let source = FakeWatchRunRelaySource()
        let (service, context) = makeService(mock: mock, source: source)
        defer { cleanUp() }
        let sent = relay()
        source.relays = [sent, sent] // iCloud handing the same run back twice

        await service.syncNow(source: "test")

        let stored = try context.fetch(FetchDescriptor<RunWorkout>())
        #expect(stored.count == 1)
        let run = try #require(stored.first)
        #expect(run.healthKitWorkoutID == sent.healthKitWorkoutID)
        #expect(run.distanceMeters == 6_000)
        #expect(run.averageHeartRate == 150)
        #expect(!run.splits.isEmpty)
        #expect(run.routeCoordinates.count == 1)
        #expect(source.deleted == [sent.healthKitWorkoutID])
        #expect(WatchRunRelayLedger.load().ids == [sent.healthKitWorkoutID])
    }

    @Test("A run whose Health copy got here first is only cleared from iCloud")
    func skipsKnownRun() async throws {
        let mock = MockHealthKitRepository()
        let source = FakeWatchRunRelaySource()
        let (service, context) = makeService(mock: mock, source: source)
        defer { cleanUp() }
        let sent = relay()
        let health = RunWorkout(date: sent.startDate, distanceMeters: 6_010, durationSeconds: 1_800)
        health.healthKitWorkoutID = sent.healthKitWorkoutID
        mock.runFetchResults = [[health]]
        source.relays = [sent]

        await service.syncNow(source: "test")

        let stored = try context.fetch(FetchDescriptor<RunWorkout>())
        #expect(stored.count == 1)
        #expect(stored.first?.distanceMeters == 6_010)
        #expect(source.deleted == [sent.healthKitWorkoutID])
        #expect(WatchRunRelayLedger.load().ids.isEmpty)
    }

    @Test("The Health copy arriving later fills the relayed run in instead of adding a second")
    func healthCopyFillsIn() async throws {
        let mock = MockHealthKitRepository()
        let source = FakeWatchRunRelaySource()
        let (service, context) = makeService(mock: mock, source: source)
        defer { cleanUp() }
        let sent = relay()
        source.relays = [sent]
        await service.syncNow(source: "first")
        let run = try #require(try context.fetch(FetchDescriptor<RunWorkout>()).first)
        run.notes = "Felt good"

        let health = RunWorkout(date: sent.startDate, distanceMeters: 6_020, durationSeconds: 1_790)
        health.healthKitWorkoutID = sent.healthKitWorkoutID
        health.averageCadenceStepsPerMinute = 172
        health.elevationGainMeters = 40
        mock.runFetchResults = [[health]]
        await service.syncNow(source: "second")

        let stored = try context.fetch(FetchDescriptor<RunWorkout>())
        #expect(stored.count == 1)
        #expect(stored.first?.id == run.id)
        #expect(stored.first?.distanceMeters == 6_020)
        #expect(stored.first?.averageCadenceStepsPerMinute == 172)
        #expect(stored.first?.elevationGainMeters == 40)
        #expect(stored.first?.notes == "Felt good")
        // Health had no route or heart-rate samples here: the relay's are kept.
        #expect(stored.first?.routeCoordinates.count == 1)
        #expect(WatchRunRelayLedger.load().ids.isEmpty)
    }

    @Test("Runs that are known or too small are cleared, not imported")
    func planRelayImport() {
        var tiny = relay(id: "tiny")
        tiny.distanceMeters = 20
        tiny.durationSeconds = 30
        let plan = WorkoutSyncService.planRelayImport(
            [relay(id: "new"), relay(id: "known"), tiny, relay(id: "new")],
            known: ["known"]
        )
        #expect(plan.toImport.map(\.healthKitWorkoutID) == ["new"])
        #expect(plan.alreadyKnown == ["known", "tiny"])
    }

    @Test("A relayed run keeps the session it was started from, for the plan link")
    func makeRunKeepsSession() {
        let session = UUID()
        let run = WorkoutSyncService.makeRun(from: relay(session: session), context: .unknownRunner)
        #expect(run.namedSessionID == session)
        #expect(run.workoutLocation == .outdoor)
        #expect(run.heartRateSamples.count == 360)
    }
}
