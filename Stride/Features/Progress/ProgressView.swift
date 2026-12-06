import SwiftUI
import Charts
import Combine
import SwiftData

struct ProgressDashboardView: View {
    /// Every session but walks, oldest first, numbers only: the page's one fetch, which
    /// its cards read too (`ProgressRuns`). The filter reaches back to the first run
    /// ("All"), so the one-year bound this fetch used to have (U9) no longer fits.
    @Query private var workouts: [RunWorkout]

    @Query private var profiles: [UserProfile]
    private var profile: UserProfile? { profiles.first }

    /// Strength sessions over the same window as the runs, for the strength card.
    @Query private var strengthSessions: [StrengthWorkout]

    @Environment(AppSettings.self) private var appSettings
    @Environment(AppContainer.self) private var container
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Chart heights grow with the text size, so bigger axis labels don't squeeze the
    /// plot flat. 180 and 140 points at the default size.
    @ScaledMetric(relativeTo: .caption) private var mainChartHeight: CGFloat = 180
    @ScaledMetric(relativeTo: .caption) private var trendChartHeight: CGFloat = 140
    /// The filter every card follows: the period pinned at the top, the run type at the
    /// top of the scrolling page.
    @State private var period: ProgressFilter.Period = .threeMonths
    @State private var runType: ProgressFilter.RunType = .all
    /// The week, month or day the runner drilled into by tapping a bar. `nil` is the
    /// whole period.
    @State private var drill: DateInterval?
    /// What the main chart measures. The hero's totals pick it.
    @State private var measure: VolumeExplorer.Metric = .distance
    /// Whether the run list shows every run rather than the latest few.
    @State private var showsAllRuns = false

    /// HealthKit ids already asked for HR samples this session, so a run whose source
    /// workout is gone isn't re-queried on every period change (N25).
    @State private var attemptedBackfillIDs: Set<String> = []
    @State private var isBackfillingHeartRate = false

    @State private var selectedPaceDate: Date? = nil
    @State private var selectedHRDate: Date? = nil
    @State private var selectedElevationDate: Date? = nil
    @State private var selectedVO2Date: Date? = nil
    /// Time in zones for the runs in scope, worked out off the main actor when the scope
    /// changes (see `zoneKey`), not on every pass of the page's body.
    @State private var zoneSlices: [HRZoneSlice] = []
    /// The highest heart-rate sample among the runs in scope, read with `zoneSlices`, so
    /// the card can say when the runner went past the max HR the zones are built on.
    @State private var zonePeakBPM: Double?
    /// Whether the zones for the current scope are still being read, so the card says
    /// so instead of "No heart-rate zone data" for the moment it takes.
    @State private var isLoadingZones = false
    /// Bumped when the backfill saves new samples, so the zones are read again. The task
    /// id can't watch the samples themselves: reading them here faults in each run's
    /// whole row on the main actor.
    @State private var heartRateRevision = 0

    @State private var progressAppeared = false
    @State private var selectedTab: ProgressTab = .stats

    /// Two tabs: trends over time, and what they add up to. Race insights moved to Plan,
    /// beside the race they predict.
    enum ProgressTab: String, CaseIterable {
        case stats    = "Stats"
        case medals   = "Achievements"
    }

    init() {
        // Imported walks never reach this screen (N38): every chart on it — volume, pace,
        // heart rate, elevation, VO₂ — is a statement about running. `ProgressPeriodStats`
        // enforces the same rule for callers that hand it an unfiltered list; excluding
        // them in the fetch also keeps the heart-rate backfill below from spending its
        // HealthKit queries on walks.
        // Numbers only: the zones read the heart-rate samples of the runs in scope,
        // which SwiftData faults in one run at a time.
        _workouts = Query(ProgressRuns.descriptor)
        _strengthSessions = Query(sort: [SortDescriptor(\StrengthWorkout.date)])
    }

    // The period arithmetic — which runs are in range, what they total, how they bucket
    // by week, and the VDOT series — lives in `ProgressPeriodStats` rather than in these
    // body-evaluated properties (D1). What's left here is the range the runner picked
    // and the unit they read it in.

    /// See `ProgressRunLists`.
    @State private var lists = ProgressRunLists()
    /// Saves of the store seen while the page is up: part of `ProgressRuns.version`, so
    /// an edited run is read again.
    @State private var saves = 0

    private var pageRuns: ProgressRuns { lists.page(workouts, saves: saves) }

    private var periodSummary: ProgressPeriodStats.Summary {
        ProgressPeriodStats.summary(for: scopedWorkouts)
    }

