import SwiftUI
import SwiftData

// MARK: - AchievementsView
//
// The Progress → Achievements sub-tab. Surfaces the run streak, the weekly
// distance-goal ring, consistency badges, and the per-distance PR medals.
// All logic lives in `StreakGoalService` / `ProgressStatsService`; this view
// only lays the results out.

private struct MedalBucket: Identifiable {
    let id: String
    let name: String
    let targetMeters: Double
    let bestRun: RunWorkout?

    /// The record's time at `targetMeters` (Riegel-equivalent from `bestRun`), 0 without one.
    var recordSeconds: Double {
        bestRun.map { ProgressStatsService.normalizedSeconds(for: $0, targetMeters: targetMeters) } ?? 0
    }
}

@MainActor
struct AchievementsView: View {
    /// Deliberately *not* date-bounded, unlike the other two Progress screens (U9):
    /// the medals are all-time personal records, and the badges count lifetime
    /// distance and the longest streak ever recorded — a window would quietly
    /// redefine all three. What made this screen expensive was recomputing those
    /// derivations several times per render, and that is fixed in `body`.
    ///
    /// Runs only, and for the same reason the window is absent: a medal is a running
    /// record, the badges count kilometres run and days run in a row, and an imported
    /// walk would quietly redefine all of them (N38).
    @Query(RunWorkout.allRunsSummaryDescriptor)
    private var workouts: [RunWorkout]

    @Environment(AppSettings.self) private var appSettings

    @State private var appeared = false
    @State private var editingGoal = false

    // Symbols sized by `.font` and the circles behind them have to scale *together*,
    // or the glyph outgrows its badge at large content sizes (U2). `@ScaledMetric`
    // was unused anywhere in the app before this.
    @ScaledMetric(relativeTo: .largeTitle) private var streakBadgeSize: CGFloat = 64
    @ScaledMetric(relativeTo: .title2) private var badgeCircleSize: CGFloat = 52
    @ScaledMetric(relativeTo: .largeTitle) private var medalGlyphSize: CGFloat = 34

    private let eligibleTypes: Set<WorkoutType> = [.easy, .tempo, .interval, .longRun, .race]

    // MARK: Derived stats

