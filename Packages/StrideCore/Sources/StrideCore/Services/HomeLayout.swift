import Foundation

// AI-arranged Home (experiment, TestFlight and Debug builds).
//
// A model picks and orders Home's cards from a fixed catalog, writes a short headline for
// each, and writes one note of its own. Today's session, its Start button and the alert
// slot stay pinned above whatever it picks. Every number a card shows still comes from the
// app; the only model-written numbers are in the headlines and the note, and a draft that
// carries a number the facts don't is dropped (headline) or refused (note), the same rule
// as `CoachTipRewriter` and the week review.
//
// Pure: the facts are built in the app, the request is `AICoachService.writeHomeLayout`.

// MARK: - Catalog

/// The cards the model can place below today's session.
public enum HomeCardKind: String, Codable, CaseIterable, Sendable {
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
    /// Conditions now where the runner usually runs (new with the AI Home).
    case weather
    /// The runner's most recent run, opening its detail (new with the AI Home).
    case lastRun = "last_run"
    /// This morning's readiness from HRV, resting heart rate and sleep.
    case readiness
    /// Days in a row with a run.
    case streak
    /// This month's distance so far, against last month by the same date.
    case month
    /// The one card the model writes entirely.
    case note

    /// What the model is told the card shows. English, like every coach prompt.
    public var promptDescription: String {
        switch self {
        case .weekSummary: return "this week's distance so far against the plan's target; tapping opens the plan"
        case .nextUp: return "the next planned session after today's"
        case .raceCountdown: return "countdown to the goal race; tapping opens the race hub"
        case .coachTip: return "today's coach tip"
        case .trainingBreak:
            return "the training break the runner set (ill, injured or away) and how the plan eases back"
        case .yearRecap: return "the runner's year in running, a shareable recap"
        case .weather: return "the weather now where the runner usually runs"
        case .lastRun: return "a recap of the runner's most recent run; tapping opens it"
        case .readiness: return "this morning's readiness score from heart-rate variability, resting heart rate and sleep"
        case .streak: return "how many days in a row the runner has run, and whether today's run keeps it going"
        case .month: return "this month's distance so far against last month by the same date"
        case .note: return "a short note you write yourself (see below)"
        }
    }
}

// MARK: - Facts

/// What the app knows about the runner right now: summaries only. No routes, no
/// coordinates, no heart-rate samples.
public struct HomeLayoutFacts: Sendable, Equatable {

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
    /// Runs in the last ``HomeLayout/recentRunDays`` days, any order. Walks excluded by the caller.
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
    /// The catalog cards that have something to show right now. ``HomeCardKind/note`` is
    /// always offered and need not be listed.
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

    /// The offered cards with the note, in catalog order.
    public var offeredWithNote: [HomeCardKind] {
        HomeCardKind.allCases.filter { $0 == .note || offered.contains($0) }
    }
}

// MARK: - Model output

/// The layout as a model wrote it, before anything has checked it.
public struct HomeLayoutDraft: Sendable, Equatable {
    public struct Card: Sendable, Equatable {
        public let id: String
        public let headline: String

        public init(id: String, headline: String) {
            self.id = id
            self.headline = headline
        }
    }

    public let reasoning: String
    public let cards: [Card]
    public let noteTitle: String
    public let noteBody: String

    public init(reasoning: String, cards: [Card], noteTitle: String, noteBody: String) {
        self.reasoning = reasoning
        self.cards = cards
        self.noteTitle = noteTitle
        self.noteBody = noteBody
    }
}

/// A checked layout, as Home draws it and the cache keeps it.
public struct HomeLayout: Codable, Sendable, Equatable {

    public struct Card: Codable, Sendable, Equatable {
        public let kind: HomeCardKind
        /// Nil when the model's headline failed its check; the card still shows.
        public let headline: String?

        public init(kind: HomeCardKind, headline: String?) {
            self.kind = kind
            self.headline = headline
        }
    }

    public struct Note: Codable, Sendable, Equatable {
        public let title: String
        public let body: String

        public init(title: String, body: String) {
            self.title = title
            self.body = body
        }
    }

    /// In order. Holds ``HomeCardKind/note`` only when ``note`` is set.
    public let cards: [Card]
    public let note: Note?
    /// The model's own account of the order, for the debug sheet.
    public let reasoning: String
    public let generatedAt: Date
    /// Display name of the model that wrote it, e.g. "Apple Intelligence".
    public let modelName: String
    /// ``HomeLayout/fingerprint(of:unit:calendar:)`` of the facts it was written from.
    public let fingerprint: String
    /// The catalog cards that were offered; a card that turns up later is appended.
    public let offered: [HomeCardKind]
    /// The prompt as sent, for the debug sheet.
    public let prompt: String

    public init(
        cards: [Card],
        note: Note?,
        reasoning: String,
        generatedAt: Date,
        modelName: String,
        fingerprint: String,
        offered: [HomeCardKind],
        prompt: String
    ) {
        self.cards = cards
        self.note = note
        self.reasoning = reasoning
        self.generatedAt = generatedAt
        self.modelName = modelName
        self.fingerprint = fingerprint
        self.offered = offered
        self.prompt = prompt
    }
}

