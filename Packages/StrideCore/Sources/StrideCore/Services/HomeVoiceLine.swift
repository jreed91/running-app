import Foundation

// The living header's line, written by the AI Coach in the runner's voice.
//
// `HomeGreeting`'s rules still decide what today is about (race day, the run done, today's
// session, race week, the streak, an open day) and write a line for it. The model gets that
// line as its brief, plus Home's facts, and writes one line of its own in the chosen voice.
//
// The checks are what keep that safe, and the rules' line shows whenever one fails:
// - One or two short sentences, at most ``HomeVoiceLine/maximumLength`` characters, no line
//   breaks, no emoji, no exclamation marks.
// - Every number has to be in what the model was given (the facts and the rules' line).
// - Cheeky never touches the runner's body, weight, pace or a missed run: a word list
//   catches the obvious ones.
//
// Pure: the request is `AICoachService.writeHomeVoiceLine`.

/// A checked line, as the header draws it and the cache keeps it.
public struct HomeVoiceLine: Codable, Sendable, Equatable {
    public let line: String
    public let generatedAt: Date
    /// Display name of the model that wrote it, e.g. "Apple Intelligence".
    public let modelName: String
    /// ``HomeVoiceLine/fingerprint(facts:greeting:voice:unit:calendar:)`` of what it was written from.
    public let fingerprint: String

    public init(line: String, generatedAt: Date, modelName: String, fingerprint: String) {
        self.line = line
        self.generatedAt = generatedAt
        self.modelName = modelName
        self.fingerprint = fingerprint
    }
}

// MARK: - Writing

extension HomeVoiceLine {

    public static let maximumLength = 110

    /// Words a Cheeky line may not use: they joke about the runner rather than the couch.
    static let cheekyOffLimits = [
        "weight", "fat", "belly", "body", "slow", "slowpoke", "lazy", "missed", "skipped", "skip",
        "out of shape", "unfit", "excuse", "guilt"
    ]

    /// The model's instructions for `voice`.
    public static func instructions(for voice: HomeVoice) -> String {
        """
        You write the one short line under the greeting at the top of a runner's Home \
        screen, in Stride, a running app. The app tells you what today is about and gives \
        its own plain line for it; write a better one of your own about the same thing, \
        specific to this runner.

        \(voiceGuide(voice))

        Write one or two short sentences, under 110 characters in all. Say "you". Use only \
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
            "Today is about: \(brief(greeting.topic))\nThe app's own line: \(greeting.line)",
            HomeFactsPrompt.stateLines(for: facts, unit: unit, calendar: calendar)
        ]
        if let weather = facts.weather {
            sections.append(HomeFactsPrompt.weatherLine(weather, unit: unit))
        }
        return "Write today's line.\n\n" + sections.joined(separator: "\n\n")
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

    /// What decides whether a cached line still fits: the moment, the rules' line, the
    /// voice and the runner's situation. Not the weather, which changes all day.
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
            greeting.line,
            HomeFactsPrompt.stateLines(for: facts, unit: unit, calendar: calendar)
        ].joined(separator: "\n--\n")
    }

    // MARK: Validation

    /// The draft made safe to show, or nil, which leaves the rules' line on screen.
    public static func validated(
        _ draft: String,
        facts: HomeFacts,
        greeting: HomeGreeting,
        voice: HomeVoice,
        unit: UnitPreference,
        modelName: String,
        calendar: Calendar = .current
    ) -> HomeVoiceLine? {
        var line = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        // A model sometimes wraps its answer in quotes.
        if line.count > 2, let first = line.first, let last = line.last,
           "\"“”'".contains(first), "\"“”'".contains(last) {
            line = String(line.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        }
        guard !line.isEmpty, line.count <= maximumLength,
              !line.contains(where: \.isNewline),
              !line.contains("!"),
              !line.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation }) else { return nil }

        if voice == .cheeky {
            let lower = line.lowercased()
            let words = Set(lower.split { !$0.isLetter }.map(String.init))
            let touchesTheRunner = cheekyOffLimits.contains { banned in
                banned.contains(" ") ? lower.contains(banned) : words.contains(banned)
            }
            if touchesTheRunner { return nil }
        }

        var given = HomeFactsPrompt.stateLines(for: facts, unit: unit, calendar: calendar) + "\n" + greeting.line
        if let weather = facts.weather {
            given += "\n" + HomeFactsPrompt.weatherLine(weather, unit: unit)
        }
        let allowed = HomeFactsPrompt.normalizedNumbers(in: given)
        guard HomeFactsPrompt.normalizedNumbers(in: line).isSubset(of: allowed) else { return nil }

        return HomeVoiceLine(
            line: line,
            generatedAt: facts.now,
            modelName: modelName,
            fingerprint: fingerprint(facts: facts, greeting: greeting, voice: voice, unit: unit, calendar: calendar)
        )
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
