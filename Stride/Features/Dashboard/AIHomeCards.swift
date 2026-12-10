import SwiftUI

// Pieces of the AI-arranged Home (experiment): the headline over each card, the cards
// that are new with it (the model's note, the weather now, the last run, readiness, the
// streak and the month), and the footer
// and debug sheet that say who arranged the screen and why. See `HomeLayout`.

// MARK: - Headline

/// A card the model placed, under the headline it wrote for it, when that passed its check.
struct AIHomeSlot<Content: View>: View {
    let headline: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            if let headline {
                Text(headline)
                    .font(.bodyStrong)
                    .foregroundStyle(.textSecondary)
                    .padding(.horizontal, AppSpacing.xs)
                    .accessibilityAddTraits(.isHeader)
            }
            content
        }
    }
}

// MARK: - Skeleton

/// Three placeholder cards, each under a placeholder headline, while the model writes
/// today's layout. Pulses like the coach's own skeleton, and holds still under Reduce
/// Motion. VoiceOver hears one line instead of three empty cards.
struct AIHomeSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            ForEach(0..<3, id: \.self) { index in
                VStack(alignment: .leading, spacing: AppSpacing.sm) {
                    CoachSkeletonLine()
                        .frame(width: index == 1 ? 140 : 190, height: 14)
                        .padding(.horizontal, AppSpacing.xs)
                    HStack(spacing: AppSpacing.mdPlus) {
                        CoachSkeletonLine()
                            .frame(width: 40, height: 40)
                        VStack(alignment: .leading, spacing: AppSpacing.sm) {
                            CoachSkeletonLine().frame(width: 80, height: 10)
                            CoachSkeletonLine().frame(maxWidth: 200, minHeight: 16, maxHeight: 16)
                            CoachSkeletonLine().frame(maxWidth: .infinity, minHeight: 12, maxHeight: 12)
                        }
                    }
                    .padding(AppSpacing.lg)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .strideCard()
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Arranging your Home"))
        .accessibilityIdentifier("aiHome.skeleton")
    }
}

// MARK: - Note

/// The one card the model writes entirely. Its numbers passed `HomeLayout`'s check.
struct AIHomeNoteCard: View {
    let note: HomeLayout.Note

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            HStack(spacing: AppSpacing.sm) {
                StrideIcon(name: .sparkles, size: 14, color: .brand, strokeWeight: 2)
                Text("From your coach")
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
            }
            .accessibilityElement(children: .combine)
            Text(note.title)
                .font(.bodyStrong)
            Text(note.body)
                .font(.dsBody)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppSpacing.lg)
        .strideCard()
        .accessibilityIdentifier("aiHome.note")
    }
}

// MARK: - Weather

/// Conditions now where the runner usually runs, with WeatherKit's required credit.
struct AIHomeWeatherCard: View {
    let weather: WorkoutWeather
    let unit: UnitPreference

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
            HStack(spacing: AppSpacing.mdPlus) {
                // Weather conditions have no StrideIcon; WeatherKit names the symbol.
                Image(systemName: weather.conditionSymbol)
                    .symbolRenderingMode(.multicolor)
                    .font(.title2)
                    .frame(width: 40)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                    Text("Weather now")
                        .strideEyebrow()
                        .foregroundStyle(.textSecondary)
                    Text("\(weather.temperatureString(unit: unit)) · \(weather.conditionDescription)")
                        .font(.bodyStrong)
                        .monospacedDigit()
                    Text("Feels like \(weather.feelsLikeString(unit: unit)) · wind \(weather.windString(unit: unit))")
                        .font(.dsCaption)
                        .foregroundStyle(.textSecondary)
                        .monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            AppleWeatherAttribution()
        }
        .padding(AppSpacing.lg)
        .strideCard()
    }
}

// MARK: - Last run

/// The runner's most recent run, opening its summary.
struct AIHomeLastRunCard: View {
    let run: RunWorkout
    let unit: UnitPreference

