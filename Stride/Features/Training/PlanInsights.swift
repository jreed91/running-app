import SwiftUI

// Plan's reference pages: the rows that open them. Moved out of `PlanTabView.swift` when
// Race Insights joined Plan, to keep that file under the length limit. The Pace Insights
// card left with its page: Race insights shows the same finish estimate and paces.

// MARK: - Plan page row

/// A row that opens one of the plan's reference pages.
struct PlanPageRow: View {
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    let icon: StrideIconName

    var body: some View {
        HStack(spacing: AppSpacing.md) {
            StrideIcon(name: icon, size: 16, color: .brand, strokeWeight: 2)
                .frame(width: 32, height: 32)
                .background(Color.brand.opacity(0.13), in: Circle())
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text(title)
                    .font(.dsSubhead.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.dsCaption)
                    .foregroundStyle(.textSecondary)
            }
            Spacer(minLength: 8)
            StrideIcon(name: .chevronRight, size: 12, color: .secondary, strokeWeight: 2.4)
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.md)
        .strideCard()
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
