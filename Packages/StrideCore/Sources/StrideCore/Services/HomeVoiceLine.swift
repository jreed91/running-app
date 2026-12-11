import Foundation

// The living header's headline and line, written by the AI Coach in the runner's voice.
//
// `HomeGreeting`'s rules still decide what today is about (race day, the run done, today's
// session, race week, the streak, an open day) and write a line for it. The model gets that
// line as its brief, plus Home's facts, and writes one line of its own in the chosen voice.
//
// The checks are what keep that safe, and the rules' line shows whenever one fails:
// - One or two short sentences, at most ``HomeVoiceLine/maximumLength`` characters, no line
//   breaks, no emoji, no exclamation marks.
// - The headline (in place of "Good morning") is one to four words, at most
//   ``HomeVoiceLine/maximumTitleLength`` characters, under the same rules. A headline that
//   fails leaves the rules' greeting above a line that passed.
// - Every number has to be in what the model was given (the facts and the rules' line).
// - Cheeky never touches the runner's body, weight, pace or a missed run: a word list
//   catches the obvious ones.
//
// Pure: the request is `AICoachService.writeHomeVoiceLine`.

/// What the model wrote, before the checks.
public struct HomeVoiceLineDraft: Sendable, Equatable {
    public let title: String
    public let line: String

    public init(title: String, line: String) {
        self.title = title
        self.line = line
    }
}

/// A checked line, as the header draws it and the cache keeps it.
public struct HomeVoiceLine: Codable, Sendable, Equatable {
    /// The headline in place of the rules' greeting; nil when the model's failed the
    /// checks (or the line was cached before headlines were written).
    public let title: String?
    public let line: String
    public let generatedAt: Date
    /// Display name of the model that wrote it, e.g. "Apple Intelligence".
    public let modelName: String
    /// ``HomeVoiceLine/fingerprint(facts:greeting:voice:unit:calendar:)`` of what it was written from.
    public let fingerprint: String

    public init(title: String? = nil, line: String, generatedAt: Date, modelName: String, fingerprint: String) {
        self.title = title
        self.line = line
        self.generatedAt = generatedAt
        self.modelName = modelName
        self.fingerprint = fingerprint
    }
}

// MARK: - Writing

extension HomeVoiceLine {

    public static let maximumLength = 110
    public static let maximumTitleLength = 24

    /// Words a Cheeky line may not use: they joke about the runner rather than the couch.
    static let cheekyOffLimits = [
        "weight", "fat", "belly", "body", "slow", "slowpoke", "lazy", "missed", "skipped", "skip",
        "out of shape", "unfit", "excuse", "guilt"
    ]

    /// The model's instructions for `voice`.
    public static func instructions(for voice: HomeVoice) -> String {
        """
        You write the headline and the one short line under it at the top of a runner's \
        Home screen, in Stride, a running app. The app tells you what today is about and \
        gives its own plain headline (a greeting such as "Good morning") and line for it; \
        write better ones of your own about the same thing, specific to this runner and \
        this time of day.

        \(voiceGuide(voice))

        The headline is one to four words, under 24 characters, with no full stop: a \
        greeting for the moment or what the day is about. The line is one or two short \
        sentences, under 110 characters in all. Say "you". Use only \
        the facts given: copy any number exactly as written and write no other numbers. Do \
        not invent runs, paces or plans. No emoji, no exclamation marks, no lists, no advice \
        about health or injury, and never mention that you are an AI.
        """
    }

    static func voiceGuide(_ voice: HomeVoice) -> String {
        switch voice {
        case .calm:
            return "Voice: calm. Plain and factual, like a good coach's note. No jokes."
        case .warm:
            return "Voice: warm. Encouraging and specific, the friend who noticed what you did. "
                + "Kind, never gushing."
        case .cheeky:
            return "Voice: cheeky. Dry humour at the expense of the couch, the weather or the plan, "
                + "never the runner. Never joke about their body, weight, pace, or a run they missed "
                + "or skipped, and never give advice."
        }
    }

