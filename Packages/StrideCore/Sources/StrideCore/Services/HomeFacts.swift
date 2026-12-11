import Foundation

// What Home knows about the runner right now (`HomeFacts`), the cards it can show
// (`HomeCardKind`), and the facts written out for the Home coach tip's prompt.
//
// The AI-arranged Home that first used these was removed on 2026-12-11 in favour of the
// customizable Home (`CustomHomeLayout`), which shows the same catalog in the runner's order.

// MARK: - Catalog

/// The cards Home can show below today's session: the customizable Home's catalog.
public enum HomeCardKind: String, Codable, CaseIterable, Sendable {
    /// The selected day's session as the hero, with its Start button (2026-12-11: a card,
    /// no longer pinned on the customizable Home).
    case today
    /// Start a free run, Plan a route and the unplanned strength session.
    case startRun = "start_run"
    /// "This week": distance against the week's target, links to Plan.
    case weekSummary = "week"
    /// The next planned session after today's.
    case nextUp = "next_up"
    /// Countdown to the goal race, opens the race hub.
    case raceCountdown = "race"
    /// The top coach tip.
    case coachTip = "coach_tip"
    /// The training break the runner set on the Plan tab.
    case trainingBreak = "break"
    /// The year-in-running recap (December and January).
    case yearRecap = "year_recap"
    /// Conditions now where the runner usually runs.
    case weather
    /// The runner's most recent run, opening its detail.
    case lastRun = "last_run"
    /// This morning's readiness from HRV, resting heart rate and sleep.
    case readiness
    /// Days in a row with a run.
    case streak
    /// This month's distance so far, against last month by the same date.
    case month
    /// Chart: distance a week for the last 8 weeks (`HomeTrends.weeklyDistance`).
    case weeklyDistance = "weekly_distance"
    /// Chart: the days with a run over the last 4 weeks (`HomeTrends.runDays`).
    case runDays = "run_days"
    /// Chart: each week's easy-run pace over the last 8 weeks (`HomeTrends.easyPace`).
    case easyPace = "easy_pace"
}

extension HomeCardKind {
    /// Whether the card can be drawn half width, two to a row: the single-figure cards.
    /// The others need the room for their words.
    /// The day card: the session for the day picked on the living header's calendar, so it
    /// always shows, right under the alerts, and can't be moved or removed. Jacob,
    /// 2026-12-11: "I select another day on the calendar that item always has to show".
    public var isFixed: Bool {
        self == .today
    }

    /// A card that only has something to show some of the time (near a race, on a break,
    /// in December and January). On Home it slots in under the alerts when it wakes, in
    /// catalog order, and the runner doesn't place it: Edit Home keeps it on its own
    /// "Sometimes" shelf. Jacob, 2026-12-11.
    public var isOccasional: Bool {
        switch self {
        case .raceCountdown, .trainingBreak, .yearRecap:
            return true
        case .today, .startRun, .weekSummary, .nextUp, .coachTip, .weather, .lastRun, .readiness, .streak,
             .month, .weeklyDistance, .runDays, .easyPace:
            return false
        }
    }

    public var canBeSmall: Bool {
        switch self {
        case .weather, .readiness, .streak, .month, .weeklyDistance, .runDays, .easyPace:
            return true
        case .today, .startRun, .weekSummary, .nextUp, .raceCountdown, .coachTip, .trainingBreak, .yearRecap,
             .lastRun:
            return false
        }
    }
}

// MARK: - Facts

/// What the app knows about the runner right now: summaries only. No routes, no
/// coordinates, no heart-rate samples.
public struct HomeFacts: Sendable, Equatable {

    public struct Run: Sendable, Equatable {
        public let date: Date
        public let type: WorkoutType
        public let meters: Double
        public let seconds: Double
        public let feel: RunFeel?
        /// What its heart rate says about the effort, by the same rule as the run's coach
        /// page, so the note can't praise an easy run the coach page calls too hard.
        public let effort: RunEffortCheck?

        public init(
            date: Date,
            type: WorkoutType,
            meters: Double,
            seconds: Double,
            feel: RunFeel?,
            effort: RunEffortCheck? = nil
        ) {
            self.date = date
            self.type = type
            self.meters = meters
            self.seconds = seconds
            self.feel = feel
            self.effort = effort
        }
    }

    public struct Session: Sendable, Equatable {
        public let date: Date
        public let type: WorkoutType
        public let meters: Double?
        public let isCompleted: Bool

        public init(date: Date, type: WorkoutType, meters: Double?, isCompleted: Bool) {
            self.date = date
            self.type = type
            self.meters = meters
            self.isCompleted = isCompleted
        }
    }

