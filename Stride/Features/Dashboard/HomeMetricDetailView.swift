import SwiftUI
import SwiftData
import Charts

// The full-screen graph a Home data card opens (Weekly distance, Run days, Easy pace, This
// month, Streak): range chips, a readout for the selected bucket, a graph to scrub, three
// stats and a way on to Progress. Designed in the Route Loop HomeLayout component
// ("Full-screen graphs"); the idea is CARROT Weather's. The numbers are StrideCore's
// `HomeMetricSeries`.

struct HomeMetricDetailView: View {
    let metric: HomeMetric

    /// Every run, numbers only: the graph reaches back further than Home's newest 60.
    @Query(RunWorkout.allRunsSummaryDescriptor) private var workouts: [RunWorkout]

    @Environment(AppSettings.self) private var appSettings
    @Environment(AppContainer.self) private var container
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @AppStorage private var rangeRaw: String
    @State private var series: HomeMetricSeries?
    @State private var selectedDate: Date?
    @State private var drawn = false
    @ScaledMetric(relativeTo: .body) private var chartHeight: CGFloat = 280

    init(metric: HomeMetric) {
        self.metric = metric
        _rangeRaw = AppStorage(wrappedValue: metric.ranges[0].rawValue, "homeGraphRange.\(metric.rawValue)")
    }

    private var range: HomeMetricRange {
        HomeMetricRange(rawValue: rangeRaw).flatMap { metric.ranges.contains($0) ? $0 : nil } ?? metric.ranges[0]
    }

    private var unit: UnitPreference { appSettings.unitPreference }

    private var shown: HomeMetricSeries.Point? {
        guard let series else { return nil }
        if let selectedDate, let point = series.point(at: selectedDate) { return point }
        return series.points.last
    }

