import SwiftUI

// Part of `RunSummaryView` (D1).
// The breakdown list and the detail pages it opens. The summary used to stack every
// reading of the run on one scroll (plan, splits, zones, laps, pace insights, six coach
// cards), which made the screen hard to take in. Each of those now sits behind one row
// here, with a one-line preview, and opens as its own page.

/// A page opened from the run summary's breakdown list.
enum RunSummaryPage: Hashable {
    case analysis
    case plannedWorkout
    case splits
    case heartRateZones
    case laps
    case paceInsights
    case coach

    var title: String {
        switch self {
        case .analysis:
            return String(localized: "Run analysis", comment: "Run detail page title")
        case .plannedWorkout:
            return String(localized: "Planned workout", comment: "Run detail page title")
        case .splits:
            return String(localized: "Splits", comment: "Run detail page title")
        case .heartRateZones:
            return String(localized: "Heart-rate zones", comment: "Run detail page title")
        case .laps:
            return String(localized: "Laps", comment: "Run detail page title")
        case .paceInsights:
            return String(localized: "Pace insights", comment: "Run detail page title")
        case .coach:
            return String(localized: "Coach", comment: "Run detail page title")
        }
    }

    /// Stride's own glyph for the page, or nil where the set has none (the coach's
    /// sparkles), which falls back to `systemImage`.
    var strideIcon: StrideIconName? {
        switch self {
        case .analysis: return .location
        case .plannedWorkout: return .calendar
        case .splits: return .chart
        case .heartRateZones: return .heart
        case .laps: return .flag
        case .paceInsights: return .tempo
        case .coach: return nil
        }
    }

    var systemImage: String {
        switch self {
        case .analysis: return "point.topleft.down.to.point.bottomright.curvepath"
        case .plannedWorkout: return "calendar"
        case .splits: return "chart.bar.xaxis"
        case .heartRateZones: return "heart"
        case .laps: return "flag.checkered"
        case .paceInsights: return "speedometer"
        case .coach: return "sparkles"
        }
    }
}

extension RunSummaryView {

    /// One row of the breakdown list: the page it opens and its one-line preview.
    struct BreakdownRow: Identifiable {
        let page: RunSummaryPage
        let summary: String?
        var id: RunSummaryPage { page }
    }

    /// The rows this run has something behind. The conditions are the ones each section
    /// used to apply inline, so a run never offers an empty page.
    var breakdownRows: [BreakdownRow] {
        var rows: [BreakdownRow] = []
        // First: the whole run on one scrubbable timeline, when it recorded the detail.
        if RunAnalysisView.isAvailable(for: workout) {
            rows.append(BreakdownRow(
                page: .analysis,
                summary: String(
                    localized: "Pace, heart rate and elevation along the route",
                    comment: "Run breakdown row preview"
                )
            ))
        }
        if let scheduled = matchedScheduled {
            rows.append(BreakdownRow(
                page: .plannedWorkout,
                summary: [
                    scheduled.workoutType.localizedName,
                    scheduled.scheduledDate.formatted(.dateTime.month(.abbreviated).day())
                ].joined(separator: " · ")
            ))
        }
        if !chartedSplits.splits.isEmpty || !workout.splits.isEmpty {
            rows.append(BreakdownRow(page: .splits, summary: splitsPreview))
        }
        if !zoneSlices.isEmpty, zoneSlices.contains(where: { $0.seconds > 0 }) {
            rows.append(BreakdownRow(page: .heartRateZones, summary: zonesPreview))
        }
        if !workout.laps.isEmpty {
            rows.append(BreakdownRow(
                page: .laps,
                summary: String(localized: "\(workout.laps.count) laps", comment: "Run breakdown row preview")
            ))
        }
        if workout.countsAsRunning, let insights = tempoInsights {
            rows.append(BreakdownRow(page: .paceInsights, summary: paceInsightsPreview(insights)))
        }
        return rows
    }

