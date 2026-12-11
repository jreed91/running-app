import Foundation
import Testing
@testable import StrideCore

/// The living header's rules: the coach voice's lines (`HomeGreeting`, `HomeVoice`) and the
/// sky it paints (`HomeSky`).
struct HomeVoiceTests {

    private func at(hour: Int, minute: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: 2027, month: 3, day: 17, hour: hour, minute: minute)) ?? .now
    }

    // MARK: Voice

    @Test func voiceChangesTheWordsNotTheMoment() {
        let streak = HomeFacts.Streak(days: 6, ranToday: true)
        let greetings = HomeVoice.allCases.map {
            HomeGreeting.make(now: at(hour: 18), today: .easy, todayDone: true, streak: streak, race: nil, voice: $0)
        }
        #expect(Set(greetings.map(\.topic)) == [.done])
        #expect(Set(greetings.map(\.line)).count == 3)
        // Every voice keeps the fact: the streak's length.
        #expect(greetings.allSatisfy { $0.line.contains("6") })
    }

    @Test func calmIsTheOriginalWording() {
        let tempo = HomeGreeting.make(now: at(hour: 7), today: .tempo, todayDone: false, streak: nil, race: nil)
        #expect(tempo.line == "Tempo today. Comfortably hard.")
        let cheeky = HomeGreeting.make(
            now: at(hour: 7), today: .tempo, todayDone: false, streak: nil, race: nil, voice: .cheeky
        )
        #expect(cheeky.line == "Tempo today. Comfortably hard, emphasis on hard.")
    }

    @Test func everyMomentHasALinePerVoice() {
        for voice in HomeVoice.allCases {
            for type in WorkoutType.allCases where type != .walk {
                #expect(HomeGreeting.line(for: type, voice: voice)?.isEmpty == false)
            }
            #expect(HomeGreeting.line(for: .walk, voice: voice) == nil)
            for condition in HomeSky.Condition.allCases {
                #expect(HomeGreeting.weatherLine(condition, temperature: "9°", voice: voice).contains("9°"))
            }
        }
    }

    @Test func linesAreMomentThenWeatherThenFollowUp() {
        let greeting = HomeGreeting.make(
            now: at(hour: 8),
            today: .longRun,
            todayDone: false,
            streak: nil,
            race: nil,
            weather: (.rain, "12°"),
            voice: .warm
        )
        #expect(greeting.lines.count == 3)
        #expect(greeting.lines[0].hasPrefix("Long run"))
        #expect(greeting.lines[1].contains("12°"))
        #expect(greeting.line(at: 3) == greeting.lines[0])
        #expect(greeting.line(at: -1) == greeting.lines[2])
        // Without weather, two lines.
        let noWeather = HomeGreeting.make(now: at(hour: 8), today: .longRun, todayDone: false, streak: nil, race: nil)
        #expect(noWeather.lines.count == 2)
    }

    @Test func linesHaveNoExclamationMarksOrEmoji() {
        var all: [String] = []
        for voice in HomeVoice.allCases {
            all += WorkoutType.allCases.compactMap { HomeGreeting.line(for: $0, voice: voice) }
            all += HomeSky.Condition.allCases.map { HomeGreeting.weatherLine($0, temperature: "9°", voice: voice) }
            all += [HomeGreeting.Topic.raceDay, .done, .today, .race, .streak, .idle].map {
                HomeGreeting.followUp($0, voice: voice)
            }
            all += [
                HomeGreeting.doneLine(streak: 4, voice: voice), HomeGreeting.doneLine(streak: nil, voice: voice),
                HomeGreeting.raceWeekLine(name: "Half", daysOut: 1, voice: voice),
                HomeGreeting.raceWeekLine(name: "Half", daysOut: 5, voice: voice),
                HomeGreeting.streakLine(days: 3, voice: voice), HomeGreeting.idleLine(voice)
            ]
        }
        for line in all {
            #expect(!line.contains("!"), "\(line)")
            #expect(!line.unicodeScalars.contains { $0.properties.isEmojiPresentation }, "\(line)")
        }
    }

    @Test func voiceStoreDefaultsToWarm() {
        let name = "HomeVoiceTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        #expect(HomeVoiceStore.load(from: defaults) == .warm)
        defaults.set("cheeky", forKey: HomeVoiceStore.key)
        #expect(HomeVoiceStore.load(from: defaults) == .cheeky)
        defaults.set("shouty", forKey: HomeVoiceStore.key)
        #expect(HomeVoiceStore.load(from: defaults) == .warm)
    }

    // MARK: Sky

    @Test func skyFollowsTheClock() {
        #expect(HomeSky.at(at(hour: 7), condition: .clear).phase == .dawn)
        #expect(HomeSky.at(at(hour: 12), condition: .clear).phase == .day)
        #expect(HomeSky.at(at(hour: 18), condition: .clear).phase == .dusk)
        #expect(HomeSky.at(at(hour: 23), condition: .clear).phase == .night)
        #expect(HomeSky.at(at(hour: 4), condition: .clear).phase == .night)
    }

    @Test func sunAndMoonRideTheirArcs() {
        #expect(HomeSky.at(at(hour: 6), condition: .clear).arc == 0)
        #expect(HomeSky.at(at(hour: 13), condition: .clear).arc == 0.5)
        #expect(HomeSky.at(at(hour: 20), condition: .clear).arc == 0)
        #expect(HomeSky.at(at(hour: 1), condition: .clear).arc == 0.5)
        #expect(HomeSky.at(at(hour: 5, minute: 59), condition: .clear).arc < 1)
        #expect(HomeSky.at(at(hour: 12), condition: .clear).showsSun)
        #expect(!HomeSky.at(at(hour: 22), condition: .clear).showsSun)
    }

    @Test func starsOnlyOnAClearNight() {
        #expect(HomeSky.at(at(hour: 23), condition: .clear).showsStars)
        #expect(!HomeSky.at(at(hour: 23), condition: .cloudy).showsStars)
        #expect(!HomeSky.at(at(hour: 12), condition: .clear).showsStars)
    }

    @Test func conditionComesFromTheWeatherSymbol() {
        #expect(HomeSky.Condition(symbol: "sun.max.fill") == .clear)
        #expect(HomeSky.Condition(symbol: "moon.stars") == .clear)
        #expect(HomeSky.Condition(symbol: "cloud.sun.fill") == .cloudy)
        #expect(HomeSky.Condition(symbol: "cloud.drizzle") == .rain)
        #expect(HomeSky.Condition(symbol: "cloud.bolt.rain.fill") == .rain)
        #expect(HomeSky.Condition(symbol: "cloud.snow") == .snow)
        #expect(HomeSky.Condition(symbol: "cloud.fog.fill") == .fog)
    }
}
