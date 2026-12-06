import SwiftUI

// MARK: - PregnancyPlanGuidanceCard

/// What a pregnancy plan shows where a race plan shows Smart Adapt.
///
/// The guidance is a pure function of where the pregnancy is
/// (`PregnancyPlanService.guidance(forWeekStarting:dueDate:)`), so nothing here is stored on
/// the plan and nothing goes stale: the card re-derives gestational age from the due date
/// every time it renders, the way the widgets re-resolve "Today" at render time.
struct PregnancyPlanGuidanceCard: View {
    let plan: TrainingPlan

    @State private var showRedFlags = false

    private var guidance: PregnancyPlanService.WeekGuidance? {
        guard let dueDate = plan.dueDate else { return nil }
        let weekStart = (plan.currentWeek?.startDate ?? Date()).startOfWeek
        let lastWeekNumber = (plan.weeks ?? []).map(\.weekNumber).max()
        let isFinalWeek = plan.currentWeek.map { $0.weekNumber == lastWeekNumber } ?? false
        return PregnancyPlanService.guidance(
            forWeekStarting: weekStart,
            dueDate: dueDate,
            isFinalWeek: isFinalWeek
        )
    }

    var body: some View {
        if let guidance {
            VStack(alignment: .leading, spacing: AppSpacing.mdPlus) {
                header(guidance)

                Text(guidance.headline)
                    .font(.dsCallout)

                Divider()

                guidanceRow(icon: "figure.walk", text: guidance.terrain)
                guidanceRow(icon: "thermometer.sun", text: guidance.heat)
                guidanceRow(icon: "heart.circle", text: guidance.pelvicFloor)

                if let postpartum = guidance.postpartum {
                    Divider()
                    guidanceRow(icon: "calendar.badge.clock", text: postpartum)
                }

                Button {
                    showRedFlags = true
                } label: {
                    // The warning stays in the icon; the button is the app's own.
                    Label {
                        Text("When to stop and call your provider")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.destructive)
                    }
                }
                .buttonStyle(.strideButton(.quiet, compact: true, fullWidth: false))

                Text(PregnancyRunningPolicy.medicalDisclaimer)
                    .font(.dsCaption2)
                    .foregroundStyle(.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(AppSpacing.lg)
            .strideCard()
            .sheet(isPresented: $showRedFlags) {
                NavigationStack {
                    PregnancyRedFlagListView()
                }
                .strideSheet()
            }
        }
    }

    private func header(_ guidance: PregnancyPlanService.WeekGuidance) -> some View {
        HStack(spacing: AppSpacing.md) {
            StrideIcon(name: .heart, size: 22, color: .brandText, strokeWeight: 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text(guidance.trimester.localizedName)
                    .font(.dsHeadline.weight(.bold))
                Text("\(guidance.gestationalAge.noteForm) weeks")
                    .font(.dsCaption)
                    .foregroundStyle(.textSecondary)
            }
            Spacer()
        }
    }

    private func guidanceRow(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: AppSpacing.smPlus) {
            Image(systemName: icon)
                .font(.dsFootnote)
                .foregroundStyle(.brandText)
                .frame(width: 18)
            Text(text)
                .font(.dsFootnote)
                .foregroundStyle(.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - PregnancyRedFlagListView

/// The stop-and-call list, reachable from the plan and never abbreviated.
struct PregnancyRedFlagListView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                ForEach(PregnancyRedFlag.allCases) { flag in
                    Label {
                        Text(flag.localizedText)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.destructive)
                    }
                }
            } footer: {
                Text("Stop exercising immediately and contact your maternity provider if any of these happen.")
            }
            .strideListRow()
        }
        .strideList()
        .navigationTitle("Stop and call")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done", systemImage: "checkmark") { dismiss() }
            }
        }
    }
}
