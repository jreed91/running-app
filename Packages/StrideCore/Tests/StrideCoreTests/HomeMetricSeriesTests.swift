import Foundation
import Testing
@testable import StrideCore

@Suite struct HomeMetricSeriesTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        calendar.firstWeekday = 2
        return calendar
    }

    /// Thursday 2026-12-10, 06:00 UTC.
    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 6)) ?? Date()
    }

    private func run(_ daysAgo: Int, km: Double = 5, pace: Double = 340, easy: Bool = true) -> HomeTrends.Run {
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: now)) ?? now
        let date = calendar.date(byAdding: .hour, value: 7, to: day) ?? day
        return HomeTrends.Run(date: date, meters: km * 1_000, seconds: km * pace, isEasy: easy)
    }

    private func make(_ metric: HomeMetric, _ range: HomeMetricRange, _ runs: [HomeTrends.Run]) -> HomeMetricSeries {
        HomeMetricSeries.make(metric, range: range, runs: runs, now: now, calendar: calendar)
    }

    @Test func weeklyDistanceCoversTheRangeEndingThisWeek() {
        let runs = (1...200).map { run($0) }
        let series = make(.weeklyDistance, .threeMonths, runs)
        #expect((13...15).contains(series.points.count))
        #expect(series.points.last?.isCurrent == true)
        #expect(series.points.filter(\.isCurrent).count == 1)
        // A full week of daily 5 km runs.
        #expect(series.points.dropLast().last?.value == 35_000)
        #expect(series.stats.second == 35_000)
    }

    @Test func allStartsAtTheFirstRun() {
        let series = make(.weeklyDistance, .all, [run(20), run(3)])
        #expect(series.points.count <= 5)
        #expect(series.points.first?.value == 5_000)
    }

    @Test func runDaysCountsDaysNotRuns() {
        let series = make(.runDays, .threeMonths, [run(1), run(1), run(2)])
        #expect(series.points.last?.value == 2)
    }

    @Test func monthBucketsAndStats() {
        let series = make(.month, .sixMonths, [run(1, km: 10), run(40, km: 20)])
        #expect(series.points.last?.value == 10_000)
        #expect(series.stats.second == 20_000)
        #expect(series.stats.third == 30_000)
    }

    @Test func easyPaceSkipsWeeksWithoutEasyRunsAndReportsChange() {
        let runs = [run(1, pace: 330), run(15, pace: 350), run(8, pace: 300, easy: false)]
        let series = make(.easyPace, .threeMonths, runs)
        #expect(series.points.count == 2)
        #expect(abs(series.stats.first - 330) < 0.001)
        #expect(abs(series.stats.third - -20) < 0.001)
        #expect(abs(series.stats.second - 330) < 0.001)
    }

    @Test func streakCountsFromTheFirstRunAndHoldsUntilTodayIsOver() {
        // Ran the last 3 days, not yet today; a run 100 days ago started an earlier streak.
        let series = make(.streak, .threeMonths, [run(100), run(3), run(2), run(1)])
        #expect(series.points.last?.isCurrent == true)
        #expect(series.points.last?.value == 3)
        #expect(series.stats.first == 3)
        #expect(series.stats.second == 3)
        #expect(series.stats.third == 3)
    }

    @Test func scrubbingFindsTheBucket() throws {
        let series = make(.weeklyDistance, .threeMonths, [run(1), run(30)])
        let last = try #require(series.points.last)
        #expect(series.point(at: last.start.addingTimeInterval(3_600)) == last)
    }

    @Test func noRunsNoPoints() {
        #expect(make(.weeklyDistance, .year, []).points.isEmpty)
        #expect(HomeMetric(card: .month) == .month)
        #expect(HomeMetric(card: .today) == nil)
    }
}