    var body: some View {
        NavigationLink {
            RunSummaryView(workout: run)
        } label: {
            HStack(spacing: AppSpacing.mdPlus) {
                StrideIcon(name: .run, size: 20, color: .brand, strokeWeight: 2)
                    .frame(width: 40)
                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                    Text("Last run · \(run.date.formatted(.relative(presentation: .named)))")
                        .strideEyebrow()
                        .foregroundStyle(.textSecondary)
                    Text(run.displayTitle)
                        .font(.bodyStrong)
                        .foregroundStyle(.primary)
                    Text(summary)
                        .font(.dsCaption)
                        .foregroundStyle(.textSecondary)
                        .monospacedDigit()
                }
                Spacer(minLength: 0)
                StrideIcon(name: .chevronRight, size: 12, color: .secondary, strokeWeight: 2)
            }
            .padding(AppSpacing.lg)
            .strideCard()
        }
        .buttonStyle(.plain)
    }

    private var summary: String {
        [
            run.distanceMeters.distanceString(unit: unit),
            run.durationSeconds.durationString,
            run.averagePaceSecondsPerKm.paceString(unit: unit)
        ].joined(separator: " · ")
    }
}

// MARK: - Readiness

/// This morning's readiness score and what is pulling it down.
struct AIHomeReadinessCard: View {
    let readiness: RecoveryReadiness

    private var isLow: Bool { Double(readiness.score) < SmartCoachCards.readinessThreshold }

    private var verdict: String {
        isLow ? String(localized: "Take it easy") : String(localized: "Good to train")
    }

