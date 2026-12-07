import Foundation
import Testing
@testable import StrideCore

// MARK: - Watch plan relay (the phone's context reaches the Watch through iCloud)

struct WatchContextRelayTests {

    private let earlier = Date(timeIntervalSince1970: 1_700_000_000)
    private var later: Date { earlier.addingTimeInterval(60) }

    private func context(at date: Date, startable: Data? = Data([1, 2, 3])) -> WatchContext {
        WatchContext(
            snapshot: .sample(now: earlier).with(generatedAt: date),
            startableWorkout: startable,
            runSession: WatchRunSession(
                sessionID: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!,
                scheduledDate: earlier,
                title: "Easy run",
                targetDistanceMeters: 6_000,
                targetPaceLowerSecondsPerKm: 330,
                targetPaceUpperSecondsPerKm: 350,
                structure: nil,
                usesRunWalkCues: false,
                maxHeartRateBPM: 190,
                usesMetricUnits: true
            )
        )
    }

    @Test("A context survives the iCloud encoding")
    func roundTrip() throws {
        let original = context(at: earlier)
        let data = try WatchContextRelay.encode(original)
        #expect(WatchContextRelay.decode(data) == original)
    }

    @Test("Unreadable bytes decode to nil rather than a half-read context")
    func unreadable() {
        #expect(WatchContextRelay.decode(Data("not a plist".utf8)) == nil)
        #expect(WatchContextRelay.decode(Data()) == nil)
    }

    @Test("The later publish wins, whichever route brought it")
    func newerWins() {
        let old = context(at: earlier)
        let new = context(at: later, startable: nil)
        #expect(WatchContextRelay.newer(old, new) == new)
        #expect(WatchContextRelay.newer(new, old) == new)
        #expect(WatchContextRelay.newer(nil, old) == old)
        #expect(WatchContextRelay.newer(old, nil) == old)
    }

    @Test("The same publish arriving twice keeps the one already shown")
    func tieKeepsCurrent() {
        let shown = context(at: earlier)
        let twin = context(at: earlier, startable: Data([9]))
        #expect(WatchContextRelay.newer(shown, twin) == shown)
    }

    @Test("Only the publish time differing is not worth an iCloud write")
    func equivalence() {
        #expect(WatchContextRelay.isEquivalent(context(at: earlier), context(at: later)))
        #expect(!WatchContextRelay.isEquivalent(context(at: earlier), context(at: later, startable: nil)))
    }
}

private extension WidgetSnapshot {
    func with(generatedAt date: Date) -> WidgetSnapshot {
        var copy = self
        copy.generatedAt = date
        return copy
    }
}
