import Foundation

/// The line at the top of the customizable Home: a greeting for the time of day and one
/// short remark about the runner's day, written by rules from the app's own numbers. It
/// is what gives that Home a voice without a model: it notices the run already done, the
/// session ahead, the race getting close, the streak.
///
/// Pure, so every branch is tested; the card that draws it is `CustomHomeGreetingCard`.
public struct HomeGreeting: Equatable, Sendable {
    public let title: String
    public let line: String
    /// What the line is about, for its icon.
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
    ///   - streak: days in a row with a run, from `HomeLayoutModel.streak`.
    ///   - race: the goal race's name and days until it, when one is set.
    public static func make(
        now: Date,
        today: WorkoutType?,
        todayDone: Bool,
        streak: HomeLayoutFacts.Streak?,
        race: (name: String, daysOut: Int)?,
        calendar: Calendar = .current
    ) -> HomeGreeting {
        let title = Self.title(hour: calendar.component(.hour, from: now))

        if let race, race.daysOut == 0 {
            return HomeGreeting(
                title: title,
                line: String(localized: "Race day. The work is done, go enjoy it.", comment: "Home greeting on race day"),
                topic: .raceDay
            )
        }
        if todayDone {
            if let streak, streak.ranToday, streak.days >= 3 {
                return HomeGreeting(
                    title: title,
                    line: String(
                        localized: "Day \(streak.days) of your streak, in the bag.",
                        comment: "Home greeting after today's run, with a streak of 3 or more days"
                    ),
                    topic: .done
                )
            }
            return HomeGreeting(
                title: title,
                line: String(localized: "Today's run is in the bag. Feet up.", comment: "Home greeting after today's run"),
                topic: .done
            )
        }
        if let today, let line = Self.line(for: today) {
            return HomeGreeting(title: title, line: line, topic: .today)
        }
        if let race, race.daysOut > 0, race.daysOut <= 7 {
            let line = race.daysOut == 1
                ? String(localized: "\(race.name) is tomorrow. Trust the taper.", comment: "Home greeting the day before the race")
                : String(
                    localized: "\(race.daysOut) days to \(race.name). Trust the taper.",
                    comment: "Home greeting in race week; the number is days until the race"
                )
            return HomeGreeting(title: title, line: line, topic: .race)
        }
        if let streak, !streak.ranToday {
            return HomeGreeting(
                title: title,
                line: String(
                    localized: "\(streak.days) days in a row. Keep it going?",
                    comment: "Home greeting with a running streak the runner hasn't extended today"
                ),
                topic: .streak
            )
        }
        return HomeGreeting(
            title: title,
            line: String(localized: "Nothing planned. Any run counts.", comment: "Home greeting on a day with nothing planned"),
            topic: .idle
        )
    }

    static func title(hour: Int) -> String {
        switch hour {
        case 5..<12: return String(localized: "Good morning", comment: "Home greeting, 5:00 to 11:59")
        case 12..<17: return String(localized: "Good afternoon", comment: "Home greeting, 12:00 to 16:59")
        case 17..<22: return String(localized: "Good evening", comment: "Home greeting, 17:00 to 21:59")
        default: return String(localized: "Still up?", comment: "Home greeting, 22:00 to 4:59")
        }
    }

    /// A remark about today's planned session, nil for a type with nothing to say.
    static func line(for type: WorkoutType) -> String? {
        switch type {
        case .rest:
            return String(localized: "Rest day. Your legs say thanks.", comment: "Home greeting on a planned rest day")
        case .easy:
            return String(localized: "Easy run today. Chatty pace.", comment: "Home greeting on a planned easy run day")
        case .tempo:
            return String(localized: "Tempo today. Comfortably hard.", comment: "Home greeting on a planned tempo day")
        case .interval:
            return String(localized: "Intervals today. Short and sharp.", comment: "Home greeting on a planned interval day")
        case .longRun:
            return String(localized: "Long run today. Settle in.", comment: "Home greeting on a planned long run day")
        case .race:
            return String(localized: "Race day. The work is done, go enjoy it.", comment: "Home greeting on race day")
        case .strength:
            return String(localized: "Strength today. Lift, then rest.", comment: "Home greeting on a planned strength day")
        case .crossTraining:
            return String(localized: "Cross-training today. Mix it up.", comment: "Home greeting on a planned cross-training day")
        case .walk:
            return nil
        }
    }
}
