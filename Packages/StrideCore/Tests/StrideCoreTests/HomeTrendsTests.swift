import Foundation
import Testing
@testable import StrideCore

@Suite struct HomeTrendsTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        calendar.firstWeekday = 2
        return calendar
    }

    /// Thursday 2026-12-10, 18:00 UTC.
    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 18)) ?? Date()
    }

    private func daysAgo(_ days: Int, hour: Int = 7) -> Date {
        let day = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now)) ?? now
        return calendar.date(byAdding: .hour, value: hour, to: day) ?? day
    }

    private func run(_ daysAgo: Int, km: Double = 5, pace: Double = 340, easy: Bool = true) -> HomeTrends.Run {
        HomeTrends.Run(date: self.daysAgo(daysAgo), meters: km * 1_000, seconds: km * pace, isEasy: easy)
    }

    // MARK: Weekly distance

    @Test func eightWeeksWithThisWeekLast() throws {
        let runs = (0..<60).map { run($0 * 2) }
        let weekly = try #require(HomeTrends.weeklyDistance(
            runs: runs, coversFrom: .distantPast, now: now, calendar: calendar
        ))
        #expect(weekly.weeks.count == 8)
        #expect(weekly.weeks.last?.isCurrent == true)
        #expect(weekly.weeks.filter(\.isCurrent).count == 1)
        // Mon 7 to Thu 10: runs 0 and 2 days ago (Thu, Tue).
        #expect(weekly.thisWeekMeters == 10_000)
        #expect(weekly.averageMeters > 0)
    }

    /// Weeks start on Monday, like the week strip and "This week", whatever the region's
    /// calendar says: a Sunday run belongs to the week before.
    @Test func defaultWeeksStartOnMonday() throws {
        var sundayFirst = Calendar(identifier: .gregorian)
        sundayFirst.firstWeekday = 1
        let friday = sundayFirst.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 12)) ?? Date()
        let sunday = sundayFirst.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 8)) ?? Date()
        let monday = sundayFirst.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 8)) ?? Date()
        var runs = [sunday, monday].map { HomeTrends.Run(date: $0, meters: 4_000, seconds: 1_400, isEasy: true) }
        runs += (1...4).map {
            HomeTrends.Run(
                date: monday.addingTimeInterval(Double(-7 * $0) * 86_400), meters: 5_000, seconds: 1_700, isEasy: true
            )
        }
        let weekly = try #require(HomeTrends.weeklyDistance(runs: runs, coversFrom: .distantPast, now: friday))
        #expect(weekly.thisWeekMeters == 4_000)
        #expect(Calendar.mondayFirst.firstWeekday == 2)
    }

    @Test func weeksBeforeTheRunsReachAreLeftOut() throws {
        let runs = (0..<20).map { run($0) }
        let weekly = try #require(HomeTrends.weeklyDistance(
            runs: runs, coversFrom: daysAgo(30, hour: 0), now: now, calendar: calendar
        ))
        #expect(weekly.weeks.count < 8)
        #expect(weekly.weeks.allSatisfy { $0.start >= daysAgo(30, hour: 0) || $0.isCurrent })
        #expect(HomeTrends.weeklyDistance(
            runs: runs, coversFrom: daysAgo(10, hour: 0), now: now, calendar: calendar
        ) == nil)
    }

    @Test func noRunsInTheFullWeeksMeansNoCard() {
        let weekly = HomeTrends.weeklyDistance(runs: [run(0)], coversFrom: .distantPast, now: now, calendar: calendar)
        #expect(weekly == nil)
    }

    // MARK: Run days

    @Test func runDaysAreFourWholeWeeks() throws {
        let days = try #require(HomeTrends.runDays(
            runs: [run(0), run(1), run(1), run(9), run(40)], coversFrom: .distantPast, now: now, calendar: calendar
        ))
        #expect(days.weeks.count == 4)
        #expect(days.weeks.allSatisfy { $0.count == 7 })
        // Two runs on one day count once; 40 days ago is outside.
        #expect(days.count == 3)
        #expect(days.weeks.last?.contains { $0.isToday && $0.ran } == true)
        // Thursday: Friday to Sunday are still to come.
        #expect(days.weeks.last?.filter(\.isFuture).count == 3)
        #expect(days.perWeek == 0.75)
    }

    @Test func runDaysNeedTheRunsToReachBack() {
        #expect(HomeTrends.runDays(runs: [run(0)], coversFrom: daysAgo(5), now: now, calendar: calendar) == nil)
        #expect(HomeTrends.runDays(runs: [], coversFrom: .distantPast, now: now, calendar: calendar) == nil)
    }

    // MARK: Easy pace

    @Test func easyPaceIsTimeOverDistancePerWeek() throws {
        let runs = [
            run(0, km: 5, pace: 330), run(1, km: 10, pace: 330),
            run(8, km: 8, pace: 340),
            run(15, km: 6, pace: 350), run(15, km: 6, pace: 350, easy: false)
        ]
        let pace = try #require(HomeTrends.easyPace(runs: runs, coversFrom: .distantPast, now: now, calendar: calendar))
        #expect(pace.points.count == 3)
        #expect(abs(pace.latest - 330) < 0.001)
        #expect(abs(pace.change - -20) < 0.001)
        #expect(pace.weeks == 8)
    }

    @Test func easyPaceSkipsShortImplausibleAndHardRuns() {
        let runs = [
            run(0, pace: 330), run(8, pace: 340),
            run(15, km: 0.5, pace: 350),
            run(22, pace: 60),
            run(29, pace: 300, easy: false)
        ]
        #expect(HomeTrends.easyPace(runs: runs, coversFrom: .distantPast, now: now, calendar: calendar) == nil)
    }
}