    var body: some View {
        // Each of these walks the whole run history, and `achievements` walks it
        // several times over. They used to be computed properties read from inside
        // the section builders — and `badgeSection` is called once per category, so
        // the full set was recomputed four times on every render pass (U9). Derived
        // once here and handed down instead.
        let streak = StreakGoalService.streak(for: workouts)
        let weekly = StreakGoalService.weeklyProgress(
            for: workouts,
            goalMeters: appSettings.weeklyGoalMeters
        )
        let achievements = StreakGoalService.achievements(
            for: workouts,
            unit: appSettings.unitPreference
        )

        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                // One stagger step per section, capped at six so a long list of
                // categories arrives together rather than trickling in.
                // The year-in-running recap lives here all year: Achievements is where the
                // runner looks back, and it keeps the recap reachable outside the Home
                // season (and for App Review).
                if !workouts.isEmpty {
                    YearRecapEntryCard(year: YearRecapSeason.recapYear())
                        .strideEntrance(appeared)
                }

                streakCard(streak)
                    .strideEntrance(appeared)

                weeklyGoalCard(weekly)
                    .strideEntrance(appeared, delay: AppAnimation.stagger)

                ForEach(Array(StreakGoalService.AchievementCategory.allCases.enumerated()), id: \.element) { index, category in
                    badgeSection(for: category, achievements: achievements)
                        .strideEntrance(appeared, delay: Double(min(2 + index, 6)) * AppAnimation.stagger)
                }

                medalsSection
                    .strideEntrance(
                        appeared,
                        delay: Double(min(2 + StreakGoalService.AchievementCategory.allCases.count, 6))
                            * AppAnimation.stagger
                    )
            }
            .padding(AppSpacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .task { appeared = true }
        }
        .background(Color.surfacePrimary)
        .overlay {
            if workouts.isEmpty {
                StrideEmptyState(
                    "No runs yet",
                    systemImage: "medal",
                    description: Text("Complete your first run to start a streak and earn badges.")
                )
            }
        }
        .sheet(isPresented: $editingGoal) {
            WeeklyGoalEditor()
                .environment(appSettings)
                .strideSheet()
        }
    }

    // MARK: Streak

    private func streakCard(_ streak: StreakGoalService.StreakSummary) -> some View {
        HStack(spacing: AppSpacing.lg) {
            ZStack {
                Circle()
                    .fill(streak.current > 0 ? Color.brand.opacity(0.15) : Color.secondary.opacity(0.12))
                    .frame(width: streakBadgeSize, height: streakBadgeSize)
                StrideIcon(
                    name: .flame,
                    size: streakBadgeSize * 0.47,
                    color: streak.current > 0 ? Color.brand : Color.secondary.opacity(0.35)
                )
            }

            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xsPlus) {
                    Text("\(streak.current)")
                        .font(.metricS)
                        .monospacedDigit()
                    Text("day streak")
                        .font(.bodyStrong)
                        .foregroundStyle(.textSecondary)
                }
                Text(streakSubtitle(streak))
                    .font(.dsCaption)
                    // Secondary, not tertiary: it is the line that says what to do.
                    .foregroundStyle(.textSecondary)
            }

            Spacer()
        }
        .padding(AppSpacing.lg)
        .strideCard(cornerRadius: AppRadius.lg)
    }

    private func streakSubtitle(_ streak: StreakGoalService.StreakSummary) -> String {
        if streak.current == 0 {
            return streak.longest > 0 ? "Longest: \(streak.longest) days • run today to start again" : "Run today to start a streak"
        }
        if !streak.isActiveToday {
            return "Longest: \(streak.longest) days • run today to keep it going"
        }
        return "Longest: \(streak.longest) days"
    }

    // MARK: Weekly goal

    private func weeklyGoalCard(_ weekly: StreakGoalService.WeeklyGoalProgress) -> some View {
        HStack(spacing: AppSpacing.lg) {
            ProgressRing(fraction: weekly.fraction, isComplete: weekly.isMet)
                .frame(width: 72, height: 72)

            VStack(alignment: .leading, spacing: 3) {
                Text("This week")
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
                Text(weekly.completedMeters.distanceString(unit: appSettings.unitPreference))
                    .font(.metricS)
                    .monospacedDigit()
                Text(weeklyGoalSubtitle(weekly))
                    .font(.dsCaption)
                    .foregroundStyle(.textSecondary)
            }

            Spacer()

            Button {
                editingGoal = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.dsCallout.weight(.semibold))
                    .foregroundStyle(.brand)
                    .padding(AppSpacing.sm)
                    .background(Color.brand.opacity(0.12), in: Circle())
            }
            .accessibilityLabel("Edit weekly goal")
        }
        .padding(AppSpacing.lg)
        .strideCard(cornerRadius: AppRadius.lg)
    }

    private func weeklyGoalSubtitle(_ weekly: StreakGoalService.WeeklyGoalProgress) -> String {
        let goal = appSettings.weeklyGoalMeters.distanceString(unit: appSettings.unitPreference)
        if weekly.isMet {
            return "Goal reached — \(goal)"
        }
        return "\(weekly.remainingMeters.distanceString(unit: appSettings.unitPreference)) to go of \(goal)"
    }

    // MARK: Badges

    private func badgeSection(
        for category: StreakGoalService.AchievementCategory,
        achievements: [StreakGoalService.Achievement]
    ) -> some View {
        let items = achievements.filter { $0.category == category }
        return VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text(category.sectionTitle)
                .strideEyebrow()
                .foregroundStyle(.textSecondary)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: AppSpacing.md), count: 3), spacing: AppSpacing.md) {
                ForEach(items) { badge in
                    badgeCell(badge, systemImage: category.systemImage)
                }
            }
        }
    }

    private func badgeCell(_ badge: StreakGoalService.Achievement, systemImage: String) -> some View {
        VStack(spacing: AppSpacing.xs) {
            ZStack {
                Circle()
                    .fill(badge.isEarned ? Color.brand.opacity(0.16) : Color.secondary.opacity(0.10))
                    .frame(width: badgeCircleSize, height: badgeCircleSize)
                if badge.isEarned {
                    Image(systemName: systemImage)
                        .font(.system(size: badgeCircleSize * 0.42))
                        .foregroundStyle(Color.brand)
                } else {
                    // Stride's own lock, as everywhere the set has the glyph.
                    // Secondary, not faded: at 40% the lock read as disabled grey on grey.
                    StrideIcon(name: .lock, size: badgeCircleSize * 0.42,
                               color: Color.secondary, strokeWeight: 2)
                    // How far along, drawn as the route around the disc, so "28%" is
                    // something you can see as well as read.
                    if badge.progress > 0 {
                        Circle()
                            .trim(from: 0, to: min(badge.progress, 1))
                            .stroke(.route, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .frame(width: badgeCircleSize, height: badgeCircleSize)
                            .accessibilityHidden(true)
                    }
                }
            }

            Text(badge.title)
                .font(.captionStrong)
                .multilineTextAlignment(.center)
                .foregroundStyle(badge.isEarned ? .primary : .secondary)

            if badge.isEarned {
                Text("Earned")
                    .font(.dsCaption)
                    .foregroundStyle(Color.successText)
            } else {
                // `.secondary`: `.tertiary` is about 2.4:1 on a card and failed contrast.
                Text("\(Int(badge.progress * 100))%")
                    .font(.dsCaption)
                    .foregroundStyle(.textSecondary)
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, AppSpacing.sm)
        .strideCard(cornerRadius: AppRadius.md)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(badge.title). \(badge.detail). \(badge.isEarned ? "Earned" : "\(Int(badge.progress * 100)) percent complete")")
    }

    // MARK: Distance medals

    private var medalsSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Distance records")
                .strideEyebrow()
                .foregroundStyle(.textSecondary)
            Text("Equivalent time from your fastest run at or past each distance")
                .font(.bodyRegular)
                .foregroundStyle(.textSecondary)
                .padding(.bottom, AppSpacing.xs)

            ForEach(buckets) { bucket in
                medalCard(bucket)
            }
        }
    }

    private var buckets: [MedalBucket] {
        let shortest: MedalBucket = appSettings.unitPreference == .imperial
            ? makeBucket(id: "1mi", name: "1 Mile", meters: 1_609.344)
            : makeBucket(id: "1K", name: "1K", meters: 1_000)
        return [
            shortest,
            makeBucket(id: "5K",  name: "5K",            meters: 5_000),
            makeBucket(id: "10K", name: "10K",           meters: 10_000),
            makeBucket(id: "HM",  name: "Half Marathon", meters: 21_097.5),
            makeBucket(id: "M",   name: "Marathon",      meters: 42_195),
        ]
    }

    private func makeBucket(id: String, name: String, meters: Double) -> MedalBucket {
        MedalBucket(id: id, name: name, targetMeters: meters, bestRun: prRun(for: meters))
    }

    private func prRun(for targetMeters: Double) -> RunWorkout? {
        ProgressStatsService.personalRecordRun(
            in: workouts,
            targetMeters: targetMeters,
            eligibleTypes: eligibleTypes
        )
    }

    private func medalCard(_ bucket: MedalBucket) -> some View {
        HStack(spacing: AppSpacing.lg) {
            Image(systemName: "medal.fill")
                .font(.system(size: medalGlyphSize))
                // Brand, not `warning`: a record is an achievement, not a caution.
                .foregroundStyle(bucket.bestRun != nil ? Color.brand : Color.secondary.opacity(0.25))
                .frame(width: medalGlyphSize * 1.3)

            VStack(alignment: .leading, spacing: 3) {
                Text(bucket.name)
                    .font(.bodyStrong)
                if let run = bucket.bestRun {
                    // The run's time *at this distance*, not its whole duration: the
                    // record for 1 mile is usually a longer run, and its total read as
                    // a 39-minute mile.
                    Text(bucket.recordSeconds.durationString)
                        .font(.metricS)
                        .foregroundStyle(.primary)
                } else {
                    Text("No runs yet")
                        .font(.bodyRegular)
                        .foregroundStyle(.textSecondary)
                }
            }

            Spacer()

            if let run = bucket.bestRun {
                VStack(alignment: .trailing, spacing: 3) {
                    Text(run.date, format: .dateTime.month(.abbreviated).day().year())
                        .font(.dsCaption)
                        .foregroundStyle(.textSecondary)
                    Text((bucket.recordSeconds / bucket.targetMeters * 1_000).paceString(unit: appSettings.unitPreference))
                        .font(.captionStrong)
                        .foregroundStyle(.textSecondary)
                        .monospacedDigit()
                }
            }
        }
        .padding(AppSpacing.lg)
        .strideCard()
    }
}

