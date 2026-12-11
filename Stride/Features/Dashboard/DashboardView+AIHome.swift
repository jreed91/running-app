import SwiftUI
import SwiftData

// MARK: - AI Home

extension DashboardView {

    /// On when the runner switched it on in Settings, in a build that offers it, with
    /// the AI Coach on, and the customizable Home off (Settings keeps the two exclusive;
    /// this covers a defaults file an older build wrote). Never in UI tests, whose
    /// screenshots need the classic Home.
    var aiHomeActive: Bool {
        aiHomeEnabled && !customHomeEnabled && AppSettings.isTestBuild && appSettings.aiInsightsEnabled
            && !UITestingSupport.isEnabled && !UITestingSupport.isHostingUnitTests
    }

    /// What the AI Home draws this redraw. See `aiHomeSnapshot()`.
    struct AIHomeSnapshot {
        /// The model's cards, or nil for the classic Home: the experiment is off, or no
        /// layout has been written yet (a first launch, or every request failed).
        let cards: [HomeLayout.Card]?
        /// Placeholders while a layout is being written: a new day, a new run, a pull to
        /// refresh. A failed or held-back request shows the cached order, or the classic Home.
        let showsSkeleton: Bool
        /// Changes when the runner's situation or the day does; empty while off.
        let refreshKey: String
        let tip: ShownCoachTip
    }

    /// Everything the AI Home needs for one redraw, from one build of its facts.
    func aiHomeSnapshot() -> AIHomeSnapshot {
        let tip = shownCoachTip()
        guard aiHomeActive else {
            return AIHomeSnapshot(cards: nil, showsSkeleton: false, refreshKey: "", tip: tip)
        }
        let facts = homeLayoutFacts(weather: homeLayoutModel.weather, tip: tip)
        let now = facts.now
        let fingerprint = HomeLayout.fingerprint(of: facts, unit: appSettings.unitPreference)
        let isCurrent = !HomeLayout.needsRefresh(homeLayoutModel.layout, fingerprint: fingerprint, now: now)
        let day = Calendar.current.startOfDay(for: now).timeIntervalSince1970
        return AIHomeSnapshot(
            cards: homeLayoutModel.layout?.cardsToShow(available: facts.offered, isCurrent: isCurrent),
            showsSkeleton: homeLayoutModel.isRefreshing,
            // `isRefreshing` too, so a request that ends after the facts moved on is
            // followed by one for the new facts instead of waiting for the next change.
            refreshKey: "\(day)|\(homeLayoutModel.isRefreshing)|" + fingerprint,
            tip: tip
        )
    }

    /// The most recent run, when it is inside the two weeks the model reads about.
    var lastRecentRun: RunWorkout? {
        guard let run = recentWorkouts.first,
              let since = Calendar.current.date(byAdding: .day, value: -HomeLayout.recentRunDays, to: Date()),
              run.date >= since else { return nil }
        return run
    }

    /// The catalog cards that have something to show right now.
    func availableHomeCards(weather: WorkoutWeather?, hasCoachTip: Bool) -> [HomeCardKind] {
        var kinds: [HomeCardKind] = [.weekSummary]
        if nextUpSession != nil, !restDayFoldsInNextUp { kinds.append(.nextUp) }
        if racePlan != nil { kinds.append(.raceCountdown) }
        if hasCoachTip { kinds.append(.coachTip) }
        if let plan = activePlan, TrainingBreakStore.current(forPlan: plan.id) != nil {
            kinds.append(.trainingBreak)
        }
        if homeYearRecapYear != nil { kinds.append(.yearRecap) }
        if weather != nil { kinds.append(.weather) }
        if lastRecentRun != nil { kinds.append(.lastRun) }
        if homeReadiness != nil { kinds.append(.readiness) }
        if HomeLayoutModel.streak(runs: recentWorkouts) != nil { kinds.append(.streak) }
        if HomeLayoutModel.month(runs: recentWorkouts) != nil { kinds.append(.month) }
        return kinds
    }

    func homeLayoutFacts(weather: WorkoutWeather?, tip: ShownCoachTip) -> HomeLayoutFacts {
        HomeLayoutModel.facts(
            runs: recentWorkouts,
            plan: activePlan,
            profile: profiles.first,
            weather: weather,
            coachTip: tip.text,
            offered: availableHomeCards(weather: weather, hasCoachTip: tip.isShown),
            readiness: homeReadiness,
            nextUp: restDayFoldsInNextUp ? nil : nextUpSession
        )
    }

    /// This morning's readiness, while it still describes today.
    var homeReadiness: RecoveryReadiness? {
        guard let recoveryReadings else { return nil }
        let now = Date()
        guard let readiness = RecoveryReadiness.evaluate(readings: recoveryReadings, runs: recentWorkouts, now: now),
              now < readiness.validUntil else { return nil }
        return readiness
    }

    func refreshAIHome(force: Bool) async {
        guard aiHomeActive else { return }
        await homeLayoutModel.refresh(
            force: force,
            container: container,
            unit: appSettings.unitPreference,
            runs: recentWorkouts
        ) { weather in
            homeLayoutFacts(weather: weather, tip: shownCoachTip())
        }
    }

    /// One catalog card, drawn the way the classic Home draws it.
    @ViewBuilder
    func aiHomeCard(_ kind: HomeCardKind, tip: HomeCoachTip.Content?) -> some View {
        let unit = appSettings.unitPreference
        switch kind {
        case .weekSummary:
            weekSummaryRow
        case .nextUp:
            if let session = nextUpSession { nextUpSection(session) }
        case .raceCountdown:
            if let racePlan {
                NavigationLink {
                    RaceDayHubView()
                } label: {
                    RaceCountdownCard(racePlan: racePlan, unit: unit)
                }
                .buttonStyle(.plain)
            }
        case .coachTip:
            coachTipSection(tip)
        case .trainingBreak:
            if let plan = activePlan { TrainingBreakCard(plan: plan, offersEntry: false) }
        case .yearRecap:
            if let recapYear = homeYearRecapYear {
                YearRecapEntryCard(year: recapYear, featured: true) {
                    yearRecapDismissedYear = recapYear
                }
            }
        case .weather:
            if let weather = homeLayoutModel.weather { AIHomeWeatherCard(weather: weather, unit: unit) }
        case .lastRun:
            if let run = lastRecentRun { AIHomeLastRunCard(run: run, unit: unit) }
        case .readiness:
            if let readiness = homeReadiness { AIHomeReadinessCard(readiness: readiness) }
        case .streak:
            if let streak = HomeLayoutModel.streak(runs: recentWorkouts) { AIHomeStreakCard(streak: streak) }
        case .month:
            if let month = HomeLayoutModel.month(runs: recentWorkouts) { AIHomeMonthCard(month: month, unit: unit) }
        case .note:
            if let note = homeLayoutModel.layout?.note { AIHomeNoteCard(note: note) }
        }
    }
}
