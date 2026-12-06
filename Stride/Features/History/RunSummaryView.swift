import AppIntents
import SwiftUI
import MapKit
import Charts
import SwiftData
import UIKit

// The run detail screen. This file holds the screen's state, the values derived from
// the run, the three on-demand loads (heart-rate zones, split backfill, share card),
// and `body`; each section it composes lives in a `RunSummaryView+*.swift` extension
// alongside it — Overview, Feel, Breakdown, TempoInsights, CoachSection, CoachStreaming,
// CoachComponents, Splits, HeartRateZones, Laps, PlannedWorkout, Chrome.
//
// The screen is a short summary (hero with the plan verdict, feel, map, one coach card,
// a breakdown list, conditions and shoes). The long readings — splits, zones, laps, pace
// insights, the planned workout and the full coach — each open as their own page from
// the breakdown list, shown in place of the summary (see `detailPageContent`).
//
// The screen used to be one 2,232-line file carrying a `swiftlint:disable file_length
// type_body_length` banner, which is the last of D1. The logic came out first — the
// coach prose (`CoachInsightText`), the chart availability rule (`SplitChartMetric`),
// the adaptation filter (`AdaptableWorkoutSelector`), the backfills — so what was left
// was view code and thin delegation, and splitting it needed no behaviour change.
// Members are `internal` rather than `private` only where a sibling file reads them.
struct RunSummaryView: View {
    let workout: RunWorkout
    /// Only the modal presentation (the post-run review sheet) gets a Close button; pushed
    /// from History or a plan day, the navigation bar's back button already does that job.
    let showsCloseButton: Bool

    @Environment(AppSettings.self) var appSettings
    @Environment(\.modelContext) var context
    @Environment(\.dismiss) var dismiss
    @Environment(AppContainer.self) var container
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    /// The plan day this run fulfilled, found by the run's own id — where this screen used
    /// to fetch **every** `ScheduledWorkout` in the store and scan it (D6).
    @Query private var scheduledLinkingThisRun: [ScheduledWorkout]
    /// The newest runs, for the two coach requests. One more than the longest slice either
    /// takes, so dropping this run from the list can never shorten it (D6).
    @Query var recentRuns: [RunWorkout]
    /// Every tempo and race run, all-time — the only history `tempoInsights` consults, so
    /// this preserves its all-time "previous best tempo" while replacing a whole-table
    /// fetch with a narrow one (D6).
    @Query private var qualityRuns: [RunWorkout]
    @Query var profiles: [UserProfile]
    @Query(
        filter: #Predicate<TrainingPlan> { $0.isActive },
        sort: \TrainingPlan.createdAt, order: .reverse
    )
    private var activePlans: [TrainingPlan]

    // Chart selection state
    @State var selectedSplitPaceKm: Int? = nil
    @State var selectedSplitHRKm: Int? = nil
    @State var selectedSplitElevKm: Int? = nil
    /// Which split chart the tab row is showing (N22).
    @State var selectedSplitMetric: SplitChartMetric = .pace

    /// The bucketed series behind the split charts, resolved once per run (N34). `nil` until
    /// the first resolve, which `chartedSplits` covers with the run's stored splits.
    @State var resolvedSplitSeries: SplitChartSeries.Resolved?
    @State private var showDeleteConfirmation = false