    private var splitsPreview: String? {
        let paces = workout.splits.map(\.paceSecondsPerKm).filter { $0 > 0 }
        guard let fastest = paces.min() else { return nil }
        let pace = fastest.paceString(unit: appSettings.unitPreference)
        return String(
            localized: "\(workout.splits.count) splits · fastest \(pace)",
            comment: "Run breakdown row preview, e.g. 8 splits · fastest 4:41 /km"
        )
    }

    private var zonesPreview: String? {
        let most = zoneSlices.max { $0.seconds < $1.seconds }
        guard let most, most.seconds > 0 else { return nil }
        return String(
            localized: "Mostly \(most.zone.shortName) \(most.zone.label)",
            comment: "Run breakdown row preview, e.g. Mostly Z3 Aerobic"
        )
    }

    private func paceInsightsPreview(_ insights: TempoInsights) -> String {
        if let previous = insights.previousBestTempoSecondsPerKm,
           previous - insights.achievedPaceSecondsPerKm > 1 {
            return String(localized: "New best tempo pace", comment: "Run breakdown row preview")
        }
        let pace = insights.achievedPaceSecondsPerKm.paceString(unit: appSettings.unitPreference)
        return String(localized: "Tempo pace \(pace)", comment: "Run breakdown row preview")
    }

    // MARK: Breakdown list

    @ViewBuilder
    var breakdownSection: some View {
        let rows = breakdownRows
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                sectionHeader(title: "Breakdown")
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        if index > 0 {
                            Divider().padding(.leading, 44)
                        }
                        breakdownRowButton(row)
                    }
                }
                .padding(.horizontal, AppSpacing.lg)
                .padding(.vertical, AppSpacing.xs)
                .strideCard()
            }
        }
    }

    /// Opens the page in place (see `detailPageContent`).
    private func breakdownRowButton(_ row: BreakdownRow) -> some View {
        Button {
            openPage = row.page
        } label: {
            HStack(spacing: AppSpacing.md) {
                // A 32pt icon tile, as a row takes it (Route Loop controls table), with
                // Stride's own glyph wherever the set has one.
                Group {
                    if let icon = row.page.strideIcon {
                        StrideIcon(name: icon, size: 16, color: .brand, strokeWeight: 2)
                    } else {
                        Image(systemName: row.page.systemImage)
                            .font(.dsFootnote.weight(.semibold))
                            .foregroundStyle(.brand)
                    }
                }
                .frame(width: 32, height: 32)
                .background(Color.brand.opacity(0.13), in: Circle())
                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                    Text(row.page.title)
                        .font(.dsSubhead.weight(.semibold))
                        .foregroundStyle(.primary)
                    if let summary = row.summary {
                        Text(summary)
                            .font(.dsCaption)
                            .foregroundStyle(.textSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                StrideIcon(name: .chevronRight, size: 12, color: .secondary, strokeWeight: 2.4)
            }
            .padding(.vertical, AppSpacing.sm)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        // `StrideUITests.testBreakdownRowOpensItsPage` taps these.
        .accessibilityIdentifier("runSummary.breakdown.\(row.page)")
    }

    // MARK: Detail pages

    /// A page's content, which the run screen shows in place of the summary.
    ///
    /// In place rather than pushed: a pushed page is a second view showing this view's
    /// charts and state, and every write it made (a chart's selection, the metric control)
    /// re-ran this view's body, which rebuilt the page, which wrote again. The app froze
    /// on Splits until iOS killed it, which read as a crash. Shown here, the page is part
    /// of this view's own body, as these sections were before the breakdown existed.
    @ViewBuilder
    func detailPageContent(_ page: RunSummaryPage) -> some View {
        switch page {
        case .analysis:
            // Its own view with its own state: scrubbing writes nothing of this view's.
            RunAnalysisView(workout: workout)
        case .plannedWorkout:
            plannedWorkoutSection
        case .splits:
            splitsCard
        case .heartRateZones:
            heartRateZoneSection
        case .laps:
            lapsSection
        case .paceInsights:
            paceInsightsSection
        case .coach:
            aiCoachSection
        }
    }
}