    var body: some View {
        HStack(spacing: AppSpacing.mdPlus) {
            StrideIcon(name: .heart, size: 20, color: isLow ? .warning : .success, strokeWeight: 2)
                .frame(width: 40)
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text("Readiness")
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
                Text("\(readiness.score) / 100 · \(verdict)")
                    .font(.bodyStrong)
                    .monospacedDigit()
                if !details.isEmpty {
                    Text(details)
                        .font(.dsCaption)
                        .foregroundStyle(.textSecondary)
                        .monospacedDigit()
                }
            }
            Spacer(minLength: 0)
        }
        .padding(AppSpacing.lg)
        .strideCard()
        .accessibilityElement(children: .combine)
    }

    /// Sleep and HRV, the two readings a runner recognises.
    private var details: String {
        var parts: [String] = []
        if let sleep = readiness.component(.sleep) {
            parts.append(String(localized: "Slept \(sleep.reading.formatted(.number.precision(.fractionLength(1)))) h"))
        }
        if let hrv = readiness.component(.heartRateVariability) {
            let percent = Int(hrv.reading.rounded())
            parts.append(percent < 0
                ? String(localized: "HRV \(abs(percent))% under your norm")
                : String(localized: "HRV \(percent)% over your norm"))
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Streak

/// Days in a row with a run.
struct AIHomeStreakCard: View {
    let streak: HomeLayoutFacts.Streak

    var body: some View {
        HStack(spacing: AppSpacing.mdPlus) {
            StrideIcon(name: .flame, size: 20, color: .brand, strokeWeight: 2)
                .frame(width: 40)
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text("Streak")
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
                Text("\(streak.days) days in a row")
                    .font(.bodyStrong)
                    .monospacedDigit()
                Text(streak.ranToday ? "Today's done." : "Run today to keep it going.")
                    .font(.dsCaption)
                    .foregroundStyle(.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(AppSpacing.lg)
        .strideCard()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Month

/// This month's distance so far, against last month by the same date.
struct AIHomeMonthCard: View {
    let month: HomeLayoutFacts.Month
    let unit: UnitPreference

    private var runCount: String {
        month.runs == 1 ? String(localized: "1 run") : String(localized: "\(month.runs) runs")
    }

    var body: some View {
        HStack(spacing: AppSpacing.mdPlus) {
            StrideIcon(name: .calendar, size: 20, color: .brand, strokeWeight: 2)
                .frame(width: 40)
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text(Date().formatted(.dateTime.month(.wide)))
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
                Text(verbatim: "\(month.meters.distanceString(unit: unit)) · \(runCount)")
                    .font(.bodyStrong)
                    .monospacedDigit()
                if let last = month.lastMonthToDateMeters {
                    Text("\(last.distanceString(unit: unit)) by this date last month")
                        .font(.dsCaption)
                        .foregroundStyle(.textSecondary)
                        .monospacedDigit()
                }
            }
            Spacer(minLength: 0)
        }
        .padding(AppSpacing.lg)
        .strideCard()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Footer and debug sheet

/// "Arranged by Apple Intelligence · 2 hr ago" under the cards; opens the debug sheet.
struct AIHomeFooter: View {
    let layout: HomeLayout
    let isRefreshing: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: AppSpacing.sm) {
                if isRefreshing {
                    ProgressView().controlSize(.mini)
                } else {
                    StrideIcon(name: .sparkles, size: 12, color: .secondary, strokeWeight: 2)
                }
                let when = layout.generatedAt.formatted(.relative(presentation: .named))
                Text("Arranged by \(layout.modelName) · \(when)")
            }
            .font(.dsCaption2)
            .foregroundStyle(.textSecondary)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("aiHome.footer")
    }
}

/// Under the classic Home while the AI Home has no layout yet: says it is working on one,
/// or why it couldn't, and opens the debug sheet.
struct AIHomeStatusFooter: View {
    let isRefreshing: Bool
    let problems: [String]
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: AppSpacing.sm) {
                if isRefreshing {
                    ProgressView().controlSize(.mini)
                    Text("Arranging your Home…")
                } else if problems.isEmpty {
                    StrideIcon(name: .sparkles, size: 12, color: .secondary, strokeWeight: 2)
                    Text("AI Home starts in a moment")
                } else {
                    StrideIcon(name: .warning, size: 12, color: .secondary, strokeWeight: 2)
                    Text("Couldn't arrange Home. Tap for details")
                }
            }
            .font(.dsCaption2)
            .foregroundStyle(.textSecondary)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("aiHome.status")
    }
}

/// What the model was told, what it chose and why, and when. TestFlight and Debug only,
/// like the switch that turns the experiment on.
struct AIHomeDebugSheet: View {
    let model: HomeLayoutModel
    let onRefresh: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let layout = model.layout {
                    details(layout)
                } else {
                    List {
                        problemSection
                        refreshSection
                    }
                }
            }
            .navigationTitle("AI Home")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    /// The last request's failures, when it had any.
    @ViewBuilder
    private var problemSection: some View {
        if !model.problems.isEmpty {
            Section("Last request failed") {
                if let when = model.lastAttemptAt {
                    LabeledContent("When") {
                        Text(when.formatted(date: .omitted, time: .shortened))
                    }
                }
                ForEach(model.problems, id: \.self) { problem in
                    Text(problem)
                        .font(.dsCaption.monospaced())
                        .textSelection(.enabled)
                }
            }
        }
    }

    private var refreshSection: some View {
        Section {
            Button {
                onRefresh()
            } label: {
                HStack {
                    Text("Refresh now")
                    if model.isRefreshing {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(model.isRefreshing)
        }
    }

    private func details(_ layout: HomeLayout) -> some View {
        List {
            problemSection
            Section("Generated") {
                LabeledContent("Model", value: layout.modelName)
                LabeledContent("When") {
                    Text(layout.generatedAt.formatted(date: .abbreviated, time: .shortened))
                }
            }
            refreshSection
            Section("Reasoning") {
                Text(layout.reasoning.isEmpty ? "None given" : layout.reasoning)
            }
            Section("Cards, in order") {
                ForEach(Array(layout.cards.enumerated()), id: \.offset) { _, card in
                    LabeledContent(card.kind.rawValue, value: card.headline ?? "(no headline)")
                }
            }
            if let note = layout.note {
                Section("Note") {
                    Text(note.title).font(.bodyStrong)
                    Text(note.body)
                }
            }
            Section("Prompt sent") {
                Text(layout.prompt)
                    .font(.dsCaption.monospaced())
                    .textSelection(.enabled)
            }
        }
    }
}
