import Foundation

// Home's coach tip, written by the AI Coach.
//
// `SmartCoachCards` still runs its rules and works out every amount. What changed is who
// decides what the tip says: the model reads the runner's last two weeks (with the same
// heart-rate read as the run's coach page), this week's plan, the race and the break, plus
// everything the rules noticed, and writes the one tip that matters most today. It can
// take up one of the rules' findings or write its own.
//
// The checks are what keep that safe:
// - Every number in the tip has to be in the facts the model was given. A tip on a rule's
//   finding may also use that finding's numbers; a tip of its own may not use any rule's,
//   so a fuelling amount can't wander onto a different day's advice.
// - A tip on a fuelling finding has to keep every amount that finding gives: "65 g an hour
//   with 450 ml" can be reworded but not dropped to "eat something".
// - Anything that fails leaves the rule's own tip on screen, as on a device without AI.
//
// Pure: the request is `AICoachService.writeHomeCoachTip`.

// MARK: - Model output

/// The tip as a model wrote it, before anything has checked it.
public struct HomeCoachTipDraft: Sendable, Equatable {
    /// A finding's id (a `SmartCoachCard.Kind` raw value), or ``HomeCoachTip/ownTopic``.
    public let topic: String
    public let title: String
    public let message: String

    public init(topic: String, title: String, message: String) {
        self.topic = topic
        self.title = title
        self.message = message
    }
}

/// A checked tip, as Home draws it and the cache keeps it.
public struct HomeCoachTip: Codable, Sendable, Equatable {
    /// The finding it is about (a `SmartCoachCard.Kind` raw value), or ``ownTopic``.
    public let topic: String
    public let title: String
    public let message: String
    public let generatedAt: Date
    /// Display name of the model that wrote it, e.g. "Apple Intelligence".
    public let modelName: String
    /// ``HomeCoachTip/fingerprint(facts:findings:unit:calendar:)`` of what it was written from.
    public let fingerprint: String

    public init(
        topic: String,
        title: String,
        message: String,
        generatedAt: Date,
        modelName: String,
        fingerprint: String
    ) {
        self.topic = topic
        self.title = title
        self.message = message
        self.generatedAt = generatedAt
        self.modelName = modelName
        self.fingerprint = fingerprint
    }

    /// What Home draws for a tip.
    public enum Content: Sendable, Equatable {
        /// One of the rules' findings in the model's words. Keeps the finding's kind,
        /// tone, glance and working, so its icon and "How this was worked out" stay.
        case finding(SmartCoachCard)
        /// A tip the model wrote about something no rule covers.
        case own(title: String, message: String)
    }
}

// MARK: - Writing

extension HomeCoachTip {

    /// The topic of a tip that takes up none of the findings.
    public static let ownTopic = "own"
    /// How many of the rules' findings the model reads, best first.
    public static let maximumFindings = 4
    public static let maximumTitleLength = 60
    public static let maximumMessageLength = 360

    public static let instructions = """
    You are Stride's running coach, writing the one coaching tip at the top of the \
    runner's Home screen today.

    You get the runner's recent running, this week's plan and anything else the app \
    knows, then the things the app's own checks noticed, best first, each with an id. \
    Decide the single most useful thing to tell this runner today. Often that is one of \
    the things the app noticed: then set topic to its id and give its advice in your own \
    words, keeping every amount and unit it gives. When something in their running \
    matters more than any of those, or the app noticed nothing, write a tip of your own \
    about it and set topic to "own". A tip of your own gives no food, drink or fuelling \
    amounts.

    Lead with what to do. Say "you", use everyday words, be warm and specific to this \
    runner, and keep each sentence to one idea. Keep the title under six words and the \
    message to two or three short sentences.

    Use only the facts given. Copy any number, distance, pace or unit exactly as written, \
    and write no other numbers: do not add, subtract, round or convert them. Do not invent \
    runs, paces, heart rates, foods or plans.

    A run's heart rate outranks how it felt. When a run was too hard by heart rate, never \
    call its effort right or easy done right, even if it felt easy; say it was too hard. \
    When how it felt and its heart rate disagree, name both.

    No lists, headings or emoji. Give no medical advice, and never mention that you are \
    an AI.
    """

    /// The findings the model reads: at most ``maximumFindings``, one per kind.
    public static func findings(_ cards: [SmartCoachCard]) -> [SmartCoachCard] {
        var seen: Set<SmartCoachCard.Kind> = []
        return Array(cards.filter { seen.insert($0.kind).inserted }.prefix(maximumFindings))
    }

    /// The facts and the findings as the model reads them.
    public static func prompt(
        facts: HomeFacts,
        findings cards: [SmartCoachCard],
        unit: UnitPreference,
        calendar: Calendar = .current
    ) -> String {
        var sections = [HomeFactsPrompt.stateLines(for: facts, unit: unit, calendar: calendar)]
        if let weather = facts.weather {
            sections.append(HomeFactsPrompt.weatherLine(weather, unit: unit))
        }
        let noticed = findings(cards)
        if noticed.isEmpty {
            sections.append("The app's checks noticed nothing in particular today.")
        } else {
            let blocks = noticed.map { card in
                "id: \(card.kind.rawValue)\ntopic: \(card.category.rawValue)\n"
                    + "title: \(card.title)\nmessage: \(card.message)"
            }
            sections.append("What the app's checks noticed, best first:\n\n" + blocks.joined(separator: "\n\n"))
        }
        return "Write today's coach tip.\n\n" + sections.joined(separator: "\n\n")
    }