    // Sizes that have to track the text beside them rather than staying pinned (U2).
    // Declared here rather than in `RunSummaryView+Overview` because a Swift
    // extension can't carry stored properties.
    @ScaledMetric(relativeTo: .largeTitle) var heroMetricSize: CGFloat = 56
    @State var showAssociateSheet = false
    @State var aiInsight: AICoachInsight?
    /// The coach's read while it is being written: `.waiting` for the first words, then
    /// the text so far. `.idle` otherwise, when `aiInsight` is what shows. See
    /// `CoachReplyStream`.
    @State var aiReadStream: CoachReplyStream = .idle
    @State var showFullAIAnalysis = false
    /// The "Update <next session>" button: applying, applied (its button stands down
    /// instead of offering to rewrite the same session again), or why not. See
    /// `NextSessionUpdate`.
    @State var nextSessionUpdate: NextSessionUpdate = .idle
    @State var coachChatRequest: AICoachChatRequest?
    @State var zoneSlices: [HRZoneSlice] = []
    /// The Breakdown page shown in place of the summary, if one is open.
    @State var openPage: RunSummaryPage?
    /// Whether the feel rating changed after a coach read was requested — the cue for the
    /// feel card to point at Refresh, since that read was written without it.
    @State var feelChangedSinceInsight = false
    /// Whether the share studio (pick a card format, then share or copy) is up. The card
    /// and its map are made there, on demand (N21), not on every run-detail open.
    @State private var showShareStudio = false
    /// The run's route written out as GPX (B6), ready only while its share sheet is up,
    /// or the error shown when the export could not be written — a full disk or a
    /// sandbox refusal is rare, but silently doing nothing when the runner taps Export
    /// is worse.
    @State private var gpxExport: ExportState<ExportedFile> = .idle
    /// Shown when deleting the run failed, so the screen doesn't just stay put unexplained.
    @State private var deleteErrorMessage: String?

    /// Runs the coach's per-run insight summarises.
    static let insightHistoryRunCount = 8
    /// Runs the coach's plan-adaptation request summarises.
    static let adaptationHistoryRunCount = 50

    init(workout: RunWorkout, showsCloseButton: Bool = false) {
        self.workout = workout
        self.showsCloseButton = showsCloseButton

        // Every linker writes the scalar id alongside the relationship
        // (`WorkoutSyncService`, `AssociateWorkoutSheet`, the run-finish path) and
        // `WorkoutRepository` clears both on delete, so this is a faithful mirror of the
        // relationship — and the same field `repairRelationships` restores from.
        // Typed as `UUID?` so the predicate compares like for like against the optional
        // stored property.
        let runID: UUID? = workout.id
        var linked = FetchDescriptor<ScheduledWorkout>(
            predicate: #Predicate { $0.linkedRunWorkoutID == runID }
        )
        linked.fetchLimit = 1
        _scheduledLinkingThisRun = Query(linked)

        // Runs only: both coach requests read this as the runner's training history, and
        // the limit has to count runs for the "one more than the longest slice" promise
        // above to hold (N38).
        //
        // Without their routes, heart-rate samples and distance series: those are this
        // screen's to draw for its own run only, and a plain fetch read all 51 runs' worth
        // on the main thread before the screen could appear — and again after every save
        // the screen makes (a backfill, the coach read's cache). The coach's prompts read
        // splits and weather, which `light` keeps.
        _recentRuns = Query(RunWorkout.light(RunWorkout.runsOnlyDescriptor(
            fetchLimit: Self.adaptationHistoryRunCount + 1
        )))

        let tempo = WorkoutType.tempo.rawValue
        let race = WorkoutType.race.rawValue
        // Numbers only: `tempoInsights` reads distances, paces and dates, and this is
        // every tempo and race run ever, which read every one of their routes.
        _qualityRuns = Query(RunWorkout.summary(
            FetchDescriptor<RunWorkout>(
                predicate: #Predicate { $0.workoutTypeRaw == tempo || $0.workoutTypeRaw == race },
                sortBy: [SortDescriptor(\.date, order: .reverse)]
            )
        ))
    }

    /// The plan day this run fulfilled. The relationship is the fast path; the id-matched
    /// query covers a CloudKit restore that landed the scalar backup before the reference.
    var matchedScheduled: ScheduledWorkout? {
        workout.scheduledWorkout ?? scheduledLinkingThisRun.first
    }

    var planForNextSessionUpdate: TrainingPlan? {
        matchedScheduled?.week?.plan
            ?? workout.scheduledWorkout?.week?.plan
            ?? activePlans.first
    }

    /// Whether the splits table shows an HR column. Asked of `SplitChartMetric` rather than
    /// re-tested here, so the table and the chart tabs answer "does this carry per-split
    /// heart rate?" by one rule — but of the table's own whole-unit splits, which are not
    /// always what the chart above it plots (N34).
    var hasSplitHR: Bool {
        SplitChartMetric.available(for: workout.splits).contains(.heartRate)
    }

