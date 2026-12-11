import Foundation

// The full-screen graphs behind Home's data cards: one series per card, over a range the
// runner picks, with the three stats under the graph. Designed in the Route Loop
// HomeLayout component ("Full-screen graphs"); the idea is CARROT Weather's, where a tap
// on any reading opens its own graph.
//
// Pure: the screen is `HomeMetricDetailView`. Values are in base units (metres, days,
// seconds per km); the view formats them in the runner's unit.

/// A Home card with a graph of its own.
public enum HomeMetric: String, CaseIterable, Sendable, Hashable {
    case weeklyDistance = "weekly_distance"
    case runDays = "run_days"
    case easyPace = "easy_pace"
    case month
    case streak

    /// The card a metric's graph opens from.
    public init?(card: HomeCardKind) {
        switch card {
        case .weeklyDistance: self = .weeklyDistance
        case .runDays: self = .runDays
        case .easyPace: self = .easyPace
        case .month: self = .month
        case .streak: self = .streak
        default: return nil
        }
    }

    public enum Bucket: Sendable { case day, week, month }

    public var bucket: Bucket {
        switch self {
        case .weeklyDistance, .runDays, .easyPace: return .week
        case .month: return .month
        case .streak: return .day
        }
    }

    /// The ranges its chips offer; the first is the default.
    public var ranges: [HomeMetricRange] {
        self == .month ? [.sixMonths, .year, .twoYears, .all] : [.threeMonths, .sixMonths, .year, .all]
    }
}

public enum HomeMetricRange: String, CaseIterable, Sendable, Hashable {
    case threeMonths = "3M"
    case sixMonths = "6M"
    case year = "1Y"
    case twoYears = "2Y"
    case all = "All"

    var months: Int? {
        switch self {
        case .threeMonths: return 3
        case .sixMonths: return 6
        case .year: return 12
        case .twoYears: return 24
        case .all: return nil
        }
    }
}

public struct HomeMetricSeries: Sendable, Equatable {

    public struct Point: Sendable, Equatable, Identifiable {
        public let start: Date
        /// Exclusive.
        public let end: Date
        public let value: Double
        /// The bucket still under way (this week, this month, today).
        public let isCurrent: Bool

        public var id: Date { start }

        public init(start: Date, end: Date, value: Double, isCurrent: Bool) {
            self.start = start
            self.end = end
            self.value = value
            self.isCurrent = isCurrent
        }
    }

    /// The three figures under the graph, in the metric's order (see the design's table).
    public struct Stats: Sendable, Equatable {
        public let first: Double
        public let second: Double
        public let third: Double

        public init(first: Double, second: Double, third: Double) {
            self.first = first
            self.second = second
            self.third = third
        }
    }

    public let metric: HomeMetric
    public let range: HomeMetricRange
    /// Oldest first. Easy pace leaves out weeks without an easy run.
    public let points: [Point]
    /// Days with a run in the range (the streak graph's third stat).
    public let runDays: Int

    public init(metric: HomeMetric, range: HomeMetricRange, points: [Point], runDays: Int = 0) {
        self.metric = metric
        self.range = range
        self.points = points
        self.runDays = runDays
    }

    /// The average of the finished buckets (all of them when none has finished), which
    /// the readout compares against and the weekly graph draws as a rule.
    public var average: Double {
        let finished = points.filter { !$0.isCurrent }
        let counted = finished.isEmpty ? points : finished
        guard !counted.isEmpty else { return 0 }
        return counted.reduce(0) { $0 + $1.value } / Double(counted.count)
    }

    public var stats: Stats {
        let values = points.map(\.value)
        let total = values.reduce(0, +)
        switch metric {
        case .weeklyDistance, .runDays, .month:
            // Average · Best · Total
            return Stats(first: average, second: values.max() ?? 0, third: total)
        case .easyPace:
            // Latest · Fastest · Change (negative is faster)
            let change = (points.last?.value ?? 0) - (points.first?.value ?? 0)
            return Stats(first: points.last?.value ?? 0, second: values.min() ?? 0, third: change)
        case .streak:
            // Current · Longest · Run days
            return Stats(first: points.last?.value ?? 0, second: values.max() ?? 0, third: Double(runDays))
        }
    }

    /// The point whose bucket holds `date`, for the graph's scrubbing.
    public func point(at date: Date) -> Point? {
        points.first { $0.start <= date && date < $0.end }
            ?? points.min { abs($0.start.timeIntervalSince(date)) < abs($1.start.timeIntervalSince(date)) }
    }