// MARK: - HomeLayout

extension HomeLayout {

    public static let recentRunDays = 14
    public static let maximumHeadlineLength = 40
    public static let maximumNoteTitleLength = 48
    public static let maximumNoteBodyLength = 280
    public static let maximumReasoningLength = 600
    /// A failed request is not retried for the same facts sooner than this, so a broken
    /// network or a refusing model doesn't turn every visit to Home into a paid request.
    public static let retryInterval: TimeInterval = 30 * 60

    // MARK: Prompt

    public static let instructions = """
    You are Stride's running coach, arranging the runner's Home screen for right now so it \
    feels alive and personal.

    Today's session and its Start button are always at the top; you arrange the cards \
    below them. Pick the cards from the catalog that matter most today, most useful \
    first, and leave out any that would be noise. Give each card a short headline said to \
    the runner, at most five words, that says why it matters today.

    Always write the note: a short coaching note in your own words. It can be an \
    observation about their recent running, encouragement, something to think about for \
    today's session or the weather, or a question for them to consider. Place it in the \
    card list with the id "note" where it reads best.

    Say "you", use everyday words, and be warm and specific. Use only the facts given. \
    Copy any number, distance or unit exactly as written, and write no other numbers: do \
    not add, subtract, round or convert them. Do not invent runs, paces, heart rates or \
    plans.

    A run's heart rate outranks how it felt. When a run was too hard by heart rate, never \
    call its effort right or easy done right, even if it felt easy; say it was too hard. \
    When how it felt and its heart rate disagree, name both.

    No lists, headings or emoji. Give no medical advice, and never mention that you are \
    an AI.
    """

    /// The facts and the catalog as the model reads them.
    public static func prompt(
        for facts: HomeLayoutFacts,
        unit: UnitPreference,
        calendar: Calendar = .current
    ) -> String {
        var sections = [stateLines(for: facts, unit: unit, calendar: calendar)]
        if let weather = facts.weather {
            sections.append(weatherLine(weather, unit: unit))
        }
        if let tip = facts.coachTip {
            sections.append("Today's coach tip says: \(tip)")
        }
        let catalog = facts.offeredWithNote
            .map { kind in
                "- \(kind.rawValue): \(kind.promptDescription)"
                    + cardContent(kind, facts: facts, unit: unit, calendar: calendar)
            }
            .joined(separator: "\n")
        sections.append("Cards you can place:\n\(catalog)")
        return "Arrange the Home screen.\n\n" + sections.joined(separator: "\n\n")
    }

    /// Everything but the weather and the time of day: what decides whether a cached
    /// layout is still about the runner's current situation. A new run, a plan edit, a
    /// race change or a card appearing changes it; the temperature does not.
    public static func fingerprint(
        of facts: HomeLayoutFacts,
        unit: UnitPreference,
        calendar: Calendar = .current
    ) -> String {
        stateLines(for: facts, unit: unit, calendar: calendar)
            + "\n" + facts.offeredWithNote.map(\.rawValue).joined(separator: ",")
    }

