import Foundation

// The greeting's line tables: one line per moment and voice, in the Route Loop design
// system's "Coach voice" rules. Calm is plain and factual, Warm encourages, Cheeky jokes
// about the couch, the weather and the plan, never about the runner's body, weight, pace
// or a missed run, and it never turns into advice. No emoji, no exclamation marks.
// Health warnings are not written here: the alert slot always speaks Calm.

extension HomeGreeting {

    /// The one of three wordings for `voice`. Autoclosures, so only the chosen one is looked up.
    static func say(
        _ voice: HomeVoice,
        calm: @autoclosure () -> String,
        warm: @autoclosure () -> String,
        cheeky: @autoclosure () -> String
    ) -> String {
        switch voice {
        case .calm: return calm()
        case .warm: return warm()
        case .cheeky: return cheeky()
        }
    }

    // MARK: The moment

    static func raceDayLine(_ voice: HomeVoice) -> String {
        say(
            voice,
            calm: String(localized: "Race day. The work is done, go enjoy it.", comment: "Home greeting on race day"),
            warm: String(
                localized: "Race day. You trained for this one. Go enjoy it.",
                comment: "Home greeting on race day, warm voice"
            ),
            cheeky: String(
                localized: "Race day. The hard part was the training. This is the parade.",
                comment: "Home greeting on race day, cheeky voice"
            )
        )
    }

    /// After today's run; `streak` from three days up.
    static func doneLine(streak: Int?, voice: HomeVoice) -> String {
        if let days = streak {
            return say(
                voice,
                calm: String(
                    localized: "Day \(days) of your streak, in the bag.",
                    comment: "Home greeting after today's run, with a streak of 3 or more days"
                ),
                warm: String(
                    localized: "\(days) days straight. That is a habit now.",
                    comment: "Home greeting after today's run with a streak, warm voice"
                ),
                cheeky: String(
                    localized: "\(days) in a row. The couch has filed a missing persons report.",
                    comment: "Home greeting after today's run with a streak, cheeky voice"
                )
            )
        }
        return say(
            voice,
            calm: String(localized: "Today's run is in the bag. Feet up.", comment: "Home greeting after today's run"),
            warm: String(
                localized: "Run done. Nice work getting out there.",
                comment: "Home greeting after today's run, warm voice"
            ),
            cheeky: String(
                localized: "Run done. Smugness permitted for the rest of the day.",
                comment: "Home greeting after today's run, cheeky voice"
            )
        )
    }

    /// A remark about today's planned session, nil for a type with nothing to say.
    static func line(for type: WorkoutType, voice: HomeVoice = .calm) -> String? {
        switch type {
        case .rest, .easy:
            return restOrEasyLine(for: type, voice: voice)
        case .tempo:
            return say(
                voice,
                calm: String(
                    localized: "Tempo today. Comfortably hard.",
                    comment: "Home greeting on a planned tempo day"
                ),
                warm: String(localized: "Tempo day. Start easy, finish proud.", comment: "Tempo day, warm voice"),
                cheeky: String(
                    localized: "Tempo today. Comfortably hard, emphasis on hard.",
                    comment: "Tempo day, cheeky voice"
                )
            )
        case .interval:
            return say(
                voice,
                calm: String(
                    localized: "Intervals today. Short and sharp.",
                    comment: "Home greeting on a planned interval day"
                ),
                warm: String(
                    localized: "Intervals today. Short, sharp, then you're done.",
                    comment: "Interval day, warm voice"
                ),
                cheeky: String(
                    localized: "Intervals today. The recovery jogs are the best part.",
                    comment: "Interval day, cheeky voice"
                )
            )
        case .longRun:
            return say(
                voice,
                calm: String(
                    localized: "Long run today. Settle in.",
                    comment: "Home greeting on a planned long run day"
                ),
                warm: String(localized: "Long run today. Settle in and enjoy it.", comment: "Long run day, warm voice"),
                cheeky: String(
                    localized: "Long run today. Pack snacks and a podcast.",
                    comment: "Long run day, cheeky voice"
                )
            )
        case .race:
            return raceDayLine(voice)
        case .strength, .crossTraining:
            return crossLine(for: type, voice: voice)
        case .walk:
            return nil
        }
    }

