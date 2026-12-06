import SwiftUI

/// The race hub's "race plan": which goal to go for and how to pace it, written by Apple
/// Intelligence from what ``RaceDayPlan`` computed. See `RaceBriefing`.
///
/// Additive, so it has no plain fallback: every number it could quote is already on the
/// hub. With AI Coach off, on a device without Apple Intelligence, or when a draft fails
/// its number check, the card is not drawn at all. Display only: the hub owns the request
/// (`RaceDayHubView.refreshBriefing`), because a view that might draw nothing cannot be
/// relied on to run its own `.task`.
struct RaceBriefingCard: View {
    /// A wording already checked against the hub's current facts, or nil while writing.
    let wording: RaceBriefingWording?

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
            Text("RACE PLAN")
                .strideEyebrow()
                .foregroundStyle(.textSecondary)
            content
                .padding(AppSpacing.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .strideCard()
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var content: some View {
        if let current = wording {
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                Text(current.headline)
                    .font(.dsHeadline)
                Text(current.pacing)
                    .font(.dsBody)
                    .fixedSize(horizontal: false, vertical: true)
                Text(current.beforeTheRace)
                    .font(.dsCallout)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                footer
            }
        } else {
            // The headline and pacing lines, still being written.
            VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
                CoachSkeletonLine().frame(maxWidth: 220, minHeight: 18, maxHeight: 18)
                CoachSkeletonLine().frame(maxWidth: .infinity, minHeight: 14, maxHeight: 14)
                CoachSkeletonLine().frame(maxWidth: 240, minHeight: 14, maxHeight: 14)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement()
            .accessibilityLabel(Text("Writing your race plan"))
        }
    }

    /// Discloses who wrote the plan, as the run page's coach does.
    private var footer: some View {
        HStack(spacing: AppSpacing.xs) {
            RunSummaryView.SparkleShape()
                .fill(Color.secondary)
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
            Text("Written by Apple Intelligence")
                .font(.dsCaption2)
                .foregroundStyle(.textSecondary)
        }
        .padding(.top, AppSpacing.xs)
    }
}