    /// Uppercase form used in chart/table headers ("KM" / "MI").
    var splitLabelUpper: String { workout.splitUnit.splitLabel }

    /// The runner's max HR (explicit or age-estimated) needed to compute HR zones.
    var maxHeartRate: Double? {
        profiles.first?.effectiveMaxHeartRate.map(Double.init)
    }

    /// Loads the time-in-zone breakdown for this run: uses persisted HR samples when present,
    /// otherwise backfills from HealthKit on demand for older imported runs (A6). No-op when the
    /// runner has no max HR configured.
    ///
    /// - Returns: whether the run gained heart-rate samples from HealthKit, which is when
    ///   its split charts are worth bucketing again.
    @discardableResult
    func loadHeartRateZones() async -> Bool {
        guard let maxHR = maxHeartRate else { zoneSlices = []; return false }
        var samples = workout.heartRateSamples
        var backfilled = false
        if samples.isEmpty, let hkID = workout.healthKitWorkoutID {
            samples = await container.healthKitRepository.fetchHeartRateSamples(forWorkoutID: hkID)
            if !samples.isEmpty {
                workout.heartRateSamples = samples   // cache so we don't re-fetch next time
                context.saveOrLog("backfilled heart-rate samples")
                backfilled = true
            }
        }
        zoneSlices = HeartRateZoneService.timeInZones(
            bpmSamples: samples,
            totalSeconds: workout.durationSeconds,
            maxHR: maxHR
        )
        return backfilled
    }

    /// Fetches the route of an outdoor run imported without one, most often a Watch run
    /// whose GPS series reached the phone after the workout did (see `RouteBackfill`).
    /// Same lazy shape as the heart-rate load: one query on open, cached onto the run. A
    /// run that truly has no route asks again on each open, which is two cheap queries.
    private func backfillRoute() async {
        guard RouteBackfill.needsRoute(workout), let hkID = workout.healthKitWorkoutID else { return }
        let coordinates = await container.healthKitRepository.fetchRouteCoordinates(forWorkoutID: hkID)
        guard !coordinates.isEmpty, workout.routeCoordinates.isEmpty else { return }
        workout.routeCoordinates = coordinates
        context.saveOrLog("backfilled route")
        // The weather load on open found no route to key off, so it did nothing.
        if workout.weather == nil, let first = coordinates.first {
            await container.attachWeather(to: workout, coordinate: first)
        }
    }

    /// Buckets splits onto a run that was imported before the importer built them (N9).
    ///
    /// Imports have carried real splits since that fix, but older imported runs have none,
    /// so this screen hides the split charts and the splits table for them permanently.
    /// This is the same lazy shape `loadHeartRateZones` uses: one query on open, cached
    /// onto the run so it never runs twice. It deliberately runs *after* the HR load, so a
    /// just-backfilled heart-rate series gives each split its own heart rate — exactly what
    /// the importer does.
    ///
    /// Splits are bucketed in the runner's current unit, since a run imported before splits
    /// existed has no recorded bucket unit of its own.
    ///
    /// The same query also stores the distance readings themselves (N34), which is what lets
    /// the charts re-bucket a short imported run into fractions of a mile instead of drawing
    /// its one whole-mile split as a lone marker. A run that already has splits but no
    /// series — everything imported between N9 and N34 — comes here for the series alone.
    ///
    /// - Returns: whether the run gained splits or a series, which is when its split charts
    ///   are worth bucketing again.
    private func backfillSplits() async -> Bool {
        let unit = appSettings.unitPreference
        let needsSplits = SplitBackfill.needsSplits(workout, splitLengthMeters: unit.splitLengthMeters)
        let needsSeries = SplitBackfill.needsDistanceSeries(workout)
        guard needsSplits || needsSeries, let hkID = workout.healthKitWorkoutID else { return false }

        let points = await container.healthKitRepository.fetchDistanceSeries(forWorkoutID: hkID)
        guard !points.isEmpty else { return false }

        var changed = false
        if needsSeries {
            workout.distanceSeries = points
            changed = true
        }
        if needsSplits {
            let splits = SplitBucketing.splits(
                from: points,
                splitLengthMeters: unit.splitLengthMeters,
                heartRateSamples: workout.heartRateSamples,
                totalDurationSeconds: workout.durationSeconds
            )
            if !splits.isEmpty {
                workout.splits = splits
                workout.splitUnit = unit
                changed = true
            }
        }
        guard changed else { return false }

        do {
            try context.save()
        } catch {
            // The splits are on the in-memory model either way, so the screen shows them
            // for this visit; only the cache is lost.
            AppLogger.log("Split backfill save failed: \(error)", label: "HealthKit", level: .error)
        }
        return true
    }