    /// Everything but the weather: what decides whether a cached tip is still about the
    /// runner's situation. A run, a plan edit, a race change or a finding changing its
    /// text changes it; the temperature does not.
    public static func fingerprint(
        facts: HomeFacts,
        findings cards: [SmartCoachCard],
        unit: UnitPreference,
        calendar: Calendar = .current
    ) -> String {
        let noticed = findings(cards).map { "\($0.kind.rawValue)\n\($0.title)\n\($0.message)" }
        return ([HomeFactsPrompt.stateLines(for: facts, unit: unit, calendar: calendar)] + noticed)
            .joined(separator: "\n--\n")
    }

    // MARK: Validation

    /// The draft made safe to show, or nil, which leaves the rule's own tip on screen.
    ///
    /// Nil when the topic names no finding, the text is blank or overlong, a number
    /// isn't in what the model was given (the facts, plus the chosen finding's own text),
    /// or a fuelling finding's amount went missing.
    public static func validated(
        _ draft: HomeCoachTipDraft,
        facts: HomeFacts,
        findings cards: [SmartCoachCard],
        unit: UnitPreference,
        modelName: String,
        calendar: Calendar = .current
    ) -> HomeCoachTip? {
        let noticed = findings(cards)
        let topic = draft.topic.trimmingCharacters(in: .whitespacesAndNewlines)
        let finding = noticed.first { $0.kind.rawValue == topic }
        guard topic == ownTopic || finding != nil else { return nil }

        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let message = draft.message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= maximumTitleLength,
              !message.isEmpty, message.count <= maximumMessageLength else { return nil }

        var situation = HomeFactsPrompt.stateLines(for: facts, unit: unit, calendar: calendar)
        if let weather = facts.weather {
            situation += "\n" + HomeFactsPrompt.weatherLine(weather, unit: unit)
        }
        var allowed = HomeFactsPrompt.normalizedNumbers(in: situation)
        let written = HomeFactsPrompt.normalizedNumbers(in: title + "\n" + message)
        if let finding {
            let own = HomeFactsPrompt.normalizedNumbers(in: finding.title + "\n" + finding.message)
            allowed.formUnion(own)
            // Fuelling advice keeps every amount the rules worked out.
            if finding.category == .nutrition, !own.isSubset(of: written) { return nil }
        }
        guard written.isSubset(of: allowed) else { return nil }

        return HomeCoachTip(
            topic: topic,
            title: title,
            message: message,
            generatedAt: facts.now,
            modelName: modelName,
            fingerprint: fingerprint(facts: facts, findings: cards, unit: unit, calendar: calendar)
        )
    }

    // MARK: Showing

    /// What to draw for this tip against the findings now, or nil when the finding it
    /// was written about has gone (or changed), so the rule's tip shows instead.
    public func content(findings cards: [SmartCoachCard]) -> Content? {
        guard topic != Self.ownTopic else { return .own(title: title, message: message) }
        guard let card = Self.findings(cards).first(where: { $0.kind.rawValue == topic }) else { return nil }
        return .finding(SmartCoachCard(
            kind: card.kind,
            title: title,
            message: message,
            glance: card.glance,
            tone: card.tone,
            score: card.score,
            derivation: card.derivation,
            expiresAt: card.expiresAt
        ))
    }

    /// Whether `cached` should be replaced: there is none, it was written on an earlier
    /// day, or the runner's situation changed since.
    public static func needsRefresh(
        _ cached: HomeCoachTip?,
        fingerprint: String,
        now: Date,
        calendar: Calendar = .current
    ) -> Bool {
        guard let cached else { return true }
        return !calendar.isDate(cached.generatedAt, inSameDayAs: now) || cached.fingerprint != fingerprint
    }
}

// MARK: - Store

/// The last checked tip and the last attempt, in this device's `UserDefaults`: it is about this device's moment, not something to sync.
public enum HomeCoachTipStore {
    static let tipKey = "aiHomeCoachTip"
    static let attemptKey = "aiHomeCoachTipAttempt"

    private struct Attempt: Codable {
        let fingerprint: String
        let date: Date
    }

    public static func load(from defaults: UserDefaults = .standard) -> HomeCoachTip? {
        guard let data = defaults.data(forKey: tipKey) else { return nil }
        return try? JSONDecoder().decode(HomeCoachTip.self, from: data)
    }

    public static func save(_ tip: HomeCoachTip, in defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(tip) else { return }
        defaults.set(data, forKey: tipKey)
    }

    /// Notes a request for `fingerprint`, so a failure isn't retried at once.
    public static func recordAttempt(fingerprint: String, at date: Date, in defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(Attempt(fingerprint: fingerprint, date: date)) else { return }
        defaults.set(data, forKey: attemptKey)
    }

    /// False within ``HomeFactsPrompt/retryInterval`` of an attempt for the same facts.
    public static func mayAttempt(fingerprint: String, now: Date, in defaults: UserDefaults = .standard) -> Bool {
        guard let data = defaults.data(forKey: attemptKey),
              let attempt = try? JSONDecoder().decode(Attempt.self, from: data),
              attempt.fingerprint == fingerprint else { return true }
        return now.timeIntervalSince(attempt.date) >= HomeFactsPrompt.retryInterval
    }

    public static func clear(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: tipKey)
        defaults.removeObject(forKey: attemptKey)
    }
}