    /// Changes when the graph's numbers do: the range, the runs, the day.
    private var seriesKey: String {
        let day = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        return "\(range.rawValue)|\(workouts.count)|\(workouts.last?.date.timeIntervalSince1970 ?? 0)|\(day)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                rangeChips
                if let series, !series.points.isEmpty {
                    readout(series)
                    chart(series)
                    stats(series)
                } else if series != nil {
                    StrideEmptyState(
                        "Nothing to graph yet",
                        systemImage: "chart.bar",
                        description: Text("Runs you log show up here.")
                    ) { EmptyView() }
                }
                progressLink
            }
            .padding(AppSpacing.lg)
        }
        .background(Color.surfacePrimary)
        .navigationTitle(metric.title)
        .navigationBarTitleDisplayMode(.large)
        .task(id: seriesKey) { buildSeries() }
    }

    private func buildSeries() {
        let runs = workouts.runsOnly.map {
            HomeTrends.Run(
                date: $0.date,
                meters: $0.distanceMeters,
                seconds: $0.durationSeconds,
                isEasy: $0.workoutType == .easy
            )
        }
        let fresh = HomeMetricSeries.make(metric, range: range, runs: runs, now: Date())
        let animation: Animation? = series == nil ? nil : (reduceMotion ? AppAnimation.reduced : AppAnimation.gentle)
        withAnimation(animation) {
            series = fresh
            selectedDate = nil
        }
        guard !drawn else { return }
        if reduceMotion {
            drawn = true
        } else {
            withAnimation(AppAnimation.gentle) { drawn = true }
        }
    }

    // MARK: Range

    private var rangeChips: some View {
        HStack(spacing: AppSpacing.sm) {
            ForEach(metric.ranges, id: \.self) { option in
                Button(option.title) { rangeRaw = option.rawValue }
                    .buttonStyle(.strideChip(selected: option == range))
            }
            Spacer(minLength: 0)
        }
        .sensoryFeedback(.selection, trigger: rangeRaw)
    }

    // MARK: Readout

    private func readout(_ series: HomeMetricSeries) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xxs) {
            if let point = shown {
                Text(verbatim: metric.figure(point.value, unit: unit))
                    .font(.dsTitle1)
                    .monospacedDigit()
                    .strideNumericTransition()
                Text(verbatim: metric.period(point))
                    .font(.dsSubhead)
                    .foregroundStyle(.textSecondary)
                if let comparison = metric.comparison(point.value, average: series.average, unit: unit) {
                    Text(verbatim: comparison)
                        .font(.dsCaption)
                        .foregroundStyle(.textSecondary)
                        .monospacedDigit()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }

    // MARK: Graph

    private func plotted(_ value: Double) -> Double {
        switch metric {
        case .weeklyDistance, .month: return value.distanceValue(unit: unit)
        // Faster is higher: pace in the runner's unit, upside down.
        case .easyPace: return -(unit == .metric ? value : value * 1.609_344)
        case .runDays, .streak: return value
        }
    }

    private func chart(_ series: HomeMetricSeries) -> some View {
        let selected = selectedDate.flatMap(series.point(at:))
        let xUnit: Calendar.Component = metric.bucket == .month ? .month : (metric.bucket == .week ? .weekOfYear : .day)
        // Past about a year of weeks the labels need the year rather than the day.
        let axisFormat: Date.FormatStyle = series.points.count > 60 && metric.bucket != .day
            ? Date.FormatStyle().month(.abbreviated).year(.twoDigits)
            : Date.FormatStyle().month(.abbreviated).day()
        return Chart {
            ForEach(series.points) { point in
                marks(
                    point,
                    value: drawn ? plotted(point.value) : (metric == .easyPace ? plotted(series.average) : 0),
                    dimmed: selected != nil && selected?.id != point.id,
                    xUnit: xUnit
                )
            }
            if metric == .weeklyDistance || metric == .month {
                RuleMark(y: .value("Average", plotted(series.average)))
                    .foregroundStyle(.textSecondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            if let selected {
                RuleMark(x: .value("Selected", selected.start, unit: xUnit))
                    .foregroundStyle(Color.brand)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
        }
        .chartXSelection(value: $selectedDate)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisGridLine().foregroundStyle(Color.textSecondary.opacity(0.2))
                AxisValueLabel(format: axisFormat)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(Color.textSecondary.opacity(0.2))
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(verbatim: metric == .easyPace
                            ? (-number).paceValueString(unit: .metric)
                            : number.formatted(.number.precision(.fractionLength(0))))
                    }
                }
            }
        }
        .frame(height: chartHeight)
        .sensoryFeedback(.selection, trigger: selected?.id)
        .chartAccessibility(String(localized: "\(metric.title) graph"), accessibilitySeries(series))
    }

    @ChartContentBuilder
    private func marks(
        _ point: HomeMetricSeries.Point,
        value: Double,
        dimmed: Bool,
        xUnit: Calendar.Component
    ) -> some ChartContent {
        let date = PlottableValue.value("Date", point.start, unit: xUnit)
        let amount = PlottableValue.value("Value", value)
        switch metric {
        case .weeklyDistance, .month, .runDays:
            BarMark(x: date, y: amount)
                .foregroundStyle(.routeBar)
                .opacity(dimmed ? 0.45 : 1)
                .cornerRadius(AppRadius.micro)
        case .easyPace:
            LineMark(x: date, y: amount)
                .foregroundStyle(.route)
                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                .interpolationMethod(.monotone)
            PointMark(x: date, y: amount)
                .foregroundStyle(Color.brand)
                .symbolSize(dimmed ? 16 : 30)
        case .streak:
            AreaMark(x: date, y: amount)
                .foregroundStyle(LinearGradient.route.opacity(0.3))
                .interpolationMethod(.stepEnd)
            LineMark(x: date, y: amount)
                .foregroundStyle(.route)
                .lineStyle(StrokeStyle(lineWidth: 2))
                .interpolationMethod(.stepEnd)
        }
    }

    private func accessibilitySeries(_ series: HomeMetricSeries) -> ChartAccessibility.Series {
        ChartAccessibility.Series(
            points: series.points.map { ChartAccessibility.Point(label: metric.period($0), value: $0.value) },
            valueAxisLabel: metric.title,
            format: { metric.figure($0, unit: unit) }
        )
    }

    // MARK: Stats

    private func stats(_ series: HomeMetricSeries) -> some View {
        let figures = series.stats
        let titles = metric.statTitles
        let values = [figures.first, figures.second, figures.third]
        return HStack(spacing: AppSpacing.md) {
            ForEach(0..<3, id: \.self) { index in
                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                    Text(titles[index])
                        .strideEyebrow()
                        .foregroundStyle(.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(verbatim: metric.statFigure(index, values[index], unit: unit))
                        .font(.bodyStrong)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(AppSpacing.md)
                .strideCard(cornerRadius: AppRadius.md)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var progressLink: some View {
        Button {
            dismiss()
            container.appNavigation.select(.progress)
        } label: {
            HStack {
                Text("See it in Progress")
                    .font(.bodyStrong)
                Spacer()
                StrideIcon(name: .chevronRight, size: 12, color: .secondary, strokeWeight: 2)
            }
            .padding(AppSpacing.lg)
            .strideCard()
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Copy

extension HomeMetric {
    var title: String {
        switch self {
        case .weeklyDistance: return String(localized: "Weekly distance")
        case .runDays: return String(localized: "Run days")
        case .easyPace: return String(localized: "Easy pace")
        case .month: return String(localized: "Monthly distance")
        case .streak: return String(localized: "Streak")
        }
    }

    var statTitles: [LocalizedStringKey] {
        switch self {
        case .weeklyDistance: return ["Average week", "Best week", "Total"]
        case .runDays: return ["Average a week", "Most", "Total"]
        case .easyPace: return ["Latest", "Fastest week", "Change"]
        case .month: return ["Average month", "Best month", "Total"]
        case .streak: return ["Current", "Longest", "Run days"]
        }
    }

    /// One bucket's value as the readout says it.
    func figure(_ value: Double, unit: UnitPreference) -> String {
        switch self {
        case .weeklyDistance, .month: return value.distanceString(unit: unit)
        case .runDays:
            return value == 1 ? String(localized: "1 run day") : String(localized: "\(Int(value.rounded())) run days")
        case .easyPace: return value.paceString(unit: unit)
        case .streak:
            return value == 1 ? String(localized: "1 day") : String(localized: "\(Int(value.rounded())) days")
        }
    }

    func statFigure(_ index: Int, _ value: Double, unit: UnitPreference) -> String {
        switch self {
        case .runDays:
            return index == 0 ? value.decimalString(fractionDigits: 1) : String(Int(value.rounded()))
        case .easyPace where index == 2:
            let perUnit = Int((abs(value) * (unit == .metric ? 1 : 1.609_344)).rounded())
            let label = unit == .metric ? String(localized: "s/km") : String(localized: "s/mi")
            if perUnit == 0 { return String(localized: "Steady") }
            return value < 0
                ? String(localized: "\(perUnit) \(label) faster")
                : String(localized: "\(perUnit) \(label) slower")
        case .streak where index == 2:
            return String(Int(value.rounded()))
        default:
            return figure(value, unit: unit)
        }
    }

    /// The bucket's dates: "Week of 1 Dec", "December 2026", "Thu, 10 Dec".
    func period(_ point: HomeMetricSeries.Point) -> String {
        switch bucket {
        case .week:
            let start = point.start.formatted(.dateTime.day().month(.abbreviated))
            return String(localized: "Week of \(start)")
        case .month:
            return point.start.formatted(.dateTime.month(.wide).year())
        case .day:
            return point.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        }
    }

    /// Against the range's average, for the readout; nil for the streak.
    func comparison(_ value: Double, average: Double, unit: UnitPreference) -> String? {
        let difference = value - average
        switch self {
        case .weeklyDistance, .month:
            let amount = abs(difference).distanceString(unit: unit)
            return difference >= 0
                ? String(localized: "+\(amount) on your average")
                : String(localized: "\(amount) under your average")
        case .runDays:
            let amount = abs(difference).decimalString(fractionDigits: 1)
            return difference >= 0
                ? String(localized: "\(amount) more than your average")
                : String(localized: "\(amount) fewer than your average")
        case .easyPace:
            let perUnit = Int((abs(difference) * (unit == .metric ? 1 : 1.609_344)).rounded())
            let label = unit == .metric ? String(localized: "s/km") : String(localized: "s/mi")
            if perUnit == 0 { return String(localized: "Right on your average") }
            return difference < 0
                ? String(localized: "\(perUnit) \(label) faster than your average")
                : String(localized: "\(perUnit) \(label) slower than your average")
        case .streak:
            return nil
        }
    }
}

extension HomeMetricRange {
    var title: LocalizedStringKey {
        switch self {
        case .threeMonths: return "3M"
        case .sixMonths: return "6M"
        case .year: return "1Y"
        case .twoYears: return "2Y"
        case .all: return "All"
        }
    }
}
