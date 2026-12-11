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
        // The fixed day card is always there, first.
        #expect(layout.cards == [.today, .weekSummary, .streak])
        #expect(layout.ordered == [.weekSummary, .streak])
        #expect(CustomHomeLayout(cards: [.streak, .today]).cards == [.today, .streak])
        #expect(CustomHomeLayout.catalog == HomeCardKind.allCases)
    }

    @Test func hiddenIsTheRestOfTheCatalogInCatalogOrder() {
        let layout = CustomHomeLayout(cards: [.streak, .weekSummary])
        #expect(layout.hidden.count == CustomHomeLayout.catalog.count - 3)
        #expect(!layout.hidden.contains(.streak))
        #expect(!layout.hidden.contains(.today))
        #expect(layout.hidden.first == .startRun)
    }

    @Test func cardsToShowKeepsTheRunnersOrderAndSkipsEmptyCards() {
        let layout = CustomHomeLayout(cards: [.streak, .nextUp, .weekSummary])
        #expect(layout.cardsToShow(available: [.weekSummary, .streak, .coachTip]) == [.today, .streak, .weekSummary])
    }

    @Test func addInsertsOnceAtTheGivenPlace() {
        var layout = CustomHomeLayout(cards: [.weekSummary, .coachTip])
        layout.add(.streak, at: 2)
        #expect(layout.ordered == [.weekSummary, .streak, .coachTip])
        layout.add(.streak)
        #expect(layout.ordered == [.weekSummary, .streak, .coachTip])
        layout.add(.month, at: 99)
        #expect(layout.cards.last == .month)
    }

    @Test func removeTakesTheCardOff() {
        var layout = CustomHomeLayout(cards: [.weekSummary, .coachTip])
        layout.remove(.weekSummary)
        #expect(layout.ordered == [.coachTip])
        #expect(layout.hidden.contains(.weekSummary))
        // The day card can't be removed.
        layout.remove(.today)
        #expect(layout.cards == [.today, .coachTip])
    }

    @Test func moveByStopsAtTheEnds() {
        var layout = CustomHomeLayout(cards: [.weekSummary, .coachTip, .streak])
        #expect(!layout.canMove(.weekSummary, by: -1))
        #expect(layout.canMove(.weekSummary, by: 1))
        let movedUp = layout.move(.streak, by: -1)
        #expect(movedUp)
        #expect(layout.ordered == [.weekSummary, .streak, .coachTip])
        let pastTop = layout.move(.weekSummary, by: -1)
        #expect(!pastTop)
        let toBottom = layout.move(.weekSummary, by: 10)
        #expect(toBottom)
        #expect(layout.ordered == [.streak, .coachTip, .weekSummary])
        let notOnHome = layout.move(.month, by: 1)
        #expect(!notOnHome)
        let fixed = layout.move(.today, by: 1)
        #expect(!fixed)
        #expect(layout.cards.first == .today)
    }

    /// Move up on Home steps over a card that isn't showing today.
    @Test func moveAmongShownSkipsHiddenCards() {
        var layout = CustomHomeLayout(cards: [.weekSummary, .nextUp, .streak, .coachTip])
        let shown = layout.cardsToShow(available: [.weekSummary, .streak, .coachTip])
        #expect(shown == [.today, .weekSummary, .streak, .coachTip])
        #expect(layout.canMove(.streak, by: -1, among: shown))
        #expect(!layout.canMove(.weekSummary, by: -1, among: shown))
        let movedUp = layout.move(.streak, by: -1, among: shown)
        #expect(movedUp)
        #expect(layout.ordered == [.streak, .weekSummary, .nextUp, .coachTip])
        let shownAfter = layout.cardsToShow(available: [.weekSummary, .streak, .coachTip])
        let movedDown = layout.move(.weekSummary, by: 1, among: shownAfter)
        #expect(movedDown)
        #expect(layout.ordered == [.streak, .nextUp, .coachTip, .weekSummary])
        let pastEnd = layout.move(.weekSummary, by: 1, among: [.streak, .coachTip, .weekSummary])
        #expect(!pastEnd)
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
        #expect(layout.cards == [.today, .streak, .weekSummary])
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

    @Test func moveBeforeLandsInFrontOfTheTargetOrAtTheEnd() {
        var layout = CustomHomeLayout(cards: [.today, .startRun, .weather, .streak])
        let up = layout.move(.streak, before: .startRun)
        #expect(up)
        #expect(layout.cards == [.today, .streak, .startRun, .weather])
        let down = layout.move(.streak, before: .weather)
        #expect(down)
        #expect(layout.cards == [.today, .startRun, .streak, .weather])
        let end = layout.move(.streak, before: nil)
        #expect(end)
        #expect(layout.cards == [.today, .startRun, .weather, .streak])
        // Onto itself, already in place, or a card that isn't on Home: nothing moves.
        let onto = layout.move(.weather, before: .weather)
        #expect(!onto)
        let inPlace = layout.move(.startRun, before: .weather)
        #expect(!inPlace)
        let missing = layout.move(.startRun, before: .lastRun)
        #expect(!missing)
        // The day card neither moves nor takes a card in front of it.
        let fixed = layout.move(.today, before: nil)
        #expect(!fixed)
        let aboveFixed = layout.move(.streak, before: .today)
        #expect(!aboveFixed)
        #expect(layout.cards == [.today, .startRun, .weather, .streak])
    }

    @Test func editorRowsKeepSleepingCardsInPlace() {
        let layout = CustomHomeLayout(
            cards: [.today, .nextUp, .weather, .coachTip, .streak, .month, .raceCountdown],
            small: [.weather, .streak, .month]
        )
        let rows = layout.editorRows(available: [.today, .weather, .streak, .month, .raceCountdown])
        // Home pairs weather and streak, as the coach tip between them is asleep; the
        // sleeping card follows their row. Month is a lone small card, full width. The race
        // countdown is on the Sometimes shelf, not the canvas.
        // The day card is fixed, so it isn't on the canvas either.
        #expect(rows == [
            .asleep(.nextUp),
            .cards([.weather, .streak]),
            .asleep(.coachTip),
            .cards([.month])
        ])
        // Everything awake: Home's own rows for the placed cards.
        let awake = layout.editorRows(available: layout.cards)
        #expect(awake == layout.rows(for: layout.ordered).map { .cards($0) })
    }

    @Test func occasionalCardsShowFirstAndNeverMove() {
        var layout = CustomHomeLayout(cards: [.today, .yearRecap, .weather, .raceCountdown, .streak])
        #expect(layout.ordered == [.weather, .streak])
        #expect(layout.occasional == [.raceCountdown, .yearRecap])
        // Awake occasional cards come first, in catalog order; asleep ones take no space.
        #expect(layout.cardsToShow(available: [.today, .weather, .streak, .yearRecap, .raceCountdown])
            == [.today, .raceCountdown, .yearRecap, .weather, .streak])
        #expect(layout.cardsToShow(available: [.streak, .yearRecap]) == [.today, .yearRecap, .streak])
        // They can't be moved, or be a drop target.
        let byOne = layout.move(.yearRecap, by: 1)
        #expect(!byOne)
        let before = layout.move(.yearRecap, before: .today)
        #expect(!before)
        let ontoOccasional = layout.move(.streak, before: .raceCountdown)
        #expect(!ontoOccasional)
        #expect(!layout.canMove(.raceCountdown, by: 1))
        // Placed cards step past the occasional ones as if they weren't there.
        let up = layout.move(.streak, by: -1)
        #expect(up)
        #expect(layout.ordered == [.streak, .weather])
        #expect(layout.canMove(.weather, by: -1))
        #expect(!layout.canMove(.weather, by: 1))
        let shown: [HomeCardKind] = [.today, .yearRecap, .streak, .weather]
        #expect(!layout.canMove(.streak, by: -1, among: shown))
        let menuUp = layout.move(.streak, by: -1, among: shown)
        #expect(!menuUp)
    }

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
