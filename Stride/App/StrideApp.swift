import SwiftUI
import SwiftData
import CoreLocation
import UserNotifications
import HealthKit

@main
struct StrideApp: App {

    @UIApplicationDelegateAdaptor(StrideAppDelegate.self) private var appDelegate
    @State private var container: AppContainer
    @State private var appSettings: AppSettings
    @State private var authService: AuthService

    init() {
        // Must run before anything below: AppContainer and AppSettings both read
        // UserDefaults / iCloud KVS during their own initialization, so clearing
        // UI-test state from a later hook would be too late to matter.
        UITestingSupport.prepareIfNeeded()

        // Before the ModelContainer below, and it unloads its own store first: Apple's
        // guidance is to avoid two frameworks mirroring the same store at once. No-op
        // without --init-cloudkit-schema, and compiled out of release builds entirely.
        #if DEBUG
        CloudKitSchemaInitializer.runIfRequested()
        #endif

        // `isHostingUnitTests` as well as `isEnabled`: a unit-test run launches this app
        // as its host, and the real on-disk/CloudKit store it used to open outlived every
        // individual test in the same coordinator.
        let appContainer = AppContainer(
            inMemory: UITestingSupport.isEnabled || UITestingSupport.isHostingUnitTests
        )
        // Before the first view reads the store, so a seeded screen never renders its
        // empty state first and animates the data in. No-op without --seed-demo-data.
        DemoDataSeed.populateIfNeeded(appContainer.modelContainer)
        // HealthKit background delivery relaunches the app *without connecting a scene*,
        // so the `.task` below never runs on that launch and the observer query it
        // registers is never set up. HealthKit then has nothing to hand the update to,
        // the run is not imported, its "Run Synced" banner never fires, and after a few
        // unanswered wakes HealthKit backs off. Apple's rule is to register observer
        // queries at launch; `init` is the SwiftUI equivalent. `startObserving` is
        // idempotent, so the `.task` call still covers a launch HealthKit refused here.
        if !UITestingSupport.isEnabled, !UITestingSupport.isHostingUnitTests {
            Task { @MainActor in
                await appContainer.workoutSyncService.startObserving()
            }
        }
        _container = State(initialValue: appContainer)
        let settings = AppSettings()
        // The coach page only draws with AI Coach on, and a UI-test launch starts with
        // every preference wiped. No-op without --seed-coach-read.
        if DemoDataSeed.seedsCoachRead {
            settings.aiInsightsEnabled = true
        }
        appContainer.runSpokenCues.appSettings = settings
        _appSettings = State(initialValue: settings)
        _authService = State(initialValue: AuthService())
        AppChrome.apply()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(container)
                .environment(appSettings)
                .environment(authService)
                .modelContainer(container.modelContainer)
                .task {
                    PulseIntegrationService.activateIfNeeded()
                    // Also skipped when hosting unit tests: the HealthKit observer and
                    // the startup sync were running underneath every unit-test run,
                    // mutating the store the tests were asserting on.
                    guard !UITestingSupport.isEnabled,
                          !UITestingSupport.isHostingUnitTests else { return }
                    // An app killed mid-run leaves its Live Activity on the Lock Screen
                    // with nothing behind it to update or end (U5b). The run went with the
                    // process, so the card comes down here rather than going stale.
                    container.runActivityController.endActivitiesFromPreviousLaunches()
                    // The run itself is saved from its last checkpoint and shown for
                    // review (P1.2). Before the review check below, so the recovered run
                    // is the one the sheet opens on.
                    container.recoverInterruptedRun()
                    // A workout session the crashed launch left running would hold the app
                    // awake with nothing recording; the run itself was just saved (P2.1).
                    if !container.workoutTrackerService.isRecording {
                        container.indoorRunSession.endLeftoverSession()
                    }
                    await container.workoutSyncService.startObserving()
                    await authService.checkCredentialState()
                    container.checkForPendingReviewWorkout()
                    // Index recent runs so Siri / Spotlight / Apple Intelligence can find
                    // and reference them by natural language.
                    await RunSpotlightIndexer.indexRecentRuns(
                        in: container.modelContainer,
                        unit: appSettings.unitPreference
                    )
                }
                .modifier(PendingReviewSheet(
                    container: container,
                    appSettings: appSettings,
                    authService: authService
                ))
                .onChange(of: container.pendingReviewWorkout) { _, newValue in
                    if newValue == nil {
                        UserDefaults.standard.removeObject(
                            forKey: NotificationService.pendingReviewWorkoutIDKey
                        )
                    }
                }
                .onOpenURL { url in
                    handleDeepLink(url)
                }
        }
        // The daily refresh that keeps the evening nudges, the Sunday recap and the heat
        // advisory current on a day the app is never opened. Declared on the scene so
        // SwiftUI registers the handler at launch, background launches included.
        .backgroundTask(.appRefresh(NotificationRefreshService.backgroundRefreshIdentifier)) { [container] in
            await container.runBackgroundRefresh()
        }
    }

    /// Handles `stride://` links: the run's Live Activity (U5b/U7) and the Home Screen /
    /// Lock Screen widgets (B1), each of which should land on the surface it was showing
    /// rather than merely foregrounding the app onto whatever was open last.
    ///
    /// Also a friend's race invite, in either spelling: the shared
    /// `https://runwithstride.app/race?…` link (a universal link, once the site
    /// serves the app-site association) and the web page's `stride://race?…` button.
    private func handleDeepLink(_ url: URL) {
        if let invite = RaceInvite(url: url) {
            container.appNavigation.openRaceInvite(invite)
            return
        }
        guard url.scheme == RunActivityDeepLink.scheme, let host = url.host else { return }

        switch host {
        case RunActivityDeepLink.activeRunHost:
            // Guarded on a run actually recording, because a Live Activity can be tapped
            // in the moment between the run finishing and the card being dismissed — and
            // reopening the HUD onto a finished tracker would show a run that has already
            // been saved.
            guard container.workoutTrackerService.isRecording else { return }
            container.activeRunPresentation.reopen()
        case StrideWidgetDeepLink.planHost:
            container.appNavigation.select(.plan)
        case StrideWidgetDeepLink.progressHost:
            container.appNavigation.select(.progress)
        case StrideWidgetDeepLink.homeHost:
            container.appNavigation.select(.home)
        default:
            break
        }
    }
}

