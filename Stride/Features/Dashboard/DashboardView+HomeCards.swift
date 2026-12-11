import SwiftUI
import SwiftData

// MARK: - Home cards

extension DashboardView {

    /// The most recent run, when it is inside the two weeks Home's facts cover.
    var lastRecentRun: RunWorkout? {
        guard let run = recentWorkouts.first,
              let since = Calendar.current.date(byAdding: .day, value: -HomeFactsPrompt.recentRunDays, to: Date()),
              run.date >= since else { return nil }
        return run
    }

    /// The catalog cards that have something to show right now.
    func availableHomeCards(weather: WorkoutWeather?, hasCoachTip: Bool) -> [HomeCardKind] {
        var kinds: [HomeCardKind] = [.today, .startRun, .weekSummary]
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
        if HomeFactsModel.streak(runs: recentWorkouts) != nil { kinds.append(.streak) }
        if HomeFactsModel.month(runs: recentWorkouts) != nil { kinds.append(.month) }
        if HomeFactsModel.weeklyDistance(runs: recentWorkouts) != nil { kinds.append(.weeklyDistance) }
        if HomeFactsModel.runDays(runs: recentWorkouts) != nil { kinds.append(.runDays) }
        if HomeFactsModel.easyPace(runs: recentWorkouts) != nil { kinds.append(.easyPace) }
        return kinds
    }

    func homeFacts(weather: WorkoutWeather?, tip: ShownCoachTip) -> HomeFacts {
        HomeFactsModel.facts(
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

    /// One catalog card; a data card (`HomeMetric`) opens its full-screen graph.
    @ViewBuilder
    func homeCard(_ kind: HomeCardKind, tip: HomeCoachTip.Content?, small: Bool = false) -> some View {
        if let metric = HomeMetric(card: kind) {
            NavigationLink {
                HomeMetricDetailView(metric: metric)
            } label: {
                homeCardContent(kind, tip: tip, small: small)
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("Opens its graph"))
        } else {
            homeCardContent(kind, tip: tip, small: small)
        }
    }

    /// One catalog card, drawn the way the classic Home draws it; `small` for half width
    /// (`HomeCardKind.canBeSmall` cards only, two to a row).
    @ViewBuilder
    private func homeCardContent(_ kind: HomeCardKind, tip: HomeCoachTip.Content?, small: Bool) -> some View {
        let unit = appSettings.unitPreference
        switch kind {
        case .today:
            selectedDaySection
        case .startRun:
            runButtons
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
            if let weather = homeFactsModel.weather { HomeWeatherCard(weather: weather, unit: unit, small: small) }
        case .lastRun:
            if let run = lastRecentRun { HomeLastRunCard(run: run, unit: unit) }
        case .readiness:
            if let readiness = homeReadiness { HomeReadinessCard(readiness: readiness, small: small) }
        case .streak:
            if let streak = HomeFactsModel.streak(runs: recentWorkouts) { HomeStreakCard(streak: streak, small: small) }
        case .month:
            if let month = HomeFactsModel.month(runs: recentWorkouts) {
                HomeMonthCard(month: month, unit: unit, small: small)
            }
        case .weeklyDistance:
            if let weekly = HomeFactsModel.weeklyDistance(runs: recentWorkouts) {
                HomeWeeklyDistanceCard(weekly: weekly, unit: unit, small: small)
            }
        case .runDays:
            if let days = HomeFactsModel.runDays(runs: recentWorkouts) { HomeRunDaysCard(days: days, small: small) }
        case .easyPace:
            if let pace = HomeFactsModel.easyPace(runs: recentWorkouts) {
                HomeEasyPaceCard(pace: pace, unit: unit, small: small)
            }
        }
    }
}