    var body: some View {
        // swiftlint:disable:next redundant_discardable_let
        let _ = lists.beginPass()
        // swiftlint:disable:next redundant_discardable_let
        let _ = ProgressTimings.bodyPass()
        let dashboard = ProgressTimings.measure("Progress dashboard") { makeDashboard() }
        NavigationStack {
            VStack(spacing: 0) {
                tabPicker
                if selectedTab == .stats, workouts.isEmpty, strengthSessions.isEmpty {
                    emptyStats
                } else if selectedTab == .stats {
                    // The period sits right under the tabs, above everything it changes,
                    // and stays there while the page scrolls under it. The run type is
                    // the page's first row (`runTypeChips`) and scrolls away.
                    filterBar(dashboard)
                        .padding(.horizontal, AppSpacing.lg)
                        .padding(.bottom, AppSpacing.xs)
                    ScrollView {
                        // Lazy: a card is built and drawn when it scrolls near the screen.
                        // Timing marks on a phone (1,609 runs) showed the data work done
                        // by +200 ms, then the main thread blocked ~105 ms at a time for
                        // the next half second with none of it in the page's own code:
                        // that is SwiftUI laying out and drawing every card and chart at
                        // once, most of them below the fold.
                        LazyVStack(alignment: .leading, spacing: AppSpacing.lg) {
                            runTypeChips
                            // One `stagger` step per card, in reading order, capped at six.
                            heroTotals(dashboard)
                                .strideEntrance(progressAppeared)
                            // Where you ran comes right after how much: the heatmap is the
                            // page's picture, not a footnote under every chart.
                            RouteHeatmapCard(runs: pageRuns, periodDays: period.days, runType: runType)
                                .equatable()
                                .strideEntrance(progressAppeared, delay: AppAnimation.stagger)
                            // The chart and the runs it drills into sit together, so a
                            // tapped bar's runs are right under it.
                            StrideColumns(spacing: AppSpacing.lg) {
                                volumeChart(dashboard)
                                    .strideEntrance(progressAppeared, delay: AppAnimation.stagger)
                            } trailing: {
                                runList
                                    .strideEntrance(progressAppeared, delay: AppAnimation.stagger * 2)
                            }
                            // Easy pace is the one trend on the page itself; heart rate, zones,
                            // elevation and VDOT are on "More stats" (Impeccable audit F2).
                            paceProgressChart
                                .strideEntrance(progressAppeared, delay: AppAnimation.stagger * 3)
                            // These three read the page's all-time runs (a record is measured
                            // against every run ever), and take the filter as parameters.
                            BestEffortsCard(runs: pageRuns, scope: scopedIDs)
                                .equatable()
                                .strideEntrance(progressAppeared, delay: AppAnimation.stagger * 6)
                            FitnessFreshnessCard(runs: pageRuns, periodDays: period.days, asOf: fitnessAsOf)
                                .equatable()
                                .strideEntrance(progressAppeared, delay: AppAnimation.stagger * 6)
                            ActivityCalendarCard(
                                runs: pageRuns,
                                runType: runType,
                                weeks: runningDaysWeeks,
                                selectedDay: drill,
                                onPick: pickDay
                            )
                            .equatable()
                            .strideEntrance(progressAppeared, delay: AppAnimation.stagger * 6)
                            if showsStrengthCard {
                                strengthCard
                                    .strideEntrance(progressAppeared, delay: AppAnimation.stagger * 6)
                            }
                            NavigationLink {
                                moreStatsPage
                            } label: {
                                PlanPageRow(
                                    title: "More stats",
                                    subtitle: "Heart rate, zones, elevation, VDOT and averages",
                                    icon: .chart
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("progress.moreStats")
                            .strideEntrance(progressAppeared, delay: AppAnimation.stagger * 6)
                        }
                        .padding()
                        .strideReadableWidth(hasColumns: true)
                        // A tap on the page outside any control undoes the drill-in. Buttons,
                        // links and the charts' own gestures sit inside and win over this one.
                        .contentShape(Rectangle())
                        .onTapGesture { clearDrill() }
                        .task {
                            progressAppeared = true
                            ProgressTimings.firstFrame()
                        }
                        .task(id: period) { await backfillHeartRateSamples() }
                    }
                } else {
                    AchievementsView()
                }
            }
            .background(Color.surfacePrimary)
            .navigationTitle("Progress")
        }
        // Any context can save, a background one included: hop to the main queue before
        // touching state, or the main-actor closure traps.
        .onReceive(
            NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: DispatchQueue.main)
        ) { _ in
            saves += 1
        }
        .onAppear { ProgressTimings.opened(runs: workouts.count, strengthSessions: strengthSessions.count) }
        .onChange(of: period) { filterChanged() }
        .onChange(of: runType) { filterChanged() }
        .onChange(of: selectedTab) {
            if selectedTab == .stats {
                progressAppeared = false
                Task { @MainActor in progressAppeared = true }
            }
        }
    }

    /// Undoes everything that belonged to the old filter: a drilled-in bar no longer
    /// exists, and a chart's picked point may no longer be drawn.
    private func filterChanged() {
        drill = nil
        showsAllRuns = false
        selectedPaceDate = nil
        selectedHRDate = nil
        selectedElevationDate = nil
        selectedVO2Date = nil
    }

    // MARK: - Dashboard: the filter, the totals and the main chart

    /// Everything the hero and the main chart draw, worked out once per body pass.
    struct DashboardSnapshot {
        let buckets: [VolumeExplorer.Bucket]
        let summaries: [VolumeExplorer.Metric: VolumeExplorer.Summary]
    }

    private func makeDashboard(now: Date = .now) -> DashboardSnapshot {
        let calendar = VolumeExplorer.calendar()
        let runs = lists.volumeRuns(pageRuns, runType: runType)
        let start = VolumeExplorer.windowStart(
            period.window, now: now, earliestRun: runs.first?.date, calendar: calendar
        )
        let buckets = VolumeExplorer.buckets(
            for: runs, grouping: period.grouping, from: start, through: now, calendar: calendar
        )
        var summaries: [VolumeExplorer.Metric: VolumeExplorer.Summary] = [:]
        for metric in VolumeExplorer.Metric.allCases {
            summaries[metric] = VolumeExplorer.summary(
                metric: metric, runs: runs, buckets: buckets, window: period.window, from: start, now: now
            )
        }
        return DashboardSnapshot(buckets: buckets, summaries: summaries)
    }

    /// Period and run type as chips, and the drill-in as a chip that undoes it. Chips
    /// rather than a second segmented control: the tabs above already draw the route
    /// under their choice, and the route means progress or go.
    private func filterBar(_ dashboard: DashboardSnapshot) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            HStack(spacing: AppSpacing.sm) {
                ForEach(ProgressFilter.Period.allCases, id: \.self) { option in
                    Button {
                        withAnimation(AppAnimation.bouncy) { period = option }
                    } label: {
                        Text(option.rawValue).monospacedDigit()
                    }
                    .buttonStyle(.strideChip(selected: period == option))
                    .accessibilityLabel(option.title)
                    .accessibilityAddTraits(period == option ? [.isButton, .isSelected] : .isButton)
                }
                Spacer(minLength: 0)
            }
            if let drill {
                HStack(spacing: AppSpacing.sm) {
                    Button {
                        withAnimation(AppAnimation.quick) {
                            self.drill = nil
                            showsAllRuns = false
                        }
                    } label: {
                        HStack(spacing: AppSpacing.xs) {
                            Text(drillTitle(drill))
                            StrideIcon(name: .close, size: 11, color: .brandText, strokeWeight: 2.4)
                        }
                    }
                    .buttonStyle(.strideChip(selected: false))
                    .accessibilityLabel(drillTitle(drill))
                    .accessibilityHint("Shows the whole period again")
                    Text("Everything below is from this \(drill.duration <= 26 * 3_600 ? String(localized: "day") : period.grouping.noun)")
                        .font(.dsCaption)
                        .foregroundStyle(.textSecondary)
                }
                .transition(.opacity)
            }
        }
    }

    /// Run type, as the first row of the scrolling page rather than pinned under the
    /// period (Impeccable audit F2): three pinned rows of controls took about 150pt above
    /// every card. The period is what most cards are about, so it stays pinned; the run
    /// type is set once and scrolls away with the page.
    private var runTypeChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AppSpacing.sm) {
                ForEach(ProgressFilter.RunType.allCases, id: \.self) { option in
                    Button {
                        withAnimation(AppAnimation.bouncy) { runType = option }
                    } label: {
                        Text(option.title)
                    }
                    .buttonStyle(.strideChip(selected: runType == option))
                    .accessibilityAddTraits(runType == option ? [.isButton, .isSelected] : .isButton)
                }
            }
            .padding(.vertical, AppSpacing.xxs)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Run type")
    }

    /// "Week of Nov 16", "October 2026".
    private func drillTitle(_ drill: DateInterval) -> String {
        // A day from the running-days grid.
        if drill.duration <= 26 * 3_600 {
            return drill.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        }
        switch period.grouping {
        case .week:
            return String(localized: "Week of \(drill.start.formatted(.dateTime.month(.abbreviated).day()))")
        case .month:
            return drill.start.formatted(.dateTime.month(.wide).year())
        }
    }

    /// The period's totals are what matters most on Progress, so they are its hero, as
    /// today's session is on Home and the race is on Plan. Each total picks what the
    /// chart below measures, which is the job the volume explorer used to do.
    private func heroTotals(_ dashboard: DashboardSnapshot) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("\(period.title) · \(runType.title)")
                .strideEyebrow()
                .foregroundStyle(Color.brandText)
            LazyVGrid(
                // Two by two; one column at the accessibility text sizes, where a
                // half-width tile can't fit "1,240 ft" at all.
                columns: typeSize.isAccessibilitySize
                    ? [GridItem(.flexible())]
                    : [GridItem(.flexible(), spacing: AppSpacing.sm), GridItem(.flexible())],
                alignment: .leading,
                spacing: AppSpacing.xs
            ) {
                ForEach(VolumeExplorer.Metric.allCases, id: \.self) { metric in
                    totalTile(metric, summary: dashboard.summaries[metric])
                }
            }
        }
        .padding(AppSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .heroCard()
    }

    private func totalTile(_ metric: VolumeExplorer.Metric, summary: VolumeExplorer.Summary?) -> some View {
        let units = VolumeUnits(metric: metric, unit: appSettings.unitPreference)
        let isOn = measure == metric
        let change = changeText(summary)
        return Button {
            withAnimation(AppAnimation.bouncy) { measure = metric }
        } label: {
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text(units.figure(summary?.total ?? 0))
                    .font(.dsTitle2.monospacedDigit())
                    .foregroundStyle(.primary)
                    // Rolls to the new total when the filter changes.
                    .strideNumericTransition()
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                Text(metric.title)
                    .font(.captionStrong)
                    .foregroundStyle(isOn ? Color.brandText : .secondary)
                Text(change)
                    .font(.dsCaption)
                    .foregroundStyle(.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                // The route under the total the chart shows: this is the one that's "on".
                Capsule()
                    .fill(.route)
                    .frame(width: 28, height: 3)
                    .opacity(isOn ? 1 : 0)
                    .padding(.top, AppSpacing.xxs)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(AppSpacing.sm)
            .contentShape(Rectangle())
        }
        .buttonStyle(BouncyButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(metric.title)
        .accessibilityValue("\(SpokenMetric.spoken(measurement: units.text(summary?.total ?? 0))). \(change)")
        .accessibilityHint("Charts \(metric.title.lowercased()) below")
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }

    /// Neutral on purpose: more running is not always better, and a down period is often
    /// the taper or the recovery the plan asked for.
    private func changeText(_ summary: VolumeExplorer.Summary?) -> String {
        guard period != .all else { return String(localized: "Since your first run") }
        guard let summary, let change = summary.change else {
            return String(localized: "Nothing the \(period.window.spokenLength) before")
        }
        let percent = Int((change * 100).rounded())
        if percent == 0 { return String(localized: "Same as the \(period.window.spokenLength) before") }
        return percent > 0
            ? String(localized: "Up \(percent)% on the \(period.window.spokenLength) before")
            : String(localized: "Down \(abs(percent))% on the \(period.window.spokenLength) before")
    }

    /// The measure the hero picked, by week or month, every empty period drawn as the gap
    /// it was. A tap on a bar drills the page into it.
    private func volumeChart(_ dashboard: DashboardSnapshot) -> some View {
        let units = VolumeUnits(metric: measure, unit: appSettings.unitPreference)
        let noun = period.grouping.noun
        let summary = dashboard.summaries[measure]
        let average = units.plotted(summary?.averagePerBucket ?? 0)
        let isEmpty = dashboard.buckets.allSatisfy { $0.value(measure) == 0 }
        return VStack(alignment: .leading, spacing: AppSpacing.sm) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(measure.title) by \(noun)")
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
                Spacer(minLength: AppSpacing.sm)
                if !isEmpty {
                    Text(drill == nil ? LocalizedStringKey("Tap a bar to drill in") : "Tap again to see all")
                        .font(.dsCaption)
                        .foregroundStyle(.textSecondary)
                }
            }
            .padding(.horizontal, AppSpacing.xs)
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                if isEmpty {
                    emptyDataPlaceholder("No runs in this filter")
                } else {
                    Chart {
                        ForEach(dashboard.buckets) { bucket in
                            BarMark(
                                x: .value("Period", bucket.start, unit: period.grouping.component),
                                y: .value(measure.title, units.plotted(bucket.value(measure)))
                            )
                            .foregroundStyle(.routeBar)
                            .cornerRadius(AppRadius.micro)
                            // Only a drilled-in page fades the other bars.
                            .opacity(drill.map { $0.start >= bucket.start && $0.start < bucket.end } ?? true ? 1 : 0.35)
                        }
                        if average > 0 {
                            RuleMark(y: .value("Average", average))
                                .foregroundStyle(Color.secondary.opacity(0.6))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        }
                    }
                    .frame(height: mainChartHeight)
                    .chartXAxis { dateAxisMarks }
                    .chartYAxis {
                        AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                            AxisGridLine()
                            AxisValueLabel {
                                if let number = value.as(Double.self) {
                                    Text(units.axis(number))
                                }
                            }
                        }
                    }
                    .chartOverlay { proxy in
                        GeometryReader { geometry in
                            Rectangle()
                                .fill(.clear)
                                .contentShape(Rectangle())
                                .onTapGesture { location in
                                    tapVolumeChart(at: location, proxy: proxy, geometry: geometry, buckets: dashboard.buckets)
                                }
                        }
                    }
                    .chartAccessibility("\(measure.title) by \(noun)", volumeSeries(dashboard.buckets, units: units))
                    if let best = summary?.best {
                        Text("Biggest \(noun): \(bucketTitle(best)), \(units.text(best.value(measure))). Dashed line: \(units.text(summary?.averagePerBucket ?? 0)) a \(noun) on average.")
                            .font(.dsFootnote)
                            .foregroundStyle(.textSecondary)
                    }
                }
            }
            .padding(AppSpacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .strideCard()
        }
    }

    /// The period's time axis, shared by every chart on the page: about six labels
    /// whatever the span, so "All" over five years reads 2021 … 2026 instead of sixty
    /// month names piled on each other.
    private var dateAxis: TrendSeries.DateAxis {
        let end = Date()
        let start = period.days.map { end.addingTimeInterval(-Double($0) * 86_400) }
            ?? filteredWorkouts.lazy.map(\.date).min()
            ?? end
        return TrendSeries.dateAxis(from: start, to: end)
    }

    private var dateAxisMarks: some AxisContent {
        let axis = dateAxis
        let component: Calendar.Component = axis.unit == .year ? .year : .month
        return AxisMarks(values: .stride(by: component, count: axis.count)) {
            AxisValueLabel(format: axis.dateFormat)
        }
    }

    /// "Week of Mar 3" or "March 2025": a trend chart's point, named for its tooltip and
    /// VoiceOver.
    private func trendBucketTitle(_ start: Date) -> String {
        switch period.grouping {
        case .week: return String(localized: "Week of \(start.formatted(.dateTime.month(.abbreviated).day()))")
        case .month: return start.formatted(.dateTime.month(.abbreviated).year())
        }
    }

    private func bucketTitle(_ bucket: VolumeExplorer.Bucket) -> String {
        drillTitle(ProgressFilter.drill(for: bucket))
    }

    private func volumeSeries(_ buckets: [VolumeExplorer.Bucket], units: VolumeUnits) -> ChartAccessibility.Series {
        ChartAccessibility.Series(
            points: buckets.map {
                ChartAccessibility.Point(label: bucketTitle($0), value: units.plotted($0.value(measure)))
            },
            valueAxisLabel: measure.title
        ) { SpokenMetric.spoken(measurement: units.axis($0)) }
    }

    // MARK: - Runs

    /// The runs behind the page: the drilled-in bar's, or the period's latest. Every
    /// drill-in ends here, one tap from the run.
    private var runList: some View {
        let unit = appSettings.unitPreference
        let inScope = scopedWorkouts.reversed()
        let all = Array(inScope)
        // A drilled-in week shows every run; the whole period shows the latest few.
        let limit = drill == nil && !showsAllRuns ? 3 : all.count
        let shown = Array(all.prefix(limit))
        return VStack(alignment: .leading, spacing: AppSpacing.sm) {
            HStack(alignment: .firstTextBaseline) {
                Text(drill.map { drillTitle($0) } ?? String(localized: "Latest runs"))
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
                Spacer(minLength: AppSpacing.sm)
                Text(all.count == 1 ? String(localized: "1 run") : String(localized: "\(all.count) runs"))
                    .font(.captionStrong)
                    .foregroundStyle(.textSecondary)
            }
            .padding(.horizontal, AppSpacing.xs)
            VStack(spacing: 0) {
                if shown.isEmpty {
                    Text(drill == nil ? "No runs in this filter." : "No runs. Time off.")
                        .font(.bodyRegular)
                        .foregroundStyle(.textSecondary)
                        .padding(AppSpacing.lg)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, workout in
                    NavigationLink {
                        RunSummaryView(workout: workout)
                    } label: {
                        ProgressRunRow(workout: workout, unit: unit)
                    }
                    .buttonStyle(.plain)
                    if index < shown.count - 1 {
                        Divider().padding(.leading, AppSpacing.lg)
                    }
                }
                if all.count > shown.count || (showsAllRuns && drill == nil && all.count > 3) {
                    Divider()
                    Button {
                        withAnimation(AppAnimation.quick) { showsAllRuns.toggle() }
                    } label: {
                        Text(showsAllRuns ? "Show fewer" : "Show all \(all.count) runs")
                            .font(.bodyStrong)
                            .foregroundStyle(Color.brandText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, AppSpacing.lg)
                            .padding(.vertical, AppSpacing.md)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .strideCard()
        }
    }

    // MARK: - Tab picker

    private var tabPicker: some View {
        StrideSegmentedControl(
            selection: $selectedTab,
            options: ProgressTab.allCases
        ) { Text($0.rawValue) }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.top, AppSpacing.sm)
        .padding(.bottom, AppSpacing.xs)
    }

    // MARK: - Chart card wrapper

    private func chartCard<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        // The title sits above the card, as section headers do on every other screen.
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text(title)
                .strideEyebrow()
                .foregroundStyle(.textSecondary)
                .padding(.horizontal, AppSpacing.xs)
            content()
                .padding(AppSpacing.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .strideCard()
        }
    }

    /// The drilled-in week, month or day, shaded on a chart that keeps the whole period,
    /// so the stretch reads in context. Nothing when the page isn't drilled in.
    @ChartContentBuilder
    private var drillBand: some ChartContent {
        if let drill {
            RectangleMark(
                xStart: .value("From", drill.start),
                xEnd: .value("To", drill.end)
            )
            .foregroundStyle(Color.brand.opacity(0.1))
        }
    }

    private var scopedIDs: Set<UUID> { Set(scopedWorkouts.map(\.id)) }

    /// The last moment of the drill-in, so fitness reads as of that day; `nil` is today.
    private var fitnessAsOf: Date? { drill.map { $0.end.addingTimeInterval(-1) } }

    /// A tap on the main chart drills into the bar under the finger. A tap on the bar
    /// already drilled into, or beside the bars, undoes it.
    private func tapVolumeChart(
        at location: CGPoint,
        proxy: ChartProxy,
        geometry: GeometryProxy,
        buckets: [VolumeExplorer.Bucket]
    ) {
        guard let plotFrame = proxy.plotFrame else { return }
        let plot = geometry[plotFrame]
        let x = location.x - plot.minX
        guard x >= 0, x <= plot.width,
              let date: Date = proxy.value(atX: x),
              let bucket = ProgressFilter.bucket(at: date, in: buckets)
        else {
            clearDrill()
            return
        }
        let picked = ProgressFilter.drill(for: bucket)
        withAnimation(AppAnimation.quick) {
            drill = drill == picked ? nil : picked
            showsAllRuns = false
        }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// Back to the whole period.
    private func clearDrill() {
        guard drill != nil else { return }
        withAnimation(AppAnimation.quick) {
            drill = nil
            showsAllRuns = false
        }
    }

    /// A tap on a running day drills into it; a second tap on the same day undoes it.
    private func pickDay(_ day: DateInterval) {
        withAnimation(AppAnimation.quick) {
            drill = drill == day ? nil : day
            showsAllRuns = false
        }
    }

    /// Weeks of running days to draw: the period's, capped at half a year so a square
    /// stays big enough to tap.
    private var runningDaysWeeks: Int {
        guard let days = period.days else { return 26 }
        return min(26, days / 7 + 1)
    }

    // MARK: - Strength

    private var strengthStats: StrengthPeriodStats {
        ProgressTimings.measure("Progress strength") { makeStrengthStats() }
    }

    private func makeStrengthStats() -> StrengthPeriodStats {
        let days = period.days ?? 36_500
        let now = Date()
        let start = now.addingTimeInterval(-Double(days) * 86_400)
        // Dates first, then the sets: `sessionLog` decodes a session's sets and faults in
        // its plan, and this ran for every session ever logged (every strength workout
        // Health imported, too) on each pass of the page.
        return StrengthPeriodStats.make(
            from: strengthSessions
                .filter { $0.date >= start && $0.date <= now && ProgressFilter.contains(drill, $0.date) }
                .map { $0.sessionLog(unit: appSettings.unitPreference) },
            withinDays: days,
            now: now
        )
    }

    /// For a runner who does strength at all: sessions in the window, or equipment chosen
    /// so the plan schedules them. A runner who never lifts doesn't get an empty card.
    private var showsStrengthCard: Bool {
        !strengthSessions.isEmpty || !(profile?.selectedEquipment.isEmpty ?? true)
    }

    private var strengthCard: some View {
        let stats = strengthStats
        let unit = appSettings.unitPreference
        return chartCard("STRENGTH") {
            if stats.sessions == 0 {
                emptyDataPlaceholder("No strength sessions in this period")
            } else {
                VStack(alignment: .leading, spacing: AppSpacing.md) {
                    HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
                        Text(verbatim: "\(stats.sessions)")
                            .font(.dsTitle3.weight(.bold))
                            .monospacedDigit()
                        Text(stats.sessions == 1 ? LocalizedStringKey("session") : "sessions")
                            .font(.dsFootnote).foregroundStyle(.textSecondary)
                        Text(verbatim: "·").foregroundStyle(.tertiary)
                        Text("\(stats.sessionsPerWeek, format: .number.precision(.fractionLength(1))) a week")
                            .font(.dsFootnote).foregroundStyle(.textSecondary)
                        // Sessions from Apple Health carry no sets, so "0 sets" beside
                        // them read as if nothing was done. Left out until some are logged.
                        if stats.workingSets > 0 {
                            Text(verbatim: "·").foregroundStyle(.tertiary)
                            Text("\(stats.workingSets) sets")
                                .font(.dsFootnote).foregroundStyle(.textSecondary)
                        }
                    }

                    if stats.lifts.isEmpty {
                        Text("Log a weight on your sets to see your lifts here.")
                            .font(.dsCaption)
                            .foregroundStyle(.textSecondary)
                    } else {
                        VStack(spacing: AppSpacing.smPlus) {
                            ForEach(stats.lifts, id: \.exerciseName) { lift in
                                strengthLiftRow(lift, unit: unit)
                            }
                        }
                        Text("Change is in estimated one-rep max, first session in this period to the latest.")
                            .font(.dsCaption)
                            .foregroundStyle(.textSecondary)
                    }
                }
            }
        }
    }

    private func strengthLiftRow(_ lift: StrengthPeriodStats.LiftTrend, unit: UnitPreference) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text(verbatim: lift.exerciseName)
                    .font(.dsSubhead.weight(.semibold))
                Text("\(StrengthProgression.weightText(lift.latestWeightKilograms, unit: unit)) × \(lift.latestReps)")
                    .font(.dsCaption)
                    .monospacedDigit()
                    .foregroundStyle(.textSecondary)
            }
            Spacer(minLength: AppSpacing.sm)
            if let change = lift.change {
                let percent = Int((change * 100).rounded())
                if percent > 0 {
                    Text("+\(percent)%")
                        .font(.dsSubhead.weight(.bold)).monospacedDigit()
                        .foregroundStyle(Color.successText)
                } else if percent < 0 {
                    Text("\(percent)%")
                        .font(.dsSubhead.weight(.bold)).monospacedDigit()
                        .foregroundStyle(.textSecondary)
                } else {
                    Text("Holding")
                        .font(.dsFootnote).foregroundStyle(.textSecondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Short spoken date label for a chart point, matching what the tooltip shows.
    private func pointLabel(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day())
    }

    // MARK: - Chart accessibility series (N18 / U10)
    //
    // Each chart's accessible payload is built here rather than inline in the view body:
    // one call per chart keeps the bodies readable and the type-checker's work small.
    //
    // These return a `ChartAccessibility.Series` rather than a finished summary string, so
    // every chart on this tab is both collapsed into one spoken sentence *and* playable as
    // an Audio Graph from the same numbers (U10).

    /// Spoken as the weekly line, which is the reading the card leads with; a run-by-run
    /// list of easy paces is the noise the line exists to smooth.
    private func easyPaceSeries(_ trend: ProgressPeriodStats.EasyPaceTrend) -> ChartAccessibility.Series {
        let unit = appSettings.unitPreference
        let points = trend.weeks.count > 1
            ? trend.weeks.map {
                ChartAccessibility.Point(label: trendBucketTitle($0.weekStart), value: $0.paceSecondsPerKm)
            }
            : trend.runs.map { ChartAccessibility.Point(label: pointLabel($0.date), value: $0.paceSecondsPerKm) }
        return ChartAccessibility.Series(
            points: points,
            valueAxisLabel: String(localized: "Easy pace", comment: "Chart value axis")
        ) { SpokenMetric.spoken(measurement: $0.paceString(unit: unit)) }
    }

    /// A bucketed trend chart's spoken payload: each week or month and its value.
    private func trendSeries(
        _ buckets: [TrendSeries.Bucket],
        axis: String,
        spoken: @escaping (Double) -> String
    ) -> ChartAccessibility.Series {
        ChartAccessibility.Series(
            points: buckets.map { ChartAccessibility.Point(label: trendBucketTitle($0.start), value: $0.value) },
            valueAxisLabel: axis,
            format: spoken
        )
    }

    // MARK: - Pace trend chart

    private var easyPaceTrend: ProgressPeriodStats.EasyPaceTrend {
        ProgressPeriodStats.easyPaceTrend(for: filteredWorkouts, grouping: period.grouping)
    }

    /// Easy and long runs as dots, with each week's typical easy pace as the line.
    ///
    /// This was every run's average pace joined into one smoothed line, which moved with
    /// the week's mix of sessions (a tempo, intervals with their recoveries, a long run)
    /// rather than with fitness, and gave no reading of whether the runner was getting
    /// faster. `ProgressPeriodStats.easyPaceTrend` explains the filter; the card now leads
    /// with that answer and the chart shows the evidence for it.
    private var paceProgressChart: some View {
        let trend = easyPaceTrend
        return chartCard("EASY PACE") {
            if trend.runs.isEmpty {
                emptyDataPlaceholder("No easy or long runs in this period")
            } else {
                VStack(alignment: .leading, spacing: AppSpacing.md) {
                    easyPaceHeadline(trend)
                    easyPaceChart(trend)
                    Text(period.grouping == .week
                         ? LocalizedStringKey("Easy and long runs only, so the effort is alike. The line is each week's typical pace.")
                         : "Easy and long runs only, so the effort is alike. The line is each month's typical pace.")
                        .font(.dsCaption)
                        .foregroundStyle(.textSecondary)
                }
            }
        }
    }

    /// The card's answer: the latest week's easy pace, and how it moved over the period.
    private func easyPaceHeadline(_ trend: ProgressPeriodStats.EasyPaceTrend) -> some View {
        let unit = appSettings.unitPreference
        return VStack(alignment: .leading, spacing: AppSpacing.xxs) {
            if let latest = trend.latestWeekPaceSecondsPerKm {
                HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
                    Text(latest.paceString(unit: unit))
                        .font(.dsTitle3.weight(.bold))
                        .monospacedDigit()
                    Text(period.grouping == .week ? LocalizedStringKey("latest week") : "latest month")
                        .font(.dsFootnote).foregroundStyle(.textSecondary)
                }
            }
            if let change = trend.changeSecondsPerKm {
                let seconds = Int(abs(change.paceSecondsValue(unit: unit)).rounded())
                if seconds < Int(SplitPaceStats.onPaceToleranceSeconds) {
                    Text("About the same as earlier in this period")
                        .font(.dsFootnote).foregroundStyle(.textSecondary)
                } else if change < 0 {
                    Text("\(seconds)s per \(unit.distanceLabel) faster than earlier in this period")
                        .font(.dsFootnote.weight(.semibold)).foregroundStyle(Color.successText)
                } else {
                    // Slower easy runs are not a warning: they're often the right call in a
                    // hot spell or a heavy week, so this stays neutral.
                    Text("\(seconds)s per \(unit.distanceLabel) slower than earlier in this period")
                        .font(.dsFootnote).foregroundStyle(.textSecondary)
                }
            } else {
                Text("Log easy runs across a few weeks to see a trend")
                    .font(.dsFootnote).foregroundStyle(.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func easyPaceChart(_ trend: ProgressPeriodStats.EasyPaceTrend) -> some View {
        // A dot per run up to half a year. Past that, a year or five of runs is hundreds
        // of dots that hide the line and slow the page, so only the monthly line is drawn.
        let showsRuns = period.grouping == .week
        let selectedRun = showsRuns ? selectedPaceDate.flatMap { closestEasyRun(to: $0, in: trend.runs) } : nil
        let selectedMonth = showsRuns ? nil : selectedPaceDate.flatMap { date in
            trend.weeks.min { abs($0.plotDate.timeIntervalSince(date)) < abs($1.plotDate.timeIntervalSince(date)) }
        }
        let paceFactor = 1.0.paceSecondsValue(unit: appSettings.unitPreference)
        let paces = showsRuns ? trend.runs.map(\.paceSecondsPerKm) : trend.weeks.map(\.paceSecondsPerKm)
        let paceTicks = PaceAxis.ticks(
            lowerSecondsPerKm: paces.min() ?? 0,
            upperSecondsPerKm: paces.max() ?? 0,
            factor: paceFactor
        )
        return Chart {
            drillBand
            if showsRuns {
                ForEach(trend.runs) { run in
                    PointMark(
                        x: .value("Date", run.date),
                        y: .value("sec/km", run.paceSecondsPerKm)
                    )
                    .foregroundStyle(Color.secondary.opacity(selectedRun?.id == run.id ? 0.9 : 0.35))
                    .symbolSize(selectedRun?.id == run.id ? 70 : 30)
                }
            }
            // A line needs two weeks to say anything; one week shows only its dots.
            if trend.weeks.count > 1 {
                ForEach(trend.weeks, id: \.weekStart) { week in
                    LineMark(
                        x: .value("Date", week.plotDate),
                        y: .value("sec/km", week.paceSecondsPerKm),
                        series: .value("Series", "Weekly")
                    )
                    // The runner's progress, so it is the route.
                    .foregroundStyle(.route)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                }
            }
            if let run = selectedRun {
                selectionRule(x: .value("Date", run.date)) {
                    StrideTooltip {
                        VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                            let day = run.date.formatted(.dateTime.month(.abbreviated).day())
                            Text("\(day) · \(run.workoutType.localizedName)")
                                .font(.dsCaption2).foregroundStyle(.textSecondary)
                            Text(run.paceSecondsPerKm.paceString(unit: appSettings.unitPreference))
                                .font(.dsCaption).bold()
                        }
                    }
                }
            }
            if let month = selectedMonth {
                selectionRule(x: .value("Date", month.plotDate)) {
                    StrideTooltip {
                        VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                            Text(trendBucketTitle(month.weekStart))
                                .font(.dsCaption2).foregroundStyle(.textSecondary)
                            Text(month.paceSecondsPerKm.paceString(unit: appSettings.unitPreference))
                                .font(.dsCaption).bold()
                        }
                    }
                }
            }
        }
        .frame(height: trendChartHeight)
        // Pace never approaches zero, so a zero-anchored domain pushed every point into one
        // band and flattened the trend; bracket the data instead. Reversed so a faster pace
        // sits higher and the line climbs as the runner improves.
        .chartYScale(domain: .automatic(includesZero: false, reversed: true))
        .chartXAxis { dateAxisMarks }
        .chartYAxis {
            // Whole minutes of the runner's unit (9:00, 10:00), not Charts' round numbers
            // of seconds per km, which read 8:02, 9:23 in miles.
            AxisMarks(values: paceTicks) { value in
                AxisGridLine()
                AxisValueLabel {
                    // The bare "M:SS" form; the headline carries the unit.
                    if let secs = value.as(Double.self), secs > 0 {
                        Text(PaceAxis.label(secondsPerKm: secs, factor: paceFactor))
                    }
                }
            }
        }
        .chartXSelection(value: $selectedPaceDate)
        .chartAccessibility("Easy pace chart", easyPaceSeries(trend))
    }

    private func closestEasyRun(
        to date: Date,
        in runs: [ProgressPeriodStats.EasyPaceTrend.Run]
    ) -> ProgressPeriodStats.EasyPaceTrend.Run? {
        runs.min(by: { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) })
    }

    // MARK: - Heart rate trend chart

    /// Average heart rate, a point per week or month (the period's grouping) rather than
    /// per run, so a few years of runs is a readable line and not a thousand marks.
    private var heartRateBuckets: [TrendSeries.Bucket] {
        let points = filteredWorkouts.compactMap { run -> TrendSeries.Point? in
            guard let hr = run.averageHeartRate, TrendSeries.plausibleHeartRate.contains(hr) else { return nil }
            return TrendSeries.Point(date: run.date, value: hr)
        }
        return TrendSeries.buckets(points, grouping: period.grouping, statistic: .mean)
    }

    private var heartRateTrendChart: some View {
        let buckets = heartRateBuckets
        // Worked out once, not once per mark: per mark it was a search of every run for
        // every run, which on a long history held the main thread for seconds.
        let selected = selectedHRDate.flatMap { TrendSeries.nearest(to: $0, in: buckets) }
        return chartCard("AVERAGE HEART RATE") {
            if buckets.isEmpty {
                emptyDataPlaceholder("No heart rate data in this period")
            } else {
                Chart {
                    drillBand
                    ForEach(buckets) { bucket in
                        LineMark(
                            x: .value("Date", bucket.plotDate),
                            y: .value("bpm", bucket.value)
                        )
                        // A trend line, not a zone: zone colours mark training intensity only.
                        .foregroundStyle(Color.brand)
                        .interpolationMethod(.monotone)
                        PointMark(
                            x: .value("Date", bucket.plotDate),
                            y: .value("bpm", bucket.value)
                        )
                        .foregroundStyle(Color.brand)
                        .symbolSize(selected?.id == bucket.id ? 80 : 30)
                    }
                    if let selected {
                        selectionRule(x: .value("Date", selected.plotDate)) {
                            StrideTooltip {
                                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                                    Text(trendBucketTitle(selected.start))
                                        .font(.dsCaption2).foregroundStyle(.textSecondary)
                                    Text("\(Int(selected.value.rounded())) bpm · \(selected.count) \(selected.count == 1 ? String(localized: "run") : String(localized: "runs"))")
                                        .font(.dsCaption).bold()
                                }
                            }
                        }
                    }
                }
                .frame(height: trendChartHeight)
                .chartXAxis { dateAxisMarks }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxisLabel("bpm")
                .chartXSelection(value: $selectedHRDate)
                .chartAccessibility("Average heart rate chart", trendSeries(buckets, axis: String(localized: "Heart rate", comment: "Chart value axis")) { "\(Int($0)) beats per minute" })
            }
        }
    }

    // MARK: - Heart-rate zone distribution

    /// The runner's max HR (explicit or age-estimated), needed to bucket samples into zones.
    private var maxHeartRate: Double? { profile?.effectiveMaxHeartRate.map(Double.init) }

    /// Fills in HR samples for runs in the visible period that don't have any (N25).
    ///
    /// Imports have persisted samples since N9, but runs imported before that carry
    /// none, and this chart only reads persisted samples — so it stayed empty and then
    /// partially filled as the runner happened to open individual runs, which reads as a
    /// bug. Bounded by `HeartRateBackfill.maximumRunsPerPass` and by
    /// `attemptedBackfillIDs`, so a run whose HealthKit source is gone is asked once.
    private func backfillHeartRateSamples() async {
        guard maxHeartRate != nil, !isBackfillingHeartRate else { return }
        let inPeriod = filteredWorkouts
        let ids = inPeriod.map(\.id)
        let attempted = attemptedBackfillIDs
        // Which runs lack samples is read off the main actor: checking it on the page's
        // runs faulted in and decoded every run's samples before the first paint.
        let reader = await HeartRateZoneReader.make(for: context.container)
        let candidates = await ProgressTimings.measure("Progress backfill check", detail: "\(ids.count) runs") {
            await reader.backfillCandidates(
                among: ids,
                alreadyAttempted: attempted,
                limit: HeartRateBackfill.maximumRunsPerPass
            )
        }
        guard !candidates.isEmpty, !Task.isCancelled, !isBackfillingHeartRate else { return }

        isBackfillingHeartRate = true
        defer { isBackfillingHeartRate = false }

        let runsByID = Dictionary(inPeriod.map { ($0.id, $0) }) { first, _ in first }
        var didChange = false
        for candidate in candidates {
            guard let hkID = candidate.healthKitWorkoutID else { continue }
            attemptedBackfillIDs.insert(hkID)
            let samples = await container.healthKitRepository.fetchHeartRateSamples(forWorkoutID: hkID)
            guard !samples.isEmpty, let run = runsByID[candidate.id] else { continue }
            run.heartRateSamples = samples
            didChange = true
        }
        ProgressTimings.log("backfill asked Health for \(candidates.count) runs")
        if didChange {
            context.saveOrLog("backfilled heart-rate samples")
            heartRateRevision += 1
        }
    }

    /// Changes when the runs in scope or the max HR change, or the backfill adds
    /// samples, so the zones are worked out again exactly then. Ids only: see
    /// `heartRateRevision`.
    private var zoneKey: Int {
        var hasher = Hasher()
        hasher.combine(heartRateRevision)
        hasher.combine(Self.zoneScopeKey(maxHR: maxHeartRate, ids: scopedWorkouts.map(\.id)))
        return hasher.finalize()
    }

    private static func zoneScopeKey(maxHR: Double?, ids: [UUID]) -> Int {
        var hasher = Hasher()
        hasher.combine(maxHR)
        hasher.combine(ids)
        return hasher.finalize()
    }

    /// The last zones worked out, by scope, so coming back to the tab draws them at once
    /// while they're read again.
    @MainActor private static var latestZones: (scope: Int, result: PeriodHeartRateZones.Result)?

    /// Aggregate time-in-zone across the runs in scope, from each run's persisted HR
    /// samples.
    ///
    /// Once per scope change, never per body pass (decoding on every pass of a drag
    /// held "All" long enough for the system to kill the app), and since then with the
    /// samples read as well as decoded off the main actor (`HeartRateZoneReader`).
    private func loadZoneSlices() async {
        guard let maxHR = maxHeartRate else {
            zoneSlices = []
            zonePeakBPM = nil
            isLoadingZones = false
            return
        }
        let ids = scopedWorkouts.map(\.id)
        let scope = Self.zoneScopeKey(maxHR: maxHR, ids: ids)
        if let latest = Self.latestZones, latest.scope == scope {
            zoneSlices = latest.result.slices
            zonePeakBPM = latest.result.peakBPM
        } else {
            isLoadingZones = true
        }
        let reader = await HeartRateZoneReader.make(for: context.container)
        let result = await ProgressTimings.measure("Progress zones", detail: "\(ids.count) runs") {
            await reader.zones(of: ids, maxHR: maxHR)
        }
        guard !Task.isCancelled else { return }
        Self.latestZones = (scope, result)
        zoneSlices = result.slices
        zonePeakBPM = result.peakBPM
        isLoadingZones = false
    }

    private var heartRateZoneChart: some View {
        let slices = zoneSlices
        let total = slices.reduce(0) { $0 + $1.seconds }
        return chartCard("TIME IN HEART-RATE ZONES") {
            if maxHeartRate == nil {
                emptyDataPlaceholder("Set your max HR in Settings to see heart-rate zones")
            } else if total <= 0 {
                if isLoadingZones || isBackfillingHeartRate {
                    // Say what's happening rather than claiming there is no data while
                    // it is being fetched (N25).
                    HStack(spacing: AppSpacing.sm) {
                        ProgressView().controlSize(.small)
                        Text("Loading heart-rate data…")
                            .font(.dsCaption)
                            .foregroundStyle(.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, AppSpacing.xxl)
                } else {
                    emptyDataPlaceholder("No heart-rate zone data in this period")
                }
            } else {
                HeartRateZoneList(
                    slices: slices,
                    note: HeartRateZoneList.basisNote(profile: profile, maxHR: maxHeartRate, peakBPM: zonePeakBPM)
                )
            }
        }
    }

    // MARK: - Elevation trend chart

    /// Climb per week or month, the period's grouping.
    private var elevationBuckets: [TrendSeries.Bucket] {
        let points = filteredWorkouts.compactMap { run -> TrendSeries.Point? in
            guard let gain = run.elevationGainMeters, gain > 0 else { return nil }
            return TrendSeries.Point(date: run.date, value: gain)
        }
        return TrendSeries.buckets(points, grouping: period.grouping, statistic: .sum)
    }

    private var elevationTrendChart: some View {
        let buckets = elevationBuckets
        let unit = appSettings.unitPreference
        let selected = selectedElevationDate.flatMap { date in
            buckets.min { abs($0.start.timeIntervalSince(date)) < abs($1.start.timeIntervalSince(date)) }
        }
        return chartCard("ELEVATION GAIN") {
            if buckets.isEmpty {
                emptyDataPlaceholder("No elevation data in this period")
            } else {
                Chart {
                    drillBand
                    ForEach(buckets) { bucket in
                        BarMark(
                            x: .value("Date", bucket.start, unit: period.grouping.component),
                            y: .value(unit.elevationLabel, bucket.value.elevationValue(unit: unit))
                        )
                        // Bars in the route's bar gradient, as every chart's bars: `success`
                        // is a status colour, and `brandGlow` alone is too light on paper.
                        .foregroundStyle(.routeBar)
                        .cornerRadius(AppRadius.micro)
                    }
                    if let selected {
                        selectionRule(x: .value("Date", selected.start, unit: period.grouping.component)) {
                            StrideTooltip {
                                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                                    Text(trendBucketTitle(selected.start))
                                        .font(.dsCaption2).foregroundStyle(.textSecondary)
                                    Text(String(format: "+%.0f %@", selected.value.elevationValue(unit: unit), unit.elevationLabel))
                                        .font(.dsCaption).bold()
                                }
                            }
                        }
                    }
                }
                .frame(height: trendChartHeight)
                .chartXAxis { dateAxisMarks }
                .chartYAxisLabel(unit.elevationLabel)
                .chartXSelection(value: $selectedElevationDate)
                .chartAccessibility("Elevation gain chart", trendSeries(buckets, axis: String(localized: "Elevation gain", comment: "Chart value axis")) {
                    SpokenMetric.spoken(value: "\(Int($0.elevationValue(unit: unit).rounded()))", unit: unit.elevationLabel)
                })
            }
        }
    }

    // MARK: - VDOT trend chart

    /// The best VDOT each week or month showed, worked out once per pass. It used to be
    /// a computed property read once per mark, and each read re-estimated VDOT for every
    /// run in the period: fine for a month, a hang for years of runs.
    private var vo2Buckets: [TrendSeries.Bucket] {
        let points = ProgressPeriodStats.vdotSamples(for: filteredWorkouts)
            .map { TrendSeries.Point(date: $0.date, value: $0.vdot) }
        return TrendSeries.buckets(points, grouping: period.grouping, statistic: .max)
    }

    private var vo2MaxTrendChart: some View {
        let buckets = vo2Buckets
        let selected = selectedVO2Date.flatMap { TrendSeries.nearest(to: $0, in: buckets) }
        // Named VDOT, as the hero above names the same number.
        return chartCard("VDOT") {
            if buckets.isEmpty {
                emptyDataPlaceholder("Not enough run data in this period")
            } else {
                Chart {
                    drillBand
                    ForEach(buckets) { bucket in
                        LineMark(
                            x: .value("Date", bucket.plotDate),
                            y: .value("VDOT", bucket.value)
                        )
                        // Fitness over time is progress, so it is the route.
                        .foregroundStyle(.route)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.monotone)
                        PointMark(
                            x: .value("Date", bucket.plotDate),
                            y: .value("VDOT", bucket.value)
                        )
                        .foregroundStyle(Color.brand)
                        .symbolSize(selected?.id == bucket.id ? 80 : 30)
                    }
                    if let selected {
                        selectionRule(x: .value("Date", selected.plotDate)) {
                            StrideTooltip {
                                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                                    Text(trendBucketTitle(selected.start))
                                        .font(.dsCaption2).foregroundStyle(.textSecondary)
                                    Text(String(format: "%.0f VDOT", selected.value))
                                        .font(.dsCaption).bold()
                                }
                            }
                        }
                    }
                }
                .frame(height: trendChartHeight)
                // Same reason as the pace chart: VDOT sits in the 30s–50s for most
                // runners, so a zero-anchored domain spends half the plot on numbers
                // nobody will record and flattens the trend the card exists to show.
                .chartYScale(domain: vo2Domain(buckets))
                .chartXAxis { dateAxisMarks }
                .chartXSelection(value: $selectedVO2Date)
                .chartAccessibility("VDOT chart", trendSeries(buckets, axis: String(localized: "VDOT", comment: "Chart value axis")) { String(format: "%.0f", $0) })
                Text("Higher is better fitness. Each point is the best \(period.grouping.noun).")
                    .font(.dsCaption)
                    .foregroundStyle(.textSecondary)
            }
        }
    }

    /// Brackets the recorded VDOT values, padded by a share of their spread and clamped so
    /// the axis never runs below zero on a very low estimate.
    private func vo2Domain(_ buckets: [TrendSeries.Bucket]) -> ClosedRange<Double> {
        let values = buckets.map(\.value)
        guard let lowest = values.min(), let highest = values.max() else { return 0...1 }
        let padding = max((highest - lowest) * 0.15, 2)
        return max(0, lowest - padding)...(highest + padding)
    }

    // MARK: - Period summary card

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