    /// A rest day and an easy day.
    private static func restOrEasyLine(for type: WorkoutType, voice: HomeVoice) -> String {
        if type == .rest {
            return say(
                voice,
                calm: String(
                    localized: "Rest day. Your legs say thanks.",
                    comment: "Home greeting on a planned rest day"
                ),
                warm: String(localized: "Rest day. This is where the fitness lands.", comment: "Rest day, warm voice"),
                cheeky: String(
                    localized: "Rest day. Doing nothing is the assignment. Ace it.",
                    comment: "Rest day, cheeky voice"
                )
            )
        }
        return say(
            voice,
            calm: String(
                localized: "Easy run today. Chatty pace.",
                comment: "Home greeting on a planned easy run day"
            ),
            warm: String(
                localized: "Easy run today. Keep it gentle and enjoy it.",
                comment: "Easy day, warm voice"
            ),
            cheeky: String(
                localized: "Easy run today. If you can't chat, it isn't easy.",
                comment: "Easy day, cheeky voice"
            )
        )
    }

    /// The two sessions that aren't running.
    private static func crossLine(for type: WorkoutType, voice: HomeVoice) -> String {
        if type == .strength {
            return say(
            voice,
            calm: String(
                localized: "Strength today. Lift, then rest.",
                comment: "Home greeting on a planned strength day"
            ),
            warm: String(localized: "Strength today. Strong legs run longer.", comment: "Strength day, warm voice"),
            cheeky: String(
                localized: "Strength today. The weights won't lift themselves.",
                comment: "Strength day, cheeky voice"
            )
        )
    }
    return say(
            voice,
            calm: String(
                localized: "Cross-training today. Mix it up.",
                comment: "Home greeting on a planned cross-training day"
            ),
            warm: String(
                localized: "Cross-training today. Fitness without the pounding.",
                comment: "Cross-training day, warm voice"
            ),
            cheeky: String(
                localized: "Cross-training today. Running's quieter cousin.",
                comment: "Cross-training day, cheeky voice"
            )
        )
    }

    static func raceWeekLine(name: String, daysOut: Int, voice: HomeVoice) -> String {
        if daysOut == 1 {
            return say(
                voice,
                calm: String(
                    localized: "\(name) is tomorrow. Trust the taper.",
                    comment: "Home greeting the day before the race"
                ),
                warm: String(
                    localized: "\(name) is tomorrow. You're ready.",
                    comment: "Day before the race, warm voice"
                ),
                cheeky: String(
                    localized: "\(name) is tomorrow. Lay out the kit, then stop checking it.",
                    comment: "Day before the race, cheeky voice"
                )
            )
        }
        return say(
            voice,
            calm: String(
                localized: "\(daysOut) days to \(name). Trust the taper.",
                comment: "Home greeting in race week; the number is days until the race"
            ),
            warm: String(
                localized: "\(daysOut) days to \(name). The hard work is banked.",
                comment: "Race week, warm voice; the number is days until the race"
            ),
            cheeky: String(
                localized: "\(daysOut) days to \(name). Taper madness is normal. Resist new shoes.",
                comment: "Race week, cheeky voice; the number is days until the race"
            )
        )
    }

    static func streakLine(days: Int, voice: HomeVoice) -> String {
        say(
            voice,
            calm: String(
                localized: "\(days) days in a row. Keep it going?",
                comment: "Home greeting with a running streak the runner hasn't extended today"
            ),
            warm: String(
                localized: "\(days) days in a row. Fancy making it \(days + 1)?",
                comment: "Streak not yet extended today, warm voice; numbers are days"
            ),
            cheeky: String(
                localized: "\(days) days in a row. The streak is watching.",
                comment: "Streak not yet extended today, cheeky voice"
            )
        )
    }

    static func idleLine(_ voice: HomeVoice) -> String {
        say(
            voice,
            calm: String(
                localized: "Nothing planned. Any run counts.",
                comment: "Home greeting on a day with nothing planned"
            ),
            warm: String(
                localized: "Nothing planned. A short run would still feel good.",
                comment: "Nothing planned, warm voice"
            ),
            cheeky: String(
                localized: "Nothing planned. The couch called. I let it go to voicemail.",
                comment: "Nothing planned, cheeky voice"
            )
        )
    }
}
