import SwiftUI

/// Compact card showing a scheduled workout — used on the Dashboard.
struct WorkoutCardView: View {
    let workout: ScheduledWorkout
    @Environment(AppSettings.self) private var appSettings

    var body: some View {
        HStack(spacing: AppSpacing.mdPlus) {
            typeIcon

            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                HStack(alignment: .center, spacing: AppSpacing.sm) {
                    Text(workout.workoutType.localizedName)
                        .font(.bodyStrong)
                    if workout.isCompleted {
                        ZStack {
                            Circle()
                                .fill(Color.success)
                                .frame(width: 16, height: 16)
                            StrideIcon(name: .check, size: 9, color: .onFill, strokeWeight: 3)
                        }
                    }
                }

                if let dist = workout.targetDistanceMeters {
                    HStack(spacing: AppSpacing.xsPlus) {
                        Text(dist.distanceString(unit: appSettings.unitPreference))
                        if let range = workout.targetPaceRange {
                            Text("·")
                            Text(
                                "\(range.lowerBound.paceString(unit: appSettings.unitPreference))"
                                + " – "
                                + "\(range.upperBound.paceString(unit: appSettings.unitPreference))"
                            )
                        }
                    }
                    .font(.dsFootnote.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                }

                if let notes = workout.notes {
                    Text(notes)
                        .font(.dsCaption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer()
            StrideIcon(name: .chevronRight, size: 12, color: Color(uiColor: .tertiaryLabel), strokeWeight: 2)
        }
        .padding(AppSpacing.lg)
        .strideCard()
    }

    private var typeIcon: some View {
        ZStack {
            Circle()
                .fill(workout.workoutType.color.opacity(0.15))
                .frame(width: 48, height: 48)
            StrideIcon(
                name: workout.workoutType.strideIcon,
                size: 24,
                color: workout.workoutType.color,
                strokeWeight: 2.0
            )
        }
    }
}