private struct PendingReviewSheet: ViewModifier {
    // `AppContainer` is `@Observable`, so reading `pendingReviewWorkout` in `body`
    // is what subscribes this modifier to it — no property wrapper needed (D4).
    let container: AppContainer
    let appSettings: AppSettings
    let authService: AuthService

    func body(content: Content) -> some View {
        content.sheet(isPresented: isPresented) {
            if let workout = container.pendingReviewWorkout {
                NavigationStack {
                    RunSummaryView(workout: workout, showsCloseButton: true)
                }
                .strideSheet()
                .environment(container)
                .environment(appSettings)
                .environment(authService)
                .modelContainer(container.modelContainer)
            }
        }
    }

    private var isPresented: Binding<Bool> {
        Binding(
            get: { container.pendingReviewWorkout != nil },
            set: { isPresented in
                if !isPresented {
                    container.pendingReviewWorkout = nil
                }
            }
        )
    }
}

@MainActor
final class StrideAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        NotificationService.shared.installAsDelegate()
        return true
    }

    /// Names ``StrideSceneDelegate`` for every scene, so an accepted training-group link
    /// (an iCloud share) reaches the app. SwiftUI keeps the window and content.
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = StrideSceneDelegate.self
        return configuration
    }
}

// MARK: - Root view

