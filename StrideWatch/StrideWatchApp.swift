import os
import SwiftUI
import WatchKit

// MARK: - StrideWatchApp

/// Stride on Apple Watch (B3): today's session with a Start button, the week's goal and
/// streak, and the race countdown — everything the phone last sent. See
/// ``WatchGlanceModel`` for where it comes from and ``WatchContext`` for what it is.
@main
struct StrideWatchApp: App {
    @WKApplicationDelegateAdaptor private var appDelegate: WatchAppDelegate
    @Environment(\.scenePhase) private var scenePhase

    private var recorder: WatchRunRecorder { appDelegate.recorder }
    private var model: WatchGlanceModel { appDelegate.model }

    var body: some Scene {
        WindowGroup {
            Group {
                // A run in progress (or its summary) replaces the home pages entirely, the
                // way Apple's Workout app does: nothing else on the wrist matters mid-run.
                if recorder.state == .idle {
                    WatchHomeView()
                } else {
                    WatchRunView()
                }
            }
                .environment(model)
                .environment(recorder)
                .tint(Color.strideBrand)
                .task {
                    model.activate()
                    if WatchDemo.isEnabled, WatchDemo.showsRun { recorder.showDemoRun() }
                }
                // Runs finished with no network go to iCloud the next time the app is
                // in front with one (``WatchRunRelayUploader``), and a plan the phone
                // changed while out of reach comes back from it (``WatchContextRelay``).
                .onChange(of: scenePhase, initial: true) { _, phase in
                    guard phase == .active else { return }
                    Task {
                        await WatchRunRelayUploader.shared.uploadPending()
                        await model.refreshFromCloud()
                        WatchBackgroundRefresh.scheduleNext()
                    }
                }
        }
    }
}

// MARK: - WatchAppDelegate

/// Owns the run recorder, because the system relaunches the app after a crash or a
/// restart mid-run and asks its delegate to recover the workout (Watch runs, PR 6), and
/// the glance model, because a background refresh wakes the app with no scene to hold it.
@MainActor
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    let recorder = WatchRunRecorder()
    let model = WatchGlanceModel()

    func handleActiveWorkoutRecovery() {
        Task { await recorder.recover() }
    }

    /// The periodic refresh (``WatchBackgroundRefresh``): sends runs still waiting to reach
    /// iCloud, and reads the phone's latest plan from it, so the next session is right when
    /// the runner raises their wrist even if the phone has been out of reach all day.
    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            if task is WKApplicationRefreshBackgroundTask {
                Task {
                    await WatchRunRelayUploader.shared.uploadPending()
                    await model.refreshFromCloud(force: true)
                    WatchBackgroundRefresh.scheduleNext()
                    task.setTaskCompletedWithSnapshot(false)
                }
            } else {
                task.setTaskCompletedWithSnapshot(false)
            }
        }
    }
}

// MARK: - WatchBackgroundRefresh

/// The background refresh the app asks for: soon while runs are waiting to reach iCloud,
/// hourly otherwise to pick up plan changes from it. watchOS decides the real time within
/// its budget. One place picks the interval so the run retry and the plan refresh cannot
/// push each other's request out.
@MainActor
enum WatchBackgroundRefresh {

    private nonisolated static let log = Logger(
        subsystem: "com.running.stride.watchkitapp",
        category: "BackgroundRefresh"
    )

    static let planInterval: TimeInterval = 60 * 60

    static func scheduleNext(now: Date = Date()) {
        guard !WatchDemo.isEnabled else { return }
        let interval = WatchRunRelayUploader.shared.hasPending
            ? WatchRunRelayUploader.retryInterval
            : planInterval
        // `@Sendable` and touching nothing on the main actor: watchOS calls it on its own
        // queue, and a closure that inherited this type's isolation would trap (#358).
        WKApplication.shared().scheduleBackgroundRefresh(
            withPreferredDate: now.addingTimeInterval(interval),
            userInfo: nil
        ) { @Sendable error in
            if let error {
                let message = error.localizedDescription
                Self.log.error("Could not schedule a background refresh: \(message, privacy: .public)")
            }
        }
    }
}
