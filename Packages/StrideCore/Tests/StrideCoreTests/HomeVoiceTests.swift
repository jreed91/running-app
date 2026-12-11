import Foundation
import Testing
@testable import StrideCore

/// The living header's rules: the coach voice's rule-written lines (`HomeGreeting`,
/// `HomeVoice`), the AI-written line's checks (`HomeVoiceLine`) and the sky (`HomeSky`).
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
        }
    }

    @Test func linesHaveNoExclamationMarksOrEmoji() {
        var all: [String] = []
        for voice in HomeVoice.allCases {
            all += WorkoutType.allCases.compactMap { HomeGreeting.line(for: $0, voice: voice) }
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

    @Test func groundIsLightWhileTheSunIsUp() {
        for phase in HomeSky.Phase.allCases {
            let sky = HomeSky(phase: phase, condition: .clear, arc: 0.5)
            #expect(sky.groundIsLight == (phase != .night))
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

    // MARK: AI-written line

    private func facts(streak: HomeFacts.Streak? = nil) -> HomeFacts {
        HomeFacts(
            now: at(hour: 8),
            runs: [HomeFacts.Run(date: at(hour: 7), type: .easy, meters: 5_000, seconds: 1_800, feel: .easy)],
            week: [],
            race: nil,
            weather: nil,
            breakNote: nil,
            coachTip: nil,
            offered: [],
            streak: streak,
            month: nil
        )
    }

    private func check(_ draft: String, voice: HomeVoice = .warm, streak: Int = 6) -> HomeVoiceLine? {
        let streakFact = HomeFacts.Streak(days: streak, ranToday: true)
        let greeting = HomeGreeting.make(
            now: at(hour: 8), today: .easy, todayDone: true, streak: streakFact, race: nil, voice: voice
        )
        return HomeVoiceLine.validated(
            draft, facts: facts(streak: streakFact), greeting: greeting, voice: voice, unit: .metric, modelName: "Test"
        )
    }

    private func check(
        title: String,
        line: String = "Six days running now.",
        voice: HomeVoice = .warm
    ) -> HomeVoiceLine? {
        let streakFact = HomeFacts.Streak(days: 6, ranToday: true)
        let greeting = HomeGreeting.make(
            now: at(hour: 8), today: .easy, todayDone: true, streak: streakFact, race: nil, voice: voice
        )
        return HomeVoiceLine.validated(
            HomeVoiceLineDraft(title: title, line: line),
            facts: facts(streak: streakFact),
            greeting: greeting,
            voice: voice,
            unit: .metric,
            modelName: "Test"
        )
    }

    @Test func aGoodHeadlinePassesWithoutItsFullStop() {
        #expect(check(title: "Morning, streaker.")?.title == "Morning, streaker")
        #expect(check(title: " \"Day 6, done\" ")?.title == "Day 6, done")
    }

    @Test func aBadHeadlineFallsBackButKeepsTheLine() {
        let drafts = [
            "Up and at it!", "Day 7, done", "Good morning to you, runner", "A very long headline here ok", "", "Hi 🔥"
        ]
        for bad in drafts {
            let checked = check(title: bad)
            #expect(checked?.line == "Six days running now.")
            #expect(checked?.title == nil)
        }
        #expect(check(title: "Slowpoke", voice: .cheeky)?.title == nil)
        // A bad line drops both, whatever the headline.
        #expect(check(title: "Morning", line: "Seven days!") == nil)
    }

    @Test func theTimeOfDayIsInTheFingerprint() {
        let greeting = { (hour: Int) in
            HomeGreeting.make(now: at(hour: hour), today: .easy, todayDone: true, streak: nil, race: nil)
        }
        let morning = HomeVoiceLine.fingerprint(facts: facts(), greeting: greeting(8), voice: .warm, unit: .metric)
        let evening = HomeVoiceLine.fingerprint(facts: facts(), greeting: greeting(19), voice: .warm, unit: .metric)
        #expect(morning != evening)
        let prompt = HomeVoiceLine.prompt(facts: facts(), greeting: greeting(8), unit: .metric)
        #expect(prompt.contains("headline: Good morning"))
    }

    @Test func theHeaderWaitsRatherThanFlashingTheRulesLine() throws {
        let line = try #require(check("Six days running now."))
        let sameMomentNewDetails = line.fingerprint + "\nReadiness: ready"
        let display = { (fingerprint: String, refreshing: Bool, may: Bool, slow: Bool) in
            HomeVoiceLine.display(
                cached: line,
                fingerprint: fingerprint,
                now: self.at(hour: 9),
                isRefreshing: refreshing,
                mayAttempt: may,
                isSlow: slow
            )
        }
        #expect(display(line.fingerprint, false, false, false) == .written(line))
        // Readiness landed after launch: same moment, so the written line stays.
        #expect(display(sameMomentNewDetails, false, true, false) == .written(line))
        // A new moment: wait for the new words, unless the request failed or is slow.
        let evening = HomeGreeting.make(now: at(hour: 19), today: .easy, todayDone: true, streak: nil, race: nil)
        let other = HomeVoiceLine.fingerprint(facts: facts(), greeting: evening, voice: .warm, unit: .metric)
        #expect(display(other, false, true, false) == .waiting)
        #expect(display(other, true, false, false) == .waiting)
        #expect(display(other, false, false, false) == .rules)
        #expect(display(other, true, false, true) == .rules)
        // Yesterday's line never shows.
        let tomorrow = HomeVoiceLine.display(
            cached: line,
            fingerprint: line.fingerprint,
            now: at(hour: 9).addingTimeInterval(86_400),
            isRefreshing: false,
            mayAttempt: true,
            isSlow: false
        )
        #expect(tomorrow == .waiting)
    }

    @Test func aGoodLinePassesTrimmedAndUnquoted() {
        let line = check("  \"Six days running now. That easy 5 km was the right call.\"  ")
        #expect(line?.line == "Six days running now. That easy 5 km was the right call.")
    }

    @Test func numbersMustComeFromTheFacts() {
        #expect(check("6 days straight. Lovely.") != nil)
        #expect(check("7 days straight. Lovely.") == nil)
        #expect(check("That was 12 km of good work.") == nil)
    }

    @Test func shapeRulesDropALine() {
        #expect(check("Six in a row!") == nil)
        #expect(check("Six in a row 🔥") == nil)
        #expect(check("Six in a row.\nNice.") == nil)
        #expect(check(String(repeating: "Run on. ", count: 20)) == nil)
        #expect(check("   ") == nil)
    }

    @Test func cheekyNeverJokesAboutTheRunner() {
        #expect(check("The couch has filed a missing persons report.", voice: .cheeky) != nil)
        #expect(check("Not bad for someone so slow.", voice: .cheeky) == nil)
        #expect(check("Burning off that belly, are we.", voice: .cheeky) == nil)
        #expect(check("Better than the run you skipped.", voice: .cheeky) == nil)
        // The list is Cheeky's: a Warm line may say "body".
        #expect(check("Your body did good work today.", voice: .warm) != nil)
    }

    @Test func instructionsAndPromptCarryTheVoiceAndTheBrief() {
        #expect(HomeVoiceLine.instructions(for: .cheeky).contains("never the runner"))
        #expect(HomeVoiceLine.instructions(for: .calm).contains("No jokes"))
        let greeting = HomeGreeting.make(now: at(hour: 8), today: .tempo, todayDone: false, streak: nil, race: nil)
        let prompt = HomeVoiceLine.prompt(facts: facts(), greeting: greeting, unit: .metric)
        #expect(prompt.contains("today's planned session"))
        #expect(prompt.contains(greeting.line))
    }

    @Test func aNewVoiceOrDayAsksAgain() throws {
        let line = try #require(check("Six days running now."))
        #expect(!HomeVoiceLine.needsRefresh(line, fingerprint: line.fingerprint, now: at(hour: 20)))
        #expect(HomeVoiceLine.needsRefresh(line, fingerprint: line.fingerprint + "x", now: at(hour: 20)))
        let tomorrow = at(hour: 8).addingTimeInterval(86_400)
        #expect(HomeVoiceLine.needsRefresh(line, fingerprint: line.fingerprint, now: tomorrow))
        let cheeky = try #require(check("Six days. The couch is in mourning.", voice: .cheeky))
        #expect(cheeky.fingerprint != line.fingerprint)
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
