import SwiftUI

// Part of `RunSummaryView` (D1).
// The planned-workout page: what the plan asked for, what the run delivered, and how
// far apart the two were. The hero carries the short form of the same comparison
// (`planVerdict`), so the answer is on the summary and the detail is one tap away.

extension RunSummaryView {

    // MARK: Plan verdict (in the hero)

    /// The hero's one-line answer to "how did it go against what it was meant to be?":
    /// the distance and pace statuses from the planned-workout page, or, for a run with no
    /// plan day, the high-effort note that used to sit where the plan card would.
    @ViewBuilder
    var planVerdict: some View {
        if let scheduled = matchedScheduled,
           scheduled.targetDistanceMeters != nil || scheduled.targetPaceRange != nil {
            let chips = HStack(spacing: AppSpacing.xsPlus) {
                if let target = scheduled.targetDistanceMeters {
                    verdictChip(
                        label: String(localized: "Distance", comment: "Plan verdict chip label"),
                        status: distanceStatus(actual: workout.distanceMeters, target: target)
                    )
                }
                if let range = scheduled.targetPaceRange {
                    verdictChip(
                        label: String(localized: "Pace", comment: "Plan verdict chip label"),
                        status: paceStatus(actual: workout.averagePaceSecondsPerKm, target: range)
                    )
                }
            }
            VStack(alignment: .leading, spacing: AppSpacing.xsPlus) {
                Text("Against the plan")
                    .font(.dsCaption2.weight(.semibold))
                    .foregroundStyle(.textSecondary)
                // Two chips side by side, stacked when large text will not fit them.
                ViewThatFits(in: .horizontal) {
                    chips
                    VStack(alignment: .leading, spacing: AppSpacing.xsPlus) {
                        chips
                    }
                }
            }
        } else if matchedScheduled == nil, let avg = workout.averageHeartRate, avg >= 155 {
            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xsPlus) {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.dsCaption.weight(.bold))
                    .foregroundStyle(.warning)
                Text("Effort higher than expected: heart rate averaged \(Int(avg)) bpm.")
                    .font(.dsCaption.weight(.semibold))
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func verdictChip(label: String, status: PaceStatus) -> some View {
        // The system's tag: status sits in the glyph, the words stay in secondary text, so
        // a warning is not yellow text on a yellow tint.
        StrideTag("\(label): \(status.label)", systemImage: status.icon, iconTint: status.color)
    }

    // MARK: Planned Workout Section

    @ViewBuilder
    var plannedWorkoutSection: some View {
        if let scheduled = matchedScheduled {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                VStack(alignment: .leading, spacing: AppSpacing.md) {
                    HStack(spacing: AppSpacing.sm) {
                        Circle()
                            .fill(scheduled.workoutType.color)
                            .frame(width: 8, height: 8)
                        Text(scheduled.workoutType.localizedName)
                            .font(.dsSubhead.weight(.bold))
                        Spacer()
                        Text(scheduled.scheduledDate.formatted(.dateTime.month(.abbreviated).day()))
                            .font(.dsCaption.weight(.medium))
                            .foregroundStyle(.textSecondary)
                    }

                    if scheduled.targetDistanceMeters != nil || scheduled.targetPaceRange != nil {
                        HStack(spacing: AppSpacing.sm) {
                            if let dist = scheduled.targetDistanceMeters {
                                let converted = appSettings.unitPreference == .imperial ? dist / 1_609.344 : dist / 1_000
                                plannedChip(icon: "arrow.right", text: "\(converted.decimalString(fractionDigits: 1)) \(appSettings.unitPreference.distanceLabel)")
                            }
                            if let range = scheduled.targetPaceRange {
                                let lo = range.lowerBound.paceString(unit: appSettings.unitPreference)
                                    .replacingOccurrences(of: " \(appSettings.unitPreference.paceLabel)", with: "")
                                let hi = range.upperBound.paceString(unit: appSettings.unitPreference)
                                plannedChip(icon: "speedometer", text: "\(lo)–\(hi)")
                            }
                        }
                    }

                    if let notes = scheduled.notes, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(notes)
                            .font(.dsCaption)
                            .foregroundStyle(.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    let hasComparison = scheduled.targetDistanceMeters != nil || scheduled.targetPaceRange != nil
                    if hasComparison {
                        Divider().padding(.vertical, AppSpacing.xxs)

                        if let targetDist = scheduled.targetDistanceMeters {
                            let converted = appSettings.unitPreference == .imperial ? targetDist / 1_609.344 : targetDist / 1_000
                            planComparisonRow(
                                label: "Distance",
                                planned: "\(converted.decimalString(fractionDigits: 2)) \(appSettings.unitPreference.distanceLabel)",
                                actual: "\(titleMetric.value) \(titleMetric.unit)",
                                status: distanceStatus(actual: workout.distanceMeters, target: targetDist)
                            )
                        }

                        if let range = scheduled.targetPaceRange {
                            let actual = workout.averagePaceSecondsPerKm
                            let lo = range.lowerBound.paceString(unit: appSettings.unitPreference)
                                .replacingOccurrences(of: " \(appSettings.unitPreference.paceLabel)", with: "")
                            let hi = range.upperBound.paceString(unit: appSettings.unitPreference)
                            planComparisonRow(
                                label: "Avg pace",
                                planned: "\(lo)–\(hi)",
                                actual: actual.paceString(unit: appSettings.unitPreference),
                                status: paceStatus(actual: actual, target: range)
                            )
                        }
                    }
                }
                .padding(AppSpacing.md)
                .strideCard()
            }
        }
    }

    private func plannedChip(icon: String, text: String) -> some View {
        StrideTag(text, systemImage: icon)
    }

    private func planComparisonRow(label: String, planned: String, actual: String, status: PaceStatus) -> some View {
        HStack(spacing: AppSpacing.xsPlus) {
            Text(label)
                .font(.dsCaption.weight(.medium))
                .foregroundStyle(.textSecondary)
                .frame(minWidth: 64, alignment: .leading)
            Text(planned)
                .font(.dsCaption.monospacedDigit())
                .foregroundStyle(.textSecondary)
                .lineLimit(1)
            StrideIcon(name: .chevronRight, size: 10, color: .secondary.opacity(0.6), strokeWeight: 2)
                .accessibilityHidden(true)
            Text(actual)
                .font(.dsCaption.weight(.bold).monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer(minLength: 4)
            // Status in the glyph, words in secondary text, as `verdictChip` does.
            StrideTag(status.label, systemImage: status.icon, iconTint: status.color)
        }
    }

    func distanceStatus(actual: Double, target: Double) -> PaceStatus {
        let ratio = actual / target
        if ratio > 1.05 {
            return PaceStatus(label: "Exceeded", icon: "arrow.up.circle.fill", color: .brand)
        } else if ratio >= 0.97 {
            return PaceStatus(label: "Completed", icon: "checkmark.circle.fill", color: .success)
        } else if ratio >= 0.90 {
            return PaceStatus(label: "Close", icon: "minus.circle.fill", color: .warning)
        } else {
            return PaceStatus(label: "Short", icon: "arrow.down.circle.fill", color: .destructive)
        }
    }

    struct PaceStatus {
        let label: String
        let icon: String
        let color: Color
    }

    func paceStatus(actual: Double, target: ClosedRange<Double>) -> PaceStatus {
        if target.contains(actual) {
            return PaceStatus(label: "On target", icon: "checkmark.circle.fill", color: .success)
        }
        let margin = (target.upperBound - target.lowerBound) * 0.1 + target.upperBound * 0.05
        if actual <= target.upperBound + margin && actual >= target.lowerBound - margin {
            return PaceStatus(label: "Slightly off target", icon: "exclamationmark.circle.fill", color: .warning)
        }
        if actual < target.lowerBound {
            return PaceStatus(label: "Too fast", icon: "bolt.fill", color: .warning)
        }
        return PaceStatus(label: "Too slow", icon: "tortoise.fill", color: .destructive)
    }
}