    static func stateLines(
        for facts: HomeLayoutFacts,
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

    /// What a card shows right now, so its headline is about that and not about a
    /// neighbouring day: Up Next is the session after today's, Last Run the newest run.
    static func cardContent(
        _ kind: HomeCardKind,
        facts: HomeLayoutFacts,
        unit: UnitPreference,
        calendar: Calendar
    ) -> String {
        let today = calendar.startOfDay(for: facts.now)
        switch kind {
        case .nextUp:
            guard let session = facts.nextUp else { return "" }
            var text = " (it shows \(relativeDay(session.date, today: today, calendar: calendar))'s "
                + session.type.displayName
            if let meters = session.meters, meters > 0 { text += ", \(meters.distanceString(unit: unit))" }
            return text + ")"
        case .lastRun:
            guard let run = facts.runs.max(by: { $0.date < $1.date }) else { return "" }
            return " (it shows \(relativeDay(run.date, today: today, calendar: calendar))'s "
                + "\(run.type.displayName), \(run.meters.distanceString(unit: unit)))"
        default:
            return ""
        }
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

    // MARK: Validation

    /// The draft made safe to show, or nil when nothing in it is usable.
    ///
    /// Unknown, repeated and unoffered cards are dropped. A headline that is blank,
    /// overlong or carries a number the prompt doesn't loses its headline, not its card.
    /// The note is all-or-nothing: one bad number and the whole note goes, since it is the
    /// one card the app has no numbers of its own for. A draft left with no cards is nil,
    /// which keeps the previous layout (or the classic Home) on screen.
    public static func validated(
        _ draft: HomeLayoutDraft,
        facts: HomeLayoutFacts,
        unit: UnitPreference,
        modelName: String,
        calendar: Calendar = .current
    ) -> HomeLayout? {
        let source = prompt(for: facts, unit: unit, calendar: calendar)
        let allowed = normalizedNumbers(in: source)
        let offered = Set(facts.offeredWithNote)

        let note = checkedNote(title: draft.noteTitle, body: draft.noteBody, allowed: allowed)

        var seen: Set<HomeCardKind> = []
        var cards: [Card] = []
        for pick in draft.cards {
            let id = pick.id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard let kind = HomeCardKind(rawValue: id), offered.contains(kind), !seen.contains(kind) else { continue }
            if kind == .note && note == nil { continue }
            seen.insert(kind)
            cards.append(Card(kind: kind, headline: checkedText(
                pick.headline, maxLength: maximumHeadlineLength, allowed: allowed
            )))
        }
        // A good note the model forgot to place goes first: it is the part written for today.
        if note != nil, !seen.contains(.note) {
            cards.insert(Card(kind: .note, headline: nil), at: 0)
        }
        guard !cards.isEmpty else { return nil }

        let reasoning = String(draft.reasoning.trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(maximumReasoningLength))
        return HomeLayout(
            cards: cards,
            note: note,
            reasoning: reasoning,
            generatedAt: facts.now,
            modelName: modelName,
            fingerprint: fingerprint(of: facts, unit: unit, calendar: calendar),
            offered: facts.offered,
            prompt: source
        )
    }

    private static func checkedNote(title: String, body: String, allowed: Set<String>) -> Note? {
        guard let title = checkedText(title, maxLength: maximumNoteTitleLength, allowed: allowed),
              let body = checkedText(body, maxLength: maximumNoteBodyLength, allowed: allowed) else { return nil }
        return Note(title: title, body: body)
    }

    private static func checkedText(_ text: String, maxLength: Int, allowed: Set<String>) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxLength,
              normalizedNumbers(in: trimmed).isSubset(of: allowed) else { return nil }
        return trimmed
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

    // MARK: Refresh and order

    /// Whether `cached` should be replaced: there is none, it was written on an earlier
    /// day, or the runner's situation changed since (a run, a plan edit, a card appearing).
    public static func needsRefresh(
        _ cached: HomeLayout?,
        fingerprint: String,
        now: Date,
        calendar: Calendar = .current
    ) -> Bool {
        guard let cached else { return true }
        return !calendar.isDate(cached.generatedAt, inSameDayAs: now) || cached.fingerprint != fingerprint
    }

    /// The cards to draw from `layout`, given what has something to show now: the
    /// layout's order, minus cards that went away, plus cards that weren't offered when
    /// it was written (they appear at the end until the next refresh places them).
    ///
    /// With `isCurrent` false (written on an earlier day, or before the runner's situation
    /// changed) the order stays but the headlines and the note go: they were written about
    /// that moment, and "Tomorrow: Tempo" read on the morning of the tempo is wrong.
    public func cardsToShow(available: [HomeCardKind], isCurrent: Bool = true) -> [Card] {
        var result = cards.filter { card in
            card.kind == .note ? note != nil && isCurrent : available.contains(card.kind)
        }
        if !isCurrent {
            result = result.map { Card(kind: $0.kind, headline: nil) }
        }
        for kind in available where kind != .note && !offered.contains(kind) {
            result.append(Card(kind: kind, headline: nil))
        }
        return result
    }
}

// MARK: - Store

/// The last checked layout and the last attempt, in this device's `UserDefaults`. A
/// layout is about this device's moment, not something to sync.
public enum HomeLayoutStore {
    /// The Settings switch (TestFlight and Debug builds only).
    public static let enabledKey = "aiHomeLayoutEnabled"
    static let layoutKey = "aiHomeLayout"
    static let attemptKey = "aiHomeLayoutAttempt"

    private struct Attempt: Codable {
        let fingerprint: String
        let date: Date
    }

    public static func load(from defaults: UserDefaults = .standard) -> HomeLayout? {
        guard let data = defaults.data(forKey: layoutKey) else { return nil }
        return try? JSONDecoder().decode(HomeLayout.self, from: data)
    }

    public static func save(_ layout: HomeLayout, in defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(layout) else { return }
        defaults.set(data, forKey: layoutKey)
    }

    /// Notes a request for `fingerprint`, so a failure isn't retried at once.
    public static func recordAttempt(fingerprint: String, at date: Date, in defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(Attempt(fingerprint: fingerprint, date: date)) else { return }
        defaults.set(data, forKey: attemptKey)
    }

    /// False within ``HomeLayout/retryInterval`` of an attempt for the same facts.
    public static func mayAttempt(fingerprint: String, now: Date, in defaults: UserDefaults = .standard) -> Bool {
        guard let data = defaults.data(forKey: attemptKey),
              let attempt = try? JSONDecoder().decode(Attempt.self, from: data),
              attempt.fingerprint == fingerprint else { return true }
        return now.timeIntervalSince(attempt.date) >= HomeLayout.retryInterval
    }

    public static func clear(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: layoutKey)
        defaults.removeObject(forKey: attemptKey)
    }
}
