import Foundation
import SwiftData

// MARK: - WorkoutSyncService

/// Observes HealthKit for new running workouts and automatically imports them
/// into SwiftData, firing a local notification for each newly synced run (or a
/// single summary notification for large recovery imports).
///
/// Lifecycle:
///   1. Created by `AppContainer` at launch.
///   2. `startObserving()` is called from `StrideApp.init`, so the observer query is
///      registered on a background launch too, and again (idempotently) from `.task`.
///   3. iOS then wakes the app (even in the background) whenever new running
///      workouts arrive in HealthKit, triggering an import + notification.
@MainActor
final class WorkoutSyncService {

    // MARK: Dependencies

    private let healthKitRepository: HealthKitRepositoryProtocol
    private let notificationService: NotificationService
    private let weatherService: WeatherService
    private let context: ModelContext
    /// Runs the Watch uploaded to iCloud for when the phone isn't nearby (``WatchRunRelay``).
    private let relaySource: any WatchRunRelaySource
    /// When iCloud was last asked for Watch runs, so foregrounds and HealthKit wakes in
    /// quick succession don't each make a round trip.
    private var lastRelayFetch: Date?
    static let minimumRelayFetchInterval: TimeInterval = 30
    private var isObserving = false
    /// Idle, or a pass running with at most one follow-up queued (M1). See `SyncPassQueue`.
    private var syncQueue: SyncPassQueue = .idle
    /// Route queries made this launch, by HealthKit id. A run is retried on later passes
    /// (its route may still be on its way from the Watch) up to
    /// ``maximumRouteBackfillAttempts`` times, then left to the run screen's own retry.
    private var routeBackfillAttempts: [String: Int] = [:]
    static let maximumRouteBackfillAttempts = 3

    /// Source label of a sync trigger that arrived while another sync was in
    /// flight. The in-flight pass replays it when it finishes instead of
    /// dropping the trigger (M1). Read-only so tests can observe queueing.
    var pendingSyncSource: String? { syncQueue.queuedSource }

    /// Called on MainActor after each batch of new workouts is imported and auto-linked.
    var onWorkoutsSynced: (([RunWorkout]) -> Void)?

    /// Called after any pass that imported at least one run, large batches included, so
    /// the notifications that depend on the runs (the streak nudge, the weekly recap) are
    /// re-armed even when the import happened in the background with no scene.
    var onRunsImported: (@MainActor () async -> Void)?

    // MARK: Init

    init(
        healthKitRepository: HealthKitRepositoryProtocol,
        notificationService: NotificationService,
        weatherService: WeatherService,
        context: ModelContext,
        relaySource: any WatchRunRelaySource = OfflineWatchRunRelaySource()
    ) {
        self.healthKitRepository = healthKitRepository
        self.notificationService = notificationService
        self.weatherService = weatherService
        self.context = context
        self.relaySource = relaySource
    }

    // MARK: Public API

    /// Enables HealthKit background delivery and registers the observer query.
    /// No-op if HealthKit is unavailable or the user denies authorization.
    /// Safe to call multiple times — HealthKit background delivery is idempotent.
    func startObserving() async {
        guard healthKitRepository.isAvailable else {
            AppLogger.log("HealthKit is unavailable; workout background sync not started.", label: "HealthKit", level: .warning)
            return
        }

        if !isObserving {
            // Claim the flag before the first suspension point: startObserving is
            // called concurrently (StrideApp.task, onboarding, the restore flow),
            // and a check-then-set separated by an await let two callers both see
            // "not observing" and register duplicate observer queries (M2).
            isObserving = true
            do {
                try await healthKitRepository.enableBackgroundDelivery()
            } catch {
                isObserving = false
                AppLogger.log(
                    "Failed to enable HealthKit background delivery: \(error.localizedDescription)",
                    label: "HealthKit",
                    level: .error
                )
                return
            }

            // The handler is called on a HealthKit background queue, so we hop to
            // MainActor before touching SwiftData or NotificationService. Keep
            // HealthKit's completion open until the async import finishes, otherwise
            // iOS can suspend the app before the notification is scheduled.
            healthKitRepository.registerObserverQuery { [weak self] completion in
                Task { @MainActor [weak self] in
                    guard let self else {
                        completion()
                        return
                    }
                    await self.handleNewWorkoutsDetected(source: "observer")
                    completion()
                }
            }
            AppLogger.log("HealthKit background workout observer registered.", label: "HealthKit", level: .info)
        }

        await handleNewWorkoutsDetected(source: "startup")
    }

    /// Runs one import pass on demand, for screens that want fresh data when they
    /// open (History) rather than waiting for the observer.
    ///
    /// This exists so those screens don't hand-roll their own importer: a second
    /// copy of this logic drifted from the canonical rules — it never linked
    /// imported runs to their scheduled day, so plan days stayed "missed" after a
    /// run the user had actually done, and it deduplicated strength sessions by
    /// calendar day, re-introducing the same-day merge M8 fixed (N4).
    ///
    /// - Parameter lookbackDays: how far back to look, as a positive number of days.
    ///   Defaults to the standard window; a fresh store always uses the 90-day
    ///   recovery window regardless of what is requested here.
    func syncNow(lookbackDays: Int? = nil, source: String = "manual") async {
        await handleNewWorkoutsDetected(source: source, lookbackDays: lookbackDays)
    }

    // MARK: Private

    private func handleNewWorkoutsDetected(source: String, lookbackDays: Int? = nil) async {
        // A trigger that lands mid-sync must not be dropped: the in-flight pass
        // snapshotted its existing-ID set before the workout that fired this
        // trigger existed, so it can miss it. Queue exactly one follow-up pass
        // and let the in-flight caller replay it (M1).
        let first = SyncPassQueue.Request(source: source, lookbackDays: lookbackDays)
        guard syncQueue.request(first) else {
            AppLogger.log(
                "Sync already in progress; queued follow-up \(source) sync.",
                label: "HealthKit",
                level: .debug
            )
            return
        }
        // The queue is now `.syncing`; `next()` hands back the follow-up owed, with the
        // widest window its triggers asked for, or returns to `.idle` when there is none.
        var current: SyncPassQueue.Request? = first
        while let request = current {
            await runSyncPass(source: request.source, lookbackDays: request.lookbackDays)
            current = syncQueue.next()
        }
    }

