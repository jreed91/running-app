import SwiftUI

// Pieces of the AI-arranged Home (experiment): the headline over each card, the cards
// that are new with it (the model's note, the weather now, the last run), and the footer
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

// MARK: - Footer and debug sheet

/// "Arranged by Claude Opus 5.5 · 2 hr ago" under the cards; opens the debug sheet.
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
                    ContentUnavailableView("No layout yet", systemImage: "sparkles")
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

    private func details(_ layout: HomeLayout) -> some View {
        let isRefreshing = model.isRefreshing
        return List {
            Section("Generated") {
                LabeledContent("Model", value: layout.modelName)
                LabeledContent("When") {
                    Text(layout.generatedAt.formatted(date: .abbreviated, time: .shortened))
                }
                Button {
                    onRefresh()
                } label: {
                    HStack {
                        Text("Refresh now")
                        if isRefreshing {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(isRefreshing)
            }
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
