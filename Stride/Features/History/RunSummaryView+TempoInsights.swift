import SwiftUI

// Part of `RunSummaryView` (D1).
// The pace-insights card shown for tempo and race runs: how this effort compares with
// the previous best, what it implies for VDOT, and how even the splits were.
// The maths behind it is `WorkoutAnalyticsService`; this is only its presentation.

extension RunSummaryView {

    // MARK: Pace insights section (tempo runs)

    @ViewBuilder
    var paceInsightsSection: some View {
        if let insights = tempoInsights {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                VStack(spacing: AppSpacing.smPlus) {
                    tempoInsightPaceRow(insights)
                    if insights.derivedVDOT != nil || insights.previousVDOT != nil {
                        Divider().padding(.horizontal, -2)
                        tempoInsightVDOTRow(insights)
                    }
                    if let consistency = insights.splitConsistencySeconds {
                        Divider().padding(.horizontal, -2)
                        tempoInsightConsistencyRow(consistency)
                    }
                }
                .padding(AppSpacing.md)
                .strideCard()

                if insights.recentTempoCount == 0 {
                    Text("This is your first tempo run — keep it up to track pace trends.")
                        .font(.dsCaption)
                        .foregroundStyle(.textSecondary)
                        .padding(.horizontal, AppSpacing.xs)
                }
            }
        }
    }

    private func tempoInsightPaceRow(_ insights: TempoInsights) -> some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text("TEMPO PACE")
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
                Text(insights.achievedPaceSecondsPerKm.paceString(unit: appSettings.unitPreference))
                    .font(.dsTitle2.weight(.semibold).monospacedDigit())
                    .kerning(-0.5)

                if let prev = insights.previousBestTempoSecondsPerKm {
                    let delta = prev - insights.achievedPaceSecondsPerKm
                    let isNew = delta > 1
                    HStack(spacing: AppSpacing.xs) {
                        Image(systemName: isNew ? "arrow.up.circle.fill" : (delta < -1 ? "arrow.down.circle.fill" : "minus.circle.fill"))
                            .font(.dsCaption2)
                        Text(isNew
                             ? "New best"
                             : (delta < -1
                                ? "\(Int(abs(delta)))s slower than best"
                                : "Matches best"))
                            .font(.dsCaption.weight(.semibold))
                    }
                    .foregroundStyle(isNew ? Color.successText : (delta < -1 ? Color.destructiveText : Color.textSecondary))
                }
            }
            Spacer()
            if let target = insights.targetThresholdSecondsPerKm {
                VStack(alignment: .trailing, spacing: AppSpacing.xs) {
                    Text("TARGET")
                        .strideEyebrow()
                        .foregroundStyle(.textSecondary)
                    Text(target.paceString(unit: appSettings.unitPreference))
                        .font(.dsCallout.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.textSecondary)
                    tempoTargetStatusChip(actual: insights.achievedPaceSecondsPerKm, target: target)
                }
            }
        }
    }

    private func tempoTargetStatusChip(actual: Double, target: Double) -> some View {
        let margin = target * 0.04
        let (label, icon, color): (String, String, Color) = {
            if actual <= target - margin {
                return ("Exceeded", "bolt.fill", .brand)
            } else if actual <= target + margin {
                return ("On target", "checkmark.circle.fill", .success)
            } else if actual <= target + margin * 3 {
                return ("Slightly slow", "exclamationmark.circle.fill", .warning)
            } else {
                return ("Off target", "tortoise.fill", .destructive)
            }
        }()
        // Status in the glyph, words in secondary text: not coloured text on its own tint.
        return StrideTag(label, systemImage: icon, iconTint: color)
    }

    private func tempoInsightVDOTRow(_ insights: TempoInsights) -> some View {
        HStack(spacing: 0) {
            if let vdot = insights.derivedVDOT {
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text("VDOT THIS RUN")
                        .strideEyebrow()
                        .foregroundStyle(.textSecondary)
                    HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
                        Text(String(format: "%.1f", vdot))
                            .font(.dsTitle3.monospacedDigit())
                        if let prev = insights.previousVDOT {
                            let delta = vdot - prev
                            Text(delta >= 0
                                 ? String(format: "+%.1f", delta)
                                 : String(format: "%.1f", delta))
                                .font(.dsCaption.weight(.bold))
                                .foregroundStyle(
                                    delta >= 0.3 ? Color.successText
                                        : (delta <= -0.3 ? Color.destructiveText : Color.textSecondary)
                                )
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let prev = insights.previousVDOT {
                VStack(alignment: .trailing, spacing: AppSpacing.xs) {
                    Text("PREV VDOT")
                        .strideEyebrow()
                        .foregroundStyle(.textSecondary)
                    Text(String(format: "%.1f", prev))
                        .font(.dsTitle3.monospacedDigit())
                        .foregroundStyle(.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private func tempoInsightConsistencyRow(_ stdDevSeconds: Double) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text("SPLIT CONSISTENCY")
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
                HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
                    Text(String(format: "±%.0fs/km", stdDevSeconds))
                        .font(.dsHeadline.monospacedDigit())
                    Text("std dev")
                        .font(.dsCaption2)
                        .foregroundStyle(.textSecondary)
                }
            }
            Spacer()
            let (label, icon, color): (String, String, Color) = {
                if stdDevSeconds <= 5 { return ("Excellent", "checkmark.circle.fill", .success) }
                if stdDevSeconds <= 12 { return ("Good", "checkmark.circle", .brand) }
                if stdDevSeconds <= 20 { return ("Variable", "exclamationmark.circle.fill", .warning) }
                return ("Uneven", "exclamationmark.triangle.fill", .destructive)
            }()
            StrideTag(label, systemImage: icon, iconTint: color)
        }
    }
}