// MARK: - Chart annotation helpers

extension ProgressDashboardView {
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

// MARK: - Run lists

extension ProgressDashboardView {
    /// The runs of the picked type in the picked period: what every chart below reads.
    private var filteredWorkouts: [RunWorkout] {
        lists.filtered(pageRuns, runType: runType, days: period.days)
    }

    /// The filtered runs narrowed to the drilled-in week, month or day, if any: what the
    /// zones, best efforts, summary and run list read. The trend charts keep the whole
    /// period and shade the drilled-in stretch instead, so the week reads in context.
    private var scopedWorkouts: [RunWorkout] {
        lists.scoped(pageRuns, runType: runType, days: period.days, drill: drill)
    }
}

// MARK: - Empty stats

extension ProgressDashboardView {
    /// Before the first run. The full page said "Nothing the 3 months before" four times
    /// over empty charts and filters (F16); History's one message and action reads better.
    private var emptyStats: some View {
        StrideEmptyState(
            "No runs yet",
            systemImage: "chart.line.uptrend.xyaxis",
            description: Text("Your distance, pace and records fill in here after your first run.")
        ) {
            Button("Start a run") {
                container.appNavigation.select(.home)
                container.activeRunPresentation.startOrReopen(
                    scheduledWorkout: nil,
                    isRunInProgress: container.workoutTrackerService.isRecording
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - More stats

/// The second tier of the Stats page, and the period averages it opens with. In an
/// extension to keep the struct's body under SwiftLint's type_body_length.
extension ProgressDashboardView {
    private var periodSummaryCard: some View {
        let summary = periodSummary

        // The filter is this card's own heading: as a separate line above "Period
        // summary" the page opened with two eyebrows in a row (F11).
        return chartCard("\(period.title) · \(runType.title)") {
            // Runs and distance are in the hero above; this card carries the averages.
            LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: AppSpacing.md) {
                summaryCell(
                    value: summary.averagePaceSecondsPerKm.map { $0.paceString(unit: appSettings.unitPreference) } ?? "--",
                    label: "Avg pace"
                )
                summaryCell(
                    value: summary.averageHeartRate.map { "\(Int($0)) bpm" } ?? "--",
                    label: "Avg heart rate"
                )
                summaryCell(
                    value: summary.averageElevationGainMeters.map { $0.elevationString(unit: appSettings.unitPreference) } ?? "--",
                    label: "Avg elevation"
                )
                summaryCell(
                    value: summary.averageVDOT.map { String(format: "%.0f", $0) } ?? "--",
                    label: "Avg VDOT"
                )
            }
        }
    }

    /// The page's second tier: the trends a runner checks now and then, moved off the
    /// main page so it ends after a dozen cards fewer (Impeccable audit F2). Same filter,
    /// named at the top since the chips stay on the page behind.
    private var moreStatsPage: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: AppSpacing.lg) {
                periodSummaryCard
                StrideColumns(spacing: AppSpacing.lg) {
                    heartRateTrendChart
                } trailing: {
                    heartRateZoneChart
                        .task(id: zoneKey) { await loadZoneSlices() }
                }
                StrideColumns(spacing: AppSpacing.lg) {
                    elevationTrendChart
                } trailing: {
                    vo2MaxTrendChart
                }
            }
            .padding()
            .strideReadableWidth(hasColumns: true)
        }
        .background(Color.surfacePrimary)
        .navigationTitle("More stats")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func summaryCell(value: String, label: String) -> some View {
        VStack(spacing: AppSpacing.xs) {
            Text(value)
                .font(.dsCallout.weight(.bold).monospacedDigit())
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(label)
                .font(.dsCaption)
                .foregroundStyle(.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(AppSpacing.md)
        .background(Color.surfaceTertiary, in: RoundedRectangle(cornerRadius: AppRadius.sm))
        // One element per cell, and a "--" placeholder is spoken as such rather than as
        // a pair of dashes (N18).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(SpokenMetric.spoken(measurement: value))
    }
}