/// Switches between onboarding and the main tab bar.
/// Navigation is driven solely by whether a UserProfile exists in the store.
/// When CloudKit delivers a restored profile, `profiles.isEmpty` flips to false
/// and the app transitions to MainTabView automatically — no button tap required.
/// `welcomeBackPending` is still used by OnboardingView to choose between the
/// "Welcome Back / Checking iCloud" screen and the standard new-user flow.
struct ContentView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppContainer.self) private var container
    @Environment(AuthService.self) private var authService
    @Environment(AppSettings.self) private var appSettings

    // Sorted newest-first to bias the UI toward the most recently updated profile
    // while launch-time dedup resolves any duplicates delivered by CloudKit.
    @Query(sort: \UserProfile.updatedAt, order: .reverse)
    private var profiles: [UserProfile]

    // Sorted newest-first so dedup keeps the most current active plan.
    @Query(
        filter: #Predicate<TrainingPlan> { $0.isActive },
        sort: \TrainingPlan.createdAt, order: .reverse
    )
    private var activePlans: [TrainingPlan]

    /// Whether this launch is a reinstall/restore, and whether the restored plan has
    /// arrived yet. Was a single `needsWorkoutKitSync` Bool, cleared when the plan
    /// arrived — which also told the permission prompt below "not a restore" whenever
    /// CloudKit delivered the plan before the profile, so that prompt never ran.
    @State private var restoreFlow: RestoreFlow = .notRestoring

    private enum RestoreFlow {
        /// An ordinary launch.
        case notRestoring
        /// Signed in with no local data: waiting for CloudKit to deliver the plan so its
        /// WorkoutKit workouts, wiped by the reinstall, can be registered again.
        case awaitingPlan
        /// The restored plan arrived and its WorkoutKit workouts were re-registered.
        case planRestored
    }
    /// The post-restore permission prompt runs once per launch: not yet, in flight (so a
    /// second trigger stands down), then done. Was two Bools whose fourth combination
    /// meant nothing.
    @State private var restorePermissionCheck: RestorePermissionCheck = .notStarted

    private enum RestorePermissionCheck {
        case notStarted, running, done
    }

    /// Store-recovery notice taken from the container once and cleared there, so the
    /// alert is driven by local state and can't reappear if the root is rebuilt.
    ///
    /// It lives here rather than on `MainTabView` because the case it exists for —
    /// a store that could not be migrated and was recreated empty — leaves no
    /// `UserProfile`, so the app shows `OnboardingView` and `MainTabView` is never
    /// mounted. Presented at the root, it reaches the user in both branches (N5).
    @State private var recoveryNotice: AppContainer.StoreRecoveryNotice?

    /// Whether onboarding was on screen during this launch: a fresh install (or a restore
    /// through welcome-back), for which there is nothing "new" to show (`WhatsNewPolicy`).
    @State private var onboardedThisLaunch = false
    /// The What's New check runs once per launch, when the tabs first come up.
    @State private var whatsNewChecked = false

    @Environment(\.scenePhase) private var scenePhase

    private let restoreLocationManager = CLLocationManager()

    var body: some View {
        Group {
            if profiles.isEmpty {
                OnboardingView()
                    .onAppear { onboardedThisLaunch = true }
            } else {
                MainTabView()
            }
        }
        .task(id: profiles.isEmpty) {
            guard !profiles.isEmpty else { return }
            await checkWhatsNew()
        }
        .task {
            guard let notice = container.storeRecoveryNotice else { return }
            container.storeRecoveryNotice = nil
            recoveryNotice = notice
        }
        // `alert(_:item:)` (iOS 27) drives presentation straight off the optional, so
        // the hand-rolled `Binding(get:set:)` bridge and the separate `presenting:`
        // argument both go away — and the action no longer has to nil the state by
        // hand, since dismissing is what clears the binding.
        .alert(
            recoveryNotice?.title ?? "",
            item: $recoveryNotice
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { notice in
            Text(notice.message)
        }
        // Keyed on the profile so it re-runs after a restore delivers one, and so it does
        // not fire on every root rebuild. One Health read per launch — the coach's
        // fuelling amounts are per kilogram, and this is where that kilogram comes from.
        .task(id: profiles.first?.id) {
            guard let profile = profiles.first else { return }
            await BodyMassSync.refresh(
                profile: profile,
                repository: container.healthKitRepository,
                context: context
            )
        }
        .task(id: activePlans.first?.id) {
            deduplicate()
            await reconcileActivePlanIntegrations()
            // A new plan replaces every widget's "next workout" and its race countdown
            // at once, so it is worth a refresh of its own rather than waiting for the
            // app to be backgrounded (B1).
            WidgetRefreshService.refresh(context: context, appSettings: appSettings)
        }
        .onChange(of: profiles.count) { _, _ in deduplicate() }
        .onChange(of: activePlans.count) { oldCount, newCount in
            deduplicate()
            // CloudKit delivered the restored plan while in a reinstall flow — re-register
            // WorkoutKit scheduled workouts, which were wiped by the reinstall.
            if oldCount == 0, newCount > 0, restoreFlow == .awaitingPlan, let plan = activePlans.first {
                restoreFlow = .planRestored
                Task {
                    try? await container.healthKitRepository.syncWorkoutPlans(
                        for: plan,
                        unitPreference: appSettings.unitPreference
                    )
                    if appSettings.morningReminderEnabled {
                        await container.notificationService.scheduleMorningReminders(for: plan)
                    }
                }
            }

            if newCount > 0 {
                Task { await requestMissingPermissionsAfterRestoreIfNeeded() }
            }
        }
        // When the user already has a saved Apple ID but no local SwiftData records yet
        // (e.g. fresh install, reinstall), skip regular onboarding and go straight to the
        // CloudKit-restore screen so they don't accidentally create a duplicate profile.
        .task {
            if authService.isSignedIn && profiles.isEmpty {
                authService.welcomeBackPending = true
                restoreFlow = .awaitingPlan
            }
        }
        .onChange(of: authService.isSignedIn) { _, isSignedIn in
            if isSignedIn && profiles.isEmpty {
                authService.welcomeBackPending = true
                restoreFlow = .awaitingPlan
            }
        }
        .onChange(of: profiles.count) { _, newCount in
            if newCount > 0 {
                Task { await requestMissingPermissionsAfterRestoreIfNeeded() }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active,
                  appSettings.morningReminderEnabled,
                  let plan = activePlans.first else { return }
            Task {
                await container.notificationService.scheduleMorningReminders(for: plan)
            }
        }
        // The forecast for tomorrow moves during today, and the app has no background
        // wake of its own to catch it — so every foreground is an opportunity to re-read
        // it and re-arm the evening banner. Cheap by construction: the service returns
        // without touching WeatherKit unless there is an eligible session tomorrow and
        // the stored forecast has aged out (`HeatAdvisory.forecastLifetime`).
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await refreshHeatAdvisory() }
        }
        // The nudges are decided against "what has happened so far today", so like the
        // advisory above they are recomputed rather than armed once and left: a run
        // logged at lunchtime has to take the evening's streak prod back down again (A9).
        //
        // `.background` matters as much as `.active` here, and for a reason the advisory
        // does not have: a run finished *in Stride* is saved while the app is open, so
        // leaving the app is the first moment after it that this can run. Without it, a
        // runner who goes out at 17:00 and doesn't reopen the app gets an 18:00 banner
        // telling them they haven't run. Cheap either way — a bounded fetch and pure
        // arithmetic, no network.
        //
        // Leaving the app is also the moment to ask for tomorrow's background refresh,
        // which re-arms all of the above on a day the runner never opens the app.
        // Re-submitting replaces the pending request, so this cannot pile them up. Kept
        // in this modifier rather than its own: one more link in this chain was enough to
        // time out the Release type-checker.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active || phase == .background else { return }
            Task { await refreshTrainingNudges() }
            if phase == .background {
                scheduleBackgroundRefresh()
            }
        }
        // The widgets' catch-all (B1). `.background` is the one that matters — it is the
        // last chance to publish whatever the runner just did before they go and look at
        // the Home Screen — and `.active` covers a snapshot that went stale while the app
        // was away, most often because the date rolled over. Neither costs a WidgetKit
        // reload unless the snapshot actually moved; see `WidgetRefreshService`.
        //
        // The runner's week in their training groups rides along (no modifier of its own,
        // for the type-checker's sake): the same moments are when a friend would want it
        // current. It throttles itself, and costs nothing for a runner with no groups.
        //
        // So do runs the Watch sent through iCloud while the phone was away from it
        // (`WatchRunRelay`): opening the app is when a runner who left the phone at home
        // looks for the run. Throttled in the sync service.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active || phase == .background else { return }
            WidgetRefreshService.refresh(context: context, appSettings: appSettings)
            Task { await FriendsWeekPublisher.publishIfDue(context: context, groups: container.trainingGroups) }
            if phase == .active {
                Task { await container.workoutSyncService.importWatchRelays(source: "foreground") }
            }
        }
    }

    /// Removes duplicate profiles and active plans, and applies the one-time
    /// legacy-field migration that recovers enum values corrupted by the
    /// field-rename commit running without @Attribute(originalName:).
    /// Opens the What's New sheet once after an update (`WhatsNewPolicy`).
    ///
    /// Waits a moment first, so a run recovered or waiting for review at launch gets its
    /// sheet; if anything else is already open over the tabs, it stands down without
    /// marking the release seen, and the sheet waits for the next launch instead of
    /// stacking on top.
    private func checkWhatsNew() async {
        guard !whatsNewChecked else { return }
        whatsNewChecked = true
        let store = WhatsNewStore()

        if UITestingSupport.isEnabled {
            // UI tests start from wiped preferences, so the sheet would cover every test.
            // `--show-whats-new` opens it on purpose (`StrideUITests`, the screenshots).
            guard ProcessInfo.processInfo.arguments.contains("--show-whats-new") else { return }
            container.appNavigation.whatsNewRelease =
                ReleaseNotes.release(forMarketingVersion: WhatsNewStore.currentMarketingVersion)
                ?? ReleaseNotes.all.first
            return
        }

        try? await Task.sleep(for: .seconds(1.5))
        guard !Task.isCancelled else { return }
        let navigation = container.appNavigation
        let somethingOpen = container.pendingReviewWorkout != nil
            || container.activeRunPresentation.isPresented
            || navigation.isSettingsPresented
            || navigation.pendingRaceInvite != nil
        let decision = WhatsNewPolicy.decide(
            marketingVersion: WhatsNewStore.currentMarketingVersion,
            lastSeen: store.lastSeen,
            onboardedThisLaunch: onboardedThisLaunch
        )
        if case .show = decision, somethingOpen { return }
        navigation.whatsNewRelease = store.apply(decision)
    }

    private func deduplicate() {
        ProfileRestoreDeduplicator.applyLegacyFields(profiles, in: context)
        ProfileRestoreDeduplicator.applyLegacyFieldsToRelated(in: context)
        ProfileRestoreDeduplicator.repairRelationships(in: context)
        try? ProfileRestoreDeduplicator.deduplicate(profiles, in: context)
        // `activePlans` is sorted newest-first, so index 0 is the plan to keep.
        ProfileRestoreDeduplicator.retireDuplicateActivePlans(activePlans, in: context)
    }

    @MainActor
    private func reconcileActivePlanIntegrations() async {
        guard !UITestingSupport.isEnabled,
              !UITestingSupport.isHostingUnitTests,
              let plan = activePlans.first else { return }

        if appSettings.morningReminderEnabled {
            await container.notificationService.scheduleMorningReminders(for: plan)
        } else {
            await container.notificationService.cancelAllMorningReminders()
        }

        // A new plan replaces tomorrow's session outright, so an advisory built against
        // the old one is about a workout that no longer exists.
        await refreshHeatAdvisory()
        // Same for the missed-workout push: a plan that was four sessions behind a moment
        // ago is not the plan the runner is following now (A9).
        await refreshTrainingNudges()

        do {
            try await container.healthKitRepository.syncWorkoutPlans(
                for: plan,
                unitPreference: appSettings.unitPreference
            )
            context.saveOrLog("the WorkoutKit plan ids")
            AppLogger.log("Active plan synced to WorkoutKit.", label: "WorkoutKit", level: .info)
        } catch {
            AppLogger.log(
                "Active plan WorkoutKit sync failed: \(error.localizedDescription)",
                label: "WorkoutKit",
                level: .error
            )
        }
    }

    /// Re-reads tomorrow's forecast and re-arms the evening heat banner. The work is
    /// `NotificationRefreshService`'s, shared with the background refresh.
    @MainActor
    private func refreshHeatAdvisory() async {
        guard !UITestingSupport.isEnabled, !UITestingSupport.isHostingUnitTests else { return }
        await container.notificationRefreshService.refreshHeatAdvisory(
            plan: activePlans.first,
            preferences: appSettings.notificationPreferences
        )
    }

    /// Recomputes tonight's nudge, tomorrow's streak nudge and the Sunday recap (A9). The
    /// work is `NotificationRefreshService`'s, shared with the HealthKit import and the
    /// background refresh.
    @MainActor
    private func refreshTrainingNudges() async {
        guard !UITestingSupport.isEnabled, !UITestingSupport.isHostingUnitTests else { return }
        await container.notificationRefreshService.refreshTrainingNudges(
            plan: activePlans.first,
            preferences: appSettings.notificationPreferences
        )
    }

    private func scheduleBackgroundRefresh() {
        guard !UITestingSupport.isEnabled, !UITestingSupport.isHostingUnitTests else { return }
        NotificationRefreshService.scheduleBackgroundRefresh()
    }

    private func requestMissingPermissionsAfterRestoreIfNeeded() async {
        guard restoreFlow != .notRestoring, !profiles.isEmpty else { return }
        guard restorePermissionCheck == .notStarted else { return }

        restorePermissionCheck = .running
        defer { restorePermissionCheck = .done }

        let locationStatus = restoreLocationManager.authorizationStatus
        if locationStatus != .authorizedAlways, locationStatus != .authorizedWhenInUse {
            restoreLocationManager.requestWhenInUseAuthorization()
            try? await Task.sleep(nanoseconds: 1_600_000_000)
        }

        if HKHealthStore.isHealthDataAvailable() {
            // HealthKit deliberately does not expose *read* authorization status, so
            // `authorizationStatus(for:)` reports only share/write permission and misfires
            // in both directions when used to gate imports (M17). `requestAuthorization()`
            // is idempotent — it never re-prompts once the user has decided — and
            // `startObserving()` guards against duplicate observer registration, so we
            // simply ensure both have run rather than branching on an unreliable signal.
            try? await container.healthKitRepository.requestAuthorization()
            await container.workoutSyncService.startObserving()
        }

        let notificationSettings = await UNUserNotificationCenter.current().notificationSettings()
        let hasNotificationAuth = notificationSettings.authorizationStatus == .authorized ||
            notificationSettings.authorizationStatus == .provisional
        if !hasNotificationAuth {
            try? await NotificationService.shared.requestAuthorization()
        }
        if appSettings.morningReminderEnabled, let plan = activePlans.first {
            await container.notificationService.scheduleMorningReminders(for: plan)
        }
    }
}

