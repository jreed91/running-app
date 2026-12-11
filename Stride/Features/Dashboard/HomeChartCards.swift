import SwiftUI
import Charts

// Home's chart cards: weekly distance, run days and easy pace. One figure on the left, a
// small chart on the right, no axes. A tap opens Progress. See `HomeTrends` for the numbers
// and the Route Loop HomeLayout component for the design.

// MARK: - Shared frame

/// The frame every chart card shares: eyebrow, figure and caption beside a 56pt chart, the
/// chart under the words at accessibility sizes.
struct HomeChartCard<Chart: View>: View {
    let eyebrow: LocalizedStringKey
    let figure: String
    let caption: String
    /// What the chart shows, for VoiceOver.
    let summary: String
    /// Half width, two to a row: the chart goes under the figure and the caption drops.
    var small = false
    @ViewBuilder let chart: () -> Chart

    @Environment(AppContainer.self) private var container
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button {
            container.appNavigation.select(.progress)
        } label: {
            layout
                .padding(AppSpacing.lg)
                .strideCard()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(eyebrow))
        .accessibilityValue(Text(verbatim: "\(figure). \(caption). \(summary)"))
        .accessibilityHint(Text("Opens Progress"))
    }

    @ViewBuilder
    private var layout: some View {
        if small {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(eyebrow)
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
                    .lineLimit(1)
                Text(verbatim: figure)
                    .font(.dsTitle3)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                chart().frame(height: 48)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                words
                chart().frame(height: 56)
            }
        } else {
            HStack(alignment: .center, spacing: AppSpacing.md) {
                words
                Spacer(minLength: 0)
                chart()
                    .frame(width: 136, height: 56)
            }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xxs) {
            Text(eyebrow)
                .strideEyebrow()
                .foregroundStyle(.textSecondary)
            Text(verbatim: figure)
                .font(.dsTitle3)
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(verbatim: caption)
                .font(.dsCaption)
                .foregroundStyle(.textSecondary)
                .monospacedDigit()
        }
    }
}

/// Whether a chart has drawn in yet: once, when it first appears; at once under Reduce Motion.
private struct ChartDrawIn: ViewModifier {
    @Binding var drawn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.onAppear {
            guard !drawn else { return }
            if reduceMotion {
                drawn = true
            } else {
                withAnimation(AppAnimation.gentle) { drawn = true }
            }
        }
    }
}

// MARK: - Weekly distance

struct HomeWeeklyDistanceCard: View {
    let weekly: HomeTrends.WeeklyDistance
    let unit: UnitPreference
    var small = false

    @State private var drawn = false

    var body: some View {
        let average = weekly.averageMeters.distanceValue(unit: unit)
        HomeChartCard(
            eyebrow: "Weekly distance",
            figure: String(localized: "\(weekly.averageMeters.distanceString(unit: unit)) a week"),
            caption: String(localized: "This week \(weekly.thisWeekMeters.distanceString(unit: unit)) so far"),
            summary: String(localized: """
                Weekly distance for \(weekly.weeks.count) weeks, highest \
                \(weekly.highestMeters.distanceString(unit: unit)).
                """),
            small: small
        ) {
            Chart {
                ForEach(weekly.weeks) { week in
                    BarMark(
                        x: .value("Week", week.start, unit: .weekOfYear),
                        y: .value("Distance", drawn ? week.meters.distanceValue(unit: unit) : 0)
                    )
                    .foregroundStyle(.routeBar)
                    .opacity(week.isCurrent ? 1 : 0.45)
                    .cornerRadius(AppRadius.micro)
                }
                RuleMark(y: .value("Average", average))
                    .foregroundStyle(.textSecondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartYScale(domain: 0...max(weekly.highestMeters.distanceValue(unit: unit), 0.1))
            .modifier(ChartDrawIn(drawn: $drawn))
        }
    }
}

// MARK: - Run days

struct HomeRunDaysCard: View {
    let days: HomeTrends.RunDays
    var small = false

    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HomeChartCard(
            eyebrow: "Run days",
            figure: days.count == 1 ? String(localized: "1 run day") : String(localized: "\(days.count) run days"),
            caption: String(
                localized: "\(days.perWeek.decimalString(fractionDigits: 1)) a week, last \(days.weeks.count) weeks"
            ),
            summary: String(
                localized: "A dot for each day of the last \(days.weeks.count) weeks, filled on days with a run."
            ),
            small: small
        ) {
            Grid(horizontalSpacing: AppSpacing.xs, verticalSpacing: AppSpacing.xs) {
                ForEach(Array(days.weeks.enumerated()), id: \.offset) { row, week in
                    GridRow {
                        ForEach(week) { day in
                            dot(day)
                                .opacity(drawn ? 1 : 0)
                                .animation(
                                    reduceMotion ? AppAnimation.reduced : AppAnimation.gentle.delay(Double(row) * 0.03),
                                    value: drawn
                                )
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .modifier(ChartDrawIn(drawn: $drawn))
        }
    }

    @ViewBuilder
    private func dot(_ day: HomeTrends.Day) -> some View {
        let size: CGFloat = 9
        if day.isFuture {
            Color.clear.frame(width: size, height: size)
        } else {
            Circle()
                .fill(day.ran ? AnyShapeStyle(Color.brand) : AnyShapeStyle(Color.textSecondary.opacity(0.2)))
                .frame(width: size, height: size)
                .overlay {
                    if day.isToday {
                        Circle().strokeBorder(Color.brand, lineWidth: 1.5).padding(-2.5)
                    }
                }
        }
    }
}

// MARK: - Easy pace

struct HomeEasyPaceCard: View {
    let pace: HomeTrends.EasyPace
    let unit: UnitPreference
    var small = false

    @State private var drawn = false

    private var caption: String {
        let change = pace.change
        guard abs(change) >= HomeTrends.EasyPace.steadyBand else {
            return String(localized: "Steady over \(pace.weeks) weeks")
        }
        // Seconds in the runner's unit: per mile is 1.609 times per km.
        let perUnit = Int((abs(change) * (unit == .metric ? 1 : 1.609_344)).rounded())
        let label = unit == .metric ? String(localized: "s/km") : String(localized: "s/mi")
        return change < 0
            ? String(localized: "\(perUnit) \(label) faster than \(pace.weeks) weeks ago")
            : String(localized: "\(perUnit) \(label) slower than \(pace.weeks) weeks ago")
    }

    var body: some View {
        let values = pace.points.map(\.secondsPerKm)
        let low = (values.min() ?? 0) - 5
        let high = (values.max() ?? 0) + 5
        HomeChartCard(
            eyebrow: "Easy pace",
            figure: pace.latest.paceString(unit: unit),
            caption: caption,
            summary: String(localized: "Easy-run pace each week for \(pace.weeks) weeks. Faster is higher."),
            small: small
        ) {
            Chart {
                ForEach(pace.points) { point in
                    LineMark(
                        x: .value("Week", point.weekStart, unit: .weekOfYear),
                        // Faster is higher: plot the pace upside down.
                        y: .value("Pace", -point.secondsPerKm)
                    )
                    .foregroundStyle(.route)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
                }
                if let last = pace.points.last {
                    PointMark(
                        x: .value("Week", last.weekStart, unit: .weekOfYear),
                        y: .value("Pace", -last.secondsPerKm)
                    )
                    .foregroundStyle(Color.brand)
                    .symbolSize(36)
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartYScale(domain: -high...(-low))
            .opacity(drawn ? 1 : 0)
            .modifier(ChartDrawIn(drawn: $drawn))
        }
    }
}
