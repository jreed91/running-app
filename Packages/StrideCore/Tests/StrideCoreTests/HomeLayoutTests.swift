import Foundation
import Testing
@testable import StrideCore

/// The AI-arranged Home: the prompt, the checks on a model's draft, the refresh rule and
/// the cache (`HomeLayout`, `HomeLayoutStore`).
struct HomeLayoutTests {

    private let calendar = Calendar.current
    private let now = Calendar.current.date(
        from: DateComponents(year: 2027, month: 3, day: 17, hour: 7)
    ) ?? .now

    private func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: now) ?? now
    }

    private func facts(
        runs: [HomeLayoutFacts.Run]? = nil,
        offered: [HomeCardKind] = [.weekSummary, .nextUp, .coachTip],
        weather: WorkoutWeather? = nil,
        now override: Date? = nil
    ) -> HomeLayoutFacts {
        HomeLayoutFacts(
            now: override ?? now,
            runs: runs ?? [
                .init(date: day(-1), type: .easy, meters: 8_000, seconds: 2_880, feel: .hard),
                .init(date: day(-3), type: .tempo, meters: 10_000, seconds: 3_000, feel: nil)
            ],
            week: [
                .init(date: day(-1), type: .easy, meters: 8_000, isCompleted: true),
                .init(date: day(0), type: .interval, meters: 9_000, isCompleted: false),
                .init(date: day(3), type: .longRun, meters: 18_000, isCompleted: false)
            ],
            race: .init(name: "Spring Half", meters: 21_097.5, daysOut: 25, goalSeconds: 6_300),
            weather: weather,
            breakNote: nil,
            coachTip: "Keep today's reps controlled.",
            offered: offered
        )
    }

    private func draft(
        cards: [HomeLayoutDraft.Card],
        noteTitle: String = "Easy felt hard",
        noteBody: String = "Yesterday's 8.0 km felt hard. Take the first rep gently today."
    ) -> HomeLayoutDraft {
        HomeLayoutDraft(
            reasoning: "Intervals today, so the tip leads.",
            cards: cards,
            noteTitle: noteTitle,
            noteBody: noteBody
        )
    }

    // MARK: Prompt

    @Test func promptCarriesSummariesAndOnlyTheOfferedCards() {
        let prompt = HomeLayout.prompt(for: facts(), unit: .metric, calendar: calendar)
        #expect(prompt.contains("Today: Wednesday"))
        #expect(prompt.contains("yesterday: Easy, 8.0 km"))
        #expect(prompt.contains("felt hard"))
        #expect(prompt.contains("today: Interval, 9.0 km"))
        #expect(prompt.contains("Spring Half, 21.1 km, in 25 days"))
        #expect(prompt.contains("- coach_tip:"))
        #expect(prompt.contains("- note:"))
        #expect(!prompt.contains("- race:"))
        #expect(!prompt.contains("- weather:"))
    }

    /// Dec 2026: an easy run at 87% hard effort that felt easy got "easy done right" on
    /// Home while its coach page said "ran too hard". The note now reads the same verdict.
    @Test func anEasyRunTooHardByHeartRateSaysSoEvenWhenItFeltEasy() {
        let run = HomeLayoutFacts.Run(
            date: now, type: .easy, meters: 4_350, seconds: 2_580, feel: .easy,
            effort: RunEffortCheck(hardEffortPercent: 87, maxHRIsEstimated: false)
        )
        let prompt = HomeLayout.prompt(for: facts(runs: [run]), unit: .metric, calendar: calendar)
        #expect(prompt.contains("felt easy, heart rate 87% of the time at a hard effort or harder, "
            + "so by heart rate this easy run was run too hard"))
        #expect(HomeLayout.instructions.contains("A run's heart rate outranks how it felt"))

        let estimated = HomeLayoutFacts.Run(
            date: now, type: .easy, meters: 4_350, seconds: 2_580, feel: .easy,
            effort: RunEffortCheck(hardEffortPercent: 87, maxHRIsEstimated: true)
        )
        let hedged = HomeLayout.prompt(for: facts(runs: [estimated]), unit: .metric, calendar: calendar)
        #expect(hedged.contains("zones estimated from age"))
        #expect(!hedged.contains("run too hard"))

        // A fresh effort read is a new situation, so a cached note written without it goes.
        let plain = HomeLayoutFacts.Run(date: now, type: .easy, meters: 4_350, seconds: 2_580, feel: .easy)
        #expect(HomeLayout.fingerprint(of: facts(runs: [run]), unit: .metric, calendar: calendar)
            != HomeLayout.fingerprint(of: facts(runs: [plain]), unit: .metric, calendar: calendar))
    }

    @Test func weatherIsInThePromptButNotTheFingerprint() {
        let weather = WorkoutWeather(
            temperatureCelsius: 4,
            feelsLikeCelsius: 1,
            humidityPercent: 80,
            windSpeedKmh: 12,
            conditionSymbol: "cloud",
            conditionDescription: "Cloudy"
        )
        let with = facts(weather: weather)
        let without = facts()
        #expect(HomeLayout.prompt(for: with, unit: .metric, calendar: calendar).contains("Cloudy, 4°C"))
        #expect(HomeLayout.fingerprint(of: with, unit: .metric, calendar: calendar)
            == HomeLayout.fingerprint(of: without, unit: .metric, calendar: calendar))
    }

    @Test func aNewRunOrANewCardChangesTheFingerprint() {
        let base = HomeLayout.fingerprint(of: facts(), unit: .metric, calendar: calendar)
        let newRun = facts(runs: [.init(date: now, type: .easy, meters: 5_000, seconds: 1_800, feel: nil)])
        let newCard = facts(offered: [.weekSummary, .nextUp, .coachTip, .raceCountdown])
        #expect(HomeLayout.fingerprint(of: newRun, unit: .metric, calendar: calendar) != base)
        #expect(HomeLayout.fingerprint(of: newCard, unit: .metric, calendar: calendar) != base)
    }

    // MARK: Validation

    @Test func keepsOrderAndDropsUnknownRepeatedAndUnofferedCards() throws {
        let layout = try #require(HomeLayout.validated(
            draft(cards: [
                .init(id: "coach_tip", headline: "Reps, not races"),
                .init(id: "note", headline: ""),
                .init(id: "made_up", headline: "Nope"),
                .init(id: "race", headline: "Not offered"),
                .init(id: " Week ", headline: "How the week is going"),
                .init(id: "coach_tip", headline: "Again")
            ]),
            facts: facts(),
            unit: .metric,
            modelName: "Apple Intelligence",
            calendar: calendar
        ))
        #expect(layout.cards.map(\.kind) == [.coachTip, .note, .weekSummary])
        #expect(layout.cards[0].headline == "Reps, not races")
        #expect(layout.note?.title == "Easy felt hard")
        #expect(layout.modelName == "Apple Intelligence")
        #expect(layout.generatedAt == now)
    }

    @Test func aHeadlineWithAnInventedNumberLosesTheHeadlineNotTheCard() throws {
        let layout = try #require(HomeLayout.validated(
            draft(cards: [.init(id: "week", headline: "Only 6 km to go")]),
            facts: facts(),
            unit: .metric,
            modelName: "m",
            calendar: calendar
        ))
        let week = try #require(layout.cards.first { $0.kind == .weekSummary })
        #expect(week.headline == nil)
    }

    @Test func aHeadlineMayQuoteAFactByValue() throws {
        let layout = try #require(HomeLayout.validated(
            draft(cards: [.init(id: "next_up", headline: "18 km on Saturday")]),
            facts: facts(),
            unit: .metric,
            modelName: "m",
            calendar: calendar
        ))
        #expect(layout.cards.first { $0.kind == .nextUp }?.headline == "18 km on Saturday")
    }

    @Test func aNoteWithAnInventedNumberIsDropped() throws {
        let layout = try #require(HomeLayout.validated(
            draft(
                cards: [.init(id: "note", headline: ""), .init(id: "week", headline: "Your week")],
                noteBody: "You've run 42 km this month."
            ),
            facts: facts(),
            unit: .metric,
            modelName: "m",
            calendar: calendar
        ))
        #expect(layout.note == nil)
        #expect(layout.cards.map(\.kind) == [.weekSummary])
    }

    @Test func aGoodNoteTheModelForgotToPlaceGoesFirst() throws {
        let layout = try #require(HomeLayout.validated(
            draft(cards: [.init(id: "week", headline: "Your week")]),
            facts: facts(),
            unit: .metric,
            modelName: "m",
            calendar: calendar
        ))
        #expect(layout.cards.map(\.kind) == [.note, .weekSummary])
    }

    @Test func aDraftWithNothingUsableIsNil() {
        let layout = HomeLayout.validated(
            draft(cards: [.init(id: "nope", headline: "x")], noteTitle: ""),
            facts: facts(),
            unit: .metric,
            modelName: "m",
            calendar: calendar
        )
        #expect(layout == nil)
    }

    // MARK: Refresh and order

    private func layout(generatedAt: Date) -> HomeLayout {
        HomeLayout(
            cards: [
                .init(kind: .note, headline: nil),
                .init(kind: .coachTip, headline: "Tip"),
                .init(kind: .nextUp, headline: nil)
            ],
            note: .init(title: "t", body: "b"),
            reasoning: "r",
            generatedAt: generatedAt,
            modelName: "m",
            fingerprint: "f",
            offered: [.weekSummary, .nextUp, .coachTip],
            prompt: "p"
        )
    }

    @Test func refreshesWithoutACacheOnANewDayOrWhenTheSituationChanged() {
        #expect(HomeLayout.needsRefresh(nil, fingerprint: "f", now: now, calendar: calendar))
        let laterToday = now.addingTimeInterval(3_600)
        #expect(!HomeLayout.needsRefresh(layout(generatedAt: now), fingerprint: "f", now: laterToday, calendar: calendar))
        #expect(HomeLayout.needsRefresh(layout(generatedAt: day(-1)), fingerprint: "f", now: now, calendar: calendar))
        #expect(HomeLayout.needsRefresh(layout(generatedAt: now), fingerprint: "g", now: now, calendar: calendar))
    }

    @Test func cardsThatWentAwayHideAndNewOnesAreAppended() {
        let shown = layout(generatedAt: now).cardsToShow(available: [.nextUp, .weekSummary, .raceCountdown])
        // coach_tip went away; week was offered and left out on purpose; race is new.
        #expect(shown.map(\.kind) == [.note, .nextUp, .raceCountdown])
    }

    @Test func aStaleLayoutKeepsItsOrderButLosesItsHeadlinesAndNote() {
        let shown = layout(generatedAt: day(-1))
            .cardsToShow(available: [.nextUp, .coachTip], isCurrent: false)
        #expect(shown.map(\.kind) == [.coachTip, .nextUp])
        #expect(shown.allSatisfy { $0.headline == nil })
    }

    @Test func promptSaysWhatUpNextAndLastRunShow() {
        let base = facts(offered: [.nextUp, .lastRun])
        let withNext = HomeLayoutFacts(
            now: base.now,
            runs: base.runs,
            week: base.week,
            race: base.race,
            weather: nil,
            breakNote: nil,
            coachTip: nil,
            offered: base.offered,
            nextUp: .init(date: day(3), type: .longRun, meters: 18_000, isCompleted: false)
        )
        let prompt = HomeLayout.prompt(for: withNext, unit: .metric, calendar: calendar)
        #expect(prompt.contains("- next_up: the next planned session after today's "
            + "(it shows Saturday's Long Run, 18.0 km)"))
        #expect(prompt.contains("(it shows yesterday's Easy, 8.0 km)"))
    }

    // MARK: Store

    @Test func storeRoundTripsAndThrottlesFailedAttempts() throws {
        let defaults = try #require(UserDefaults(suiteName: "HomeLayoutTests-\(UUID().uuidString)"))
        #expect(HomeLayoutStore.load(from: defaults) == nil)
        let saved = layout(generatedAt: now)
        HomeLayoutStore.save(saved, in: defaults)
        #expect(HomeLayoutStore.load(from: defaults) == saved)

        #expect(HomeLayoutStore.mayAttempt(fingerprint: "f", now: now, in: defaults))
        HomeLayoutStore.recordAttempt(fingerprint: "f", at: now, in: defaults)
        #expect(!HomeLayoutStore.mayAttempt(fingerprint: "f", now: now.addingTimeInterval(60), in: defaults))
        #expect(HomeLayoutStore.mayAttempt(fingerprint: "g", now: now.addingTimeInterval(60), in: defaults))
        let afterRetry = now.addingTimeInterval(HomeLayout.retryInterval)
        #expect(HomeLayoutStore.mayAttempt(fingerprint: "f", now: afterRetry, in: defaults))

        HomeLayoutStore.clear(in: defaults)
        #expect(HomeLayoutStore.load(from: defaults) == nil)
    }
}
