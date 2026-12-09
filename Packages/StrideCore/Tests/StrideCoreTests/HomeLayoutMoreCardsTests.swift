import Foundation
import Testing
@testable import StrideCore

/// The AI Home's readiness, streak and month cards: what the model reads about them and
/// how the month is counted.
struct HomeLayoutMoreCardsTests {

    private let calendar = Calendar.current
    private let now = Calendar.current.date(
        from: DateComponents(year: 2027, month: 3, day: 17, hour: 7)
    ) ?? .now

    private func date(_ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: 8)) ?? now
    }

    private func facts(
        readiness: String? = nil,
        streak: HomeLayoutFacts.Streak? = nil,
        month: HomeLayoutFacts.Month? = nil
    ) -> HomeLayoutFacts {
        HomeLayoutFacts(
            now: now,
            runs: [],
            week: [],
            race: nil,
            weather: nil,
            breakNote: nil,
            coachTip: nil,
            offered: [.readiness, .streak, .month],
            readiness: readiness,
            streak: streak,
            month: month
        )
    }

    @Test func promptCarriesTheNewFactsAndCards() {
        let prompt = HomeLayout.prompt(
            for: facts(
                readiness: "Readiness this morning: 54/100 (under 60, so today should be easy or a rest day).",
                streak: .init(days: 6, ranToday: false),
                month: .init(meters: 62_000, runs: 7, lastMonthToDateMeters: 48_000)
            ),
            unit: .metric,
            calendar: calendar
        )
        #expect(prompt.contains("Readiness this morning: 54/100"))
        #expect(prompt.contains("Run streak: 6 days in a row, not run yet today"))
        #expect(prompt.contains("This month so far: 62"))
        #expect(prompt.contains("in 7 runs; last month by the same date: 48"))
        #expect(prompt.contains("- readiness:"))
        #expect(prompt.contains("- streak:"))
        #expect(prompt.contains("- month:"))
    }

    @Test func aHeadlineMayQuoteTheStreak() {
        let facts = facts(streak: .init(days: 6, ranToday: true))
        let draft = HomeLayoutDraft(
            reasoning: "",
            cards: [.init(id: "streak", headline: "6 days and counting")],
            noteTitle: "Keep it rolling",
            noteBody: "That's 6 days in a row."
        )
        let layout = HomeLayout.validated(draft, facts: facts, unit: .metric, modelName: "Test", calendar: calendar)
        #expect(layout?.cards.first { $0.kind == .streak }?.headline == "6 days and counting")
        #expect(layout?.note != nil)
    }

    @Test func monthCountsThisMonthAndLastMonthToTheSameDate() {
        let runs: [(date: Date, meters: Double)] = [
            (date(3, 2), 10_000), (date(3, 16), 8_000),
            (date(2, 3), 5_000), (date(2, 17), 6_000), (date(2, 18), 20_000),
            (date(1, 30), 9_000)
        ]
        let month = HomeLayoutFacts.Month.from(runs: runs, coversFrom: date(1, 1), now: now, calendar: calendar)
        #expect(month?.meters == 18_000)
        #expect(month?.runs == 2)
        // 3 and 17 February count; the 18th is past the same date; January is not last month.
        #expect(month?.lastMonthToDateMeters == 11_000)
    }

    @Test func monthLeavesLastMonthOutWhenTheRunsDoNotReachIt() {
        let runs: [(date: Date, meters: Double)] = [(date(3, 2), 10_000), (date(2, 20), 5_000)]
        let month = HomeLayoutFacts.Month.from(runs: runs, coversFrom: date(2, 10), now: now, calendar: calendar)
        #expect(month?.meters == 10_000)
        #expect(month?.lastMonthToDateMeters == nil)
    }

    @Test func noMonthWithoutARunThisMonth() {
        let runs: [(date: Date, meters: Double)] = [(date(2, 20), 5_000)]
        #expect(HomeLayoutFacts.Month.from(runs: runs, coversFrom: date(1, 1), now: now, calendar: calendar) == nil)
    }

    @Test func theNewFactsChangeTheFingerprint() {
        let plain = HomeLayout.fingerprint(of: facts(), unit: .metric, calendar: calendar)
        let withStreak = HomeLayout.fingerprint(of: facts(streak: .init(days: 3, ranToday: true)), unit: .metric, calendar: calendar)
        #expect(plain != withStreak)
    }
}