    /// The brief and the facts as the model reads them.
    public static func prompt(
        facts: HomeFacts,
        greeting: HomeGreeting,
        unit: UnitPreference,
        calendar: Calendar = .current
    ) -> String {
        var sections = [
            "Today is about: \(brief(greeting.topic))\nThe app's own headline: \(greeting.title)"
                + "\nThe app's own line: \(greeting.line)",
            HomeFactsPrompt.stateLines(for: facts, unit: unit, calendar: calendar)
        ]
        if let weather = facts.weather {
            sections.append(HomeFactsPrompt.weatherLine(weather, unit: unit))
        }
        return "Write the headline and line for now.\n\n" + sections.joined(separator: "\n\n")
    }

    static func brief(_ topic: HomeGreeting.Topic) -> String {
        switch topic {
        case .raceDay: return "race day."
        case .done: return "today's run is done."
        case .today: return "today's planned session, still to do."
        case .race: return "the race is this week."
        case .streak: return "a running streak they haven't added to today."
        case .idle: return "an open day with nothing planned."
        }
    }

    /// What decides whether a cached line still fits: the moment, the rules' greeting and
    /// line, the voice and the runner's situation. The greeting changes with the time of day,
    /// so a headline written for the morning isn't shown in the evening. Not the weather,
    /// which changes all day.
    public static func fingerprint(
        facts: HomeFacts,
        greeting: HomeGreeting,
        voice: HomeVoice,
        unit: UnitPreference,
        calendar: Calendar = .current
    ) -> String {
        [
            voice.rawValue,
            greeting.topic.rawValue,
            greeting.title,
            greeting.line,
            HomeFactsPrompt.stateLines(for: facts, unit: unit, calendar: calendar)
        ].joined(separator: "\n--\n")
    }

    // MARK: Validation

    /// The draft made safe to show, or nil, which leaves the rules' greeting and line on
    /// screen. The headline is checked on its own: one that fails is dropped (the rules'
    /// greeting shows) and the line still shows.
    public static func validated(
        _ draft: HomeVoiceLineDraft,
        facts: HomeFacts,
        greeting: HomeGreeting,
        voice: HomeVoice,
        unit: UnitPreference,
        modelName: String,
        calendar: Calendar = .current
    ) -> HomeVoiceLine? {
        let allowed = allowedNumbers(facts: facts, greeting: greeting, unit: unit, calendar: calendar)
        guard let line = checked(draft.line, maximum: maximumLength, voice: voice, allowed: allowed) else {
            return nil
        }
        var title = checked(draft.title, maximum: maximumTitleLength, voice: voice, allowed: allowed)
        if let headline = title {
            // A headline, not a sentence: no full stop, and at most four words.
            let trimmed = headline.hasSuffix(".") && !headline.hasSuffix("...") ? String(headline.dropLast()) : headline
            title = trimmed.split(separator: " ").count <= 4 ? trimmed : nil
        }
        return HomeVoiceLine(
            title: title,
            line: line,
            generatedAt: facts.now,
            modelName: modelName,
            fingerprint: fingerprint(facts: facts, greeting: greeting, voice: voice, unit: unit, calendar: calendar)
        )
    }

    /// The line alone (no headline), as `validated(_:facts:greeting:voice:unit:modelName:calendar:)`
    /// checks it.
    public static func validated(
        _ draft: String,
        facts: HomeFacts,
        greeting: HomeGreeting,
        voice: HomeVoice,
        unit: UnitPreference,
        modelName: String,
        calendar: Calendar = .current
    ) -> HomeVoiceLine? {
        validated(
            HomeVoiceLineDraft(title: "", line: draft),
            facts: facts,
            greeting: greeting,
            voice: voice,
            unit: unit,
            modelName: modelName,
            calendar: calendar
        )
    }

    /// Every number the model was given: the facts, the rules' greeting and line, the weather.
    static func allowedNumbers(
        facts: HomeFacts,
        greeting: HomeGreeting,
        unit: UnitPreference,
        calendar: Calendar
    ) -> Set<String> {
        var given = HomeFactsPrompt.stateLines(for: facts, unit: unit, calendar: calendar)
            + "\n" + greeting.title + "\n" + greeting.line
        if let weather = facts.weather {
            given += "\n" + HomeFactsPrompt.weatherLine(weather, unit: unit)
        }
        return HomeFactsPrompt.normalizedNumbers(in: given)
    }

