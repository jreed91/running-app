import Foundation
import Testing
@testable import StrideCore

/// What Home knows about the runner, as the Home coach tip's prompt reads it
/// (`HomeFacts`, `HomeFactsPrompt`), and how the month is counted.
struct HomeFactsTests {

    private let calendar = Calendar.current
    private let now = Calendar.current.date(
        from: DateComponents(year: 2027, month: 3, day: 17, hour: 7)
    ) ?? .now

    private func date(_ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: 8)) ?? now
    }

    private func facts(
        runs: [HomeFacts.Run] = [],
        streak: HomeFacts.Streak? = nil,
        month: HomeFacts.Month? = nil
    ) -> HomeFacts {
        HomeFacts(
            now: now,
            runs: runs,
            week: [],
            race: nil,
            weather: nil,
            breakNote: nil,
            coachTip: nil,
            offered: [.streak, .month],
            streak: streak,
            month: month
        )
    }

    @Test func anEasyRunTooHardByHeartRateSaysSoEvenWhenItFeltEasy() {
        let run = HomeFacts.Run(
            date: now, type: .easy, meters: 4_350, seconds: 2_580, feel: .easy,
            effort: RunEffortCheck(hardEffortPercent: 87, maxHRIsEstimated: false)
        )
        let lines = HomeFactsPrompt.stateLines(for: facts(runs: [run]), unit: .metric, calendar: calendar)
        #expect(lines.contains("felt easy, heart rate 87% of the time at a hard effort or harder, "
            + "so by heart rate this easy run was run too hard"))

        let estimated = HomeFacts.Run(
            date: now, type: .easy, meters: 4_350, seconds: 2_580, feel: .easy,
            effort: RunEffortCheck(hardEffortPercent: 87, maxHRIsEstimated: true)
        )
        let hedged = HomeFactsPrompt.stateLines(for: facts(runs: [estimated]), unit: .metric, calendar: calendar)
        #expect(hedged.contains("zones estimated from age"))
        #expect(!hedged.contains("run too hard"))
    }

    @Test func stateLinesCarryTheStreakAndTheMonth() {
        let lines = HomeFactsPrompt.stateLines(
            for: facts(
                streak: .init(days: 4, ranToday: false),
                month: .init(meters: 42_000, runs: 6, lastMonthToDateMeters: 30_000)
            ),
            unit: .metric,
            calendar: calendar
        )
        #expect(lines.contains("Run streak: 4 days in a row, not run yet today"))
        #expect(lines.contains("This month so far:"))
        #expect(lines.contains("last month by the same date"))
    }

    @Test func numbersCompareByValue() {
        #expect(HomeFactsPrompt.normalizedNumbers(in: "24.0 km at 5:12")
            == HomeFactsPrompt.normalizedNumbers(in: "24 km, 5:12"))
    }

    @Test func monthCountsThisMonthAndLastMonthToTheSameDate() {
        let runs: [(date: Date, meters: Double)] = [
            (date(3, 2), 10_000), (date(3, 16), 8_000),
            (date(2, 3), 5_000), (date(2, 17), 6_000), (date(2, 18), 20_000),
            (date(1, 30), 9_000)
        ]
        let month = HomeFacts.Month.from(runs: runs, coversFrom: date(1, 1), now: now, calendar: calendar)
        #expect(month?.meters == 18_000)
        #expect(month?.runs == 2)
        // 3 and 17 February count; the 18th is past the same date; January is not last month.
        #expect(month?.lastMonthToDateMeters == 11_000)
    }

    @Test func monthLeavesLastMonthOutWhenTheRunsDoNotReachIt() {
        let runs: [(date: Date, meters: Double)] = [(date(3, 2), 10_000), (date(2, 20), 5_000)]
        let month = HomeFacts.Month.from(runs: runs, coversFrom: date(2, 10), now: now, calendar: calendar)
        #expect(month?.meters == 10_000)
        #expect(month?.lastMonthToDateMeters == nil)
    }

    @Test func noMonthWithoutARunThisMonth() {
        let runs: [(date: Date, meters: Double)] = [(date(2, 20), 5_000)]
        #expect(HomeFacts.Month.from(runs: runs, coversFrom: date(1, 1), now: now, calendar: calendar) == nil)
    }
}
