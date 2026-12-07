import Foundation
import Observation
@preconcurrency import WatchConnectivity
@preconcurrency import WorkoutKit

// MARK: - WatchGlanceModel

/// What the watch app shows, and the one thing it does (B3).
///
/// The watch app has no store of its own. Everything it draws is the ``WatchContext`` the
/// iPhone last sent — the same ``WidgetSnapshot`` the Home Screen widgets render — so the
/// wrist and the Home Screen cannot disagree about what today's session is. The system
/// keeps the newest context across launches (`WCSession.receivedApplicationContext`), so
/// the watch has something to show even when the phone is out of reach.
@MainActor
@Observable
final class WatchGlanceModel {

    enum StartState: Equatable {
        case idle
        case opening
        /// The Workout app would not open the plan. Kept as a state rather than an alert:
        /// the card says so in place, beside the button that failed.
        case failed
    }

    /// `nil` until the phone has sent anything, or when what it sent does not decode.
    private(set) var context: WatchContext?
    private(set) var startState: StartState = .idle

    @ObservationIgnored private var receiver: WatchSessionReceiver?

    /// Activates the session and loads whatever context the system already holds.
    func activate() {
        // App Store screenshots: a watch simulator has no paired phone to send a context,
        // so `--seed-demo-data` (the iPhone app's demo flag) shows the widget gallery's
        // sample week instead. A user's launch never carries the flag.
        if WatchDemo.isEnabled {
            context = WatchContext(snapshot: .sample(), startableWorkout: Data())
            return
        }
        guard receiver == nil, WCSession.isSupported() else { return }
        // The iCloud copy last read, if any: it may be newer than what the phone last sent
        // over WatchConnectivity, which `apply` sorts out when that arrives.
        if let cached = WatchContextCloudCache.load() { apply(cached) }
        let receiver = WatchSessionReceiver { [weak self] context in
            Task { @MainActor in self?.apply(context) }
        }
        self.receiver = receiver
        let session = WCSession.default
        session.delegate = receiver
        session.activate()
    }

    /// Shows `context` if it was published after the one on screen. The same context can
    /// arrive by both routes, and either can be the stale one (``WatchContextRelay/newer(_:_:)``).
    private func apply(_ context: WatchContext) {
        guard WatchContextRelay.newer(self.context, context) == context, self.context != context else { return }
        self.context = context
        startState = .idle
    }

    @ObservationIgnored private var isFetchingFromCloud = false
    @ObservationIgnored private var lastCloudFetch: Date?

    /// How soon a second foreground may read iCloud again. Background refresh is not held
    /// back by it (`force`): watchOS already spaces those.
    static let cloudFetchInterval: TimeInterval = 60

    /// Reads the phone's iCloud copy of the context (``WatchContextRelay``) and shows it if
    /// it is newer than what WatchConnectivity brought. This is how a plan change reaches a
    /// Watch the phone is nowhere near. Called when the app comes to the front and from
    /// background refresh.
    func refreshFromCloud(force: Bool = false, now: Date = Date()) async {
        guard !WatchDemo.isEnabled, !isFetchingFromCloud else { return }
        if !force, let lastCloudFetch, now.timeIntervalSince(lastCloudFetch) < Self.cloudFetchInterval { return }
        isFetchingFromCloud = true
        lastCloudFetch = now
        defer { isFetchingFromCloud = false }
        guard let fetched = await WatchContextCloudReader().fetch() else { return }
        WatchContextCloudCache.save(fetched)
        apply(fetched)
    }

    /// Opens today's session in the Workout app, as the same structured workout the
    /// phone scheduled there.
    ///
    /// Stride hands the run to Apple's Workout app rather than recording it itself: that
    /// is the path plan workouts already take, and the run comes back into Stride through
    /// HealthKit and is linked to today's plan day like any other Watch run. Recording
    /// in Stride's own app (an `HKWorkoutSession` with live coaching) is the next slice.
    func startToday() async {
        guard let data = context?.startableWorkout, startState != .opening else { return }
        startState = .opening
        do {
            let plan = try WorkoutPlan(from: data)
            try await plan.openInWorkoutApp()
            startState = .idle
        } catch {
            startState = .failed
        }
    }
}

// MARK: - WatchDemo

/// Launch arguments for capturing App Store screenshots in a watch simulator, mirroring
/// the iPhone app's `DemoDataSeed`: `--seed-demo-data` loads the sample snapshot, and
/// `--demo-page <n>` opens on page `n` (0 today, 1 week, 2 race) so each page can be
/// captured without a swipe.
enum WatchDemo {
    static var isEnabled: Bool {
        ProcessInfo.processInfo.arguments.contains("--seed-demo-data")
    }

    static var initialPage: Int {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "--demo-page"),
              arguments.indices.contains(flag + 1),
              let page = Int(arguments[flag + 1]) else { return 0 }
        return page
    }

    /// `--demo-run`: opens on a run in progress (Watch runs, PR 6c), with ``sampleRunSession``
    /// on its first rep, for the App Store's Watch screenshots. Nothing is recorded.
    static var showsRun: Bool {
        ProcessInfo.processInfo.arguments.contains("--demo-run")
    }

    /// 2 km warm-up, 5 × 800 m at 4:00/km with 90 s jogs, 1.5 km cool-down.
    static var sampleRunSession: WatchRunSession {
        WatchRunSession(
            sessionID: UUID(),
            scheduledDate: Date(),
            title: String(localized: "Intervals"),
            targetDistanceMeters: 8_500,
            targetPaceLowerSecondsPerKm: 235,
            targetPaceUpperSecondsPerKm: 245,
            structure: WorkoutStructure(
                warmup: WorkoutSegment(distanceMeters: 2_000, label: String(localized: "Warm-up")),
                mainSets: [WorkoutSet(
                    repetitions: 5,
                    workSegment: WorkoutSegment(
                        distanceMeters: 800,
                        targetPaceSecondsPerKm: 240,
                        label: String(localized: "Rep")
                    ),
                    recoverySegment: WorkoutSegment(durationSeconds: 90, label: String(localized: "Jog")),
                    label: String(localized: "Reps")
                )],
                cooldown: WorkoutSegment(distanceMeters: 1_500, label: String(localized: "Cool-down")),
                totalEstimatedDistanceMeters: 8_500,
                totalEstimatedDurationSeconds: 2_700
            ),
            usesRunWalkCues: false,
            maxHeartRateBPM: 190,
            usesMetricUnits: true
        )
    }
}

// MARK: - WatchSessionReceiver

/// The `WCSession` delegate, kept apart from the model.
///
/// `WCSessionDelegate` callbacks arrive on a background queue with no isolation, and
/// satisfying the protocol from the main-actor model would mean making its surface
/// `nonisolated`. This decodes on the callback's queue and hands the model a `Sendable`
/// value — the same split `RunVoiceSessionDeactivator` makes in the iPhone app.
private final class WatchSessionReceiver: NSObject, WCSessionDelegate {

    private let deliver: @Sendable (WatchContext) -> Void

    init(deliver: @escaping @Sendable (WatchContext) -> Void) {
        self.deliver = deliver
    }

    /// The last context the phone sent before this launch is already on the watch; this is
    /// the first moment it can be read.
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        guard activationState == .activated,
              let context = WatchContext(applicationContext: session.receivedApplicationContext)
        else { return }
        deliver(context)
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveApplicationContext applicationContext: [String: Any]
    ) {
        guard let context = WatchContext(applicationContext: applicationContext) else { return }
        deliver(context)
    }
}
