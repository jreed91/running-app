import Foundation

/// The line at the top of the customizable Home's living header: a greeting for the time
/// of day and one short remark about the runner's day, written by rules from the app's own
/// numbers. It notices the run already done, the session ahead, the race getting close, the
/// streak.
///
/// The runner's `HomeVoice` (Calm, Warm, Cheeky) changes only the wording, never the facts.
/// With the AI Coach on, `HomeVoiceLine` writes the line instead and this is its fallback
/// and its brief (the `topic` and `line` tell the model what today is about).
/// Pure, so every branch is tested; the view that draws it is `LivingHeaderView`.
public struct HomeGreeting: Equatable, Sendable {
    public let title: String
    public let line: String
    /// What the line is about.
    public let topic: Topic

    public enum Topic: String, Sendable {
        case raceDay, done, today, race, streak, idle
    }

    public init(title: String, line: String, topic: Topic) {
        self.title = title
        self.line = line
        self.topic = topic
    }

    /// The greeting for `now`.
    /// - Parameters:
    ///   - today: today's planned session type, nil without one.
    ///   - todayDone: today's session (or a run, without a plan) is done.
    ///   - streak: days in a row with a run, from `HomeFactsModel.streak`.
    ///   - race: the goal race's name and days until it, when one is set.
    ///   - voice: how the line is worded; Calm is the plain, factual one.
    public static func make(
        now: Date,
        today: WorkoutType?,
        todayDone: Bool,
        streak: HomeFacts.Streak?,
        race: (name: String, daysOut: Int)?,
        voice: HomeVoice = .calm,
        calendar: Calendar = .current
    ) -> HomeGreeting {
        let title = Self.title(hour: calendar.component(.hour, from: now))
        let (topic, line) = moment(today: today, todayDone: todayDone, streak: streak, race: race, voice: voice)
        return HomeGreeting(title: title, line: line, topic: topic)
    }

    /// The most important thing about the day, and its line.
    static func moment(
        today: WorkoutType?,
        todayDone: Bool,
        streak: HomeFacts.Streak?,
        race: (name: String, daysOut: Int)?,
        voice: HomeVoice
    ) -> (Topic, String) {
        if let race, race.daysOut == 0 {
            return (.raceDay, raceDayLine(voice))
        }
        if todayDone {
            if let streak, streak.ranToday, streak.days >= 3 {
                return (.done, doneLine(streak: streak.days, voice: voice))
            }
            return (.done, doneLine(streak: nil, voice: voice))
        }
        if let today, let line = Self.line(for: today, voice: voice) {
            return (.today, line)
        }
        if let race, race.daysOut > 0, race.daysOut <= 7 {
            return (.race, raceWeekLine(name: race.name, daysOut: race.daysOut, voice: voice))
        }
        if let streak, !streak.ranToday {
            return (.streak, streakLine(days: streak.days, voice: voice))
        }
        return (.idle, idleLine(voice))
    }

    static func title(hour: Int) -> String {
        switch hour {
        case 5..<12: return String(localized: "Good morning", comment: "Home greeting, 5:00 to 11:59")
        case 12..<17: return String(localized: "Good afternoon", comment: "Home greeting, 12:00 to 16:59")
        case 17..<22: return String(localized: "Good evening", comment: "Home greeting, 17:00 to 21:59")
        default: return String(localized: "Still up?", comment: "Home greeting, 22:00 to 4:59")
        }
    }
}
