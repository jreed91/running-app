import Foundation
import Observation

/// Home's AI-arranged layout (experiment): the cached layout, the weather for its weather
/// card, and the refresh that asks a model for a new one. See `HomeLayout` for the rules.
///
/// The cached layout shows at once; a refresh runs when Home appears and the runner's
/// situation changed (a run, a plan edit, a card appearing) or the day turned. A failed
/// refresh leaves the cached layout, or the classic Home on a first launch.
@Observable
@MainActor
final class HomeLayoutModel {

    private(set) var layout: HomeLayout? = HomeLayoutStore.load()
    private(set) var isRefreshing = false
    /// Conditions near now where the runner usually runs; nil until fetched or without
    /// an outdoor run to place them.
    private(set) var weather: WorkoutWeather?
    /// Why the last request produced no layout, one line per model tried; empty after a
    /// success. Shown under the cards and in the debug sheet.
    private(set) var problems: [String] = []
    /// When the last request finished, successful or not.
    private(set) var lastAttemptAt: Date?
    @ObservationIgnored private var weatherFetchedAt: Date?

    /// Asks for a new layout when the cached one is stale (or always, with `force`).
    func refresh(
        force: Bool,
        container: AppContainer,
        unit: UnitPreference,
        runs: [RunWorkout],
        makeFacts: (WorkoutWeather?) -> HomeLayoutFacts
    ) async {
        guard !isRefreshing else { return }
        // The weather and the request run in tasks of their own, not as part of Home's
        // `.task(id:)`. Home re-keys that task as its facts settle (the weather landing
        // changes the offered cards), and cancelling it used to cancel the model's
        // request: "CancellationError", no layout for the day, and yesterday's headlines
        // left on screen (2026-12-10).
        let service = container.weatherService
        await Task { await self.loadWeather(runs: runs, service: service) }.value
        let facts = makeFacts(weather)
        let now = facts.now
        let fingerprint = HomeLayout.fingerprint(of: facts, unit: unit)
        guard force || (HomeLayout.needsRefresh(layout, fingerprint: fingerprint, now: now)
            && HomeLayoutStore.mayAttempt(fingerprint: fingerprint, now: now)) else { return }

        HomeLayoutStore.recordAttempt(fingerprint: fingerprint, at: now)
        isRefreshing = true
        defer { isRefreshing = false }
        let coach = container.aiCoachService
        let attempt = await Task { await coach.writeHomeLayout(for: facts, unit: unit) }.value
        lastAttemptAt = Date()
        for problem in attempt.problems {
            AppLogger.log("Home layout: \(problem)", label: "ai-home", level: .error)
        }
        guard let fresh = attempt.layout else {
            problems = attempt.problems.isEmpty ? ["No model answered"] : attempt.problems
            return
        }
        problems = []
        HomeLayoutStore.save(fresh)
        layout = fresh
    }

    /// The weather card without a layout request: the customizable Home places it too.
    /// In a task of its own for the same reason as `refresh`.
    func loadWeatherIfNeeded(container: AppContainer, runs: [RunWorkout]) async {
        let service = container.weatherService
        await Task { await self.loadWeather(runs: runs, service: service) }.value
    }

    /// Reads the weather at most once an hour, from the usual run location's forecast.
    /// The location goes to WeatherKit only, never to the layout's prompt.
    private func loadWeather(runs: [RunWorkout], service: WeatherService) async {
        let now = Date()
        if let fetched = weatherFetchedAt, now.timeIntervalSince(fetched) < 3_600 { return }
        weatherFetchedAt = now
        let outdoor = runs.filter { $0.workoutLocation == .outdoor }.prefix(5)
        guard let coordinate = HeatAdvisoryService.usualRunLocation(from: Array(outdoor)) else { return }
        let forecast = await service.hourlyForecast(at: coordinate, on: now)
        let hour = Calendar.current.component(.hour, from: now)
        weather = HeatAdvisoryService.closestHour(to: hour, in: forecast)?.conditions
    }

    // MARK: - Facts

    /// `RunEffortCheck`s already worked out this launch, by run, max HR and duration.
    /// Home builds its facts on every redraw (the refresh key), and Home's runs are
    /// fetched without their heart-rate samples, so reading them faults in a blob per
    /// run; once a launch is enough. A run whose samples arrive later (a HealthKit
    /// backfill when its page opens) is read again at the next launch.
    private static var effortChecks: [String: RunEffortCheck?] = [:]