    /// One piece of text made safe to show, or nil: trimmed and unquoted, within `maximum`
    /// characters, one line, no exclamation marks or emoji, only numbers from `allowed`,
    /// and nothing Cheeky may not say.
    static func checked(_ draft: String, maximum: Int, voice: HomeVoice, allowed: Set<String>) -> String? {
        var text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        // A model sometimes wraps its answer in quotes.
        if text.count > 2, let first = text.first, let last = text.last,
           "\"“”'".contains(first), "\"“”'".contains(last) {
            text = String(text.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        }
        guard !text.isEmpty, text.count <= maximum,
              !text.contains(where: \.isNewline),
              !text.contains("!"),
              !text.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation }) else { return nil }

        if voice == .cheeky {
            let lower = text.lowercased()
            let words = Set(lower.split { !$0.isLetter }.map(String.init))
            let touchesTheRunner = cheekyOffLimits.contains { banned in
                banned.contains(" ") ? lower.contains(banned) : words.contains(banned)
            }
            if touchesTheRunner { return nil }
        }
        guard HomeFactsPrompt.normalizedNumbers(in: text).isSubset(of: allowed) else { return nil }
        return text
    }

    /// Whether `cached` should be replaced: there is none, it was written on an earlier day,
    /// or the moment, the voice or the runner's situation changed since.
    public static func needsRefresh(
        _ cached: HomeVoiceLine?,
        fingerprint: String,
        now: Date,
        calendar: Calendar = .current
    ) -> Bool {
        guard let cached else { return true }
        return !calendar.isDate(cached.generatedAt, inSameDayAs: now) || cached.fingerprint != fingerprint
    }
}

// MARK: - What the header shows

/// What the living header draws while the AI Coach's words come and go.
public enum HomeVoiceLineDisplay: Equatable, Sendable {
    /// The AI Coach's headline and line.
    case written(HomeVoiceLine)
    /// A request is on its way: a quiet placeholder rather than the rules' words, which
    /// would show for a moment and then be replaced (Jacob, 2026-12-11: "I always see the
    /// fallback text before the AI one loads").
    case waiting
    /// The rules' greeting and line: AI off, the request failed or is slow.
    case rules
}

extension HomeVoiceLine {

    /// The moment part of a fingerprint (voice, topic, greeting and rules' line), without
    /// the runner's details.
    static func moment(of fingerprint: String) -> String {
        fingerprint.components(separatedBy: "\n--\n").prefix(4).joined(separator: "\n--\n")
    }

    /// What to draw now.
    ///
    /// - A line written for these facts shows.
    /// - A line written today for the same moment shows while a newer one is written: only
    ///   details moved (last night's readiness landing after launch, a run's heart-rate
    ///   read), and its words still fit.
    /// - Otherwise the placeholder while a request is due or on its way, and the rules'
    ///   words once it failed, is throttled, or has taken longer than `isSlow` allows.
    public static func display(
        cached: HomeVoiceLine?,
        fingerprint: String,
        now: Date,
        isRefreshing: Bool,
        mayAttempt: Bool,
        isSlow: Bool,
        calendar: Calendar = .current
    ) -> HomeVoiceLineDisplay {
        if let cached, calendar.isDate(cached.generatedAt, inSameDayAs: now),
           cached.fingerprint == fingerprint || moment(of: cached.fingerprint) == moment(of: fingerprint) {
            return .written(cached)
        }
        if isSlow { return .rules }
        return isRefreshing || mayAttempt ? .waiting : .rules
    }
}

// MARK: - Store

/// The last checked line and the last attempt, in this device's `UserDefaults`.
public enum HomeVoiceLineStore {
    static let lineKey = "aiHomeVoiceLine"
    static let attemptKey = "aiHomeVoiceLineAttempt"

    private struct Attempt: Codable {
        let fingerprint: String
        let date: Date
    }

    public static func load(from defaults: UserDefaults = .standard) -> HomeVoiceLine? {
        guard let data = defaults.data(forKey: lineKey) else { return nil }
        return try? JSONDecoder().decode(HomeVoiceLine.self, from: data)
    }

    public static func save(_ line: HomeVoiceLine, in defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(line) else { return }
        defaults.set(data, forKey: lineKey)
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
}
