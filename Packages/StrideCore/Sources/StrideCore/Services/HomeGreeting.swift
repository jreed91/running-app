import Foundation

/// The lines at the top of the customizable Home: a greeting for the time of day and a few
/// short remarks about the runner's day, written by rules from the app's own numbers. It
/// is what gives that Home a voice without a model: it notices the run already done, the
/// session ahead, the race getting close, the streak, the weather.
///
/// The runner's `HomeVoice` (Calm, Warm, Cheeky) changes only the wording, never the facts.
/// The first line is the moment's; a tap on the living header shows the next (`line(at:)`).
/// Pure, so every branch is tested; the view that draws it is `LivingHeaderView`.
public struct HomeGreeting: Equatable, Sendable {
    public let title: String
    /// The moment's line first, then the weather's (when known), then a follow-up. Never empty.
    public let lines: [String]
    /// What the lines are about, for the header's icon.
    public let topic: Topic

    public enum Topic: String, Sendable {
        case raceDay, done, today, race, streak, idle
    }

    public init(title: String, lines: [String], topic: Topic) {
        self.title = title
        self.lines = lines.isEmpty ? [""] : lines
        self.topic = topic
    }

    /// The moment's own line.
    public var line: String { lines[0] }

    /// The line a tap count lands on, cycling.
    public func line(at index: Int) -> String {
        lines[((index % lines.count) + lines.count) % lines.count]
    }

    /// The greeting for `now`.
    /// - Parameters:
    ///   - today: today's planned session type, nil without one.
    ///   - todayDone: today's session (or a run, without a plan) is done.
    ///   - streak: days in a row with a run, from `HomeFactsModel.streak`.
    ///   - race: the goal race's name and days until it, when one is set.
    ///   - weather: the sky and the temperature as the runner reads it ("9°"), when known.
    ///   - voice: how the lines are worded; Calm is the plain, factual one.
    public static func make(
        now: Date,
        today: WorkoutType?,
        todayDone: Bool,
        streak: HomeFacts.Streak?,
        race: (name: String, daysOut: Int)?,
        weather: (condition: HomeSky.Condition, temperature: String)? = nil,
        voice: HomeVoice = .calm,
        calendar: Calendar = .current
    ) -> HomeGreeting {
        let title = Self.title(hour: calendar.component(.hour, from: now))
        let (topic, first) = moment(today: today, todayDone: todayDone, streak: streak, race: race, voice: voice)
        var lines = [first]
        if let weather {
            lines.append(weatherLine(weather.condition, temperature: weather.temperature, voice: voice))
        }
        lines.append(followUp(topic, voice: voice))
        return HomeGreeting(title: title, lines: lines, topic: topic)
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
