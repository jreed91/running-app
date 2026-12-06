import SwiftUI
import Charts
import SwiftData

struct RaceInsightsView: View {

    /// Bounded to a year (U9). Every figure on this screen comes from
    /// `WorkoutAnalyticsService.snapshot`, whose widest lookback is eight weeks, or
    /// from the most recent qualifying run — so a year is already far more history
    /// than anything here reads.
    @Query private var workouts: [RunWorkout]

    @Query private var profiles: [UserProfile]
    private var profile: UserProfile? { profiles.first }

    @Query(filter: #Predicate<TrainingPlan> { $0.isActive == true })
    private var activePlans: [TrainingPlan]

    @Environment(AppSettings.self) private var appSettings

    @State private var appeared = false

    init() {
        // A `@Query`'s descriptor is fixed at view-initialisation, so the window is
        // set here rather than in a computed property.
        let cutoff = Calendar.current.date(byAdding: .day, value: -365, to: Date())
            ?? Date.distantPast
        // Runs only — this screen predicts race times (N38, B8).
        let walkRaw = WorkoutType.walk.rawValue
        let crossTrainingRaw = WorkoutType.crossTraining.rawValue
        // Numbers only; the snapshot's splits for its last few weeks fault in per run.
        _workouts = Query(RunWorkout.summary(FetchDescriptor<RunWorkout>(
            predicate: #Predicate {
                $0.date >= cutoff && $0.workoutTypeRaw != walkRaw && $0.workoutTypeRaw != crossTrainingRaw
            },
            sortBy: [SortDescriptor(\RunWorkout.date)]
        )))
    }

    // MARK: - Snapshot

    private var snapshot: PerformanceSnapshot? {
        guard let prof = profile else { return nil }
        return WorkoutAnalyticsService().snapshot(from: workouts, profile: prof)
    }

    // MARK: - Race and fitness

    /// The race being predicted: the active plan's when it has one, as the race hub and
    /// Plan read it, so all three predict the same race against the same goal.
    private var racePlan: TrainingPlan? {
        guard let plan = activePlans.first, plan.planKind.hasGoalRace, plan.targetRace.isGoalRace,
              plan.effectiveRaceDistanceMeters > 0 else { return nil }
        return plan
    }

    private var raceDistanceMeters: Double? {
        racePlan?.effectiveRaceDistanceMeters ?? profile?.effectiveRaceDistanceMeters
    }

    private var goalFinishSeconds: TimeInterval {
        racePlan?.goalTimeSeconds ?? profile?.goalFinishTime ?? 0
    }

    private var raceDisplayName: String {
        racePlan?.targetRace.localizedName ?? profile?.goalRace.localizedName ?? "Race"
    }

    /// The fitness every figure here predicts from; see `RaceDayPlan.currentVDOT`.
    private var currentVDOT: Double? {
        RaceDayPlan.currentVDOT(runs: workouts, profile: profile)
    }

    /// The same prediction Plan's pace insights and the race hub show.
    private var predictedFinishSeconds: TimeInterval? {
        guard let distance = raceDistanceMeters else { return nil }
        return RaceDayPlan.predictedFinishSeconds(
            runs: workouts,
            profile: profile,
            distanceMeters: distance,
            now: Date()
        )
    }

    // MARK: - Prediction points

    /// One point per week, the week's fastest prediction (Impeccable audit F1). One point
    /// per run zigzagged by minutes per mile, because an easy run predicts a slow race and
    /// an interval session a fast one, and the trend chip was fitted to that zigzag.
    private var pacePredictionPoints: [PacePredictionPoint] {
        guard let raceDistance = raceDistanceMeters else { return [] }
        let perRun: [(date: Date, secondsPerKm: Double)] = workouts.compactMap { workout in
            guard let pace = PaceCalculatorService.predictedRacePaceSecondsPerKm(
                workoutDistanceMeters: workout.distanceMeters,
                workoutDurationSeconds: workout.durationSeconds,
                raceDistanceMeters: raceDistance
            ) else { return nil }
            return (date: workout.date, secondsPerKm: pace)
        }
        return PaceCalculatorService.weeklyBestPredictions(perRun).map {
            PacePredictionPoint(date: $0.weekStart, predictedPaceSecondsPerKm: $0.secondsPerKm)
        }
    }

    /// `color` fills the dot; `textColor` is the darker shade for the word beside it.
    private typealias PaceTrend = (label: String, color: Color, textColor: Color)