enum ProfileRestoreDeduplicator {
    static func preferredProfile(from profiles: [UserProfile]) -> UserProfile? {
        profiles.max(by: isLessPreferred)
    }

    /// Copies old CloudKit field values from `*Legacy` shadow properties into the
    /// current `*Raw` fields whenever the current field still holds its default value.
    /// Nils out the legacy property afterwards so the migration is self-clearing.
    @MainActor
    static func applyLegacyFields(_ profiles: [UserProfile], in context: ModelContext) {
        var dirty = false
        for profile in profiles {
            if profile.genderRaw == Gender.preferNotToShare.rawValue,
               let legacy = profile.genderLegacy,
               legacy != Gender.preferNotToShare.rawValue {
                profile.genderRaw = legacy
                dirty = true
            }
            profile.genderLegacy = nil

            if profile.goalRaceRaw == RaceType.fiveK.rawValue,
               let legacy = profile.goalRaceLegacy,
               legacy != RaceType.fiveK.rawValue {
                profile.goalRaceRaw = legacy
                dirty = true
            }
            profile.goalRaceLegacy = nil

            if profile.fitnessLevelRaw == FitnessLevel.beginner.rawValue,
               let legacy = profile.fitnessLevelLegacy,
               legacy != FitnessLevel.beginner.rawValue {
                profile.fitnessLevelRaw = legacy
                dirty = true
            }
            profile.fitnessLevelLegacy = nil
        }
        if dirty { context.saveOrLog("the profile enum migration") }
    }