// MARK: - ProgressRing

/// A thin circular progress ring used for the weekly-goal card.
private struct ProgressRing: View {
    let fraction: Double
    let isComplete: Bool

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.15), lineWidth: 8)
            Circle()
                .trim(from: 0, to: max(0.001, fraction))
                .stroke(
                    isComplete ? AnyShapeStyle(Color.success) : AnyShapeStyle(.route),
                    style: StrokeStyle(lineWidth: 8, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            if isComplete {
                Image(systemName: "checkmark")
                    .font(.dsTitle3.weight(.bold))
                    .foregroundStyle(Color.success)
                    // Draws itself in the first time the ring closes, rather than
                    // appearing fully formed with no acknowledgement that anything
                    // was earned.
                    .transition(.symbolEffect(.drawOn))
            } else {
                Text("\(Int(fraction * 100))%")
                    .font(.captionStrong)
                    .monospacedDigit()
                    .foregroundStyle(.textSecondary)
            }
        }
        // The transition above only runs if the insertion is animated, and the ring's
        // completion is a data change rather than a user gesture. Routed through
        // `adaptiveAnimation` so Reduce Motion still gets a plain cross-fade.
        .adaptiveAnimation(AppAnimation.bouncy, value: isComplete)
    }
}

// MARK: - WeeklyGoalEditor

/// Sheet for adjusting the weekly distance goal in the user's unit.
private struct WeeklyGoalEditor: View {
    @Environment(AppSettings.self) private var appSettings
    @Environment(\.dismiss) private var dismiss

    private var stepMeters: Double {
        appSettings.unitPreference == .metric ? 1_000 : 1_609.344
    }

    var body: some View {
        @Bindable var settings = appSettings
        NavigationStack {
            Form {
                Section {
                    Stepper(
                        value: $settings.weeklyGoalMeters,
                        in: 3_000...200_000,
                        step: stepMeters
                    ) {
                        HStack {
                            Text("Weekly goal")
                            Spacer()
                            Text(settings.weeklyGoalMeters.distanceString(unit: settings.unitPreference))
                                .foregroundStyle(.textSecondary)
                                .monospacedDigit()
                        }
                    }
                } footer: {
                    Text("Your target running distance each week. The Achievements ring fills as you log runs Monday through Sunday.")
                }
                .strideListRow()
            }
            .strideList()
            .navigationTitle("Weekly goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

#Preview {
    AchievementsView()
        .environment(AppSettings())
        .modelContainer(for: RunWorkout.self, inMemory: true)
}