    // MARK: Building

    /// The series for `metric` over `range` from every run (`HomeTrends.Run`), ending with
    /// the bucket that holds `now`. Empty without runs.
    public static func make(
        _ metric: HomeMetric,
        range: HomeMetricRange,
        runs: [HomeTrends.Run],
        now: Date,
        calendar: Calendar = .mondayFirst
    ) -> HomeMetricSeries {
        let past = runs.filter { $0.date <= now }
        guard let firstRun = past.map(\.date).min() else {
            return HomeMetricSeries(metric: metric, range: range, points: [])
        }
        let component = metric.bucket.component
        guard let current = calendar.dateInterval(of: component, for: now) else {
            return HomeMetricSeries(metric: metric, range: range, points: [])
        }
        var from = firstRun
        if let months = range.months, let back = calendar.date(byAdding: .month, value: -months, to: now) {
            from = max(from, back)
        }
        guard let firstBucket = calendar.dateInterval(of: component, for: from)?.start else {
            return HomeMetricSeries(metric: metric, range: range, points: [])
        }

        // Bucket starts, oldest first. Bounded: 30 years of days.
        var starts: [Date] = []
        var cursor = firstBucket
        while cursor <= current.start, starts.count < 11_000 {
            starts.append(cursor)
            guard let next = calendar.date(byAdding: component, value: 1, to: cursor), next > cursor else { break }
            cursor = next
        }

        let points: [Point]
        var runDays = 0
        switch metric {
        case .weeklyDistance, .month:
            var meters: [Date: Double] = [:]
            for run in past {
                guard let start = calendar.dateInterval(of: component, for: run.date)?.start else { continue }
                meters[start, default: 0] += max(run.meters, 0)
            }
            points = starts.map { point($0, value: meters[$0] ?? 0, current: current.start, component, calendar) }
        case .runDays:
            var days: [Date: Set<Date>] = [:]
            for run in past {
                guard let start = calendar.dateInterval(of: component, for: run.date)?.start else { continue }
                days[start, default: []].insert(calendar.startOfDay(for: run.date))
            }
            points = starts.map {
                point($0, value: Double(days[$0]?.count ?? 0), current: current.start, component, calendar)
            }
        case .easyPace:
            var meters: [Date: Double] = [:]
            var seconds: [Date: Double] = [:]
            for run in past where run.isEasy && run.meters >= 1_000 && run.seconds > 0 {
                let pace = run.seconds / (run.meters / 1_000)
                guard TrendSeries.plausiblePaceSecondsPerKm.contains(pace),
                      let start = calendar.dateInterval(of: component, for: run.date)?.start else { continue }
                meters[start, default: 0] += run.meters
                seconds[start, default: 0] += run.seconds
            }
            points = starts.compactMap { start in
                guard let distance = meters[start], let time = seconds[start], distance > 0 else { return nil }
                return point(start, value: time / (distance / 1_000), current: current.start, component, calendar)
            }
        case .streak:
            // Counted from the first run, so a streak running into the range starts at its
            // true length.
            let ranOn = Set(past.map { calendar.startOfDay(for: $0.date) })
            var streak = 0
            var all: [Point] = []
            var day = calendar.startOfDay(for: firstRun)
            while day <= current.start, all.count < 11_000 {
                streak = ranOn.contains(day) ? streak + 1 : 0
                if day >= firstBucket, ranOn.contains(day) { runDays += 1 }
                if day >= firstBucket {
                    all.append(point(day, value: Double(streak), current: current.start, component, calendar))
                }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day), next > day else { break }
                day = next
            }
            // Today without a run yet doesn't break the streak until the day is over.
            if let last = all.last, last.isCurrent, last.value == 0, all.count >= 2 {
                all[all.count - 1] = Point(
                    start: last.start, end: last.end, value: all[all.count - 2].value, isCurrent: true
                )
            }
            points = all
        }
        return HomeMetricSeries(metric: metric, range: range, points: points, runDays: runDays)
    }

    private static func point(
        _ start: Date,
        value: Double,
        current: Date,
        _ component: Calendar.Component,
        _ calendar: Calendar
    ) -> Point {
        let end = calendar.date(byAdding: component, value: 1, to: start) ?? start
        return Point(start: start, end: end, value: value, isCurrent: start == current)
    }
}

extension HomeMetric.Bucket {
    var component: Calendar.Component {
        switch self {
        case .day: return .day
        case .week: return .weekOfYear
        case .month: return .month
        }
    }
}