    /// What an easy or long run's heart rate says about its effort, by the rule the
    /// run's coach page uses. Nil for other types, without samples or a max HR.
    static func effortCheck(for run: RunWorkout, maxHR: Double?, maxHRIsEstimated: Bool) -> RunEffortCheck? {
        let type = run.intendedWorkoutType
        guard type == .easy || type == .longRun, let maxHR else { return nil }
        let key = "\(run.id)|\(maxHR)|\(maxHRIsEstimated)|\(run.durationSeconds)"
        if let cached = effortChecks[key] { return cached }
        let zones = HeartRateZoneService.timeInZones(
            bpmSamples: run.heartRateSamples,
            totalSeconds: run.durationSeconds,
            maxHR: maxHR
        )
        let check = RunEffortCheck.check(type: type, zones: zones, maxHRIsEstimated: maxHRIsEstimated)
        effortChecks[key] = .some(check)
        return check
    }

    /// Days in a row with a run, from two or up; nil below that.
    static func streak(runs: [RunWorkout], now: Date = Date(), calendar: Calendar = .current) -> HomeLayoutFacts.Streak? {
        let summary = StreakGoalService.streak(for: runs, now: now, calendar: calendar)
        guard summary.current >= 2 else { return nil }
        return HomeLayoutFacts.Streak(days: summary.current, ranToday: summary.isActiveToday)
    }

    /// This month so far. Home holds its newest runs only, so last month is compared only
    /// when they reach back to its start (or Home holds fewer runs than it asks for).
    static func month(runs: [RunWorkout], now: Date = Date(), calendar: Calendar = .current) -> HomeLayoutFacts.Month? {
        let running = runs.runsOnly
        let holdsEverything = runs.count < DashboardView.recentRunsFetchLimit
        let coversFrom: Date = holdsEverything ? .distantPast : (running.map(\.date).min() ?? now)
        return HomeLayoutFacts.Month.from(
            runs: running.map { (date: $0.date, meters: $0.distanceMeters) },
            coversFrom: coversFrom,
            now: now,
            calendar: calendar
        )
    }

    /// Home's state as the model reads it: the last two weeks of runs, this week's plan,
    /// the goal race, the weather and which cards have something to show.
    static func facts(
        runs: [RunWorkout],
        plan: TrainingPlan?,
        profile: UserProfile?,
        weather: WorkoutWeather?,
        coachTip: String?,
        offered: [HomeCardKind],
        readiness: RecoveryReadiness? = nil,
        nextUp: ScheduledWorkout? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> HomeLayoutFacts {
        let since = calendar.date(
            byAdding: .day, value: -HomeLayout.recentRunDays, to: calendar.startOfDay(for: now)
        ) ?? now
        let maxHR = profile?.effectiveMaxHeartRate.map(Double.init)
        let maxHRIsEstimated = (profile?.maxHeartRateBPM ?? 0) <= 0
        let recent = runs.runsOnly.filter { $0.date >= since && $0.date <= now }.map {
            HomeLayoutFacts.Run(
                date: $0.date,
                type: $0.intendedWorkoutType,
                meters: $0.distanceMeters,
                seconds: $0.durationSeconds,
                feel: $0.feel,
                effort: effortCheck(for: $0, maxHR: maxHR, maxHRIsEstimated: maxHRIsEstimated)
            )
        }
        let week = (plan?.currentWeek?.workouts ?? []).map {
            HomeLayoutFacts.Session(
                date: $0.scheduledDate,
                type: $0.workoutType,
                meters: $0.targetDistanceMeters,
                isCompleted: $0.isCompleted
            )
        }
        let race = RaceDayPlan.resolve(profile: profile, plan: plan, runs: runs, now: now, calendar: calendar)
            .map { resolved -> HomeLayoutFacts.Race in
                let daysOut: Int
                if case .finished(let daysSince) = resolved.phase {
                    daysOut = -daysSince
                } else {
                    daysOut = resolved.phase.daysOut ?? 0
                }
                return HomeLayoutFacts.Race(
                    name: resolved.raceName,
                    meters: resolved.distanceMeters,
                    daysOut: daysOut,
                    goalSeconds: resolved.goal?.finishSeconds
                )
            }
        let breakNote = plan
            .flatMap { TrainingBreakStore.current(forPlan: $0.id, now: now, calendar: calendar) }?
            .coachNote(on: now, calendar: calendar)
        return HomeLayoutFacts(
            now: now,
            runs: recent,
            week: week,
            race: race,
            weather: weather,
            breakNote: breakNote,
            coachTip: coachTip,
            offered: offered,
            readiness: readiness.map(\.promptSummary),
            streak: streak(runs: runs, now: now, calendar: calendar),
            month: month(runs: runs, now: now, calendar: calendar),
            nextUp: nextUp.map {
                HomeLayoutFacts.Session(
                    date: $0.scheduledDate,
                    type: $0.workoutType,
                    meters: $0.targetDistanceMeters,
                    isCompleted: $0.isCompleted
                )
            }
        )
    }
}
