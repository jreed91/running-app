import SwiftUI

// MARK: - Onboarding: specialized plans
//
// The pregnancy plan's onboarding surface. Kept out of `OnboardingSubviews.swift` because
// it is a self-contained branch of the flow — the goal step's specialized section, the two
// steps that replace race timing and 5K calibration, and its own summary screen.
//
// Every number and every warning below comes from `PregnancyRunningPolicy`, which carries
// its sources; see `docs/PREGNANCY_RUNNING_EVIDENCE.md`.

// MARK: - OBSpecializedPlanCard

/// The pregnancy option on the goal step.
///
/// Deliberately below a "Specialized" heading rather than as a sixth `OBRaceCard`: it is not
/// a race distance, it selects a different generator, and the five cards above it are all
/// answers to "how far". Putting it in the same list would make "Pregnancy" read as a goal
/// distance and would hide that choosing it changes the rest of onboarding.
struct OBSpecializedPlanCard: View {
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: AppSpacing.mdPlus) {
                ZStack {
                    Circle().fill(Color.brand.opacity(0.15)).frame(width: 48, height: 48)
                    StrideIcon(name: .heart, size: 22, color: .brand, strokeWeight: 2.2)
                }
                VStack(alignment: .leading, spacing: 3) {
                    OBTitleTagLayout {
                        Text("Pregnancy").font(.dsSubhead.weight(.semibold))
                        Text("No race target")
                            .font(.dsCaption.weight(.semibold))
                            .foregroundStyle(.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    Text("Built from ACOG and Canadian guidelines · runs to your due date")
                        .font(.dsCaption).foregroundStyle(.textSecondary)
                }
                Spacer()
                OBRadio(isSelected: isSelected, color: .brand)
            }
            .padding(AppSpacing.lg)
            .strideCard(cornerRadius: AppRadius.lg)
            .overlay(RoundedRectangle(cornerRadius: AppRadius.lg, style: .continuous)
                .strokeBorder(isSelected ? Color.brand : Color.clear, lineWidth: 2))
        }
        .buttonStyle(BouncyButtonStyle())
        .foregroundStyle(.primary)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("onboarding.plan.pregnancy")
    }
}

// MARK: - OBDueDateCard

struct OBDueDateCard: View {
    @Binding var dueDate: Date
    /// Gestational age on the plan's first day, so the runner can sanity-check the date
    /// against what their own notes say before anything is generated.
    let gestationalAgeAtStart: GestationalAge
    let minimumDate: Date

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.mdPlus) {
            HStack(spacing: AppSpacing.smPlus) {
                StrideIcon(name: .calendar, size: 18, color: .brand)
                Text("DUE DATE")
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
            }

            DatePicker(
                "Estimated due date",
                selection: $dueDate,
                in: minimumDate...minimumDate.adding(days: 300),
                displayedComponents: .date
            )
            .font(.dsSubhead.weight(.semibold))

            HStack(spacing: AppSpacing.sm) {
                Text(gestationalAgeAtStart.noteForm)
                    .font(.dsSubhead.weight(.bold).monospacedDigit())
                    .foregroundStyle(.brandText)
                Text("weeks at plan start · \(gestationalAgeAtStart.trimester.localizedName)")
                    .font(.dsCaption)
                    .foregroundStyle(.textSecondary)
            }
        }
        .padding(AppSpacing.lg)
        .strideCard(cornerRadius: AppRadius.lg)
    }
}

// MARK: - OBPregnancyHealthCheckCard

/// The contraindication gate, on the step that decides whether a plan gets built at all.
///
/// The lists are collapsed by default but reproduced in full when opened, and the confirm
/// row is the only thing that enables the step's Continue button. An abridged version of
/// either list would read as complete, which is the failure this screen exists to avoid.
struct OBPregnancyHealthCheckCard: View {
    @Binding var isConfirmed: Bool