    private func runSyncPass(source: String, lookbackDays: Int? = nil) async {
        let existingIDs: Set<String>
        let hasHistory: Bool
        do {
            // Ids only (P3): every pass compares against every stored workout, and a full
            // fetch would read each one's route and samples to do it.
            let stored = try context.fetch(RunWorkout.identityDescriptor)
            let tombstoned = try context.fetch(FetchDescriptor<DeletedWorkout>())
            let storedIDs = Set(stored.compactMap(\.healthKitWorkoutID))
            let tombstonedIDs = Set(tombstoned.map(\.healthKitWorkoutID))
            hasHistory = !storedIDs.isEmpty || !tombstonedIDs.isEmpty
            // Runs that came from the Watch through iCloud are let through once more, so
            // their Health copy can fill them in (`fillInRelayedRuns`).
            var ledger = WatchRunRelayLedger.load()
            ledger.prune(now: Date(), keeping: storedIDs)
            ledger.save()
            existingIDs = storedIDs.union(tombstonedIDs)
                .subtracting(ledger.awaitingHealthCopy(stored: storedIDs, tombstoned: tombstonedIDs))
        } catch {
            AppLogger.log(
                "Failed to fetch existing workouts before HealthKit sync (\(source)): \(error.localizedDescription)",
                label: "HealthKit",
                level: .error
            )
            return
        }

        // On a fresh install or reinstall the local store is empty, so look back up to 90 days
        // to recover runs that may not have synced to CloudKit before the app was removed.
        // For normal syncs (store already has data) keep the window short for performance,
        // unless the caller asked for a wider one.
        let window = !hasHistory
            ? Self.freshInstallLookbackDays
            : max(Self.defaultLookbackDays, lookbackDays ?? 0)
        let cutoff = Calendar.current.date(byAdding: .day, value: -window, to: Date()) ?? Date()

        var newWorkouts: [RunWorkout]
        do {
            newWorkouts = try await fetchImportableWorkouts(
                from: cutoff,
                existingIDs: existingIDs,
                source: source
            )
            if newWorkouts.isEmpty, source == "observer" {
                AppLogger.log(
                    "Observer sync found no importable workouts; retrying after HealthKit settles.",
                    label: "HealthKit",
                    level: .debug
                )
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                newWorkouts = try await fetchImportableWorkouts(
                    from: cutoff,
                    existingIDs: existingIDs,
                    source: "\(source)-retry"
                )
            }
        } catch {
            AppLogger.log(
                "Failed to import HealthKit workouts (\(source)): \(error.localizedDescription)",
                label: "HealthKit",
                level: .error
            )
            return
        }

        newWorkouts = fillInRelayedRuns(newWorkouts, source: source)
        newWorkouts = relinkOwnExports(newWorkouts, source: source)

        if newWorkouts.isEmpty {
            AppLogger.log("No new HealthKit running workouts found during \(source) sync.", label: "HealthKit", level: .debug)
        } else {
            await insertImportedRuns(newWorkouts, source: source)
        }

        // After the HealthKit import, so a run whose Health copy is already here is skipped
        // rather than imported from iCloud first and filled in straight after.
        await importRelayedRuns(source: source, force: false)

        // Runs imported by this very pass are skipped: their route was just read, and a
        // Watch route that wasn't there a moment ago won't be now. The next pass gets them.
        await backfillLateRoutes(
            skipping: Set(newWorkouts.compactMap(\.healthKitWorkoutID)),
            source: source
        )

        await syncWalkingWorkouts(source: source, lookbackCutoff: cutoff, existingIDs: existingIDs)
        await syncCrossTrainingWorkouts(source: source, lookbackCutoff: cutoff, existingIDs: existingIDs)
        await syncStrengthWorkouts(source: source, lookbackCutoff: cutoff)
    }

    /// Inserts newly imported runs and does everything that follows an import: shoe, plan
    /// link, save, notifications, the review sheet and weather. Shared by the HealthKit
    /// pass and the Watch's iCloud relay. Returns whether the save succeeded.
    @discardableResult
    private func insertImportedRuns(_ newWorkouts: [RunWorkout], source: String) async -> Bool {
        var saved = true
        for workout in newWorkouts {
            context.insert(workout)
        }
        ShoeAssignment.assignDefaultShoe(to: newWorkouts, in: context)
        nameCustomWorkoutRuns(newWorkouts)
        linkToScheduledWorkouts(newWorkouts)
        do {
            try context.save()
        } catch {
            saved = false
            AppLogger.log(
                "Failed to save imported HealthKit workouts (\(source)): \(error.localizedDescription)",
                label: "HealthKit",
                level: .error
            )
        }

        // The evening streak nudge is otherwise only re-armed by the foreground
        // refresh, which needs a scene. A run recorded on the Watch or in another app
        // arrives here with the app in the background and no scene connected, and the
        // 18:00 banner would tell the runner they have not run today straight after
        // they did.
        if !newWorkouts.runsOnly.isEmpty {
            await onRunsImported?()
        }

        if Self.shouldBatchSyncNotifications(count: newWorkouts.count) {
            // A large import (fresh-install 90-day recovery) fired one banner per
            // recovered run — 50+ simultaneous notifications. Send one summary
            // instead, and skip the auto-review sheet: surfacing one arbitrary
            // weeks-old run for review makes no sense for a bulk recovery (M5).
            try? await notificationService.notifyRunBatchSynced(count: newWorkouts.count)
        } else {
            let unit = AppSettings.syncedUnitPreference()
            for workout in newWorkouts {
                try? await notificationService.notifyNewRunSynced(workout, unit: unit)
            }
            if let first = newWorkouts.first {
                UserDefaults.standard.set(
                    first.id.uuidString,
                    forKey: NotificationService.pendingReviewWorkoutIDKey
                )
            }
            onWorkoutsSynced?(newWorkouts)
        }

        // Weather comes last (P2.6). It is a WeatherKit round trip per run, and a
        // background wake has a short budget: with weather first, a slow fetch held
        // the "Run synced" banner back or lost it when the app was suspended. The
        // runs are already saved and the review sheet holds the live model, so the
        // weather shows up there when it lands; the review snapshot is rewritten
        // so a tap that restores from it gets the weather too.
        for workout in newWorkouts {
            if let coordinate = workout.routeCoordinates.first {
                await attachWeather(to: workout, coordinate: coordinate)
                notificationService.refreshReviewSnapshot(for: workout)
            }
        }
        AppLogger.log(
            "Imported \(newWorkouts.count) HealthKit running workout(s) during \(source) sync.",
            label: "HealthKit",
            level: .info
        )
        return saved
    }

