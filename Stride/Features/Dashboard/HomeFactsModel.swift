import Foundation
import Observation

/// What Home knows about the runner: the weather for its weather card, the facts the Home
/// coach tip reads (`HomeFacts`), and the streak and month its cards show.
@Observable
@MainActor
final class HomeFactsModel {

    /// Conditions near now where the runner usually runs; nil until fetched or without
    /// an outdoor run to place them.
    private(set) var weather: WorkoutWeather?
    @ObservationIgnored private var weatherFetchedAt: Date?
    /// Where the runner usually runs (the weather's spot), for the header's scenery. Stays
    /// on the phone.
    private(set) var runLocation: Coordinate?

    /// Loads the weather card's conditions. In a task of its own, not as part of Home's
    /// `.task(id:)`: Home re-keys that task as its facts settle, and cancelling it used to
    /// cancel the request (2026-12-10).
    /// `force` (pull to refresh) skips the once-an-hour limit.
    func loadWeatherIfNeeded(container: AppContainer, runs: [RunWorkout], force: Bool = false) async {
        let service = container.weatherService
        await Task { await self.loadWeather(runs: runs, service: service, force: force) }.value
    }

    /// Reads the weather at most once an hour unless forced, from the usual run
    /// location's forecast. The location goes to WeatherKit only, never to a model's prompt.
    private func loadWeather(runs: [RunWorkout], service: WeatherService, force: Bool) async {
        let now = Date()
        if !force, let fetched = weatherFetchedAt, now.timeIntervalSince(fetched) < 3_600 { return }
        weatherFetchedAt = now
        let outdoor = runs.filter { $0.workoutLocation == .outdoor }.prefix(5)
        guard let coordinate = HeatAdvisoryService.usualRunLocation(from: Array(outdoor)) else { return }
        if runLocation != coordinate { runLocation = coordinate }
        let forecast = await service.hourlyForecast(at: coordinate, on: now)
        let hour = Calendar.current.component(.hour, from: now)
        let fresh = HeatAdvisoryService.closestHour(to: hour, in: forecast)?.conditions
        // A failed pull to refresh keeps the sky it had rather than clearing it.
        if fresh != nil || !force { weather = fresh }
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
    static func streak(runs: [RunWorkout], now: Date = Date(), calendar: Calendar = .current) -> HomeFacts.Streak? {
        let summary = StreakGoalService.streak(for: runs, now: now, calendar: calendar)
        guard summary.current >= 2 else { return nil }
        return HomeFacts.Streak(days: summary.current, ranToday: summary.isActiveToday)
    }

    /// This month so far. Home holds its newest runs only, so last month is compared only
    /// when they reach back to its start (or Home holds fewer runs than it asks for).
    static func month(runs: [RunWorkout], now: Date = Date(), calendar: Calendar = .current) -> HomeFacts.Month? {
        let running = runs.runsOnly
        let holdsEverything = runs.count < DashboardView.recentRunsFetchLimit
        let coversFrom: Date = holdsEverything ? .distantPast : (running.map(\.date).min() ?? now)
        return HomeFacts.Month.from(
            runs: running.map { (date: $0.date, meters: $0.distanceMeters) },
            coversFrom: coversFrom,
            now: now,
            calendar: calendar
        )
    }

    // MARK: - Chart cards

    /// Home's runs as the chart cards read them, and the oldest date they are complete
    /// from: Home holds its newest runs only (`DashboardView.recentRunsFetchLimit`).
    static func trendRuns(_ runs: [RunWorkout], now: Date = Date()) -> (runs: [HomeTrends.Run], coversFrom: Date) {
        let running = runs.runsOnly
        let holdsEverything = runs.count < DashboardView.recentRunsFetchLimit
        let coversFrom: Date = holdsEverything ? .distantPast : (running.map(\.date).min() ?? now)
        let trendRuns = running.map {
            HomeTrends.Run(
                date: $0.date,
                meters: $0.distanceMeters,
                seconds: $0.durationSeconds,
                isEasy: $0.workoutType == .easy
            )
        }
        return (trendRuns, coversFrom)
    }

    static func weeklyDistance(runs: [RunWorkout], now: Date = Date()) -> HomeTrends.WeeklyDistance? {
        let input = trendRuns(runs, now: now)
        return HomeTrends.weeklyDistance(runs: input.runs, coversFrom: input.coversFrom, now: now)
    }

    static func runDays(runs: [RunWorkout], now: Date = Date()) -> HomeTrends.RunDays? {
        let input = trendRuns(runs, now: now)
        return HomeTrends.runDays(runs: input.runs, coversFrom: input.coversFrom, now: now)
    }

    static func easyPace(runs: [RunWorkout], now: Date = Date()) -> HomeTrends.EasyPace? {
        let input = trendRuns(runs, now: now)
        return HomeTrends.easyPace(runs: input.runs, coversFrom: input.coversFrom, now: now)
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
    ) -> HomeFacts {
        let since = calendar.date(
            byAdding: .day, value: -HomeFactsPrompt.recentRunDays, to: calendar.startOfDay(for: now)
        ) ?? now
        let maxHR = profile?.effectiveMaxHeartRate.map(Double.init)
        let maxHRIsEstimated = (profile?.maxHeartRateBPM ?? 0) <= 0
        let recent = runs.runsOnly.filter { $0.date >= since && $0.date <= now }.map {
            HomeFacts.Run(
                date: $0.date,
                type: $0.intendedWorkoutType,
                meters: $0.distanceMeters,
                seconds: $0.durationSeconds,
                feel: $0.feel,
                effort: effortCheck(for: $0, maxHR: maxHR, maxHRIsEstimated: maxHRIsEstimated)
            )
        }
        let week = (plan?.currentWeek?.workouts ?? []).map {
            HomeFacts.Session(
                date: $0.scheduledDate,
                type: $0.workoutType,
                meters: $0.targetDistanceMeters,
                isCompleted: $0.isCompleted
            )
        }
        let race = RaceDayPlan.resolve(profile: profile, plan: plan, runs: runs, now: now, calendar: calendar)
            .map { resolved -> HomeFacts.Race in
                let daysOut: Int
                if case .finished(let daysSince) = resolved.phase {
                    daysOut = -daysSince
                } else {
                    daysOut = resolved.phase.daysOut ?? 0
                }
                return HomeFacts.Race(
                    name: resolved.raceName,
                    meters: resolved.distanceMeters,
                    daysOut: daysOut,
                    goalSeconds: resolved.goal?.finishSeconds
                )
            }
        let breakNote = plan
            .flatMap { TrainingBreakStore.current(forPlan: $0.id, now: now, calendar: calendar) }?
            .coachNote(on: now, calendar: calendar)
        return HomeFacts(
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
                HomeFacts.Session(
                    date: $0.scheduledDate,
                    type: $0.workoutType,
                    meters: $0.targetDistanceMeters,
                    isCompleted: $0.isCompleted
                )
            }
        )
    }
}
