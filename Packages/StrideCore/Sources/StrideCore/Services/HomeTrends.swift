import Foundation

// The numbers behind Home's chart cards: weekly distance, run days and easy pace.
//
// Home holds only its newest runs, so each summary is given the oldest date those runs are
// complete from (`coversFrom`) and leaves out, or declines, what it can't see. A short chart
// that looks like a slump is worse than no card.

public enum HomeTrends {

    /// One run, as the chart cards read it.
    public struct Run: Sendable, Equatable {
        public let date: Date
        public let meters: Double
        public let seconds: Double
        public let isEasy: Bool

        public init(date: Date, meters: Double, seconds: Double, isEasy: Bool) {
            self.date = date
            self.meters = meters
            self.seconds = seconds
            self.isEasy = isEasy
        }
    }

    // MARK: Weekly distance

    public struct Week: Sendable, Equatable, Identifiable {
        public let start: Date
        public let meters: Double
        /// This week, still under way.
        public let isCurrent: Bool

        public var id: Date { start }

        public init(start: Date, meters: Double, isCurrent: Bool) {
            self.start = start
            self.meters = meters
            self.isCurrent = isCurrent
        }
    }

    public struct WeeklyDistance: Sendable, Equatable {
        /// Oldest first, this week last.
        public let weeks: [Week]

        public init(weeks: [Week]) {
            self.weeks = weeks
        }

        /// The average of the full weeks shown.
        public var averageMeters: Double {
            let full = weeks.filter { !$0.isCurrent }
            guard !full.isEmpty else { return 0 }
            return full.reduce(0) { $0 + $1.meters } / Double(full.count)
        }

        public var thisWeekMeters: Double {
            weeks.last(where: \.isCurrent)?.meters ?? 0
        }

        public var highestMeters: Double {
            weeks.map(\.meters).max() ?? 0
        }
    }

    /// Up to `count` weeks ending with this one, or nil when fewer than 3 full weeks are
    /// covered or none of them has a run.
    public static func weeklyDistance(
        runs: [Run],
        coversFrom: Date,
        now: Date,
        count: Int = 8,
        calendar: Calendar = .mondayFirst
    ) -> WeeklyDistance? {
        let starts = weekStarts(endingWith: now, count: count, coversFrom: coversFrom, calendar: calendar)
        guard let thisWeek = starts.last else { return nil }
        var totals: [Date: Double] = [:]
        for run in runs where run.date <= now {
            guard let start = calendar.dateInterval(of: .weekOfYear, for: run.date)?.start else { continue }
            totals[start, default: 0] += max(run.meters, 0)
        }
        let weeks = starts.map { Week(start: $0, meters: totals[$0] ?? 0, isCurrent: $0 == thisWeek) }
        let full = weeks.filter { !$0.isCurrent }
        guard full.count >= 3, full.contains(where: { $0.meters > 0 }) else { return nil }
        return WeeklyDistance(weeks: weeks)
    }

    // MARK: Run days

    public struct Day: Sendable, Equatable, Identifiable {
        public let date: Date
        public let ran: Bool
        public let isToday: Bool
        /// Later this week: drawn empty.
        public let isFuture: Bool

        public var id: Date { date }

        public init(date: Date, ran: Bool, isToday: Bool, isFuture: Bool) {
            self.date = date
            self.ran = ran
            self.isToday = isToday
            self.isFuture = isFuture
        }
    }

    public struct RunDays: Sendable, Equatable {
        /// Whole weeks, oldest first, each starting on the calendar's first weekday.
        public let weeks: [[Day]]

        public init(weeks: [[Day]]) {
            self.weeks = weeks
        }

        public var count: Int {
            weeks.joined().filter(\.ran).count
        }

        /// Run days a week, over the weeks shown.
        public var perWeek: Double {
            weeks.isEmpty ? 0 : Double(count) / Double(weeks.count)
        }
    }