    // MARK: - Watch runs through iCloud

    /// Imports runs the Watch uploaded to iCloud (``WatchRunRelay``) without a HealthKit
    /// pass: for the app coming to the front, which is when a runner who left the phone
    /// behind looks for the run. Every sync pass does this too.
    func importWatchRelays(source: String) async {
        await importRelayedRuns(source: source)
    }

    /// Reads the Watch's runs from iCloud and imports any the store doesn't have yet.
    ///
    /// A run already stored (its Health copy got here first), or deleted by the runner, is
    /// only cleared from iCloud. An imported one is noted in the ``WatchRunRelayLedger``,
    /// so the HealthKit pass fills it in when the Health copy arrives instead of skipping
    /// it as a duplicate.
    private func importRelayedRuns(source: String) async {
        let now = Date()
        if let last = lastRelayFetch, now.timeIntervalSince(last) < Self.minimumRelayFetchInterval { return }
        // Claimed before the first await, so a second caller in the meantime stands down
        // rather than importing the same runs twice.
        lastRelayFetch = now

        let relays: [WatchRunRelay]
        do {
            relays = try await relaySource.fetchRelays()
        } catch {
            AppLogger.log(
                "Could not read Watch runs from iCloud (\(source)): \(error.localizedDescription)",
                label: "WatchRelay",
                level: .warning
            )
            return
        }
        guard !relays.isEmpty else { return }

        // Re-read after the await: a HealthKit pass may have stored some meanwhile.
        guard let stored = try? context.fetch(RunWorkout.identityDescriptor),
              let tombstoned = try? context.fetch(FetchDescriptor<DeletedWorkout>()) else { return }
        let known = Set(stored.compactMap(\.healthKitWorkoutID)).union(tombstoned.map(\.healthKitWorkoutID))

        let plan = Self.planRelayImport(relays, known: known)
        let importContext = WorkoutImportContext.resolve(from: context)
        let runs = plan.toImport.map { Self.makeRun(from: $0, context: importContext) }

        var cleared = plan.alreadyKnown
        if !runs.isEmpty, await insertImportedRuns(runs, source: "\(source)-watch-relay") {
            var ledger = WatchRunRelayLedger.load()
            for run in runs {
                guard let id = run.healthKitWorkoutID else { continue }
                ledger.add(id, at: now)
                cleared.append(id)
            }
            ledger.save()
        }
        await relaySource.delete(healthKitWorkoutIDs: cleared)
    }

    /// Which relays to import, and which only to clear from iCloud: the store has them,
    /// the runner deleted them, or they are too small to be a run (the same floor the
    /// HealthKit import applies). Each run once, should iCloud hand one back twice.
    static func planRelayImport(
        _ relays: [WatchRunRelay],
        known: Set<String>
    ) -> (toImport: [WatchRunRelay], alreadyKnown: [String]) {
        var toImport: [WatchRunRelay] = []
        var alreadyKnown: [String] = []
        var seen = Set<String>()
        for relay in relays where seen.insert(relay.healthKitWorkoutID).inserted {
            if known.contains(relay.healthKitWorkoutID)
                || !HealthKitRepository.isImportableWorkout(
                    distanceMeters: relay.distanceMeters, durationSeconds: relay.durationSeconds
                ) {
                alreadyKnown.append(relay.healthKitWorkoutID)
            } else {
                toImport.append(relay)
            }
        }
        return (toImport, alreadyKnown)
    }

    /// The run a relay stands for, built the way the HealthKit import builds one, minus
    /// what only Health has (cadence, elevation); the Health copy fills those in later.
    static func makeRun(from relay: WatchRunRelay, context: WorkoutImportContext) -> RunWorkout {
        let run = RunWorkout(
            date: relay.startDate,
            distanceMeters: relay.distanceMeters,
            durationSeconds: relay.durationSeconds,
            workoutType: HealthKitRepository.inferWorkoutType(
                distanceMeters: relay.distanceMeters,
                durationSeconds: relay.durationSeconds,
                paces: context.paces
            ),
            workoutLocation: .outdoor
        )
        run.healthKitWorkoutID = relay.healthKitWorkoutID
        run.namedSessionID = relay.sessionID
        run.averageHeartRate = relay.averageHeartRate
        run.maxHeartRate = relay.maxHeartRate
        if !relay.heartRateSamples.isEmpty { run.heartRateSamples = relay.heartRateSamples }
        if !relay.route.isEmpty { run.routeCoordinates = relay.route }
        if !relay.distanceSeries.isEmpty { run.distanceSeries = relay.distanceSeries }
        let splits = SplitBucketing.splits(
            from: relay.distanceSeries,
            splitLengthMeters: context.splitUnit.splitLengthMeters,
            heartRateSamples: relay.heartRateSamples,
            totalDurationSeconds: relay.durationSeconds
        )
        if !splits.isEmpty {
            run.splits = splits
            run.splitUnit = context.splitUnit
        }
        return run
    }