    private func paceTrend(_ points: [PacePredictionPoint]) -> PaceTrend {
        guard points.count >= 3 else {
            return ("Not enough data", .secondary, .textSecondary)
        }
        let rawPoints = points.map {
            (x: $0.date.timeIntervalSinceReferenceDate, y: $0.predictedPaceSecondsPerKm)
        }
        guard let slopePerSecond = PaceCalculatorService.linearRegressionSlope(rawPoints) else {
            return ("Stable", .secondary, .textSecondary)
        }
        let slopePerWeek = slopePerSecond * 7 * 86_400
        switch slopePerWeek {
        case ..<(-1.0): return ("Improving", Color.success, Color.successText)
        case 1.0...:    return ("Declining", Color.destructive, Color.destructiveText)
        default:        return ("Stable", .secondary, .textSecondary)
        }
    }

    private var currentPredictedFinishTime: String {
        predictedFinishSeconds?.durationString ?? "--:--"
    }

    /// Seconds the predicted finish is behind (+) or ahead (−) of the goal, or
    /// `nil` when there is no goal or not enough data to make a prediction. Returning
    /// `nil` (rather than 0) keeps the "On goal pace" state from showing when the
    /// gap is simply unknown.
    private var goalGapSeconds: Double? {
        guard goalFinishSeconds > 0, let predicted = predictedFinishSeconds else { return nil }
        return predicted - goalFinishSeconds
    }

    /// The same paces as Plan's pace insights, from the same VDOT.
    private var trainingPacesForVDOT: TrainingPaces? {
        currentVDOT.map { PaceCalculatorService.trainingPaces(forVDOT: $0) }
    }

    private var improvementTips: [String] {
        guard let snap = snapshot else { return [] }
        var tips: [String] = []

        switch snap.performanceTrend {
        case .improving:
            tips.append("Your fitness is trending up. Consider adding 4–6 strides after easy runs to sharpen leg turnover.")
        case .onTrack:
            tips.append("You're on track. Adding a weekly tempo run will push your lactate threshold higher.")
        case .struggling:
            tips.append("Your recent sessions show signs of fatigue. Prioritise an extra easy day and focus on sleep quality this week.")
        }

        if let fatigue = snap.intervalFatigueRatio, fatigue > 1.15 {
            tips.append("Your heart rate is drifting high late in intervals. Replace one interval day with an easy aerobic run.")
        }

        let weeklyKm = snap.averageWeeklyDistanceMeters / 1_000
        if tips.count < 3, weeklyKm < 25 {
            // In the runner's own unit; 20 mi is the round figure nearest 30 km.
            let unit = appSettings.unitPreference
            let average: Double
            let target: Int
            switch unit {
            case .metric:   average = weeklyKm;              target = 30
            case .imperial: average = weeklyKm / 1.609_344;  target = 20
            }
            tips.append(String(
                format: "Your weekly volume averages %.0f %@. Gradually building to %d+ %@ (10%% per week) will improve your aerobic base.",
                average,
                unit.distanceLabel,
                target,
                unit.distanceLabel
            ))
        }

        if tips.count < 3, snap.recentQualityPaceSecondsPerKm == nil {
            tips.append("No quality sessions detected recently. Adding one tempo or interval workout per week accelerates fitness gains.")
        }

        if tips.count < 3, let gap = goalGapSeconds, gap > 0 {
            let gapMinutes = Int(gap / 60)
            tips.append(String(format: "You're about %d min behind your goal. Weekly threshold workouts are the most effective way to close that gap.", gapMinutes))
        }

        return Array(tips.prefix(3))
    }

    // MARK: - Body