    /// Applies the same legacy-field recovery to RunWorkout, ScheduledWorkout,
    /// TrainingPlan, TrainingWeek, and SavedRoute.
    @MainActor
    static func applyLegacyFieldsToRelated(in context: ModelContext) {
        var dirty = false

        // Only the runs that still carry a legacy value, which after the first launch
        // with the migration is none. This ran at every launch over every run, reading
        // each one's route and samples with it, so a long imported history made every
        // launch slow.
        let legacyRuns = FetchDescriptor<RunWorkout>(
            predicate: #Predicate { $0.workoutTypeLegacy != nil || $0.workoutLocationLegacy != nil }
        )
        if let runs = try? context.fetch(RunWorkout.summary(legacyRuns)) {
            for run in runs {
                if run.workoutTypeRaw == WorkoutType.easy.rawValue,
                   let legacy = run.workoutTypeLegacy,
                   legacy != WorkoutType.easy.rawValue {
                    run.workoutTypeRaw = legacy
                    dirty = true
                }
                run.workoutTypeLegacy = nil

                if run.workoutLocationRaw == WorkoutLocation.outdoor.rawValue,
                   let legacy = run.workoutLocationLegacy,
                   legacy != WorkoutLocation.outdoor.rawValue {
                    run.workoutLocationRaw = legacy
                    dirty = true
                }
                run.workoutLocationLegacy = nil
                // Clearing the legacy value is itself the change to keep, or the run
                // would be fetched again next launch.
                dirty = true
            }
        }

        if let scheduled = try? context.fetch(FetchDescriptor<ScheduledWorkout>()) {
            for workout in scheduled {
                if workout.workoutTypeRaw == WorkoutType.easy.rawValue,
                   let legacy = workout.workoutTypeLegacy,
                   legacy != WorkoutType.easy.rawValue {
                    workout.workoutTypeRaw = legacy
                    dirty = true
                }
                workout.workoutTypeLegacy = nil

                if workout.workoutLocationRaw == WorkoutLocation.outdoor.rawValue,
                   let legacy = workout.workoutLocationLegacy,
                   legacy != WorkoutLocation.outdoor.rawValue {
                    workout.workoutLocationRaw = legacy
                    dirty = true
                }
                workout.workoutLocationLegacy = nil
            }
        }

        if let plans = try? context.fetch(FetchDescriptor<TrainingPlan>()) {
            for plan in plans {
                if plan.targetRaceRaw == RaceType.fiveK.rawValue,
                   let legacy = plan.targetRaceLegacy,
                   legacy != RaceType.fiveK.rawValue {
                    plan.targetRaceRaw = legacy
                    dirty = true
                }
                plan.targetRaceLegacy = nil
            }
        }

        if let weeks = try? context.fetch(FetchDescriptor<TrainingWeek>()) {
            for week in weeks {
                if week.phaseRaw == TrainingPhase.base.rawValue,
                   let legacy = week.phaseLegacy,
                   legacy != TrainingPhase.base.rawValue {
                    week.phaseRaw = legacy
                    dirty = true
                }
                week.phaseLegacy = nil
            }
        }

        if let routes = try? context.fetch(FetchDescriptor<SavedRoute>()) {
            for route in routes {
                if route.routeTypeRaw == RouteType.loop.rawValue,
                   let legacy = route.routeTypeLegacy,
                   legacy != RouteType.loop.rawValue {
                    route.routeTypeRaw = legacy
                    dirty = true
                }
                route.routeTypeLegacy = nil
            }
        }

        if dirty { context.saveOrLog("the route enum migration") }
    }

