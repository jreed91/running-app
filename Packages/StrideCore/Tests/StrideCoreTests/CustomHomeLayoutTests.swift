import Foundation
import Testing
@testable import StrideCore

/// The customizable Home: the layout's editing, presets, store, the experiment switch and
/// the greeting (`CustomHomeLayout`, `CustomHomeStore`, `HomeExperiment`, `HomeGreeting`).
struct CustomHomeLayoutTests {

    private func freshDefaults() -> UserDefaults {
        let name = "CustomHomeLayoutTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    // MARK: Layout

    @Test func initDropsTheNoteAndDuplicates() {
        let layout = CustomHomeLayout(cards: [.weekSummary, .streak, .weekSummary])
        #expect(layout.cards == [.weekSummary, .streak])
        #expect(CustomHomeLayout.catalog == HomeCardKind.allCases)
    }

    @Test func hiddenIsTheRestOfTheCatalogInCatalogOrder() {
        let layout = CustomHomeLayout(cards: [.streak, .weekSummary])
        #expect(layout.hidden.count == CustomHomeLayout.catalog.count - 2)
        #expect(!layout.hidden.contains(.streak))
        #expect(layout.hidden.first == .today)
    }

    @Test func cardsToShowKeepsTheRunnersOrderAndSkipsEmptyCards() {
        let layout = CustomHomeLayout(cards: [.streak, .raceCountdown, .weekSummary])
        #expect(layout.cardsToShow(available: [.weekSummary, .streak, .coachTip]) == [.streak, .weekSummary])
    }

    @Test func addInsertsOnceAtTheGivenPlace() {
        var layout = CustomHomeLayout(cards: [.weekSummary, .coachTip])
        layout.add(.streak, at: 1)
        #expect(layout.cards == [.weekSummary, .streak, .coachTip])
        layout.add(.streak)
        #expect(layout.cards == [.weekSummary, .streak, .coachTip])
        layout.add(.month, at: 99)
        #expect(layout.cards.last == .month)
    }

    @Test func removeTakesTheCardOff() {
        var layout = CustomHomeLayout(cards: [.weekSummary, .coachTip])
        layout.remove(.weekSummary)
        #expect(layout.cards == [.coachTip])
        #expect(layout.hidden.contains(.weekSummary))
    }

    @Test func moveByStopsAtTheEnds() {
        var layout = CustomHomeLayout(cards: [.weekSummary, .coachTip, .streak])
        #expect(!layout.canMove(.weekSummary, by: -1))
        #expect(layout.canMove(.weekSummary, by: 1))
        let movedUp = layout.move(.streak, by: -1)
        #expect(movedUp)
        #expect(layout.cards == [.weekSummary, .streak, .coachTip])
        let pastTop = layout.move(.weekSummary, by: -1)
        #expect(!pastTop)
        let toBottom = layout.move(.weekSummary, by: 10)
        #expect(toBottom)
        #expect(layout.cards == [.streak, .coachTip, .weekSummary])
        let notOnHome = layout.move(.month, by: 1)
        #expect(!notOnHome)
    }

    /// Move up on Home steps over a card that isn't showing today.
    @Test func moveAmongShownSkipsHiddenCards() {
        var layout = CustomHomeLayout(cards: [.weekSummary, .raceCountdown, .streak, .coachTip])
        let shown = layout.cardsToShow(available: [.weekSummary, .streak, .coachTip])
        #expect(shown == [.weekSummary, .streak, .coachTip])
        #expect(layout.canMove(.streak, by: -1, among: shown))
        #expect(!layout.canMove(.weekSummary, by: -1, among: shown))
        let movedUp = layout.move(.streak, by: -1, among: shown)
        #expect(movedUp)
        #expect(layout.cards == [.streak, .weekSummary, .raceCountdown, .coachTip])
        let shownAfter = layout.cardsToShow(available: [.weekSummary, .streak, .coachTip])
        let movedDown = layout.move(.weekSummary, by: 1, among: shownAfter)
        #expect(movedDown)
        #expect(layout.cards == [.streak, .raceCountdown, .coachTip, .weekSummary])
        let pastEnd = layout.move(.weekSummary, by: 1, among: [.streak, .coachTip, .weekSummary])
        #expect(!pastEnd)
    }

    /// Matches SwiftUI's `Array.move(fromOffsets:toOffset:)`, which `onMove` assumes.
    @Test func moveFromOffsetsMatchesSwiftUIsListReorder() {
        let start: [HomeCardKind] = [.weekSummary, .nextUp, .raceCountdown, .coachTip]
        // Drag the first row below the third: lands before index 3.
        var down = CustomHomeLayout(cards: start)
        down.move(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        #expect(down.cards == [.nextUp, .raceCountdown, .weekSummary, .coachTip])
        // Drag the last row to the top.
        var up = CustomHomeLayout(cards: start)
        up.move(fromOffsets: IndexSet(integer: 3), toOffset: 0)
        #expect(up.cards == [.coachTip, .weekSummary, .nextUp, .raceCountdown])
        // To the very end.
        var end = CustomHomeLayout(cards: start)
        end.move(fromOffsets: IndexSet(integer: 1), toOffset: 4)
        #expect(end.cards == [.weekSummary, .raceCountdown, .coachTip, .nextUp])
        // Two rows at once keep their order.
        var two = CustomHomeLayout(cards: start)
        two.move(fromOffsets: IndexSet([0, 2]), toOffset: 4)
        #expect(two.cards == [.nextUp, .coachTip, .weekSummary, .raceCountdown])
    }

    // MARK: Presets

    @Test func presetsAreDistinctAndRecognised() {
        let layouts = CustomHomeLayout.Preset.allCases.map(\.layout)
        #expect(Set(layouts.map(\.cards)).count == layouts.count)
        for preset in CustomHomeLayout.Preset.allCases {
            #expect(preset.layout.matchingPreset == preset)
            #expect(!preset.layout.cards.isEmpty)
        }
        var edited = CustomHomeLayout.Preset.numbers.layout
        edited.move(.month, by: 1)
        #expect(edited.matchingPreset == nil)
    }

    /// The starter keeps the classic Home's order: today, the run buttons, recap, break,
    /// race, next up, week, tip.
    @Test func starterIsTheClassicOrder() {
        #expect(CustomHomeLayout.starter.cards == [
            .today, .startRun, .yearRecap, .trainingBreak, .raceCountdown, .nextUp, .weekSummary, .coachTip
        ])
    }