    /// Writes this run's route out as GPX and presents the share sheet (B6).
    ///
    /// The file goes to the temporary directory because it exists only to be handed to
    /// whatever the runner picks in the share sheet — the system clears it, and keeping a
    /// second copy of every exported route inside the app's container would be a slowly
    /// growing pile of duplicated GPS traces for no benefit. Overwriting a same-named
    /// leftover from an earlier export of the same run is deliberate.
    private func exportGPX() {
        // A shared file is trimmed like the card. A route privacy hides completely (a short
        // run round the block from home) leaves nothing to send, and the runner is told so
        // rather than handed an empty file or nothing at all.
        guard workout.hasStoredRoute else { return }
        guard let document = GPXExport.document(for: workout, privacy: RoutePrivacy.load()) else {
            gpxExport.fail("Route privacy hides all of this run, so there's no route to export. You can change what's hidden in Settings, Route privacy.")
            return
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(GPXExport.fileName(for: workout))
        do {
            try document.write(to: url, atomically: true, encoding: .utf8)
            gpxExport.succeed(ExportedFile(url: url))
        } catch {
            AppLogger.log("GPX export failed: \(error.localizedDescription)", label: "Share", level: .error)
            gpxExport.fail(error.localizedDescription)
        }
    }

    var recentHistory: [RunWorkout] {
        recentRuns.filter { $0.id != workout.id }
    }

    /// The tempo and race runs before this one. `tempoInsights` consults only those two
    /// types — an all-time best tempo and races inside six weeks — which is why the narrow
    /// query above can stand in for the whole table; `WorkoutAnalyticsServiceTests` pins
    /// that so a future widening of the rule fails a test rather than this screen.
    private var qualityHistory: [RunWorkout] {
        qualityRuns.filter { $0.id != workout.id }
    }

    var tempoInsights: TempoInsights? {
        guard displayType == .tempo, let profile = profiles.first else { return nil }
        return WorkoutAnalyticsService().tempoInsights(
            for: workout,
            history: qualityHistory,
            profile: profile
        )
    }

    var displayType: WorkoutType {
        workout.scheduledWorkout?.workoutType ?? workout.workoutType
    }

    var workoutTone: Color {
        displayType.color
    }

    /// The small uppercase label over the hero number: "Tempo run", but plain "Walk" or
    /// "Cross Training" for the imported sessions that are not runs.
    var kickerTitle: String {
        // "Long Run" already says run; "Long Run run" read as a typo on every long run.
        guard workout.countsAsRunning, displayType != .longRun else {
            return displayType.localizedName
        }
        return String(localized: "\(displayType.localizedName) run", comment: "Run summary kicker, e.g. Tempo run")
    }

    /// Whether the screen shows a running pace. A ride's minutes per kilometre is not
    /// one, and an elliptical session has no distance to divide by (B8).
    var showsPace: Bool { !workout.isCrossTraining }

    /// A cross-training session with no distance — elliptical, stairs, a Watch "cross
    /// training" workout — leads with its time instead of "0.00 km" (B8).
    var leadsWithDuration: Bool { workout.isCrossTraining && workout.distanceMeters <= 0 }

    /// The hero number: the distance, or the time for a session that has none.
    var heroMetric: (value: String, unit: String) {
        guard leadsWithDuration else { return titleMetric }
        return (
            value: workout.durationSeconds.durationString,
            unit: String(localized: "total", comment: "Unit beside a workout's total time")
        )
    }

    var titleMetric: (value: String, unit: String) {
        let converted = appSettings.unitPreference == .imperial
            ? workout.distanceMeters / 1_609.344
            : workout.distanceMeters / 1_000
        return (converted.decimalString(fractionDigits: 2), appSettings.unitPreference.distanceLabel)
    }

    /// The run screen itself: everything but an opened Breakdown page.
    @ViewBuilder
    private var summaryContent: some View {
        // The answer first (what the run was and how it went against the plan),
        // then the one thing the screen asks of the runner, then the route, the
        // coach's headline, and a list of everything else. Each long reading opens
        // as its own page so this scroll stays short.
        // Two columns when opened full width on a wide page (iPhone Duo open, in
        // landscape): the run and its route on the leading side, what to make of it on
        // the trailing side. As History's detail column it is too narrow for two, and one
        // column is the old order.
        StrideColumns(spacing: AppSpacing.md) {
            titleBlock
            // A walk is not training, so there is nothing for its rating to adjust. The
            // rating is read against a *run's* intended type, so not a ride either (B8).
            // Under the hero while the run is fresh, which is when the question is worth
            // asking; under the route once it is a day old, so a run opened from History
            // leads with its own data rather than with a question.
            if workout.countsAsRunning, asksFeelFirst {
                feelSection
            }
            routeMap
            if workout.countsAsRunning, !asksFeelFirst {
                feelSection
            }
        } trailing: {
            // The coach and the pace read are both written against the runner's
            // training paces, which say nothing about a walk. Absent rather than
            // shown empty: an insight on a walk is not a smaller insight, it is one
            // about the wrong thing. The same holds for a ride or a swim (B8).
            if workout.countsAsRunning {
                coachSummaryCard
                // The fastest stretches inside this run, marked when one is a record.
                // Draws nothing when the run has none.
                RunBestEffortsCard(workout: workout)
            }
            breakdownSection
                .id(Self.breakdownAnchor)
            // A walk can never fulfil a planned session, so the screen does not offer
            // to link one — the same rule the importer's linker applies (N38). The sheet
            // lists run days only, so it is not offered for cross-training either (B8).
            if workout.scheduledWorkout == nil, workout.countsAsRunning {
                linkToPlannedWorkoutButton
            }
            weatherSection
            // Shoes are for running; a ride or a swim has none to pick (B8).
            if !workout.isCrossTraining {
                RunShoeRow(workout: workout)
            }
        }
    }

    /// Whether "How did that feel?" sits right under the hero: within a day of the run's
    /// end, when it is the one thing the screen asks of the runner.
    private var asksFeelFirst: Bool {
        let end = workout.date.addingTimeInterval(workout.durationSeconds)
        return Date().timeIntervalSince(end) < 24 * 60 * 60
    }

    /// Scroll anchors: the top for an opened page, and the breakdown for coming back to it.
    static let topAnchor = "runSummary.top"
    static let breakdownAnchor = "runSummary.breakdown"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.md) {
                    if let openPage {
                        detailPageContent(openPage)
                    } else {
                        summaryContent
                    }
                }
                .padding(.horizontal, AppSpacing.lg)
                .padding(.bottom, AppSpacing.xxxl)
                .strideReadableWidth(hasColumns: openPage == nil)
                .id(Self.topAnchor)
            }
            .onChange(of: openPage) { _, page in
                proxy.scrollTo(page == nil ? Self.breakdownAnchor : Self.topAnchor, anchor: .top)
            }
        }
        .task(id: workout.id) {
            // Heart-rate zones are content on the screen, so they load first; the share
            // card renders on demand (N21). Splits follow the HR load so a backfilled
            // heart-rate series can be bucketed into them (N9).
            // Bucketed up front so a short run opens straight into its finer charts rather
            // than showing the one whole-mile bar for as long as the two loads below take,
            // and again after them so a backfilled heart-rate or distance series lands in
            // the charts on the same open that fetched it (N34).
            //
            // Bucketed again only when a backfill gave the run something new: the second
            // pass re-read the same splits and series for nothing on every other open.
            resolveSplitChartSeries()
            let gainedHeartRate = await loadHeartRateZones()
            let gainedSplits = await backfillSplits()
            if gainedHeartRate || gainedSplits {
                resolveSplitChartSeries()
            }
            await backfillRoute()
        }
        .background(Color.surfacePrimary.ignoresSafeArea())
        // Onscreen context: with a run open, "send this run to Sam" or "how does this
        // compare with last week" lets Siri resolve "this run" to this entity.
        .appEntityIdentifier(EntityIdentifier(for: RunWorkoutEntity.self, identifier: workout.id))
        .task(id: workout.id) { RunDetailsIntent.donateViewing(workout, unit: appSettings.unitPreference) }
        .navigationTitle(openPage?.title ?? workout.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(openPage != nil)
        .toolbar {
            if openPage != nil {
                // `.cancellationAction`, not `.topBarLeading`: on iPhone Duo the bars stack
                // down the side of the display, and back and close belong at the top of
                // that stack. It never shares the bar with the close button below.
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        openPage = nil
                    } label: {
                        Label("Back", systemImage: "chevron.backward")
                    }
                }
            }
            // A page's only control is the way back; the run's own actions wait for it.
            if showsCloseButton, openPage == nil {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Label("Close", systemImage: "xmark")
                    }
                }
            }
            if openPage == nil {
                ToolbarItem(placement: .primaryAction) {
                    // Always present, rather than popping into the toolbar seconds after the
                    // screen appears once a pre-render finished (N21). One menu for the run's
                    // actions: the picture of it and the data behind it are different asks
                    // (B6), and Delete sits at the bottom of it rather than as a bright trash
                    // can one thumb-width from Share.
                    Menu {
                        Button {
                            showShareStudio = true
                        } label: {
                            Label("Share run card", systemImage: "photo")
                        }
                        .accessibilityIdentifier("runSummary.shareCard")
                        // Only for runs that have a route — an indoor run has nothing to put in
                        // a GPX, so the option is absent rather than disabled and unexplained.
                        // `hasStoredRoute`, not decoding the route: the toolbar is built
                        // on every redraw of this screen.
                        if workout.hasStoredRoute {
                            Button {
                                exportGPX()
                            } label: {
                                Label("Export route as GPX", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                            }
                        }
                        Divider()
                        Button(role: .destructive) {
                            showDeleteConfirmation = true
                        } label: {
                            Label("Delete workout", systemImage: "trash")
                        }
                    } label: {
                        // A `Label`, not a bare image: a toolbar shows the icon, and an
                        // overflow menu (iPhone Duo's side bar runs out of room) shows both.
                        Label("Run actions", systemImage: "ellipsis")
                    }
                    .accessibilityLabel("Run actions")
                    .accessibilityIdentifier("runSummary.actions")
                }
            }
        }
        .sheet(isPresented: $showAssociateSheet) {
            AssociateWorkoutSheet(workout: workout)
                .strideSheet()
        }
        .sheet(isPresented: $showShareStudio) {
            RunShareStudioView(workout: workout)
        }
        .sheet(item: $gpxExport.shareItem) { file in
            ShareSheet(items: [file.url])
        }
        .alert("Couldn't export this route", isPresented: $gpxExport.isShowingError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(gpxExport.errorMessage ?? "")
        }
        .sheet(item: $coachChatRequest) { request in
            AICoachChatView(workout: workout, initialPrompt: request.prompt)
                .strideSheet()
        }
        .confirmationDialog("Delete this workout?", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                // Repository owns tombstone creation + scheduled-day reset (isCompleted).
                // Only leave the screen once the run is actually gone.
                do {
                    try container.workoutRepository.delete(workout)
                    dismiss()
                } catch {
                    AppLogger.log(
                        "Failed to delete a run: \(error.localizedDescription)",
                        label: "History",
                        level: .error
                    )
                    deleteErrorMessage = error.localizedDescription
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This workout will be permanently removed.")
        }
        .alert("Couldn't delete that workout", isPresented: Binding(
            get: { deleteErrorMessage != nil },
            set: { if !$0 { deleteErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { deleteErrorMessage = nil }
        } message: {
            Text(deleteErrorMessage ?? "")
        }
        .onAppear {
            if aiInsight == nil {
                aiInsight = workout.cachedAIInsight
            }
            startCoachReadIfNeeded()
        }
        .task {
            guard workout.weather == nil, let coord = workout.routeCoordinates.first else { return }
            await container.attachWeather(to: workout, coordinate: coord)
        }
    }
}