    @State private var showAbsolute = false
    @State private var showRelative = false

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.mdPlus) {
            HStack(spacing: AppSpacing.smPlus) {
                StrideIcon(name: .heart, size: 18, color: .brand)
                Text("HEALTH CHECK")
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
            }

            Text("Some conditions mean no more activity than usual daily living. Others mean the decision is your provider's, not this app's.")
                .font(.dsCaption)
                .foregroundStyle(.secondary)

            disclosure(
                title: "Don't start without talking to your provider",
                isExpanded: $showAbsolute,
                items: PregnancyContraindication.absolute
            )
            disclosure(
                title: "Your provider's call, not ours",
                isExpanded: $showRelative,
                items: PregnancyContraindication.relative
            )

            Divider()

            Button {
                withAnimation(AppAnimation.snappy) { isConfirmed.toggle() }
            } label: {
                HStack(alignment: .top, spacing: AppSpacing.md) {
                    ZStack {
                        RoundedRectangle(cornerRadius: AppRadius.xs)
                            .fill(isConfirmed ? Color.brand : Color.surfaceTertiary)
                            .frame(width: 26, height: 26)
                        if isConfirmed {
                            StrideIcon(name: .check, size: 14, color: .onFill, strokeWeight: 2.6)
                        }
                    }
                    Text("None of those apply to me, and I've talked to my maternity provider about running.")
                        .font(.dsFootnote)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
            .accessibilityAddTraits(isConfirmed ? .isSelected : [])
            .accessibilityIdentifier("onboarding.pregnancy.confirm")

            Text(PregnancyRunningPolicy.medicalDisclaimer)
                .font(.dsCaption2)
                .foregroundStyle(.secondary)
        }
        .padding(AppSpacing.lg)
        .strideCard(cornerRadius: AppRadius.lg)
    }

    private func disclosure(
        title: String,
        isExpanded: Binding<Bool>,
        items: [PregnancyContraindication]
    ) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Button {
                withAnimation(AppAnimation.snappy) { isExpanded.wrappedValue.toggle() }
            } label: {
                HStack(spacing: AppSpacing.sm) {
                    Text(title)
                        .font(.dsFootnote.weight(.semibold))
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    StrideIcon(
                        name: isExpanded.wrappedValue ? .chevronDown : .chevronRight,
                        size: 12,
                        color: .secondary,
                        strokeWeight: 2.4
                    )
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)

            if isExpanded.wrappedValue {
                VStack(alignment: .leading, spacing: AppSpacing.xsPlus) {
                    ForEach(items) { item in
                        HStack(alignment: .top, spacing: AppSpacing.sm) {
                            Text("•").font(.dsCaption).foregroundStyle(.textSecondary)
                            Text(item.localizedText)
                                .font(.dsCaption)
                                .foregroundStyle(.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .transition(.opacity)
            }
        }
        .padding(AppSpacing.sm)
        .background(Color.surfaceTertiary.opacity(0.6), in: RoundedRectangle(cornerRadius: AppRadius.sm))
    }
}

// MARK: - OBPrePregnancyRunningCard

/// The two inputs the taper is built from.
///
/// Minutes rather than distance, because the plan prescribes minutes; and the
/// hard-sessions question is asked outright rather than inferred from fitness level, because
/// ACOG 804's "may continue vigorous activity" allowance keys on exactly that habit.
struct OBPrePregnancyRunningCard: View {
    @Binding var weeklyMinutes: Int
    @Binding var habituallyVigorous: Bool
    /// Called the first time the runner changes the minutes, so onboarding can stop
    /// re-seeding the field from their fitness level.
    var onEditMinutes: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.mdPlus) {
            HStack(spacing: AppSpacing.smPlus) {
                StrideIcon(name: .timer, size: 18, color: .brand)
                Text("BEFORE PREGNANCY")
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
            }

            NumericStepperField(
                title: "Weekly running",
                value: $weeklyMinutes,
                range: 0...600,
                step: 15,
                suffix: "min",
                onEdit: { onEditMinutes?() }
            )

            Divider()

            Toggle(isOn: $habituallyVigorous) {
                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                    Text("I regularly ran hard sessions")
                        .font(.dsFootnote.weight(.semibold))
                    Text("Intervals, tempo, or racing")
                        .font(.dsCaption2)
                        .foregroundStyle(.textSecondary)
                }
            }
            .tint(.brand)

            Text("Your plan tapers from these minutes. If you ran hard sessions, you keep one steadier run a week until 28 weeks.")
                .font(.dsCaption2)
                .foregroundStyle(.textSecondary)
        }
        .padding(AppSpacing.lg)
        .strideCard(cornerRadius: AppRadius.lg)
    }
}

// MARK: - OBPregnancyReady

/// The final onboarding screen for a pregnancy plan.
///
/// A separate screen from `OBReady` rather than a mode of it: every stat that one leads with
/// — projected finish time, peak weekly volume, the build-to-peak mileage chart — is
/// meaningless here, and a pregnancy plan's headline numbers are gestational age and the
/// weekly activity floor.
struct OBPregnancyReady: View {
    let planWeeks: Int
    let gestationalAgeAtStart: GestationalAge
    let runDaysPerWeek: Int
    var progressTotal = 8
    let isCreatingPlan: Bool
    let onBack: () -> Void
    let onViewPlan: () -> Void

    private let howItWorks: [(icon: StrideIconName, text: String)] = [
        (.calendar, "You keep running the same number of days. It's the length of each run that comes down."),
        (.timer, "Sessions are set in minutes at a talk-test effort — no pace targets, because pregnancy moves the pace–effort relationship every week."),
        (.walk, "From 28 weeks runs become run/walk by default, and cross-training keeps every week at the 150-minute guideline floor."),
        (.heart, "Pelvic floor work leads every strength session — that part is daily. Nothing is scheduled lying on your back from 16 weeks.")
    ]