    /// Re-stitches RunWorkout ↔ ScheduledWorkout relationships using the primitive ID backup
    /// fields after a CloudKit restore. CloudKit delivers records asynchronously and may
    /// resolve relationship references only after both sides have arrived; the stored UUIDs
    /// let us repair any gaps without waiting for a second sync cycle.
    @MainActor
    static func repairRelationships(in context: ModelContext) {
        // Runs whose link is missing, and the runs the plan's unlinked sessions name: not
        // every run ever stored. This runs at every launch, and a fetch of every run read
        // each one's route and samples along with it.
        let unlinkedRuns = FetchDescriptor<RunWorkout>(
            predicate: #Predicate { $0.linkedScheduledWorkoutID != nil && $0.scheduledWorkout == nil }
        )
        guard let runs = try? context.fetch(RunWorkout.summary(unlinkedRuns)),
              let scheduled = try? context.fetch(FetchDescriptor<ScheduledWorkout>()) else { return }

        let scheduledByID = Dictionary(scheduled.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let wantedRunIDs = Array(Set(scheduled.filter { $0.completedWorkout == nil }.compactMap(\.linkedRunWorkoutID)))
        let namedRuns = wantedRunIDs.isEmpty ? [] : ((try? context.fetch(RunWorkout.summary(FetchDescriptor<RunWorkout>(
            predicate: #Predicate { wantedRunIDs.contains($0.id) }
        )))) ?? [])
        let runsByID = Dictionary(namedRuns.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var dirty = false

        for run in runs where run.scheduledWorkout == nil {
            guard let linkedID = run.linkedScheduledWorkoutID,
                  let match = scheduledByID[linkedID] else { continue }
            run.scheduledWorkout = match
            if match.completedWorkout == nil {
                match.completedWorkout = run
                match.isCompleted = true
            }
            dirty = true
        }

        for sw in scheduled where sw.completedWorkout == nil {
            guard let linkedID = sw.linkedRunWorkoutID,
                  let match = runsByID[linkedID] else { continue }
            sw.completedWorkout = match
            sw.isCompleted = true
            if match.scheduledWorkout == nil {
                match.scheduledWorkout = sw
            }
            dirty = true
        }

        if dirty { context.saveOrLog("restored run-to-plan links") }
    }

    /// Restores the single-active-plan invariant by **deactivating** every plan after
    /// the first, which the caller supplies newest-first.
    ///
    /// These duplicates are not corrupt data: two active plans is what a CloudKit
    /// multi-device race produces, when a plan created on one device arrives while
    /// another device's plan is still active. Deleting the loser — as this did — threw
    /// away a real training block, its weeks, and every completed workout in them,
    /// on a path that runs at every launch (N2). Deactivating keeps the block in
    /// Plan History and is just as effective at making `fetchActivePlan` deterministic.
    ///
    /// - Returns: how many plans were retired.
    @MainActor
    @discardableResult
    static func retireDuplicateActivePlans(
        _ activePlansNewestFirst: [TrainingPlan],
        in context: ModelContext
    ) -> Int {
        guard activePlansNewestFirst.count > 1 else { return 0 }
        let toRetire = activePlansNewestFirst.dropFirst().filter(\.isActive)
        guard !toRetire.isEmpty else { return 0 }
        toRetire.forEach { $0.isActive = false }
        context.saveOrLog("retired duplicate active plans")
        return toRetire.count
    }

    @MainActor
    static func deduplicate(_ profiles: [UserProfile], in context: ModelContext) throws {
        guard profiles.count > 1, let winner = preferredProfile(from: profiles) else { return }

        for profile in profiles where profile.persistentModelID != winner.persistentModelID {
            mergeRestoreFields(from: profile, into: winner)
        }

        for profile in profiles where profile.persistentModelID != winner.persistentModelID {
            context.delete(profile)
        }

        try context.save()
    }

    private static func isLessPreferred(_ lhs: UserProfile, _ rhs: UserProfile) -> Bool {
        if lhs.updatedAt != rhs.updatedAt {
            return lhs.updatedAt < rhs.updatedAt
        }

        if lhs.createdAt != rhs.createdAt {
            return lhs.createdAt < rhs.createdAt
        }

        return lhs.id.uuidString < rhs.id.uuidString
    }

    /// During CloudKit restore, we can briefly end up with both:
    /// - a newly created local onboarding profile (often blank/default fields), and
    /// - a restored profile containing real personal preferences.
    ///
    /// Keep newest-profile semantics overall, but copy user-facing fields that
    /// are still blank/default on the winner before deleting the older profile.
    private static func mergeRestoreFields(from source: UserProfile, into target: UserProfile) {
        if target.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !source.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            target.name = source.name
        }

        if target.gender == .preferNotToShare,
           source.gender != .preferNotToShare {
            target.gender = source.gender
        }

        if !source.preferredRunDayIndices.isEmpty {
            target.preferredRunDayIndices = source.preferredRunDayIndices
            target.weeklyRunDays = source.weeklyRunDays
        }

        target.updatedAt = max(target.updatedAt, source.updatedAt)
    }
}