    /// Days in a row with a run, ending today or yesterday.
    public struct Streak: Sendable, Equatable {
        public let days: Int
        public let ranToday: Bool

        public init(days: Int, ranToday: Bool) {
            self.days = days
            self.ranToday = ranToday
        }
    }

    /// Running this calendar month so far.
    public struct Month: Sendable, Equatable {
        public let meters: Double
        public let runs: Int
        /// Last month's distance up to the same day of the month; nil when the runs Home
        /// holds don't reach back that far.
        public let lastMonthToDateMeters: Double?

        public init(meters: Double, runs: Int, lastMonthToDateMeters: Double?) {
            self.meters = meters
            self.runs = runs
            self.lastMonthToDateMeters = lastMonthToDateMeters
        }

        /// This month so far from runs given as date and distance, or nil without a run
        /// this month. `coversFrom` is the oldest date the runs are complete from: last
        /// month's figure is left out when it doesn't reach back to last month's start.
        public static func from(
            runs: [(date: Date, meters: Double)],
            coversFrom: Date,
            now: Date,
            calendar: Calendar = .current
        ) -> Month? {
            guard let monthStart = calendar.dateInterval(of: .month, for: now)?.start,
                  let lastStart = calendar.date(byAdding: .month, value: -1, to: monthStart) else { return nil }
            let thisMonth = runs.filter { $0.date >= monthStart && $0.date <= now }
            guard !thisMonth.isEmpty else { return nil }
            let day = calendar.component(.day, from: now)
            // The same point last month, capped at its end (31 March against February).
            let sameDay = calendar.date(byAdding: .day, value: day, to: lastStart).map { min($0, monthStart) }
                ?? monthStart
            let last: Double? = coversFrom <= lastStart
                ? runs.filter { $0.date >= lastStart && $0.date < sameDay }.reduce(0) { $0 + $1.meters }
                : nil
            return Month(
                meters: thisMonth.reduce(0) { $0 + $1.meters },
                runs: thisMonth.count,
                lastMonthToDateMeters: last
            )
        }
    }

    public struct Race: Sendable, Equatable {
        public let name: String
        public let meters: Double
        /// Days until race day; negative once it has been run.
        public let daysOut: Int
        public let goalSeconds: Double?

        public init(name: String, meters: Double, daysOut: Int, goalSeconds: Double?) {
            self.name = name
            self.meters = meters
            self.daysOut = daysOut
            self.goalSeconds = goalSeconds
        }
    }

    public let now: Date
    /// Runs in the last ``HomeFactsPrompt/recentRunDays`` days, any order. Walks excluded by the caller.
    public let runs: [Run]
    /// This week's planned sessions; empty without a plan.
    public let week: [Session]
    public let race: Race?
    /// Conditions near now, where the runner usually runs. Never the location itself.
    public let weather: WorkoutWeather?
    /// A line about the training break, from `TrainingBreak.coachNote(on:)`.
    public let breakNote: String?
    /// The coach tip's text, when the tip card is offered.
    public let coachTip: String?
    /// The catalog cards that have something to show right now.
    public let offered: [HomeCardKind]
    /// This morning's readiness as the AI Coach reads it (`RecoveryReadiness.promptSummary`).
    public let readiness: String?
    public let streak: Streak?
    public let month: Month?
    /// The session the Up Next card shows (the one after today's), so the model's
    /// headline over it names that session and not another day's.
    public let nextUp: Session?

    public init(
        now: Date,
        runs: [Run],
        week: [Session],
        race: Race?,
        weather: WorkoutWeather?,
        breakNote: String?,
        coachTip: String?,
        offered: [HomeCardKind],
        readiness: String? = nil,
        streak: Streak? = nil,
        month: Month? = nil,
        nextUp: Session? = nil
    ) {
        self.now = now
        self.runs = runs
        self.week = week
        self.race = race
        self.weather = weather
        self.breakNote = breakNote
        self.coachTip = coachTip
        self.offered = offered
        self.readiness = readiness
        self.streak = streak
        self.month = month
        self.nextUp = nextUp
    }

}

// MARK: - Prompt text

/// The facts written out for a coach prompt (the Home coach tip reads them), and the
/// number check every model-written Home line goes through.
public enum HomeFactsPrompt {

    /// How far back the runs in ``HomeFacts`` reach.
    public static let recentRunDays = 14
    /// A failed request is not retried for the same facts sooner than this, so a broken
    /// network or a refusing model doesn't turn every visit to Home into a paid request.
    public static let retryInterval: TimeInterval = 30 * 60