    /// The last `weekCount` calendar weeks, this one last, or nil when the runs don't reach
    /// back to the first of them or none of the days has a run.
    public static func runDays(
        runs: [Run],
        coversFrom: Date,
        now: Date,
        weekCount: Int = 4,
        calendar: Calendar = .mondayFirst
    ) -> RunDays? {
        let starts = weekStarts(endingWith: now, count: weekCount, coversFrom: .distantPast, calendar: calendar)
        guard starts.count == weekCount, let first = starts.first, coversFrom <= first else { return nil }
        let ranOn = Set(runs.filter { $0.date <= now }.map { calendar.startOfDay(for: $0.date) })
        let today = calendar.startOfDay(for: now)
        let weeks: [[Day]] = starts.map { start in
            (0..<7).compactMap { offset in
                guard let date = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
                let day = calendar.startOfDay(for: date)
                return Day(date: day, ran: ranOn.contains(day), isToday: day == today, isFuture: day > today)
            }
        }
        let result = RunDays(weeks: weeks)
        return result.count > 0 ? result : nil
    }

    // MARK: Easy pace

    public struct PacePoint: Sendable, Equatable, Identifiable {
        public let weekStart: Date
        public let secondsPerKm: Double

        public var id: Date { weekStart }

        public init(weekStart: Date, secondsPerKm: Double) {
            self.weekStart = weekStart
            self.secondsPerKm = secondsPerKm
        }
    }

    public struct EasyPace: Sendable, Equatable {
        /// Oldest first; weeks without an easy run are left out.
        public let points: [PacePoint]
        /// How many weeks the chart spans, first to this one.
        public let weeks: Int

        public init(points: [PacePoint], weeks: Int) {
            self.points = points
            self.weeks = weeks
        }

        public var latest: Double { points.last?.secondsPerKm ?? 0 }

        /// Seconds per km from the first point to the latest: negative is faster.
        public var change: Double {
            guard let first = points.first, let last = points.last else { return 0 }
            return last.secondsPerKm - first.secondsPerKm
        }

        /// Within this many seconds per km reads as steady.
        public static let steadyBand: Double = 3
    }

    /// Each week's easy pace (time over distance of its easy runs) for up to `count` weeks
    /// ending with this one, or nil with fewer than 3 such weeks. Implausible paces are
    /// left out (`TrendSeries.plausiblePaceSecondsPerKm`).
    public static func easyPace(
        runs: [Run],
        coversFrom: Date,
        now: Date,
        count: Int = 8,
        calendar: Calendar = .mondayFirst
    ) -> EasyPace? {
        let starts = weekStarts(endingWith: now, count: count, coversFrom: coversFrom, calendar: calendar)
        guard let firstStart = starts.first else { return nil }
        var meters: [Date: Double] = [:]
        var seconds: [Date: Double] = [:]
        for run in runs where run.isEasy && run.date <= now && run.meters >= 1_000 && run.seconds > 0 {
            let pace = run.seconds / (run.meters / 1_000)
            guard TrendSeries.plausiblePaceSecondsPerKm.contains(pace),
                  let start = calendar.dateInterval(of: .weekOfYear, for: run.date)?.start,
                  start >= firstStart else { continue }
            meters[start, default: 0] += run.meters
            seconds[start, default: 0] += run.seconds
        }
        let points = starts.compactMap { start -> PacePoint? in
            guard let distance = meters[start], let time = seconds[start], distance > 0 else { return nil }
            return PacePoint(weekStart: start, secondsPerKm: time / (distance / 1_000))
        }
        guard points.count >= 3 else { return nil }
        return EasyPace(points: points, weeks: starts.count)
    }

    // MARK: Weeks

    /// The starts of up to `count` calendar weeks ending with `now`'s, oldest first, leaving
    /// out any week that starts before `coversFrom`. This week is always kept.
    static func weekStarts(endingWith now: Date, count: Int, coversFrom: Date, calendar: Calendar) -> [Date] {
        guard count > 0, let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return [] }
        var starts: [Date] = []
        for back in stride(from: count - 1, through: 0, by: -1) {
            guard let start = calendar.date(byAdding: .weekOfYear, value: -back, to: thisWeek) else { continue }
            if back == 0 || start >= coversFrom { starts.append(start) }
        }
        return starts
    }
}
