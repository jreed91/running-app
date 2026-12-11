import SwiftUI
import SwiftData

// MARK: - DashboardView

struct DashboardView: View {
    @Query(
        filter: #Predicate<TrainingPlan> { $0.isActive },
        sort: \TrainingPlan.createdAt, order: .reverse
    )
    private var activePlans: [TrainingPlan]

    /// The dashboard reads runs only for *this week* — the seven load bars and the two
    /// week totals — so the newest 60 is far more than it can use, where the unbounded
    /// query loaded every run ever logged on every render (D6).
    ///
    /// Imported walks are excluded in the fetch rather than in the bars: every number on
    /// this screen is a running number, and the limit has to count runs to mean what the
    /// comment above says (N38). `light`: Home draws no route or samples (PR #593).
    /// How many of the newest runs Home holds.
    static let recentRunsFetchLimit = 60

    static var recentRunsDescriptor: FetchDescriptor<RunWorkout> {
        RunWorkout.light(RunWorkout.runsOnlyDescriptor(
            sortBy: [SortDescriptor(\RunWorkout.date, order: .reverse)],
            fetchLimit: recentRunsFetchLimit
        ))
    }

    @Query(DashboardView.recentRunsDescriptor)
    var recentWorkouts: [RunWorkout]

    @Environment(AppSettings.self) var appSettings
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.dynamicTypeSize) var dynamicTypeSize
    @Environment(AppContainer.self) var container
    @Environment(\.modelContext) private var context
    @Query var profiles: [UserProfile]
    /// The recap year the runner closed the Home recap card for (`YearRecapSeason`).
    @AppStorage(YearRecapSeason.homeDismissedYearKey) var yearRecapDismissedYear: Int = 0
    /// The strength workout to present. Captured at tap time and driven through
    /// `fullScreenCover(item:)` so the cover can never open onto an empty,
    /// undismissable screen when the selected day changes mid-presentation.
    @State private var strengthWorkout: ScheduledWorkout?
    /// An unplanned strength session to present ("Strength session" under the run
    /// buttons), captured at tap time like `strengthWorkout`.
    @State private var unplannedStrength: UnplannedStrengthSession?
    /// An unplanned strength session was cut off mid-way (app closed, crash) and can be
    /// picked up again. Read on appear and when the session screen closes.
    @State private var canResumeUnplannedStrength = false
    @State var selectedDate = Date()
    /// Timestamp of the last time the rearrange-workouts prompt was flagged
    /// (dismissed or acted on). Used to limit the prompt to once per week.
    @AppStorage(MissedWorkoutDetector.promptFlaggedDateKey) private var missedWorkoutPromptFlaggedInterval: Double = 0
    @State private var isHandlingRecovery = false
    @State private var recoveryAlert: RecoveryAlert?

    /// What a plan recovery has to tell the runner: a failure, or a success that did
    /// less than the button promised — today, a shift race day left no room for (N6).
    ///
    /// One piece of state and one `.alert`, because two `.alert` modifiers on the same
    /// view do not reliably both present.
    private struct RecoveryAlert: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    @Namespace private var workoutCardNamespace
    @State var dashboardAppeared = false

    /// The advisory whose sheet is open. Held separately from the service's published
    /// advisory so that answering it can take the card down immediately without pulling
    /// the sheet out from under itself mid-dismissal.
    @State private var heatSheetAdvisory: HeatAdvisory?
    /// Route Genius, opened from beside the free-run button. It used to be a card on the
    /// Plan tab, a long way from the moment a route is wanted: just before heading out.
    @State private var showRouteGenius = false

    /// The live heat advisory, published by the service rather than read here: the
    /// refresh that produces it runs from the scene root, so a copy cached in `@State` on
    /// appear would miss the one that arrives a moment later.
    private var heatAdvisory: HeatAdvisory? { container.heatAdvisoryService.advisory }

    /// Last night's HRV, resting heart rate and sleep, for the readiness card (B7). Read
    /// on every return to the foreground rather than once, because the screen can stay
    /// alive overnight and yesterday's readings are the wrong answer the next morning.
    @State var recoveryReadings: RecoveryReadings?
    @Environment(\.scenePhase) private var scenePhase

    /// Apple Intelligence's wording for the Coach Tips, each bound to the card text it was
    /// written from. Empty until the model answers, and for good on a device without it —
    /// either way the cards keep their hard-coded copy. See `CoachTipRewriter`.
    @State private var coachTipWording: [CoachTipWording] = []

    /// The coach tip the AI Coach wrote for today, cached on this device. See `HomeCoachTip`.
    @State private var homeCoachTipModel = HomeCoachTipModel()

    /// What Home knows about the runner: the weather card's conditions and the facts the
    /// coach tip and the extra cards read. See `HomeFactsModel`.
    @State var homeFactsModel = HomeFactsModel()

    /// The customizable Home (experiment, TestFlight and Debug): the runner's own layout,
    /// the Settings switch and the editor. See `CustomHomeLayout`.
    @State var customHomeModel = CustomHomeModel()
    @AppStorage(CustomHomeStore.enabledKey) var customHomeEnabled = false
    /// How the living header's coach talks (Calm, Warm, Cheeky). See `HomeVoice`.
    @AppStorage(HomeVoiceStore.key) var homeVoice: HomeVoice = .standard
    @AppStorage(HomeSceneryChoice.key) var homeSceneryChoice: HomeSceneryChoice = .automatic
    /// The living header's line, written by the AI Coach in that voice. See `HomeVoiceLine`.
    @State var homeVoiceLineModel = HomeVoiceLineModel()
    @State var showsCustomHomeEditor = false
    /// The header debug panel (test builds); `opensHeaderDebug` waits for the editor to close.
    @State var showsHeaderDebug = false
    @State var opensHeaderDebug = false
    /// The living header's sky height, and whether the sky is still behind the bar: the bar's
    /// small "Home" title is white over the sky and turns ink once the page slides under it
    /// (Jacob, after CARROT: "I also like how the scrolling works").
    @State var customHomeSkyHeight: CGFloat = 180
    @State private var skyBehindBar = true
    /// Counts pulls to refresh. The AI Coach's tip and line are asked for again on the
    /// next redraw after each pull rather than inside it: see `pullToRefresh`.
    @State private var pullRefreshCount = 0

    var activePlan: TrainingPlan? { activePlans.first }

    /// The goal race, but only once it is close enough to be a thing about *today* — the
    /// Plan tab is where the countdown lives all season (A10).
    var racePlan: RaceDayPlan? {
        guard let resolved = RaceDayPlan.resolve(
            profile: profiles.first,
            plan: activePlan,
            runs: recentWorkouts
        ), resolved.deservesDashboardPlacement else { return nil }
        return resolved
    }

    private var missedWorkoutInfo: MissedWorkoutInfo? {
        guard let plan = activePlan else { return nil }
        guard let info = MissedWorkoutDetector.detect(in: plan) else { return nil }
        // Only surface the rearrange-workouts prompt once per week. If the user
        // already flagged it this week (dismissed or acted on it), stay hidden
        // until the next week begins.
        if missedWorkoutPromptFlaggedInterval != 0,
           Date(timeIntervalSince1970: missedWorkoutPromptFlaggedInterval).startOfWeek == Date().startOfWeek {
            return nil
        }
        return info
    }

    var body: some View {
        // Worked out once per redraw: the tip reads the runs, the plan, the race and a
        // fetch count, and asking for it once per use made scrolling Home choppy (2026-12-10).
        let tip = shownCoachTip()
        NavigationStack {
            ScrollView {
                // The week strip scrolls with the page, so the large title collapses
                // over it like every other tab's content.
                VStack(spacing: 0) {
                    // The customizable Home opens on the living header instead, with the
                    // same strip on its ground (one hero rather than two stacked cards).
                    Group {
                        if customHomeActive {
                            customHomeHeader(tip: tip)
                        } else {
                            WeekCalendarView(activePlan: activePlan, selectedDate: $selectedDate)
                        }
                    }
                    // The living header runs full width and keeps the margin inside.
                    .padding(.horizontal, customHomeActive ? 0 : AppSpacing.lg)
                    .padding(.top, AppSpacing.sm)

                    // Two columns when the page is wide enough (iPhone Duo open, in
                    // landscape): what's on (today, alerts, the race, what's next) on the
                    // leading side; how the week is going and the ways to start on the
                    // trailing side. One column is the same order as always.
                    StrideColumns(spacing: AppSpacing.lg) {
                        // Today first: the screen used to open on a week readout and up to
                        // three alert cards before it got to the run. The selected day's
                        // session, with its Start button, is now what Home leads with.
                        // One `stagger` step per section, in reading order, capped at six.
                        if customHomeActive {
                            // Customizable Home: the alert slot, then the runner's cards,
                            // Today and Start a run among them, in the runner's order.
                            customHomeLeading(tip: tip)
                        } else {
                            selectedDaySection
                                .strideEntrance(dashboardAppeared)
                            // On a day with nothing to start, the free run is the day's
                            // action, so it sits under today's card rather than below the
                            // fold under the coach's tip.
                            if !scheduledStartIsShowing {
                                runButtons
                                    .strideEntrance(dashboardAppeared, delay: AppAnimation.stagger)
                            }
                            // December: the year in running, featured right under the day's
                            // own action rather than below the fold (`YearRecapSeason`).
                            if YearRecapSeason.isFeaturedSeason(), let recapYear = homeYearRecapYear {
                                YearRecapEntryCard(year: recapYear, featured: true) {
                                    yearRecapDismissedYear = recapYear
                                }
                                .strideEntrance(dashboardAppeared, delay: AppAnimation.stagger)
                            }
                            // A break the runner set on the Plan tab ("Not feeling your best?"):
                            // why today's session is a rest day or a short easy run. Draws
                            // nothing without one.
                            if let plan = activePlan {
                                TrainingBreakCard(plan: plan, offersEntry: false)
                                    .strideEntrance(dashboardAppeared, delay: AppAnimation.stagger * 2)
                            }
                            alertSlot
                                .strideEntrance(dashboardAppeared, delay: AppAnimation.stagger * 2)
                            if let racePlan = racePlan {
                                NavigationLink {
                                    RaceDayHubView()
                                } label: {
                                    RaceCountdownCard(racePlan: racePlan, unit: appSettings.unitPreference)
                                }
                                .buttonStyle(.plain)
                                .strideEntrance(dashboardAppeared, delay: AppAnimation.stagger * 3)
                            }
                            if let session = nextUpSession, !restDayFoldsInNextUp {
                                nextUpSection(session)
                                    .strideEntrance(dashboardAppeared, delay: AppAnimation.stagger * 4)
                            }
                        }
                    } trailing: {
                        if customHomeActive {
                            customHomeTrailing
                        } else {
                            weekSummaryRow
                                .strideEntrance(dashboardAppeared, delay: AppAnimation.stagger * 5)
                            // January: the recap keeps its quieter place under the week.
                            if !YearRecapSeason.isFeaturedSeason(), let recapYear = homeYearRecapYear {
                                YearRecapEntryCard(year: recapYear) {
                                    yearRecapDismissedYear = recapYear
                                }
                                .strideEntrance(dashboardAppeared, delay: AppAnimation.stagger * 5)
                            }
                            if tip.isShown {
                                coachTipSection(tip.content)
                                    .strideEntrance(dashboardAppeared, delay: AppAnimation.stagger * 6)
                            }
                            // Under the day's own Start button they step down to secondary
                            // and wait at the bottom, so the screen has one primary action.
                            if scheduledStartIsShowing {
                                runButtons
                                    .strideEntrance(dashboardAppeared, delay: AppAnimation.stagger * 6)
                            }
                        }
                    }
                    .padding(.horizontal, AppSpacing.lg)
                    .padding(.vertical, AppSpacing.lg)
                }
                .strideReadableWidth(hasColumns: true)
            }
            .task { dashboardAppeared = true }
            // Pull to refresh: picks up a run that just synced, then asks the AI Coach for
            // a fresh tip whatever the cache says.
            .refreshable {
                await pullToRefresh()
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                // The hills take the bottom ~56pt of the sky; once they reach the bar, it's page.
                geometry.contentOffset.y + geometry.contentInsets.top < customHomeSkyHeight - 56
            } action: { _, behind in
                skyBehindBar = behind
            }
            .background(Color.surfacePrimary)
            // A large title like Plan, History and Progress. "Home" rather than "Today":
            // the selected day's section below already says "Today".
            .navigationTitle("Home")
            // On the customizable Home the living header's greeting is the page's headline and
            // its sky runs up behind the bar, so the bar keeps a small inline title of its own
            // (the system's large black "Home" sat on the sky).
            .navigationBarTitleDisplayMode(customHomeActive ? .inline : .large)
            // Settings left the tab bar for this button: rarely visited, so it sits behind
            // the runner's profile rather than taking one of the everyday tabs.
            .toolbar {
                if customHomeActive {
                    ToolbarItem(placement: .principal) {
                        // White over the sky, ink once the page is under the bar.
                        Group {
                            if skyBehindBar {
                                Text("Home").foregroundStyle(.white).sceneTextShadow()
                            } else {
                                Text("Home").foregroundStyle(.primary)
                            }
                        }
                        .font(.headline)
                        .animation(reduceMotion ? AppAnimation.reduced : AppAnimation.quick, value: skyBehindBar)
                    }
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            showsCustomHomeEditor = true
                        } label: {
                            Label("Edit Home", systemImage: "slider.horizontal.3")
                        }
                        .accessibilityIdentifier("home.editHome")
                    }
                    if AppSettings.isTestBuild && !UITestingSupport.isEnabled {
                        ToolbarItem(placement: .topBarLeading) {
                            Button {
                                showsHeaderDebug = true
                            } label: {
                                Label("Header debug", systemImage: "ladybug")
                            }
                            .accessibilityIdentifier("home.headerDebug")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        container.appNavigation.openSettings()
                    } label: {
                        Label("Settings", systemImage: "person.crop.circle")
                    }
                    .accessibilityIdentifier("home.settings")
                }
            }
            // The active-run HUD is presented by `MainTabView`, not here: a run started
            // from this tab now outlives the screen that shows it, so it can be
            // minimised into the tab-bar accessory instead of only finished (U7).
            // Strength stays local — it has no minimised form.
            .fullScreenCover(item: $strengthWorkout) { workout in
                StrengthActiveView(scheduledWorkout: workout)
            }
            .fullScreenCover(item: $unplannedStrength, onDismiss: refreshStrengthResume) { session in
                StrengthActiveView(scheduledWorkout: nil, unplannedPlan: session.plan)
            }
            .sheet(isPresented: $showRouteGenius) {
                RouteGeniusView(
                    viewModel: container.makeRouteGeniusViewModel(appSettings: appSettings)
                )
                .strideSheet()
            }
            .sheet(item: $heatSheetAdvisory) { advisory in
                HeatAdaptationSheet(
                    advisory: advisory,
                    workout: scheduledWorkout(id: advisory.workoutID),
                    unit: appSettings.unitPreference,
                    onAnswered: { answerHeatAdvisory(advisory) }
                )
                // The decision is the feature. A swipe-away is the outcome the runner
                // would take at 21:00 on a Monday and regret at 16:00 on a Tuesday, so
                // the sheet has no Close button and no drag-to-dismiss — the only exits
                // are its two buttons, and both of them count as an answer.
                .interactiveDismissDisabled(true)
                .strideSheet()
            }
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                recoveryReadings = await container.healthKitRepository.fetchRecoveryReadings(
                    endingAt: Date(),
                    baselineDays: RecoveryReadiness.baselineDays
                )
            }
            // Keyed on the cards' text, so it runs when a tip changes and not on every
            // render; `refreshCoachTipWording` then asks only about the ones that did.
            .task(id: CoachTipRewriter.requestKey(for: coachCards)) {
                await refreshCoachTipWording()
            }
            // Keyed on the runner's situation, the findings and the day, so a new run, a
            // plan edit or a new morning asks the AI Coach for a new tip.
            // The living header's AI line: a new moment, voice, run or day asks again.
            .task(id: homeVoiceLineRefreshKey) {
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled else { return }
                await refreshHomeVoiceLine(force: false)
            }
            // After a pull to refresh, from a redraw that already holds the runs Health
            // just synced: the tip and the line both describe the newest run.
            .task(id: pullRefreshCount) {
                guard pullRefreshCount > 0 else { return }
                // Side by side: neither waits for the other's model request.
                Task { await refreshAICoachTip(force: true) }
                await refreshHomeVoiceLine(force: true)
            }
            .task(id: aiCoachTipRefreshKey) {
                // Settle first: last night's readiness lands a moment after Home does and
                // would otherwise start a second request.
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled else { return }
                await refreshAICoachTip(force: false)
            }
            .sheet(isPresented: $showsCustomHomeEditor, onDismiss: openHeaderDebugIfAsked) {
                customHomeEditor()
            }
            .sheet(isPresented: $showsHeaderDebug) { headerDebugPanel() }
            // The customizable Home's sky and weather card; again on each return.
            .task(id: "\(customHomeActive)|\(scenePhase)") {
                await loadCustomHomeWeather()
            }
            // The AI-arranged Home experiment was retired (2026-12-11): clears what it
            // left in this device's defaults.
            .task { HomeExperiment.removeRetiredAIHome() }
            .task {
                // An advisory written last night should be on screen before the forecast
                // refresh at the scene root has had a chance to run.
                container.heatAdvisoryService.loadStoredAdvisory()
            }
            // Raised, not merely offered. An unanswered advisory presents itself the
            // moment Home is on screen — including the launch that follows a tap on the
            // evening banner, where `initial: true` is what catches an advisory that was
            // already loaded before this modifier started observing.
            .onChange(of: heatAdvisory, initial: true) { _, _ in
                presentHeatAdvisoryIfNeeded()
            }
            // A strength session is a `fullScreenCover` owned by this same view, and a
            // sheet raised over one from the same presenter does not reliably appear —
            // it just leaves the binding set with nothing on screen. So the advisory
            // waits for the cover to close and asks then.
            .onChange(of: strengthWorkout) { _, _ in
                presentHeatAdvisoryIfNeeded()
            }
            // The evening banner promises "tap to move it", so a tap has to land on the
            // sheet rather than merely foregrounding the app. A tap that arrives before
            // this loop exists — the cold-launch case — is buffered by the service and
            // replayed here, the same way a synced-run tap is (D4).
            // The evening nudges point at surfaces rather than at a sheet: the recovery
            // card is on this screen, the streak lives on Progress' Achievements tab, and
            // so does the week the recap summarises. Buffered and replayed the same way a
            // heat-advisory tap is, for the cold-launch case (A9, D4).
            .task {
                for await kind in container.notificationService.trainingNudgeTaps {
                    switch kind {
                    case .streak, .weeklyRecap:
                        container.appNavigation.select(.progress)
                    case .missedWorkouts:
                        container.appNavigation.select(.home)
                    }
                }
            }
            .task {
                for await idString in container.notificationService.heatAdvisoryTaps {
                    guard let id = UUID(uuidString: idString) else { continue }
                    container.appNavigation.select(.home)
                    let advisory = container.heatAdvisoryService.loadStoredAdvisory()
                    if let advisory, advisory.workoutID == id {
                        heatSheetAdvisory = advisory
                    }
                }
            }
            // `alert(_:item:)` (iOS 27): presentation follows the optional directly, so
            // the bridging `Binding` is gone and the message reads the item it was
            // given rather than re-reading the state behind a `?? ""`.
            .alert(
                recoveryAlert?.title ?? "",
                item: $recoveryAlert
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { alert in
                Text(alert.message)
            }
        }
    }

    // MARK: - Heat advisory

    /// Raises the adaptation sheet for an unanswered advisory.
    ///
    /// The advisory is a question rather than a notice, so it is presented rather than
    /// left to be noticed — the card behind it is what the runner sees *after* answering
    /// has become impossible to avoid, and on the session's own day once the evening's
    /// window has closed.
    ///
    /// Held back in UI tests, where an unconditional modal over the Home tab would block
    /// every flow that starts there.
    private func presentHeatAdvisoryIfNeeded() {
        guard let advisory = heatAdvisory else { return }
        guard heatSheetAdvisory == nil, strengthWorkout == nil else { return }
        guard !UITestingSupport.isEnabled, !UITestingSupport.isHostingUnitTests else { return }
        heatSheetAdvisory = advisory
    }

    /// Records the runner's answer and takes the card down.
    ///
    /// Both answers land here — applying the adaptation and declining it — because both
    /// are decisions, and a card that stays up after the runner has decided is a card they
    /// learn to ignore. The dismissal is keyed by session *and* tier in
    /// `HeatAdvisoryStore`, so a forecast that worsens overnight still gets to ask again.
    private func answerHeatAdvisory(_ advisory: HeatAdvisory) {
        withAnimation(AppAnimation.bouncy) {
            container.heatAdvisoryService.markAnswered(advisory)
        }
    }

    /// The plan row an advisory names, or `nil` if it has since been completed or deleted.
    private func scheduledWorkout(id: UUID) -> ScheduledWorkout? {
        var descriptor = FetchDescriptor<ScheduledWorkout>(
            predicate: #Predicate { $0.id == id }
        )
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    // MARK: - Alert slot

    /// The one card on Home that asks something of the runner, when anything does. Heat,
    /// missed sessions and worn shoes used to stack as three cards above today's run; only
    /// the most urgent shows now. Heat first, because it goes stale at midnight; then the
    /// missed sessions, which hold up the plan; then the shoes, which can wait a run.
    /// The others surface in turn once the one above them is answered.
    @ViewBuilder
    var alertSlot: some View {
        if let advisory = heatAdvisory {
            HeatAdvisoryCard(
                advisory: advisory,
                unit: appSettings.unitPreference,
                onAdapt: { heatSheetAdvisory = advisory },
                onKeepAsPlanned: { answerHeatAdvisory(advisory) }
            )
        } else if let info = missedWorkoutInfo {
            MissedWorkoutsRecoveryCard(
                info: info,
                isLoading: isHandlingRecovery,
                onPickUpWhereLeftOff: { handlePickUp(info: info) },
                onRebuild: { handleRebuild() },
                onDismiss: { flagMissedWorkoutPrompt() }
            )
        } else {
            // Draws nothing unless a pair is due for replacement.
            ShoeReplacementCard()
        }
    }

    // MARK: - Year in running

    /// The recap year Home offers a card for, or `nil`: only in December and January
    /// (`YearRecapSeason.isHomeSeason`), not after the runner closed it for that year, and
    /// only when that year has enough runs for a recap. Counted, not fetched: Home's own
    /// query holds just the newest 60 runs.
    var homeYearRecapYear: Int? {
        guard YearRecapSeason.isHomeSeason() else { return nil }
        let year = YearRecapSeason.recapYear()
        guard yearRecapDismissedYear != year,
              let interval = YearRecapSeason.interval(of: year) else { return nil }
        let start = interval.start
        let end = interval.end
        let walkRaw = WorkoutType.walk.rawValue
        let crossTrainingRaw = WorkoutType.crossTraining.rawValue
        let descriptor = FetchDescriptor<RunWorkout>(predicate: #Predicate {
            $0.date >= start && $0.date < end
                && $0.workoutTypeRaw != walkRaw && $0.workoutTypeRaw != crossTrainingRaw
        })
        let count = (try? context.fetchCount(descriptor)) ?? 0
        return count >= YearInRunning.minimumRunsForRecap ? year : nil
    }

    // MARK: - Week Summary

    /// The week in one row. Plan owns the week (its sessions, its target, how far along it
    /// is), so Home says how it's going and links there rather than keeping a second
    /// summary with its own percentage, which it used to print twice: as a number and as
    /// the ring beside it.
    @ViewBuilder
    var weekSummaryRow: some View {
        let target = activePlan?.currentWeek.flatMap { $0.targetDistanceKm > 0 ? $0 : nil }
        let content = HStack(spacing: AppSpacing.md) {
            if let week = target {
                let pct = min(week.completedDistanceKm / week.targetDistanceKm, 1.0)
                ZStack {
                    ProgressRingView(progress: pct, size: 40, lineWidth: 4)
                    Text(String(format: "%.0f%%", pct * 100))
                        .font(.dsCaption2.weight(.bold).monospacedDigit())
                }
                .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text("This week")
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
                    .accessibilityIdentifier("dashboard.thisWeekHeader")
                Text(weekSummaryLine(target: target))
                    .font(.bodyStrong)
                    .monospacedDigit()
                    // Ink inside the button too, not the tint a button label picks up.
                    .foregroundStyle(.primary)
            }
            Spacer(minLength: 0)
            if target != nil {
                StrideIcon(name: .chevronRight, size: 12, color: .secondary, strokeWeight: 2)
            }
        }
        .padding(AppSpacing.md)
        .strideCard()

        if target != nil {
            Button {
                container.appNavigation.select(.plan)
            } label: {
                content
            }
            .buttonStyle(BouncyButtonStyle())
            .accessibilityHint(String(localized: "Opens this week on your plan", comment: "Hint on Home's week row"))
        } else {
            content
        }
    }

    /// "2.1 of 13.4 mi · 1 run", or "2.1 mi · 1 run" with no plan target to measure against.
    private func weekSummaryLine(target: TrainingWeek?) -> String {
        let monday = Date().startOfWeek
        let runs = recentWorkouts.filter { $0.date >= monday }
        let meters = runs.reduce(0) { $0 + $1.distanceMeters }
        let count = AttributedString(
            localized: "^[\(runs.count) run](inflect: true)",
            comment: "Number of runs this week on Home"
        )
        let runText = String(count.characters)
        guard let week = target else {
            return "\(meters.distanceString(unit: appSettings.unitPreference)) · \(runText)"
        }
        let unit = appSettings.unitPreference
        let done = meters.distanceValue(unit: unit).decimalString(fractionDigits: 1)
        let goal = week.targetDistanceKm.distanceStringFromKm(unit: unit)
        return String(
            localized: "\(done) of \(goal) · \(runText)",
            comment: "Home's week line: distance run of the week's target, and the number of runs"
        )
    }

    // MARK: - Selected Day Section

    var selectedDaySection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
            Text(selectedDayLabel)
                .strideEyebrow()
                .foregroundStyle(.textSecondary)
                .padding(.horizontal, AppSpacing.xs)
                .adaptiveAnimation(AppAnimation.bouncy, value: selectedDate)

            Group {
            // A day can hold more than one session — a plan pairs a run with a gym
            // day, and "pick up where I left off" shifts a run onto one. Render every
            // session instead of an arbitrary first match, which left the other one
            // unreachable from the dashboard entirely (N12).
            if sessionsForSelectedDate.isEmpty {
                // "Nothing scheduled" is three different things, and calling them all a
                // rest day claimed a plan said something it never said (N23).
                switch selectedDayState {
                case .rest, .scheduled:
                    if restDayFoldsInNextUp, let session = nextUpSession {
                        nextUpSection(session, restDayNote: String(
                            localized: "Rest day. Recovery is part of training.",
                            comment: "Rest-day line at the top of Home's up-next card"
                        ))
                    } else {
                        restDayCard
                    }
                case .beforePlanStart(let daysUntilStart):
                    planStartsSoonCard(daysUntilStart: daysUntilStart)
                case .outsidePlan:      outsidePlanCard
                case .noPlan:
                    VStack(spacing: AppSpacing.sm) {
                        noPlanCard
                        // The card used to point at the Plan tab with no way to get there.
                        Button("Create a plan") { container.appNavigation.select(.plan) }
                            .buttonStyle(.strideButton(.secondary, compact: true))
                    }
                }
            } else {
                ForEach(sessionsForSelectedDate) { workout in
                    VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
                        NavigationLink {
                            WorkoutDetailView(workout: workout)
                                .navigationTransition(
                                    .zoom(sourceID: workout.persistentModelID, in: workoutCardNamespace)
                                )
                        } label: {
                            WorkoutCardView(workout: workout)
                                .matchedTransitionSource(id: workout.persistentModelID, in: workoutCardNamespace)
                        }
                        .buttonStyle(.plain)

                        if canStartSelectedDay && !workout.isCompleted {
                            startButton(for: workout)
                        }
                    }
                }
            }
            }
            .id(selectedDate)
            .transition(reduceMotion ? AnyTransition.opacity : .asymmetric(
                insertion: .move(edge: .bottom).combined(with: .opacity),
                removal: .opacity
            ))
            .adaptiveAnimation(AppAnimation.bouncy, value: selectedDate)
        }
    }

    /// Start control for one of the selected day's sessions.
    ///
    /// Also offered for a session missed by a day: the linker already accepts a
    /// one-day-late completion, so refusing to *start* one made the UI stricter than
    /// the data model and left "run it untracked and hope the importer links it" as
    /// the only way to finish yesterday's tempo (N24). The title names the day so a
    /// late start is never ambiguous.
    private func startButton(for workout: ScheduledWorkout) -> some View {
        Button {
            if workout.workoutType == .strength {
                strengthWorkout = workout
            } else {
                startRun(fulfilling: workout)
            }
        } label: {
            HStack(spacing: AppSpacing.smPlus) {
                // `onFill`, the style's text colour on the route: white on orange is 2.8:1 (U3a).
                StrideIcon(name: .play, size: 18, color: .onFill, strokeWeight: 2.2)
                Text(startButtonTitle(for: workout))
            }
        }
        .buttonStyle(.strideButton())
        .accessibilityIdentifier("dashboard.startScheduledWorkout.\(workout.workoutType.sessionKind.rawValue)")
    }

    private func startButtonTitle(for workout: ScheduledWorkout) -> LocalizedStringKey {
        let isStrength = workout.workoutType == .strength
        if Calendar.current.isDateInToday(selectedDate) {
            return isStrength ? "Start strength workout" : "Start this workout"
        }
        return isStrength ? "Start yesterday's strength workout" : "Start yesterday's workout"
    }

    /// The same row as a session (`WorkoutCardView`), with the moon in recovery blue: the
    /// design system's rest day (Jacob, 2026-12-11: "the Rest day doesn't match the design").
    private var restDayCard: some View {
        HStack(spacing: AppSpacing.mdPlus) {
            ZStack {
                Circle().fill(Color.zoneRecovery.opacity(0.15)).frame(width: 48, height: 48)
                StrideIcon(name: .moon, size: 24, color: .zoneRecovery, strokeWeight: 2.0)
            }
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text("Rest day").font(.bodyStrong)
                Text("Recovery is part of training.")
                    .font(.dsFootnote.weight(.medium))
                    .foregroundStyle(.textSecondary)
            }
            Spacer()
        }
        .padding(AppSpacing.lg)
        .strideCard()
        .accessibilityElement(children: .combine)
    }

    /// Shown for a date before the plan begins — which, because the default start is the
    /// next Monday, is the *first* thing most runners see after finishing onboarding.
    ///
    /// `outsidePlanCard` used to cover this, and it is the wrong voice for it: grey, past
    /// tense, and framed as an absence. A plan that hasn't started yet is good news with a
    /// date attached, so this one is branded, counts down, and names what to do meanwhile —
    /// the free-run button is directly beneath it (S4).
    private func planStartsSoonCard(daysUntilStart: Int) -> some View {
        let when: String = {
            switch daysUntilStart {
            case 0:
                return String(localized: "today", comment: "When a training plan's first day falls")
            case 1:
                return String(localized: "tomorrow", comment: "When a training plan's first day falls")
            default:
                return String(
                    localized: "in \(daysUntilStart) days",
                    comment: "When a training plan's first day falls"
                )
            }
        }()

        return emptyDayCard(
            icon: .calendar,
            tint: .brand,
            title: String(
                localized: "Your plan starts soon",
                comment: "Title for the day card shown before a plan's first day"
            ),
            subtitle: String(
                localized: "Week 1 begins \(when). Start a free run any time before then.",
                comment: "Subtitle for the day card shown before a plan's first day"
            )
        )
    }

    /// Shown for a date past the end of the active plan — scrolling to next month is not
    /// the plan prescribing rest (N23).
    ///
    /// Dates *before* the plan begins never reach here: `ScheduledDayResolver` classifies
    /// those as `.beforePlanStart`, which `planStartsSoonCard` answers. That split matters
    /// because onboarding hands back a plan starting on the coming week boundary, so the
    /// runner's very first Home screen used to be this grey card — the same dead end shown
    /// for scrolling into December, on the one day they most need to be told things work.
    private var outsidePlanCard: some View {
        VStack(spacing: AppSpacing.sm) {
            emptyDayCard(
                icon: .calendar,
                tint: .secondary,
                title: "Outside your plan",
                subtitle: activePlan.map { plan in
                    "Your plan ran \(plan.startDate.formatted(.dateTime.month().day())) – "
                        + "\(plan.endDate.formatted(.dateTime.month().day()))."
                } ?? "This day isn't part of your training plan."
            )
            // A way on from the dead end, like the no-plan card's "Create a plan".
            Button("View plan") { container.appNavigation.select(.plan) }
                .buttonStyle(.strideButton(.secondary, compact: true))
        }
    }

    // MARK: - Up Next

    /// What the plan asks for next, with enough of the prescription to plan a day around.
    ///
    /// This used to be a one-line label — workout type, date, chevron — shown *only* on
    /// days the plan left empty (S23). It is now a standing part of the screen and carries
    /// the prescription with it, so "what am I doing next, and can I fit it in today?" is
    /// answerable without opening anything.
    ///
    /// It reads ``ScheduledDayResolver/upcomingSession(onOrAfter:in:calendar:)`` — anchored
    /// to today, not to the browsed day — and looks one session further ahead when the
    /// selected day is already rendering the upcoming one in full above.
    ///
    /// Tapping it opens the session's detail rather than starting it: `canStart`
    /// deliberately refuses future days so the plan is not run out of order, and a card
    /// that looks like a start button but is not one would be worse than no card.
    func nextUpSection(_ workout: ScheduledWorkout, restDayNote: String? = nil) -> some View {
        NavigationLink {
            WorkoutDetailView(workout: workout)
        } label: {
            NextUpCardView(
                briefing: NextUpBriefing.make(for: workout, unit: appSettings.unitPreference),
                workoutType: workout.workoutType,
                // Today's session leads the screen, so this is a plain card under it. On a
                // rest day it *is* today's card, so it leads as the hero unless the race
                // countdown is up (one hero per screen).
                isHero: restDayNote != nil && racePlan == nil,
                restDayNote: restDayNote
            )
        }
        .buttonStyle(.plain)
    }

    /// Today is a rest day with a session coming: one card that says both, rather than a
    /// "Rest day" card and an "Up next" card stacked, with no hero between them.
    /// Never on the customizable Home, where Up next is a card of its own in the runner's
    /// order (Jacob, 2026-12-11: "make sure the ordering matches what the user selected").
    var restDayFoldsInNextUp: Bool {
        guard !customHomeActive else { return false }
        guard Calendar.current.isDateInToday(selectedDate), nextUpSession != nil else { return false }
        switch selectedDayState {
        case .rest, .scheduled: return sessionsForSelectedDate.isEmpty
        default: return false
        }
    }

    /// Shown when there is no active plan at all — a CTA, not a rest day (N23).
    private var noPlanCard: some View {
        emptyDayCard(
            icon: .calendar,
            tint: .brand,
            title: "No training plan yet",
            subtitle: "Build a plan around your race, or start a free run below."
        )
    }

    private func emptyDayCard(
        icon: StrideIconName,
        tint: Color,
        title: String,
        subtitle: String
    ) -> some View {
        HStack(spacing: AppSpacing.mdPlus) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.15))
                    .frame(width: 48, height: 48)
                StrideIcon(name: icon, size: 22, color: tint, strokeWeight: 2.2)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.bodyStrong)
                Text(subtitle)
                    .font(.dsCaption)
                    .foregroundStyle(.textSecondary)
            }
            Spacer()
        }
        .padding(AppSpacing.lg)
        // A plain card: the tint lives in the icon tile. A tinted ground made this one of
        // three different card treatments stacked on Home.
        .strideCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title). \(subtitle)")
    }

    // MARK: - Free Run Button

    /// True when the selected day's own session has its start button on screen. The free
    /// run then steps down to a secondary button, so the screen has one primary action.
    var scheduledStartIsShowing: Bool {
        canStartSelectedDay && sessionsForSelectedDate.contains { !$0.isCompleted }
    }

    var runButtons: some View {
        VStack(spacing: AppSpacing.sm) {
            startRunButton
            planRouteButton
            if let plan = unplannedStrengthPlan {
                unplannedStrengthButton(plan)
            }
        }
    }

    /// The exercises an unplanned strength session would run, or nil when there is none
    /// to offer (see ``StrengthLibrary/unplannedPlan(weekStrengthPlan:isPregnancyPlan:equipment:focus:phase:preferences:)``).
    private var unplannedStrengthPlan: StrengthWorkoutPlan? {
        let week = activePlan?.currentWeek
        let profile = profiles.first
        return StrengthLibrary.unplannedPlan(
            weekStrengthPlan: (week?.workouts ?? [])
                .sorted { $0.scheduledDate < $1.scheduledDate }
                .first { $0.workoutType == .strength }?
                .strengthPlan,
            isPregnancyPlan: activePlan?.isPregnancyPlan == true,
            equipment: profile?.selectedEquipment ?? [],
            focus: profile?.strengthFocus ?? .runningSpecific,
            phase: week?.phase,
            preferences: StrengthPreferences.load()
        )
    }

    private func refreshStrengthResume() {
        canResumeUnplannedStrength = StrengthSessionCheckpoint.load()?.resumes(scheduledWorkoutID: nil) == true
    }

    /// A strength session the plan didn't schedule: a gym day, a rainy day, an extra one.
    /// Quiet, under "Plan a route", so the run stays the day's action.
    private func unplannedStrengthButton(_ plan: StrengthWorkoutPlan) -> some View {
        Button {
            unplannedStrength = UnplannedStrengthSession(plan: plan)
        } label: {
            HStack(spacing: AppSpacing.sm) {
                StrideIcon(name: .dumbbell, size: 16, color: .brandText, strokeWeight: 2.2)
                // The session screen restores an interrupted session from its checkpoint.
                Text(canResumeUnplannedStrength ? "Resume strength session" : "Start a strength session")
            }
        }
        .buttonStyle(.strideButton(.quiet))
        .onAppear(perform: refreshStrengthResume)
        .accessibilityIdentifier("dashboard.startUnplannedStrength")
        .accessibilityHint(
            String(
                localized: "Starts a strength session that isn't in your plan, about \(plan.estimatedDurationMinutes) minutes",
                comment: "Hint on Home's unplanned strength button"
            )
        )
    }

    @ViewBuilder
    private var startRunButton: some View {
        if scheduledStartIsShowing && !container.workoutTrackerService.isRecording {
            Button {
                startRun(fulfilling: nil)
            } label: {
                HStack(spacing: AppSpacing.smPlus) {
                    StrideIcon(name: .run, size: 20, color: .brandText, strokeWeight: 2.0)
                    Text(freeRunButtonTitle)
                }
            }
            .buttonStyle(.strideButton(.secondary))
            .accessibilityIdentifier("dashboard.startFreeRun")
        } else {
            primaryFreeRunButton
        }
    }

    /// Route Genius, as a quiet button under the run button.
    private var planRouteButton: some View {
        Button {
            showRouteGenius = true
        } label: {
            HStack(spacing: AppSpacing.sm) {
                StrideIcon(name: .bolt, size: 16, color: .brandText, strokeWeight: 2.2)
                Text("Plan a route")
            }
        }
        .buttonStyle(.strideButton(.quiet))
        .accessibilityHint(
            String(
                localized: "Builds a route matched to today's distance and elevation",
                comment: "Hint on Home's route button"
            )
        )
    }

    private var primaryFreeRunButton: some View {
        Button {
            startRun(fulfilling: nil)
        } label: {
            HStack(spacing: AppSpacing.smPlus) {
                StrideIcon(name: .run, size: 20, color: .onFill, strokeWeight: 2.0)
                Text(freeRunButtonTitle)
            }
        }
        .buttonStyle(.strideButton())
        .accessibilityIdentifier("dashboard.startFreeRun")
    }

    /// The app's most-tapped control has a second job since U7: a run can be minimised
    /// into the tab-bar accessory, and this button stays on screen underneath it. Tapping
    /// it then reopens the run rather than starting another, so it has to say so.
    ///
    /// Typed `LocalizedStringKey` explicitly — a ternary of two bare literals infers
    /// `String`, which picks `Text`'s non-localizing overload and drops both strings out
    /// of the catalog.
    private var freeRunButtonTitle: LocalizedStringKey {
        container.workoutTrackerService.isRecording ? "Back to your run" : "Start a free run"
    }

    /// Starts a run, or reopens the one already recording (U7).
    private func startRun(fulfilling workout: ScheduledWorkout?) {
        container.activeRunPresentation.startOrReopen(
            scheduledWorkout: workout,
            isRunInProgress: container.workoutTrackerService.isRecording
        )
    }

    // MARK: - Helpers

    private var selectedDayLabel: String {
        if Calendar.current.isDateInToday(selectedDate) { return "Today" }
        if Calendar.current.isDateInTomorrow(selectedDate) { return "Tomorrow" }
        return selectedDate.formatted(.dateTime.weekday(.wide).month().day())
    }

    /// Sessions scheduled on the selected day, excluding an explicit rest day.
    private var sessionsForSelectedDate: [ScheduledWorkout] {
        ScheduledDayResolver.sessions(on: selectedDate, in: activePlan)
    }

    /// What the selected day means when it holds no session: an actual rest day, a date
    /// outside the plan, or no plan at all (N23).
    private var selectedDayState: ScheduledDayResolver.DayState {
        ScheduledDayResolver.dayState(on: selectedDate, in: activePlan)
    }

    /// The session the runner is training toward right now — today's, if it is still
    /// outstanding, otherwise the next one on the plan.
    ///
    /// Anchored to *today* rather than to `selectedDate`: the coaching cards answer
    /// "what should I do about my next run", and that answer must not change because the
    /// calendar strip was scrolled back to look at last Tuesday.
    private var upcomingSession: ScheduledWorkout? {
        ScheduledDayResolver.upcomingSession(onOrAfter: Date(), in: activePlan)
    }

    /// What the "Up next" card shows: the upcoming session, unless the selected day is
    /// already rendering it in full above — in which case the card looks one further
    /// ahead rather than repeating the card directly above it.
    var nextUpSession: ScheduledWorkout? {
        guard let upcoming = upcomingSession else { return nil }
        guard sessionsForSelectedDate.contains(where: { $0.id == upcoming.id }) else { return upcoming }
        return ScheduledDayResolver.nextSession(after: upcoming.scheduledDate, in: activePlan)
    }

    /// The coaching strip's cards. Rebuilt on each render from the same queries the rest
    /// of the screen reads, so a run saved moments ago is already reflected in them.
    ///
    /// The day state is resolved for **today**, not for `selectedDate`: it is what tells
    /// the coach whether the runner is on a rest day, waiting for a plan to start, or
    /// past the end of one, and scrolling the week strip to look at last Tuesday must not
    /// change the advice.
    private var coachCards: [SmartCoachCard] {
        // One tip, the top-ranked one. Home used to show a primary card and two supporting
        // ones; the ranking already says which matters, so the others are not drawn (and not
        // sent to the model for rewording either).
        Array(coachFindings.prefix(1))
    }

    /// Every card the rules produced for Home, best first: what the AI Coach reads as
    /// "what the app noticed" when it writes the tip (`HomeCoachTip`).
    private var coachFindings: [SmartCoachCard] {
        let cards = SmartCoachCards.cards(
            SmartCoachCards.Context(
                nextSession: upcomingSession,
                recentRuns: recentWorkouts,
                profile: profiles.first,
                dayState: ScheduledDayResolver.dayState(on: Date(), in: activePlan),
                unit: appSettings.unitPreference,
                recoveryReadings: recoveryReadings
            )
        )
        // The coach's heat card reasons backwards, from the weather recorded on the last
        // run; the advisory reasons forwards, from tomorrow's forecast. Both are about the
        // heat, and stacking them puts two hydration tips on one screen — so when there is
        // a forecast on the page, the retrospective one stands down.
        // The day card above already says the plan starts soon, or that there is no plan;
        // the coach repeating it put "Week 1 begins…" on the screen twice.
        var fresh = cards.filter { $0.kind != .planStartsSoon && $0.kind != .noPlan }
        if heatAdvisory != nil {
            fresh = fresh.filter { $0.kind != .heat }
        }
        return fresh
    }

    // MARK: AI coach tip

    /// Whether the AI Coach writes Home's tip: the runner has the AI Coach on. Never in
    /// UI tests or unit-test hosting, whose copy has to be the rules' own.
    private var aiCoachTipActive: Bool {
        appSettings.aiInsightsEnabled && !UITestingSupport.isEnabled && !UITestingSupport.isHostingUnitTests
    }

    /// What the AI Coach reads: Home's facts (two weeks of runs with
    /// the coach page's heart-rate read, this week's plan, the race, the break).
    var aiCoachTipFacts: HomeFacts {
        HomeFactsModel.facts(
            runs: recentWorkouts,
            plan: activePlan,
            profile: profiles.first,
            weather: homeFactsModel.weather,
            coachTip: nil,
            offered: [],
            readiness: homeReadiness
        )
    }

    /// The AI Coach's tip to draw, or nil for the rules' own: AI off, no tip yet, or the
    /// cached one was written for another day or another situation.
    private var aiCoachTipContent: HomeCoachTip.Content? {
        guard aiCoachTipActive, let tip = homeCoachTipModel.tip else { return nil }
        let fingerprint = HomeCoachTip.fingerprint(
            facts: aiCoachTipFacts, findings: coachFindings, unit: appSettings.unitPreference
        )
        guard !HomeCoachTip.needsRefresh(tip, fingerprint: fingerprint, now: Date()) else { return nil }
        return tip.content(findings: coachFindings)
    }

    /// The tip as drawn: the AI Coach's (`content`, from `aiCoachTipContent`) when it has
    /// one for now, else the rules' own (reworded by Apple Intelligence when the AI Coach
    /// is off; see `CoachTipRewriter`).
    @ViewBuilder
    func coachTipSection(_ content: HomeCoachTip.Content?) -> some View {
        switch content {
        case .finding(let card):
            SmartCoachCardsSection(cards: [card])
        case .own(let title, let message):
            SmartCoachCardsSection(cards: [], ownTip: (title: title, message: message))
        case nil:
            if !coachCards.isEmpty {
                SmartCoachCardsSection(cards: CoachTipRewriter.apply(coachTipWording, to: coachCards))
            }
        }
    }

    /// The tip as Home shows it this redraw: whether there is one, and its text as the AI
    /// Home's model reads it. One read of `aiCoachTipContent`, which builds its own facts.
    struct ShownCoachTip {
        let content: HomeCoachTip.Content?
        let isShown: Bool
        let text: String?
    }

    func shownCoachTip() -> ShownCoachTip {
        let content = aiCoachTipContent
        return ShownCoachTip(
            content: content,
            isShown: content != nil || !coachCards.isEmpty,
            text: shownCoachTipText(content)
        )
    }

    private func shownCoachTipText(_ content: HomeCoachTip.Content?) -> String? {
        switch content {
        case .finding(let card): return "\(card.title). \(card.message)"
        case .own(let title, let message): return "\(title). \(message)"
        case nil: return coachCards.first.map { "\($0.title). \($0.message)" }
        }
    }

    /// Changes when the runner's situation, the findings or the day do; empty while the
    /// AI Coach is off.
    private var aiCoachTipRefreshKey: String {
        guard aiCoachTipActive else { return "" }
        let day = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        return "\(day)|" + HomeCoachTip.fingerprint(
            facts: aiCoachTipFacts, findings: coachFindings, unit: appSettings.unitPreference
        )
    }

    private func refreshAICoachTip(force: Bool) async {
        guard aiCoachTipActive else { return }
        await homeCoachTipModel.refresh(
            force: force,
            service: container.aiCoachService,
            provider: appSettings.aiProvider,
            unit: appSettings.unitPreference,
            facts: aiCoachTipFacts,
            findings: coachFindings
        )
    }

    /// Home's pull to refresh: Health's recent workouts (a Watch run that hasn't landed
    /// yet), last night's recovery readings and, on the customizable Home, the weather
    /// for the sky and the weather card. The spinner ends there.
    ///
    /// The AI Coach's tip and the header's line are asked for after it, by
    /// `pullRefreshCount`'s task: this function's view value still holds the runs from
    /// before the sync, so asking from here could miss the run just synced, and it kept
    /// the spinner up for the length of two model requests.
    private func pullToRefresh() async {
        guard !UITestingSupport.isEnabled else { return }
        let repo = container.healthKitRepository
        if repo.isAvailable, (try? await repo.requestAuthorization()) != nil {
            await container.workoutSyncService.syncNow(lookbackDays: HomeFactsPrompt.recentRunDays, source: "home")
        }
        recoveryReadings = await repo.fetchRecoveryReadings(
            endingAt: Date(),
            baselineDays: RecoveryReadiness.baselineDays
        )
        if customHomeActive {
            await homeFactsModel.loadWeatherIfNeeded(container: container, runs: recentWorkouts, force: true)
        }
        pullRefreshCount += 1
    }

    /// Asks Apple's model (the runner's AI Coach choice, Private Cloud Compute by
    /// default) to reword whichever Coach Tips have no wording for their current text yet.
    /// The hard-coded copy stays on screen until an answer passes
    /// `CoachTipRewriter`'s checks, and stays for good on a card whose rewrite does not.
    ///
    /// Held back in UI tests and unit-test hosting, where the copy has to be the
    /// deterministic one.
    private func refreshCoachTipWording() async {
        guard !UITestingSupport.isEnabled, !UITestingSupport.isHostingUnitTests else { return }
        // With the AI Coach on it writes the tip itself; rewording the rules' copy as well
        // would spend a second request on text that is only a fallback.
        guard !aiCoachTipActive else { return }
        let cards = coachCards
        let pending = CoachTipRewriter.cardsNeedingWording(cards, existing: coachTipWording)
        guard !pending.isEmpty else { return }
        let fresh = await container.aiCoachService.writeCoachTips(
            for: pending,
            provider: appSettings.aiProvider
        )
        // A newer set of cards has already started its own request.
        guard !Task.isCancelled else { return }
        coachTipWording = CoachTipRewriter.merging(fresh, into: coachTipWording, keeping: coachCards)
    }

    /// Whether the selected day's sessions can still be started (today, or one day
    /// late — the same tolerance the sync linker applies).
    private var canStartSelectedDay: Bool {
        ScheduledDayResolver.canStart(workoutScheduledOn: selectedDate)
    }

    func workoutOnDay(_ date: Date) -> ScheduledWorkout? {
        ScheduledDayResolver.workouts(on: date, in: activePlan).first
    }

    // MARK: - Missed Workout Recovery

    /// Puts the recovery card away for the week — and takes the evening push down with
    /// it. The two share one dismissal (`MissedWorkoutDetector.promptFlaggedDateKey`), so
    /// a card the runner has just answered must not resurface on the Lock Screen at 18:00
    /// (A9).
    private func flagMissedWorkoutPrompt() {
        missedWorkoutPromptFlaggedInterval = Date().timeIntervalSince1970
        container.notificationService.cancelTrainingNudge(.missedWorkouts)
    }

    private func handlePickUp(info: MissedWorkoutInfo) {
        guard let plan = activePlan, !isHandlingRecovery else { return }
        runRecovery(failureMessage: String(
            localized: "We couldn't move your missed workouts forward.",
            comment: "Alert message when shifting missed workouts fails"
        )) {
            let outcome = try container.planLifecycle.shiftMissedWorkoutsForward(
                plan: plan,
                by: info.daysToShift,
                context: context
            )
            // A shift the race date blocked outright changed nothing, so the card has
            // to stay: Rebuild is the only recovery left and hiding the prompt for a
            // week would take it away.
            return (notice: pickUpNotice(for: outcome), flagPrompt: !outcome.isNoOp)
        }
    }

    /// What to tell the runner when race day limited the shift they asked for (N6).
    private func pickUpNotice(for outcome: MissedWorkoutShift.Outcome) -> String? {
        guard outcome.wasClampedByRace else { return nil }
        guard !outcome.wasBlockedByRace else {
            return String(
                localized: """
                    Your remaining sessions are already as close to race day as they can go, \
                    so nothing moved. Rebuild my plan will fit a fresh block into the time you \
                    have left.
                    """,
                comment: "Alert message when race day blocked the missed-workout shift entirely"
            )
        }
        // Inflection only happens in an `AttributedString`, so build one and take its text.
        let message = AttributedString(
            localized: """
                Moved your remaining sessions forward by ^[\(outcome.appliedDays) day](inflect: true) — \
                any further and they'd land on or after race day.
                """,
            comment: "Alert message when race day limited the missed-workout shift"
        )
        return String(message.characters)
    }

    private func handleRebuild() {
        guard let plan = activePlan, let profile = profiles.first, !isHandlingRecovery else { return }
        runRecovery(failureMessage: String(
            localized: "We couldn't rebuild your plan.",
            comment: "Alert message when rebuilding the plan fails"
        )) {
            // A rebuild starts again from today: size it from what Health says they ran.
            let recentVolume = await container.healthKitRepository.recentRunningVolume()
            try container.planLifecycle.rebuildPlan(
                replacing: plan,
                profile: profile,
                context: context,
                recentVolume: recentVolume,
                unitPreference: appSettings.unitPreference
            )
            return (notice: nil, flagPrompt: true)
        }
    }

    /// Runs a plan-recovery mutation with the card's loading state applied.
    ///
    /// The work is main-actor SwiftData work (a rebuild first awaits a Health read), hopped
    /// through a `Task` — that yields a render pass between raising the flag and
    /// doing the work, which is what makes `MissedWorkoutsRecoveryCard`'s loading
    /// overlay reachable at all. Failures now surface in an alert instead of only
    /// reaching the log.
    ///
    /// The work reports back whether it did anything the runner should be told about,
    /// and whether the prompt has earned its once-a-week dismissal.
    private func runRecovery(
        failureMessage: String,
        _ work: @escaping @MainActor () async throws -> (notice: String?, flagPrompt: Bool)
    ) {
        isHandlingRecovery = true
        Task { @MainActor in
            defer { isHandlingRecovery = false }
            do {
                let result = try await work()
                if result.flagPrompt {
                    flagMissedWorkoutPrompt()
                }
                recoveryAlert = result.notice.map {
                    RecoveryAlert(
                        title: String(localized: "Race day is in the way", comment: "Plan recovery alert title"),
                        message: $0
                    )
                }
            } catch {
                recoveryAlert = RecoveryAlert(
                    title: String(localized: "Couldn't update your plan", comment: "Plan recovery alert title"),
                    message: "\(failureMessage)\n\n\(error.localizedDescription)"
                )
                AppLogger.log("Plan recovery failed: \(error)", label: "Dashboard", level: .error)
            }
        }
    }
}

// MARK: - UnplannedStrengthSession

/// What `fullScreenCover(item:)` needs to present an unplanned strength session: the
/// exercises, captured when the button was tapped, under an identity of their own.
private struct UnplannedStrengthSession: Identifiable {
    let id = UUID()
    let plan: StrengthWorkoutPlan
}