    static func stateLines(
        for facts: HomeFacts,
        unit: UnitPreference,
        calendar: Calendar
    ) -> String {
        let today = calendar.startOfDay(for: facts.now)
        var lines: [String] = []
        lines.append("Today: \(weekdayName(facts.now, calendar: calendar))")

        let runs = facts.runs.sorted { $0.date > $1.date }
        if runs.isEmpty {
            lines.append("Runs in the last \(recentRunDays) days: none")
        } else {
            lines.append("Runs in the last \(recentRunDays) days, newest first:")
            for run in runs {
                var line = "- \(relativeDay(run.date, today: today, calendar: calendar)): "
                    + "\(run.type.displayName), \(run.meters.distanceString(unit: unit)) "
                    + "in \(run.seconds.durationString)"
                if run.meters > 0 {
                    line += ", pace \((run.seconds / (run.meters / 1_000)).paceString(unit: unit))"
                }
                if let feel = run.feel { line += ", felt \(feel.promptName)" }
                if let effort = run.effort { line += effortClause(effort, type: run.type) }
                lines.append(line)
            }
        }

        if facts.week.isEmpty {
            lines.append("Training plan this week: none")
        } else {
            lines.append("Plan this week:")
            for session in facts.week.sorted(by: { $0.date < $1.date }) {
                var line = "- \(relativeDay(session.date, today: today, calendar: calendar)): "
                    + session.type.displayName
                if let meters = session.meters, meters > 0 {
                    line += ", \(meters.distanceString(unit: unit))"
                }
                if session.isCompleted {
                    line += ", done"
                } else if calendar.startOfDay(for: session.date) < today {
                    line += ", missed"
                }
                lines.append(line)
            }
        }

        if let race = facts.race {
            var line = "Goal race: \(race.name), \(race.meters.distanceString(unit: unit)), "
            switch race.daysOut {
            case 0: line += "today"
            case 1: line += "tomorrow"
            case let days where days > 1: line += "in \(days) days"
            default: line += "already run"
            }
            if let goal = race.goalSeconds { line += ", goal time \(goal.durationString)" }
            lines.append(line)
        }
        if let breakNote = facts.breakNote {
            lines.append("Training break: \(breakNote)")
        }
        if let readiness = facts.readiness {
            lines.append(readiness)
        }
        if let streak = facts.streak {
            lines.append("Run streak: \(streak.days) days in a row, "
                + (streak.ranToday ? "already run today" : "not run yet today"))
        }
        if let month = facts.month {
            var line = "This month so far: \(month.meters.distanceString(unit: unit)) in \(month.runs) "
                + (month.runs == 1 ? "run" : "runs")
            if let last = month.lastMonthToDateMeters {
                line += "; last month by the same date: \(last.distanceString(unit: unit))"
            }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    /// The heart-rate read of a run, as the run's coach page reads it.
    private static func effortClause(_ effort: RunEffortCheck, type: WorkoutType) -> String {
        let share = ", heart rate \(effort.hardEffortPercent)% of the time at a hard effort or harder"
        guard effort.ranTooHard else {
            return share + " (zones estimated from age, so possibly reading high)"
        }
        let name = type.displayName.lowercased()
        let session = name.hasSuffix("run") ? name : name + " run"
        return share + ", so by heart rate this \(session) was run too hard"
    }

    static func weatherLine(_ weather: WorkoutWeather, unit: UnitPreference) -> String {
        "Weather now where they usually run: \(weather.conditionDescription), "
            + "\(weather.temperatureString(unit: unit)), feels like \(weather.feelsLikeString(unit: unit)), "
            + "wind \(weather.windString(unit: unit))"
    }

    private static func relativeDay(_ date: Date, today: Date, calendar: Calendar) -> String {
        let day = calendar.startOfDay(for: date)
        let offset = calendar.dateComponents([.day], from: today, to: day).day ?? 0
        switch offset {
        case 0: return "today"
        case 1: return "tomorrow"
        case -1: return "yesterday"
        default: return weekdayName(date, calendar: calendar) + (offset < 0 ? " (\(-offset) days ago)" : "")
        }
    }

    private static func weekdayName(_ date: Date, calendar: Calendar) -> String {
        let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        let index = calendar.component(.weekday, from: date) - 1
        return names.indices.contains(index) ? names[index] : ""
    }

    /// Digit-written numbers compared by value, so "24 km" matches "24.0 km". Times and
    /// paces ("5:12") stay as written. Same reading as the week review's check.
    public static func normalizedNumbers(in text: String) -> Set<String> {
        Set(CoachTipRewriter.numbers(in: text).map { number in
            guard !number.contains(":"),
                  let value = Double(number.replacingOccurrences(of: ",", with: "")) else { return number }
            return String(format: "%g", value)
        })
    }
}
