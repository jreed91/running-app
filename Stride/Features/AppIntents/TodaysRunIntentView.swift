import SwiftUI

struct TodaysRunIntentView: View {
    let data: TodaysRunData?

    var body: some View {
        if let data {
            HStack(spacing: AppSpacing.lg) {
                ZStack {
                    Circle()
                        .fill(data.workoutType.color.opacity(0.15))
                        .frame(width: 52, height: 52)
                    Image(systemName: data.workoutType.icon)
                        .font(.dsTitle2)
                        .foregroundStyle(data.workoutType.color)
                }
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text(data.workoutType.localizedName)
                        .font(.dsHeadline)
                    if let meters = data.distanceMeters {
                        Text(meters.distanceString(unit: AppSettings.syncedUnitPreference()))
                            .font(.dsSubhead)
                            .foregroundStyle(.textSecondary)
                    }
                    if let notes = data.notes, !notes.isEmpty {
                        Text(notes)
                            .font(.dsCaption)
                            .foregroundStyle(.textSecondary)
                            .lineLimit(2)
                    }
                }
                Spacer()
            }
            .padding()
        } else {
            HStack(spacing: AppSpacing.md) {
                StrideIcon(name: .run, size: 24, color: .secondary)
                Text("Rest day — no run scheduled")
                    .font(.dsSubhead)
                    .foregroundStyle(.textSecondary)
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
    }
}
