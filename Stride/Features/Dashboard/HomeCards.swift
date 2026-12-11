import SwiftUI

// The cards Home adds to its classic set (the weather now, the last run, readiness, the
// streak and the month), placed by the customizable Home. See `HomeCardKind`.

// MARK: - Weather

/// Conditions now where the runner usually runs, with WeatherKit's required credit.
struct HomeWeatherCard: View {
    let weather: WorkoutWeather
    let unit: UnitPreference

    var small = false

    var body: some View {
        if small {
            HomeSmallTile(
                eyebrow: "Weather now",
                figure: weather.temperatureString(unit: unit),
                caption: weather.conditionDescription
            ) {
                Image(systemName: weather.conditionSymbol)
                    .symbolRenderingMode(.multicolor)
                    .font(.dsTitle3)
            }
        } else {
            full
        }
    }

    private var full: some View {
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
struct HomeLastRunCard: View {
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
struct HomeReadinessCard: View {
    let readiness: RecoveryReadiness

    var small = false

    private var isLow: Bool { Double(readiness.score) < SmartCoachCards.readinessThreshold }

    private var verdict: String {
        isLow ? String(localized: "Take it easy") : String(localized: "Good to train")
    }

    var body: some View {
        if small {
            HomeSmallTile(eyebrow: "Readiness", figure: "\(readiness.score) / 100", caption: verdict) {
                StrideIcon(name: .heart, size: 18, color: isLow ? .warning : .success, strokeWeight: 2)
            }
        } else {
            full
        }
    }

    private var full: some View {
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
struct HomeStreakCard: View {
    let streak: HomeFacts.Streak

    var small = false

    var body: some View {
        if small {
            HomeSmallTile(
                eyebrow: "Streak",
                figure: String(localized: "\(streak.days) days"),
                caption: streak.ranToday
                    ? String(localized: "Today's done.")
                    : String(localized: "Run today to keep it.")
            ) {
                StrideIcon(name: .flame, size: 18, color: .brand, strokeWeight: 2)
            }
        } else {
            full
        }
    }

    private var full: some View {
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
struct HomeMonthCard: View {
    let month: HomeFacts.Month
    let unit: UnitPreference

    var small = false

    private var runCount: String {
        month.runs == 1 ? String(localized: "1 run") : String(localized: "\(month.runs) runs")
    }

    var body: some View {
        if small {
            HomeSmallTile(
                eyebrow: LocalizedStringKey(Date().formatted(.dateTime.month(.wide))),
                figure: month.meters.distanceString(unit: unit),
                caption: runCount
            ) {
                StrideIcon(name: .calendar, size: 18, color: .brand, strokeWeight: 2)
            }
        } else {
            full
        }
    }

    private var full: some View {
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

// MARK: - Small tile

/// A card at half width, two to a row (`CustomHomeLayout.small`): its icon, eyebrow, one
/// figure and a short caption, stacked. Both tiles in a row take the taller one's height.
struct HomeSmallTile<Icon: View>: View {
    let eyebrow: LocalizedStringKey
    let figure: String
    let caption: String
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            HStack(spacing: AppSpacing.xs) {
                icon()
                    .accessibilityHidden(true)
                Text(eyebrow)
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
                    .lineLimit(1)
            }
            Text(verbatim: figure)
                .font(.dsTitle3)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(verbatim: caption)
                .font(.dsCaption)
                .foregroundStyle(.textSecondary)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(AppSpacing.lg)
        .strideCard()
        .accessibilityElement(children: .combine)
    }
}
