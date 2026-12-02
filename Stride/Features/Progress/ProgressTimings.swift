import Foundation
import OSLog

/// Timing marks for opening the Progress tab, so "it's slow" can be measured on a real
/// phone instead of guessed from the code.
///
/// Two outputs:
/// - Lines in the log under the label `progress-perf`, which TestFlight builds keep in
///   Settings → TestFlight → Pulse Console. Each says what ran, how long it took, and
///   how long after the tab opened.
/// - Signpost intervals (subsystem = bundle id, category `Progress`) for Instruments'
///   os_signpost track, beside the SwiftUI and Hangs tracks.
///
/// While the tab is opening it also watches the main thread for the first few seconds
/// and logs every stretch it was blocked for longer than `stallThreshold`, which is
/// what reads as a slow, stuck page. Only in builds with diagnostics on (Debug and
/// TestFlight), so an App Store build pays nothing for it.
@MainActor
enum ProgressTimings {
    static let signposter = OSSignposter(
        subsystem: Bundle.main.bundleIdentifier ?? "com.running.stride",
        category: "Progress"
    )

    private static let label = "progress-perf"
    /// How long the stall watcher runs after the tab opens.
    private static let watchSeconds: Double = 6
    /// A gap longer than this between two ticks of the watcher is logged as a stall.
    private static let stallThreshold: Double = 0.1
    private static let tick: Duration = .milliseconds(20)

    private static var openedAt: ContinuousClock.Instant?
    private static var bodyPasses = 0
    private static var watcher: Task<Void, Never>?

    private static var isEnabled: Bool { PulseIntegrationService.isDiagnosticsEnabled }

    /// The tab appeared: start the clock, count body passes from here, and watch the
    /// main thread.
    static func opened(runs: Int, strengthSessions: Int) {
        guard isEnabled else { return }
        let now = ContinuousClock.now
        openedAt = now
        bodyPasses = 0
        signposter.emitEvent("Progress opened")
        log("opened: \(runs) sessions, \(strengthSessions) strength sessions")
        watcher?.cancel()
        watcher = Task { @MainActor in
            var last = ContinuousClock.now
            while !Task.isCancelled, now.duration(to: .now) < .seconds(watchSeconds) {
                try? await Task.sleep(for: tick)
                let current = ContinuousClock.now
                let gap = last.duration(to: current)
                if gap > .seconds(stallThreshold) {
                    log("main thread blocked \(ms(gap)) ms, ending at +\(sinceOpen()) ms")
                }
                last = current
            }
            log("watch ended: \(bodyPasses) body passes in the first \(Int(watchSeconds)) s")
        }
    }

    /// The first frame is on screen (the page's first `.task` ran).
    static func firstFrame() {
        guard isEnabled, openedAt != nil else { return }
        signposter.emitEvent("Progress first frame")
        log("first frame at +\(sinceOpen()) ms after \(bodyPasses) body passes")
    }

    /// Called at the top of the page's `body`.
    static func bodyPass() {
        guard isEnabled else { return }
        bodyPasses += 1
        signposter.emitEvent("Progress body")
    }

    /// Runs `work`, logging how long it took when it is slower than `minimumMs`.
    static func measure<T>(_ name: StaticString, minimumMs: Int = 4, _ work: () -> T) -> T {
        guard isEnabled else { return work() }
        let state = signposter.beginInterval(name)
        let start = ContinuousClock.now
        let result = work()
        let took = start.duration(to: .now)
        signposter.endInterval(name, state)
        if took >= .milliseconds(minimumMs) {
            log("\(name): \(ms(took)) ms (main thread), done at +\(sinceOpen()) ms")
        }
        return result
    }

    /// Runs async `work`, logging how long it took from start to finish. Most of it is
    /// off the main thread; the stall lines say whether any of it blocked.
    static func measure<T>(_ name: StaticString, detail: String = "", _ work: () async -> T) async -> T {
        guard isEnabled else { return await work() }
        let state = signposter.beginInterval(name)
        let start = ContinuousClock.now
        let result = await work()
        let took = start.duration(to: .now)
        signposter.endInterval(name, state)
        log("\(name)\(detail.isEmpty ? "" : " (\(detail))"): \(ms(took)) ms, done at +\(sinceOpen()) ms")
        return result
    }

    static func log(_ message: String) {
        guard isEnabled else { return }
        AppLogger.log("Progress \(message)", label: label, level: .notice)
    }

    private static func sinceOpen() -> Int {
        openedAt.map { ms($0.duration(to: .now)) } ?? -1
    }

    private static func ms(_ duration: Duration) -> Int {
        let (seconds, attoseconds) = duration.components
        return Int(seconds) * 1_000 + Int(attoseconds / 1_000_000_000_000_000)
    }
}
