import SwiftUI

struct WeeklySummaryIntentView: View {
    let data: WeeklySummaryData

    private var unit: UnitPreference { AppSettings.syncedUnitPreference() }

    var body: some View {
        HStack(spacing: AppSpacing.lg) {
            ZStack {
                Circle()
                    .fill(Color.brand.opacity(0.12))
                    .frame(width: 52, height: 52)
                StrideIcon(name: .chart, size: 24, color: .brandText, strokeWeight: 2)
            }
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text("This week")
                    .font(.dsSubhead)
                    .foregroundStyle(.textSecondary)
                Text(data.totalMeters.distanceString(unit: unit))
                    .font(.dsTitle2.monospacedDigit())
            }
            Spacer()
        }
        .padding()
    }
}