    var body: some View {
        // Worked out once per pass: the hero's trend and the chart both read it, and it
        // runs a prediction for every run of the year.
        let points = pacePredictionPoints
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                raceFitnessHeroCard(trend: paceTrend(points))
                    .strideEntrance(appeared)

                predictedRacePaceChart(points)
                    .strideEntrance(appeared, delay: AppAnimation.stagger)

                trainingZonesCard
                    .strideEntrance(appeared, delay: AppAnimation.stagger * 2)

                performanceMetricsCard
                    .strideEntrance(appeared, delay: AppAnimation.stagger * 3)

                improvementTipsCard
                    .strideEntrance(appeared, delay: AppAnimation.stagger * 4)
            }
            .padding()
            .strideReadableWidth()
            .task { appeared = true }
        }
        .background(Color.surfacePrimary)
    }

    // MARK: - Card 1: Race Fitness Hero

    private func raceFitnessHeroCard(trend: PaceTrend) -> some View {
        let raceName = raceDisplayName
        let goalTime = goalFinishSeconds
        let gap = goalGapSeconds

        return VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("RACE FITNESS")
                .strideEyebrow()
                .foregroundStyle(.textSecondary)

            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text("Predicted \(raceName)")
                        .font(.dsCaption)
                        .foregroundStyle(.textSecondary)
                    Text(currentPredictedFinishTime)
                        .font(.metricSmall)

                    if goalTime > 0 {
                        HStack(spacing: AppSpacing.xs) {
                            Text("Goal:")
                                .font(.captionStrong)
                                .foregroundStyle(.textSecondary)
                            Text(goalTime.durationString)
                                .font(.captionStrong)
                                .foregroundStyle(.textSecondary)
                        }
                        // Only show a goal comparison when a prediction exists; a nil
                        // gap means "no data", not "on goal pace".
                        if let gap {
                            if gap > 0 {
                                // m:ss, like Pace insights' "2:57 ahead of goal".
                                Text("\(gap.durationString) behind goal")
                                    .font(.captionStrong)
                                    .foregroundStyle(.destructiveText)
                            } else if gap < 0 {
                                Text("\((-gap).durationString) ahead of goal")
                                    .font(.captionStrong)
                                    .foregroundStyle(.successText)
                            } else {
                                Text("On goal pace")
                                    .font(.captionStrong)
                                    .foregroundStyle(.successText)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .trailing, spacing: AppSpacing.xs) {
                    Text("Trend")
                        .font(.dsCaption)
                        .foregroundStyle(.textSecondary)
                    HStack(spacing: AppSpacing.xs) {
                        Circle()
                            .fill(trend.color)
                            .frame(width: 8, height: 8)
                        Text(trend.label)
                            .font(.bodyStrong)
                            .foregroundStyle(trend.textColor)
                    }
                }
            }
        }
        .padding(AppSpacing.lg)
        .strideCard()
    }

    // MARK: - Card 2: Predicted Race Pace Chart

    /// The chart is its own view, `PredictedPaceChart`, holding its own selection: a drag
    /// across it used to re-run this whole screen's body on every touch, and each pass
    /// worked out the year's predictions again once per drawn point (to find the selected
    /// one) and the performance snapshot twice.
    private func predictedRacePaceChart(_ points: [PacePredictionPoint]) -> some View {
        chartCard("PREDICTED RACE PACE") {
            if points.isEmpty {
                emptyDataPlaceholder("Log at least 2 runs of 1.5 km+ to see a prediction.")
            } else {
                PredictedPaceChart(points: points, unit: appSettings.unitPreference)
            }
        }
    }

    // MARK: - Card 3: Training Zones

    private var trainingZonesCard: some View {
        chartCard("TRAINING ZONES") {
            if let paces = trainingPacesForVDOT {
                VStack(spacing: 0) {
                    zoneRow(
                        label: "Easy",
                        paceText: "\(paces.easyRange.lowerBound.paceString(unit: appSettings.unitPreference)) – \(paces.easyRange.upperBound.paceString(unit: appSettings.unitPreference))",
                        color: .zoneEasy,
                        icon: .walk
                    )
                    Divider().padding(.leading, AppSpacing.huge)
                    zoneRow(
                        label: "Marathon",
                        paceText: paces.marathon.paceString(unit: appSettings.unitPreference),
                        color: .zoneMarathon,
                        icon: .run
                    )
                    Divider().padding(.leading, AppSpacing.huge)
                    zoneRow(
                        label: "Tempo",
                        paceText: paces.threshold.paceString(unit: appSettings.unitPreference),
                        color: .zoneTempo,
                        icon: .tempo
                    )
                    Divider().padding(.leading, AppSpacing.huge)
                    zoneRow(
                        label: "Interval",
                        paceText: paces.interval.paceString(unit: appSettings.unitPreference),
                        color: .zoneInterval,
                        icon: .bolt
                    )
                    Divider().padding(.leading, AppSpacing.huge)
                    zoneRow(
                        label: "Repetition",
                        paceText: paces.repetition.paceString(unit: appSettings.unitPreference),
                        color: .zoneMax,
                        icon: .flame
                    )
                }
            } else {
                emptyDataPlaceholder("Log quality runs to unlock personalised training zones.")
            }
        }
    }

    private func zoneRow(label: String, paceText: String, color: Color, icon: StrideIconName) -> some View {
        HStack(spacing: AppSpacing.smPlus) {
            StrideIcon(name: icon, size: 18, color: color, strokeWeight: 2.0)
                .frame(width: 22)
            Text(label)
                .font(.bodyStrong)
                .foregroundStyle(.primary)
            Spacer()
            Text(paceText)
                .font(.dsFootnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(color)
        }
        .padding(.vertical, AppSpacing.md)
    }

    // MARK: - Card 4: Performance Metrics

    private var performanceMetricsCard: some View {
        chartCard("PERFORMANCE METRICS") {
            if let snap = snapshot {
                LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: AppSpacing.md) {
                    // The VDOT the zones and prediction above use, whole like Progress' hero.
                    metricsCell(
                        value: currentVDOT.map { String(format: "%.0f", $0) } ?? "--",
                        label: "VDOT"
                    )
                    metricsCell(
                        value: weeklyVolumeString(meters: snap.averageWeeklyDistanceMeters),
                        label: "Avg weekly vol"
                    )
                    if let fatigue = snap.intervalFatigueRatio {
                        metricsCell(
                            value: String(format: "%.2f", fatigue),
                            label: "Interval fatigue",
                            valueColor: fatigue > 1.15 ? .destructiveText : .successText,
                            // The colour alone is not the verdict.
                            note: fatigue > 1.15 ? String(localized: "High") : String(localized: "Normal")
                        )
                    }
                    if let ratio = snap.lastIntervalPaceRatio {
                        metricsCell(
                            value: String(format: "%.0f%%", ratio * 100),
                            label: "vs interval target",
                            valueColor: ratio < 1.0 ? .successText : (ratio > 1.07 ? .destructiveText : .primary),
                            note: ratio < 1.0 ? String(localized: "Faster")
                                : (ratio > 1.07 ? String(localized: "Slower") : String(localized: "On target"))
                        )
                    }
                }
            } else {
                emptyDataPlaceholder("Log more runs to see performance metrics.")
            }
        }
    }

    private func weeklyVolumeString(meters: Double) -> String {
        switch appSettings.unitPreference {
        case .metric:   return String(format: "%.0f km/wk", meters / 1_000)
        case .imperial: return String(format: "%.0f mi/wk", meters / 1_609.344)
        }
    }

    private func metricsCell(
        value: String,
        label: String,
        valueColor: Color = .primary,
        note: String? = nil
    ) -> some View {
        VStack(spacing: AppSpacing.xs) {
            Text(value)
                .font(.dsCallout.weight(.bold).monospacedDigit())
                .foregroundStyle(valueColor)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            if let note {
                Text(note)
                    .font(.dsCaption2.weight(.semibold))
                    .foregroundStyle(valueColor)
            }
            Text(label)
                .font(.dsCaption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(AppSpacing.md)
        .background(Color.surfaceTertiary, in: RoundedRectangle(cornerRadius: AppRadius.sm))
    }

    // MARK: - Card 5: Improvement Tips

    private var improvementTipsCard: some View {
        let tips = improvementTips
        return VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("IMPROVEMENT TIPS")
                .strideEyebrow()
                .foregroundStyle(.secondary)

            if tips.isEmpty {
                emptyDataPlaceholder("Log more runs to get personalised tips.")
            } else {
                VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
                    ForEach(Array(tips.enumerated()), id: \.offset) { index, tip in
                        HStack(alignment: .top, spacing: AppSpacing.smPlus) {
                            Text("\(index + 1)")
                                .font(.captionStrong)
                                .foregroundStyle(.onFill)
                                .frame(width: 20, height: 20)
                                .background(Color.brand, in: Circle())
                            Text(tip)
                                .font(.bodyRegular)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .padding(AppSpacing.lg)
        .strideCard()
    }

    // MARK: - Shared helpers (mirrors ProgressDashboardView pattern)

    private func chartCard<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        // The title sits above the card, as section headers do on every other screen.
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text(title)
                .strideEyebrow()
                .foregroundStyle(.secondary)
                .padding(.horizontal, AppSpacing.xs)
            content()
                .padding(AppSpacing.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .strideCard()
        }
    }

    private func emptyDataPlaceholder(_ message: String) -> some View {
        HStack(spacing: AppSpacing.smPlus) {
            StrideIcon(name: .chart, size: 16, color: .secondary, strokeWeight: 1.8)
            Text(message)
                .font(.bodyRegular)
                .foregroundStyle(.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 60)
    }

}

// MARK: - Prediction points

/// One week's fastest race prediction, as the chart and the trend read it.
private struct PacePredictionPoint: Identifiable {
    /// The week's start. Stable across recomputes, so the selected point's id still
    /// matches the one drawn (a fresh `UUID()` per compute never did).
    var id: Date { date }
    let date: Date
    let predictedPaceSecondsPerKm: Double
}

// MARK: - PredictedPaceChart

/// The predicted-race-pace chart, with its own selection. Its own view so a drag across
/// it re-runs only this body, with the points already worked out, rather than the whole
/// Race insights screen on every touch.
private struct PredictedPaceChart: View {
    let points: [PacePredictionPoint]
    let unit: UnitPreference

    @State private var selectedDate: Date?

    var body: some View {
        // Found once per pass, not once per drawn point.
        let selected = selectedDate.flatMap(closestPoint(to:))
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Chart {
                ForEach(points) { point in
                    LineMark(
                        x: .value("Date", point.date),
                        y: .value("Predicted pace", point.predictedPaceSecondsPerKm)
                    )
                    .foregroundStyle(.route)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.catmullRom)
                    PointMark(
                        x: .value("Date", point.date),
                        y: .value("Predicted pace", point.predictedPaceSecondsPerKm)
                    )
                    .foregroundStyle(Color.brand)
                    .symbolSize(selected?.id == point.id ? 80 : 36)
                }
                if let point = selected {
                    selectionRule(x: .value("Date", point.date)) {
                        StrideTooltip {
                            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                                Text("Week of \(point.date.formatted(.dateTime.month(.abbreviated).day()))")
                                    .font(.dsCaption2).foregroundStyle(.textSecondary)
                                Text(point.predictedPaceSecondsPerKm.paceString(unit: unit))
                                    .font(.dsCaption).bold()
                            }
                        }
                    }
                }
            }
            .frame(height: 140)
            // Reversed so a faster pace sits higher and the line climbs as fitness grows.
            .chartYScale(domain: .automatic(includesZero: false, reversed: true))
            .chartYAxis {
                AxisMarks { value in
                    AxisValueLabel {
                        if let secs = value.as(Double.self) {
                            Text(secs.paceString(unit: unit)
                                .replacingOccurrences(of: " \(unit.paceLabel)", with: ""))
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .month)) {
                    AxisValueLabel(format: .dateTime.month(.abbreviated))
                }
            }
            .chartXSelection(value: $selectedDate)
            .chartAccessibility("Predicted race pace chart", accessibilitySeries)
            Text("Your fastest prediction each week, so easy runs don't pull the line down.")
                .font(.dsCaption)
                .foregroundStyle(.textSecondary)
        }
    }

    /// The prediction series' accessible form (N18). A `Series` rather than a finished
    /// summary string, so the chart is playable as an Audio Graph too (U10).
    private var accessibilitySeries: ChartAccessibility.Series {
        let spokenUnit = unit
        return ChartAccessibility.Series(
            points: points.map {
                ChartAccessibility.Point(
                    label: $0.date.formatted(.dateTime.month(.abbreviated).day()),
                    value: $0.predictedPaceSecondsPerKm
                )
            },
            valueAxisLabel: String(localized: "Predicted pace", comment: "Chart value axis")
        ) { SpokenMetric.spoken(measurement: $0.paceString(unit: spokenUnit)) }
    }

    private func closestPoint(to date: Date) -> PacePredictionPoint? {
        points.min(by: {
            abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
        })
    }

    @ChartContentBuilder
    private func selectionRule<X: Plottable, Label: View>(
        x: PlottableValue<X>,
        @ViewBuilder label: () -> Label
    ) -> some ChartContent {
        // The selected point is "you are here" on the chart, so the rule is the brand's.
        RuleMark(x: x)
            .foregroundStyle(Color.brand.opacity(0.55))
            .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [4, 4]))
            .annotation(
                position: .top,
                overflowResolution: .init(x: .fit(to: .chart), y: .disabled),
                content: label
            )
    }
}