    var body: some View {
        ZStack(alignment: .bottom) {
            MapBackdrop().ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer().frame(height: 54)
                HStack(spacing: AppSpacing.mdPlus) {
                    OBBackButton(
                        identifier: "onboarding.back.\(progressTotal)",
                        isDisabled: isCreatingPlan,
                        action: onBack
                    )

                    StrideProgressBar(value: 1, height: 4)
                        .accessibilityHidden(true)
                    Text("\(progressTotal)/\(progressTotal)")
                        .font(.dsCaption2.weight(.bold).monospacedDigit())
                        .foregroundStyle(.textSecondary)
                }
                .padding(.horizontal, AppSpacing.xxl)
                .padding(.top, AppSpacing.sm)
                .padding(.bottom, 22)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: AppSpacing.lg) {
                        VStack(alignment: .leading, spacing: AppSpacing.sm) {
                            Text("Your plan")
                                .strideEyebrow()
                                .foregroundStyle(.brandText)
                            Text("\(planWeeks)-week pregnancy plan\nthrough to your due date.")
                                .font(.dsTitle1.weight(.heavy))
                                .kerning(-0.7)
                                .foregroundStyle(.primary)
                                .lineSpacing(-2)
                        }

                        // The plan summary: the screen's one hero.
                        HStack(spacing: 0) {
                            OBPregnancyStat(label: "WEEKS", value: "\(planWeeks)")
                            Rectangle().fill(Color.secondary.opacity(0.2)).frame(width: 1, height: 36)
                            OBPregnancyStat(label: "AT START", value: gestationalAgeAtStart.noteForm)
                            Rectangle().fill(Color.secondary.opacity(0.2)).frame(width: 1, height: 36)
                            OBPregnancyStat(label: "RUN DAYS", value: "\(runDaysPerWeek)")
                        }
                        .padding(AppSpacing.lg)
                        .heroCard()

                        VStack(alignment: .leading, spacing: AppSpacing.md) {
                            ForEach(howItWorks, id: \.text) { row in
                                HStack(alignment: .top, spacing: AppSpacing.md) {
                                    StrideIcon(name: row.icon, size: 16, color: .brand, strokeWeight: 2.0)
                                        .padding(.top, 1)
                                    Text(row.text)
                                        .font(.dsFootnote)
                                        .foregroundStyle(.textSecondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                        .padding(AppSpacing.lg)
                        .strideCard(cornerRadius: AppRadius.lg)

                        // A card like the one above. The warning is in each row's glyph, as on
                        // the plan's own red-flag list, not in a red ground or a red eyebrow.
                        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
                            Text("STOP AND CALL YOUR PROVIDER")
                                .strideEyebrow()
                                .foregroundStyle(.textSecondary)
                            ForEach(PregnancyRedFlag.allCases) { flag in
                                HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.dsCaption2)
                                        .foregroundStyle(.destructive)
                                        .accessibilityHidden(true)
                                    Text(flag.localizedText)
                                        .font(.dsCaption)
                                        .foregroundStyle(.textSecondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            Text("This list stays on every workout in your plan.")
                                .font(.dsCaption2)
                                .foregroundStyle(.secondary)
                                .padding(.top, AppSpacing.xxs)
                        }
                        .padding(AppSpacing.lg)
                        .strideCard(cornerRadius: AppRadius.lg)

                        Text(PregnancyRunningPolicy.medicalDisclaimer)
                            .font(.dsCaption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, AppSpacing.xxl)
                    .padding(.top, AppSpacing.sm)
                    .padding(.bottom, AppSpacing.lg)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) { cta }
            }
        }
    }

    private var cta: some View {
        Button(action: onViewPlan) {
            Group {
                if isCreatingPlan {
                    ProgressView().tint(.onFill)
                } else {
                    HStack(spacing: AppSpacing.smPlus) {
                        Text("Start my plan")
                        StrideIcon(name: .chevronRight, size: 15, color: .onFill, strokeWeight: 2.6)
                    }
                }
            }
        }
        .buttonStyle(.strideButton())
        .disabled(isCreatingPlan)
        .accessibilityIdentifier("onboarding.startTraining")
        .padding(.horizontal, AppSpacing.xxl)
        .padding(.top, AppSpacing.sm)
        .padding(.bottom, 44)
    }
}

// MARK: - OBPregnancyStat

private struct OBPregnancyStat: View {
    let label: String
    let value: String

    var body: some View {
        VStack(spacing: AppSpacing.xsPlus) {
            Text(label)
                .strideEyebrow()
                .foregroundStyle(.secondary)
            Text(value)
                .font(.dsTitle2.monospacedDigit())
                .kerning(-0.5)
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity)
    }
}