    // MARK: Store

    @Test func storeRoundTripsAndStartsFromTheStarter() {
        let defaults = freshDefaults()
        #expect(CustomHomeStore.load(from: defaults) == .starter)
        let layout = CustomHomeLayout(cards: [.streak, .weather])
        CustomHomeStore.save(layout, in: defaults)
        #expect(CustomHomeStore.load(from: defaults) == layout)
        CustomHomeStore.clear(in: defaults)
        #expect(CustomHomeStore.load(from: defaults) == .starter)
    }

    /// A newer build's card this build doesn't know is dropped, not the whole layout.
    @Test func unknownCardsAreDroppedOnLoad() throws {
        let json = Data(#"{"version":2,"cards":["streak","hologram","week"]}"#.utf8)
        let layout = try JSONDecoder().decode(CustomHomeLayout.self, from: json)
        #expect(layout.cards == [.streak, .weekSummary])
    }

    /// Before Today and Start a run were cards they were pinned on top: an old layout gets
    /// them there, so nothing moves on update.
    @Test func oldLayoutsGetTodayAndStartRunOnTop() throws {
        let json = Data(#"{"cards":["streak","week"]}"#.utf8)
        let layout = try JSONDecoder().decode(CustomHomeLayout.self, from: json)
        #expect(layout.cards == [.today, .startRun, .streak, .weekSummary])
        // Saved again, it stays as the runner arranges it.
        var moved = layout
        moved.move(.today, by: 3)
        let again = try JSONDecoder().decode(CustomHomeLayout.self, from: JSONEncoder().encode(moved))
        #expect(again == moved)
    }

    @Test func presetsLeadWithTodayOrTheRunButtons() {
        for preset in CustomHomeLayout.Preset.allCases {
            #expect(preset.layout.cards.prefix(3).contains(.today))
            #expect(preset.layout.cards.contains(.startRun))
        }
    }

    // MARK: Sizes

    @Test func onlySingleFigureCardsCanBeSmall() {
        var layout = CustomHomeLayout(cards: [.today, .streak, .month], small: [.today, .streak])
        #expect(layout.small == [.streak])
        layout.setSmall(.today, true)
        #expect(!layout.isSmall(.today))
        layout.setSmall(.weather, true)
        #expect(!layout.isSmall(.weather))
        layout.setSmall(.month, true)
        #expect(layout.isSmall(.month))
        layout.remove(.month)
        #expect(!layout.isSmall(.month))
    }

    @Test func smallNeighboursShareARowAndALoneOneIsFullWidth() {
        let layout = CustomHomeLayout(
            cards: [.today, .streak, .month, .runDays, .weeklyDistance, .easyPace],
            small: [.streak, .month, .runDays, .easyPace]
        )
        let rows = layout.rows(for: layout.cards)
        #expect(rows == [[.today], [.streak, .month], [.runDays], [.weeklyDistance], [.easyPace]])
        // Rows follow what's shown: with the month card hidden today, streak and run days pair.
        #expect(layout.rows(for: [.today, .streak, .runDays]) == [[.today], [.streak, .runDays]])
    }

    @Test func sizesSurviveSaving() throws {
        let layout = CustomHomeLayout.Preset.numbers.layout
        let again = try JSONDecoder().decode(CustomHomeLayout.self, from: JSONEncoder().encode(layout))
        #expect(again == layout)
        #expect(again.isSmall(.runDays))
    }

    // MARK: Experiment switch

    @Test func experimentSwitchesBetweenClassicAndCustomizable() {
        let defaults = freshDefaults()
        #expect(HomeExperiment.current(in: defaults) == .classic)
        HomeExperiment.select(.customizable, in: defaults)
        #expect(HomeExperiment.current(in: defaults) == .customizable)
        HomeExperiment.select(.classic, in: defaults)
        #expect(HomeExperiment.current(in: defaults) == .classic)
    }

    /// The removed AI-arranged Home's keys are cleared; nothing else is touched.
    @Test func retiredAIHomeKeysAreRemoved() {
        let defaults = freshDefaults()
        defaults.set(true, forKey: "aiHomeLayoutEnabled")
        defaults.set(Data([1]), forKey: "aiHomeLayout")
        defaults.set(true, forKey: CustomHomeStore.enabledKey)
        HomeExperiment.removeRetiredAIHome(from: defaults)
        #expect(defaults.object(forKey: "aiHomeLayoutEnabled") == nil)
        #expect(defaults.object(forKey: "aiHomeLayout") == nil)
        #expect(defaults.bool(forKey: CustomHomeStore.enabledKey))
    }

    // MARK: Greeting

    private func at(hour: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2027, month: 3, day: 17, hour: hour)) ?? .now
    }