    /// Takes out of a HealthKit import the runs already stored from a Watch relay, and
    /// fills the stored ones in from Health instead. Returns the rest, to insert.
    ///
    /// Checked against the store as it is now, not the pass's snapshot: a relay imported
    /// while the HealthKit query was in flight is caught here too, rather than stored twice.
    private func fillInRelayedRuns(_ imported: [RunWorkout], source: String) -> [RunWorkout] {
        guard !imported.isEmpty,
              let stored = try? context.fetch(RunWorkout.identityDescriptor) else { return imported }
        let storedIDs = Set(stored.compactMap(\.healthKitWorkoutID))
        var remaining: [RunWorkout] = []
        var ledger = WatchRunRelayLedger.load()
        var filled = 0
        for health in imported {
            guard let hkID = health.healthKitWorkoutID, storedIDs.contains(hkID) else {
                remaining.append(health)
                continue
            }
            let descriptor = FetchDescriptor<RunWorkout>(predicate: #Predicate { $0.healthKitWorkoutID == hkID })
            if let existing = try? context.fetch(descriptor).first {
                Self.fillIn(existing, from: health)
                filled += 1
            }
            ledger.remove(hkID)
        }
        guard filled > 0 else { return remaining }
        ledger.save()
        do {
            try context.save()
            AppLogger.log(
                "Filled in \(filled) Watch run(s) from their Apple Health copy during \(source) sync.",
                label: "WatchRelay",
                level: .info
            )
        } catch {
            AppLogger.log(
                "Failed to save Watch runs filled in from Health (\(source)): \(error.localizedDescription)",
                label: "WatchRelay",
                level: .error
            )
        }
        return remaining
    }

    /// Health's numbers over the relay's. What the runner set on the run (type, notes,
    /// feel, shoe, plan link) and the weather stay as they are.
    static func fillIn(_ run: RunWorkout, from health: RunWorkout) {
        run.distanceMeters = health.distanceMeters
        run.durationSeconds = health.durationSeconds
        run.averagePaceSecondsPerKm = health.averagePaceSecondsPerKm
        run.averageHeartRate = health.averageHeartRate ?? run.averageHeartRate
        run.maxHeartRate = health.maxHeartRate ?? run.maxHeartRate
        run.averageCadenceStepsPerMinute = health.averageCadenceStepsPerMinute ?? run.averageCadenceStepsPerMinute
        run.elevationGainMeters = health.elevationGainMeters ?? run.elevationGainMeters
        if !health.heartRateSamples.isEmpty { run.heartRateSamples = health.heartRateSamples }
        if !health.routeCoordinates.isEmpty { run.routeCoordinates = health.routeCoordinates }
        if !health.distanceSeries.isEmpty { run.distanceSeries = health.distanceSeries }
        if !health.splits.isEmpty {
            run.splits = health.splits
            run.splitUnit = health.splitUnit
        }
    }

    // MARK: - Late route backfill

    /// Fills in the route of recent runs that were imported without one (see
    /// `RouteBackfill`): a Watch workout reaches HealthKit before its GPS route does, so
    /// the pass the workout triggered often read an empty route, and the run's id being
    /// "existing" kept every later pass from looking again.
    private func backfillLateRoutes(skipping justImported: Set<String>, source: String) async {
        let cutoff = Calendar.current.date(
            byAdding: .day, value: -RouteBackfill.syncLookbackDays, to: Date()
        ) ?? Date()
        let descriptor = FetchDescriptor<RunWorkout>(predicate: #Predicate { $0.date >= cutoff })
        guard let recent = try? context.fetch(descriptor) else { return }

        let exhausted = routeBackfillAttempts
            .filter { $0.value >= Self.maximumRouteBackfillAttempts }
            .keys
        let candidates = RouteBackfill.runsNeedingRoute(
            in: recent,
            alreadyAttempted: justImported.union(exhausted)
        )
        guard !candidates.isEmpty else { return }

        var filled: [RunWorkout] = []
        for run in candidates {
            guard let hkID = run.healthKitWorkoutID else { continue }
            routeBackfillAttempts[hkID, default: 0] += 1
            let coordinates = await healthKitRepository.fetchRouteCoordinates(forWorkoutID: hkID)
            // Re-checked after the await: the run screen may have filled it meanwhile.
            guard !coordinates.isEmpty, run.routeCoordinates.isEmpty else { continue }
            run.routeCoordinates = coordinates
            filled.append(run)
        }
        guard !filled.isEmpty else { return }

        do {
            try context.save()
        } catch {
            AppLogger.log(
                "Failed to save backfilled routes (\(source)): \(error.localizedDescription)",
                label: "HealthKit",
                level: .error
            )
        }
        AppLogger.log(
            "Backfilled late routes for \(filled.count) run(s) during \(source) sync.",
            label: "HealthKit",
            level: .info
        )

        // The import skipped weather for these, since it is keyed off the first point.
        for run in filled where run.weather == nil {
            if let coordinate = run.routeCoordinates.first {
                await attachWeather(to: run, coordinate: coordinate)
            }
        }
    }

    // MARK: - Walking workout sync

    /// Imports walking workouts from HealthKit as `.walk` runs (N38).
    ///
    /// Quieter than the run pass, in the three ways that matter:
    ///
    /// - **No plan linking.** A walk can never complete a scheduled day, so it is never
    ///   offered to `linkToScheduledWorkouts`. Turning a missed easy run into a completed
    ///   one because the runner walked the dog is the failure this exists to prevent.
    /// - **No notification and no review sheet.** The synced-run banner exists to say
    ///   "your run is in, come and look at it". A walk is context, not an achievement;
    ///   a banner per walk is the kind of thing people turn all notifications off over.
    /// - **No weather.** The weather snapshot is fetched per workout from WeatherKit and
    ///   is read by the coach's run analysis, which never looks at a walk.
    ///
    /// `existingIDs` is the same set the run pass used — one fetch covers both, since
    /// walks and runs share the `RunWorkout` table and the tombstone table.
    private func syncWalkingWorkouts(
        source: String,
        lookbackCutoff: Date,
        existingIDs: Set<String>
    ) async {
        guard AppSettings.syncedWalkImportEnabled() else { return }

        let walks: [RunWorkout]
        do {
            walks = try await healthKitRepository.fetchImportableWalkingWorkouts(
                from: lookbackCutoff,
                to: Date(),
                existingIDs: existingIDs,
                context: WorkoutImportContext.resolve(from: context)
            )
        } catch {
            AppLogger.log(
                "Failed to import HealthKit walking workouts (\(source)): \(error.localizedDescription)",
                label: "HealthKit",
                level: .error
            )
            return
        }

        guard !walks.isEmpty else { return }
        for walk in walks { context.insert(walk) }
        context.saveOrLog("imported walking workouts")
        AppLogger.log(
            "Imported \(walks.count) HealthKit walking workout(s) during \(source) sync.",
            label: "HealthKit",
            level: .info
        )
    }

    // MARK: - Cross-training workout sync

    /// Imports rides, swims, rows and other cardio from HealthKit as `.crossTraining`
    /// sessions (B8), and lets each one complete the plan's cross-training day.
    ///
    /// Quiet like the walk pass — no banner, no review sheet, no weather — because the
    /// synced-run banner and the review sheet are about a run's pace and splits, which a
    /// ride does not have. Unlike a walk it *does* complete a plan day, but only a
    /// cross-training one: `linkCrossTrainingToScheduledWorkouts` never considers a run
    /// day, and the run linker never considers a cross-training session.
    ///
    /// `existingIDs` is the set the run pass built: all three share the `RunWorkout` and
    /// tombstone tables, so a deleted ride is not re-imported.
    private func syncCrossTrainingWorkouts(
        source: String,
        lookbackCutoff: Date,
        existingIDs: Set<String>
    ) async {
        let sessions: [RunWorkout]
        do {
            sessions = try await healthKitRepository.fetchImportableCrossTrainingWorkouts(
                from: lookbackCutoff,
                to: Date(),
                existingIDs: existingIDs,
                context: WorkoutImportContext.resolve(from: context)
            )
        } catch {
            AppLogger.log(
                "Failed to import HealthKit cross-training workouts (\(source)): \(error.localizedDescription)",
                label: "HealthKit",
                level: .error
            )
            return
        }

        guard !sessions.isEmpty else { return }
        for session in sessions { context.insert(session) }
        linkCrossTrainingToScheduledWorkouts(sessions)
        context.saveOrLog("imported cross-training workouts")
        AppLogger.log(
            "Imported \(sessions.count) HealthKit cross-training workout(s) during \(source) sync.",
            label: "HealthKit",
            level: .info
        )
    }

    /// Matches each imported cross-training session to an unlinked cross-training day
    /// on the same calendar day or the day before, the window runs and strength use.
    ///
    /// The session is stored as a `RunWorkout`, so it completes the day through the same
    /// `completedWorkout` link a run does — which is what makes the day open onto it and
    /// survive a CloudKit restore via `linkedRunWorkoutID`. Totals that read that link as
    /// running (`TrainingWeek.completedDistanceKm`, the plan summary) take `runsOnly`.
    private func linkCrossTrainingToScheduledWorkouts(_ sessions: [RunWorkout]) {
        let toLink = sessions.filter { $0.isCrossTraining && $0.scheduledWorkout == nil }
        guard !toLink.isEmpty else { return }

        let descriptor = FetchDescriptor<ScheduledWorkout>(
            predicate: #Predicate { $0.isCompleted == false }
        )
        guard let allIncomplete = try? context.fetch(descriptor) else { return }
        var available = allIncomplete.filter {
            $0.completedWorkout == nil
                && $0.workoutType == .crossTraining
                && Self.belongsToLivePlan($0)
        }

        let calendar = Calendar.current
        // Oldest first, so two sessions on consecutive days fill their own days rather
        // than the newer one taking the older one's slot.
        for session in toLink.sorted(by: { $0.date < $1.date }) {
            let sessionDay = calendar.startOfDay(for: session.date)
            let dayMatches = available.filter { scheduled in
                let scheduledDay = calendar.startOfDay(for: scheduled.scheduledDate)
                let diff = calendar.dateComponents([.day], from: scheduledDay, to: sessionDay).day ?? Int.max
                return diff >= 0 && diff <= 1
            }
            // Same day beats the day before.
            guard let match = dayMatches.max(by: { $0.scheduledDate < $1.scheduledDate }) else { continue }

            session.scheduledWorkout = match
            match.completedWorkout = session
            match.isCompleted = true
            match.linkedRunWorkoutID = session.id
            session.linkedScheduledWorkoutID = match.id
            notificationService.cancelMorningReminder(for: match)
            available.removeAll { $0.id == match.id }
        }
    }

    // MARK: - Stride's own exports (P1.3)

    /// Drops imports that are Stride's own export of a run already in the store, and
    /// stamps the HealthKit id onto that stored run instead.
    ///
    /// `HealthKitRepository.save(_:)` writes the workout to Health, then its route, and
    /// only then returns the id `persistFinishedRun` stores. Writing the workout fires this
    /// app's own observer, so a pass can read the export back while the stored run still
    /// has no `healthKitWorkoutID`, and `existingIDs` (HealthKit UUIDs only) let it
    /// through as a second run. An app killed between the local save and the Health save
    /// returning left the same gap for good. The importer carries the export's
    /// `StrideWorkoutID` metadata over as the imported run's `id`, which is what this
    /// matches on.
    ///
    /// The stored runs are fetched here, after the import's awaits, rather than reused
    /// from the snapshot `existingIDs` came from: a run finished while HealthKit was being
    /// read is exactly the one whose export this pass may be holding.
    private func relinkOwnExports(_ imported: [RunWorkout], source: String) -> [RunWorkout] {
        guard !imported.isEmpty else { return imported }
        let stored: [RunWorkout]
        do {
            stored = try context.fetch(RunWorkout.identityDescriptor)
        } catch {
            AppLogger.log(
                "Failed to fetch stored runs to match own exports (\(source)): \(error.localizedDescription)",
                label: "HealthKit",
                level: .error
            )
            return imported
        }
        let afterExports = Self.withoutOwnExports(imported, stored: stored)
        let relinked = imported.count - afterExports.count
        if relinked > 0 {
            context.saveOrLog("runs relinked to their own HealthKit export")
            AppLogger.log(
                "Linked \(relinked) HealthKit workout(s) to the Stride run that exported them (\(source)).",
                label: "HealthKit",
                level: .info
            )
        }

        let (remaining, copies) = Self.splittingSameTimeCopies(afterExports, stored: stored)
        if !copies.isEmpty {
            // Tombstoned, so the next pass does not read the copy's route and samples
            // again only to drop it again.
            for copy in copies {
                if let hkID = copy.healthKitWorkoutID {
                    context.insert(DeletedWorkout(healthKitWorkoutID: hkID))
                }
            }
            context.saveOrLog("HealthKit copies of runs Stride already has")
            AppLogger.log(
                "Skipped \(copies.count) HealthKit workout(s) recorded at the same time as a stored run (\(source)).",
                label: "HealthKit",
                level: .info
            )
        }
        return remaining
    }

    /// Splits `imported` into the runs to keep and the ones recorded at the same time as a
    /// run Stride already has.
    ///
    /// A second recording of the same run is a second workout in Health with its own UUID
    /// and no `StrideWorkoutID`: the Workout app on a Watch started alongside a phone run
    /// (the Watch's Start opens today's session there), or another app writing the same
    /// run. ``withoutOwnExports(_:stored:)`` cannot see it, and it came in as a second run
    /// and, typed from its pace, completed the plan's session for the day, beside the
    /// free run the runner actually started. Two runs that share most of their time are one
    /// run, so the stored one stands and the copy is dropped.
    static func splittingSameTimeCopies(
        _ imported: [RunWorkout],
        stored: [RunWorkout]
    ) -> (kept: [RunWorkout], copies: [RunWorkout]) {
        let storedRuns = stored.runsOnly
        guard !storedRuns.isEmpty else { return (imported, []) }
        var kept: [RunWorkout] = []
        var copies: [RunWorkout] = []
        for run in imported {
            if storedRuns.contains(where: { isSameRecording(run, $0) }) {
                copies.append(run)
            } else {
                kept.append(run)
            }
        }
        return (kept, copies)
    }

    /// Share of the shorter workout's duration two runs must overlap by to be the same run.
    /// Half: a Watch started a few minutes after the phone, or stopped a few minutes before
    /// it, is still the same run, and two separate runs never share half their time.
    static let sameRecordingOverlapShare = 0.5

    /// Whether two runs are the same run recorded twice: their time ranges overlap by at
    /// least ``sameRecordingOverlapShare`` of the shorter one.
    static func isSameRecording(_ lhs: RunWorkout, _ rhs: RunWorkout) -> Bool {
        guard lhs.id != rhs.id else { return true }
        let lhsEnd = lhs.date.addingTimeInterval(max(lhs.durationSeconds, 0))
        let rhsEnd = rhs.date.addingTimeInterval(max(rhs.durationSeconds, 0))
        let overlap = min(lhsEnd, rhsEnd).timeIntervalSince(max(lhs.date, rhs.date))
        let shorter = min(lhs.durationSeconds, rhs.durationSeconds)
        guard overlap > 0, shorter > 0 else { return false }
        return overlap >= shorter * sameRecordingOverlapShare
    }

    /// `imported` minus every run whose `id` is already a stored run's, i.e. Stride's own
    /// export of it. A stored run with no HealthKit id yet takes the export's.
    ///
    /// One already linked keeps its id: a second HealthKit copy of a run Stride has is
    /// still a copy, so it is dropped either way.
    static func withoutOwnExports(_ imported: [RunWorkout], stored: [RunWorkout]) -> [RunWorkout] {
        let storedByID = Dictionary(stored.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return imported.filter { run in
            guard let original = storedByID[run.id] else { return true }
            if original.healthKitWorkoutID == nil {
                original.healthKitWorkoutID = run.healthKitWorkoutID
            }
            return false
        }
    }

    /// Days of history a routine sync looks back over.
    static let defaultLookbackDays = 7

    /// Days of history a sync looks back over when the local store holds no runs at
    /// all — a fresh install or reinstall, where CloudKit may not have everything.
    static let freshInstallLookbackDays = 90

    /// Imports larger than this send one summary notification instead of a
    /// banner per run. Small batches (a normal day's sync) keep the per-run
    /// banner with its tap-to-review flow.
    static let maxIndividualSyncNotifications = 3

    /// Whether an import of `count` runs should collapse to a single summary
    /// notification rather than one banner per run.
    static func shouldBatchSyncNotifications(count: Int) -> Bool {
        count > maxIndividualSyncNotifications
    }

    private func fetchImportableWorkouts(
        from cutoff: Date,
        existingIDs: Set<String>,
        source: String
    ) async throws -> [RunWorkout] {
        AppLogger.log(
            "Querying HealthKit running workouts for \(source) sync since \(cutoff.formatted(.iso8601)). Existing HK IDs: \(existingIDs.count).",
            label: "HealthKit",
            level: .debug
        )
        return try await healthKitRepository.fetchImportableWorkouts(
            from: cutoff,
            to: Date(),
            existingIDs: existingIDs,
            context: WorkoutImportContext.resolve(from: context)
        )
    }

    /// Matches each newly imported `RunWorkout` to an unlinked, **run-type** `ScheduledWorkout`
    /// on the same calendar day (or the day before, allowing for late completions).
    ///
    /// This is the single linker for runs. It never considers strength, cross-training, or rest
    /// days as candidates (an imported run must not complete a gym day), and it never overwrites
    /// the run's own `workoutType` from the schedule — the run keeps the type inferred from its
    /// data; the schedule link records which planned session it fulfilled. Workout type is used
    /// only as a tiebreaker when several run days share the same date.
    ///
    /// Walks are excluded on the same principle as the gym day, from the other side: an
    /// imported walk is not a run and must not complete one. The walk sync pass never calls
    /// this, and the guard here is what keeps that true if a future caller does (N38). The
    /// same `runsOnly` guard keeps an imported ride off a run day (B8).
    ///
    /// Internal because a run recovered from a checkpoint (P1.2) has no scheduled session
    /// attached either — the screen that knew it went with the process — and is linked here.
    ///
    /// A run recorded in Stride on the Watch names the session it was started from
    /// (``RunWorkout/namedSessionID``, Watch runs PR 5). Those are linked first, to exactly
    /// that session whatever its day, so a session run a day or two late, or one the plan
    /// moved while the phone was away, is still the one completed. A named session that is
    /// no longer available (deleted, retired, already done) falls back to the day match.
    /// Titles a run recorded on the Watch from one of the runner's own workouts with that
    /// workout's name (Custom workouts, PR 5). The Watch names the ``SavedWorkout`` it
    /// followed the way it names a plan session, through ``RunWorkout/namedSessionID``; an id
    /// that is no saved workout (a plan session, or a workout deleted since) changes nothing.
    ///
    /// Before the plan link, which still day-matches such a run like any free run.
    func nameCustomWorkoutRuns(_ runWorkouts: [RunWorkout]) {
        let named = runWorkouts.filter { $0.namedSessionID != nil && $0.customWorkoutName == nil }
        guard !named.isEmpty,
              let saved = try? context.fetch(FetchDescriptor<SavedWorkout>()),
              !saved.isEmpty else { return }
        let byID = Dictionary(saved.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for run in named {
            guard let id = run.namedSessionID, let workout = byID[id] else { continue }
            run.customWorkoutName = workout.name
            run.customWorkoutID = workout.id
            if workout.lastUsedAt.map({ $0 < run.date }) ?? true {
                workout.markUsed(now: run.date)
            }
        }
    }

    func linkToScheduledWorkouts(_ runWorkouts: [RunWorkout]) {
        let toLink = runWorkouts.runsOnly.filter { $0.scheduledWorkout == nil }
        guard !toLink.isEmpty else { return }

        let descriptor = FetchDescriptor<ScheduledWorkout>(
            predicate: #Predicate { $0.isCompleted == false }
        )
        guard let allIncomplete = try? context.fetch(descriptor) else { return }
        // Keep only run-type slots not already linked to another run, and only from a
        // plan that is still active — retired plans keep their future workouts, and
        // without this filter a new run could complete a day in a plan the runner has
        // already moved on from (N1/N2 keep those plans in the store).
        var available = allIncomplete.filter {
            $0.completedWorkout == nil && $0.workoutType.isRunType && Self.belongsToLivePlan($0)
        }

        var unmatched: [RunWorkout] = []
        for run in toLink {
            guard let named = run.namedSessionID,
                  let match = available.first(where: { $0.id == named }) else {
                unmatched.append(run)
                continue
            }
            link(run, to: match)
            available.removeAll { $0.id == match.id }
        }

        let calendar = Calendar.current
        for run in unmatched {
            let runDay = calendar.startOfDay(for: run.date)

            // Accept scheduled workouts from the same day or up to one day earlier
            // (covers users who complete a workout slightly past midnight, or a day late).
            let dayMatches = available.filter { scheduled in
                let scheduledDay = calendar.startOfDay(for: scheduled.scheduledDate)
                let diff = calendar.dateComponents([.day], from: scheduledDay, to: runDay).day ?? Int.max
                return diff >= 0 && diff <= 1
            }

            guard !dayMatches.isEmpty else { continue }

            // Prefer a type match, then fall back to the workout closest in scheduled time.
            let best = dayMatches.min { a, b in
                let aType = a.workoutType == run.workoutType
                let bType = b.workoutType == run.workoutType
                if aType != bType { return aType }
                return abs(a.scheduledDate.timeIntervalSince(run.date)) <
                       abs(b.scheduledDate.timeIntervalSince(run.date))
            }

            if let match = best {
                link(run, to: match)
                // Remove from available pool so it can't be matched twice.
                available.removeAll { $0.id == match.id }
            }
        }
    }

    private func link(_ run: RunWorkout, to match: ScheduledWorkout) {
        run.scheduledWorkout = match
        match.completedWorkout = run
        match.isCompleted = true
        match.linkedRunWorkoutID = run.id
        run.linkedScheduledWorkoutID = match.id
        // A Watch run at 06:30 completes the day before the 08:00 "Workout
        // today" reminder fires, and nothing else takes that reminder down
        // while the app stays in the background.
        notificationService.cancelMorningReminder(for: match)
    }

    // MARK: - Strength workout sync

    private func syncStrengthWorkouts(source: String, lookbackCutoff: Date) async {
        let stored: [StrengthWorkout]
        let existingIDs: Set<String>
        do {
            stored = try context.fetch(FetchDescriptor<StrengthWorkout>())
            let tombstoned = try context.fetch(FetchDescriptor<DeletedWorkout>())
            // Union tombstones so a deleted Watch gym session is not re-imported forever.
            existingIDs = Set(stored.compactMap(\.healthKitWorkoutID))
                .union(tombstoned.map(\.healthKitWorkoutID))
        } catch {
            AppLogger.log(
                "Failed to fetch existing strength workouts before HealthKit sync (\(source)): \(error.localizedDescription)",
                label: "HealthKit",
                level: .error
            )
            return
        }

        let hkWorkouts: [StrengthWorkout]
        do {
            hkWorkouts = try await healthKitRepository.fetchImportableStrengthWorkouts(
                from: lookbackCutoff,
                to: Date(),
                existingIDs: existingIDs
            )
        } catch {
            AppLogger.log(
                "Failed to import HealthKit strength workouts (\(source)): \(error.localizedDescription)",
                label: "HealthKit",
                level: .error
            )
            return
        }

        guard !hkWorkouts.isEmpty else { return }

        // Fetched again after the HealthKit read, as the run pass does: a session finished
        // while it was awaited is exactly the one whose export this pass may be holding.
        let storedNow = (try? context.fetch(FetchDescriptor<StrengthWorkout>())) ?? stored
        let merge = Self.mergeStrengthImports(hkWorkouts, stored: storedNow, context: context)
        linkStrengthToScheduledWorkouts(merge.inserted)
        context.saveOrLog("imported strength workouts")
        AppLogger.log(
            "Strength sync (\(source)): inserted=\(merge.inserted.count), linked=\(merge.linked), "
                + "duplicates=\(merge.duplicates).",
            label: "HealthKit",
            level: .info
        )
    }

    /// Puts strength workouts read from Health into the store under
    /// ``StrengthImportMerge``'s rules: new sessions are inserted, another recording of a
    /// stored session without a HealthKit id lends it its id, and a recording of one that
    /// already has its own is tombstoned so the next pass doesn't read it again.
    ///
    /// Shared by the background sync and the Settings import, so a session reached from
    /// either is merged the same way. Leaves saving to the caller.
    @discardableResult
    static func mergeStrengthImports(
        _ imported: [StrengthWorkout],
        stored: [StrengthWorkout],
        context: ModelContext
    ) -> (inserted: [StrengthWorkout], linked: Int, duplicates: Int) {
        let decisions = StrengthImportMerge.decisions(
            imported: imported.map(\.mergeSession),
            stored: stored.map(\.mergeSession)
        )
        let storedByID = Dictionary(stored.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var inserted: [StrengthWorkout] = []
        var linked = 0
        var duplicates = 0
        for workout in imported {
            guard let hkID = workout.healthKitWorkoutID else { continue }
            switch decisions[hkID] {
            case .insert:
                context.insert(workout)
                inserted.append(workout)
            case .link(let storedID):
                storedByID[storedID]?.healthKitWorkoutID = hkID
                linked += 1
            case .duplicate:
                context.insert(DeletedWorkout(healthKitWorkoutID: hkID))
                duplicates += 1
            case nil:
                continue
            }
        }
        return (inserted, linked, duplicates)
    }

    /// Whether a scheduled workout is a legitimate link target: it belongs to the
    /// active plan, or to no plan at all.
    ///
    /// A workout with no plan is legacy/orphaned data and stays eligible — excluding
    /// it would silently stop linking on stores that predate the relationship. Only
    /// an explicitly *retired* plan's days are off limits.
    static func belongsToLivePlan(_ scheduled: ScheduledWorkout) -> Bool {
        guard let plan = scheduled.week?.plan else { return true }
        return plan.isActive
    }

    private func linkStrengthToScheduledWorkouts(_ workouts: [StrengthWorkout]) {
        let descriptor = FetchDescriptor<ScheduledWorkout>(
            predicate: #Predicate { $0.isCompleted == false }
        )
        guard let allIncomplete = try? context.fetch(descriptor) else { return }
        var available = allIncomplete.filter {
            $0.completedStrengthWorkout == nil
                && $0.workoutType == .strength
                && Self.belongsToLivePlan($0)
        }
        let calendar = Calendar.current
        var dirty = false
        for workout in workouts {
            let workoutDay = calendar.startOfDay(for: workout.date)
            if let match = available.first(where: {
                let scheduledDay = calendar.startOfDay(for: $0.scheduledDate)
                let diff = calendar.dateComponents([.day], from: scheduledDay, to: workoutDay).day ?? Int.max
                return diff >= 0 && diff <= 1
            }) {
                workout.scheduledWorkout = match
                match.completedStrengthWorkout = workout
                match.isCompleted = true
                match.linkedStrengthWorkoutID = workout.id
                workout.linkedScheduledWorkoutID = match.id
                notificationService.cancelMorningReminder(for: match)
                available.removeAll { $0.id == match.id }
                dirty = true
            }
        }
        if dirty { context.saveOrLog("strength-to-plan links") }
    }

    /// Delegates to the one definition on `WeatherService` (N27) — this used to be a
    /// second, quieter copy of `AppContainer.attachWeather`.
    private func attachWeather(to workout: RunWorkout, coordinate: Coordinate) async {
        await weatherService.attach(to: workout, coordinate: coordinate, context: context)
    }
}

// MARK: - Import context resolution

extension WorkoutImportContext {

    /// Reads the runner's context out of the store so every importer classifies and
    /// buckets imported runs the same way: training paces derived from the most
    /// recently updated profile's 5 K estimate (N10) and the unit the runner reads
    /// their splits in (N9). A store with no profile — or a profile with no estimate
    /// — yields `.unknownRunner` paces, which classify every run as easy rather than
    /// guessing.
    @MainActor
    static func resolve(from context: ModelContext) -> WorkoutImportContext {
        var descriptor = FetchDescriptor<UserProfile>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        let estimate = (try? context.fetch(descriptor))?.first?.currentEstimated5KTimeSeconds
        var paces: TrainingPaces?
        if let estimate, estimate > 0 {
            paces = PaceCalculatorService.trainingPaces(from5KTimeSeconds: estimate)
        }
        return WorkoutImportContext(paces: paces, splitUnit: AppSettings.syncedUnitPreference())
    }
}