    @Test func greetingTitleFollowsTheClock() {
        #expect(HomeGreeting.title(hour: 6) == "Good morning")
        #expect(HomeGreeting.title(hour: 13) == "Good afternoon")
        #expect(HomeGreeting.title(hour: 19) == "Good evening")
        #expect(HomeGreeting.title(hour: 23) == "Still up?")
        #expect(HomeGreeting.title(hour: 3) == "Still up?")
    }

    @Test func greetingPicksTheMostImportantThing() {
        let streak = HomeFacts.Streak(days: 5, ranToday: true)
        // Race day beats everything.
        let raceDay = HomeGreeting.make(
            now: at(hour: 7), today: .race, todayDone: false, streak: streak, race: ("City 10K", 0)
        )
        #expect(raceDay.topic == .raceDay)
        // A finished day with a streak counts the streak.
        let done = HomeGreeting.make(now: at(hour: 18), today: .easy, todayDone: true, streak: streak, race: nil)
        #expect(done.topic == .done)
        #expect(done.line.contains("5"))
        // A short streak just says it's done.
        let doneShort = HomeGreeting.make(
            now: at(hour: 18),
            today: .easy,
            todayDone: true,
            streak: .init(days: 2, ranToday: true),
            race: nil
        )
        #expect(doneShort.line == "Today's run is in the bag. Feet up.")
        // Today's session before the race countdown.
        let tempo = HomeGreeting.make(now: at(hour: 7), today: .tempo, todayDone: false, streak: nil, race: ("Half", 3))
        #expect(tempo.topic == .today)
        #expect(tempo.line.hasPrefix("Tempo"))
    }

    @Test func greetingFallsBackThroughRaceStreakAndIdle() {
        let race = HomeGreeting.make(now: at(hour: 9), today: nil, todayDone: false, streak: nil, race: ("Half", 4))
        #expect(race.topic == .race)
        #expect(race.line.contains("4") && race.line.contains("Half"))
        let tomorrow = HomeGreeting.make(now: at(hour: 9), today: nil, todayDone: false, streak: nil, race: ("Half", 1))
        #expect(tomorrow.line.contains("tomorrow"))
        // Further out than a week, the race isn't today's news.
        let farRace = HomeGreeting.make(now: at(hour: 9), today: nil, todayDone: false, streak: nil, race: ("Half", 30))
        #expect(farRace.topic == .idle)
        let streak = HomeGreeting.make(
            now: at(hour: 9),
            today: nil,
            todayDone: false,
            streak: .init(days: 4, ranToday: false),
            race: nil
        )
        #expect(streak.topic == .streak)
        #expect(streak.line.contains("4"))
        // Walks have no remark of their own.
        let walk = HomeGreeting.make(now: at(hour: 9), today: .walk, todayDone: false, streak: nil, race: nil)
        #expect(walk.topic == .idle)
    }
}
