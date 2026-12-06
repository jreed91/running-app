import SwiftUI
import SwiftData

struct NewPlanOnboardingView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppContainer.self) private var container
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var appSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Query private var profiles: [UserProfile]

    // Navigation
    @State private var step = 0
    @State private var goingForward = true

    // Step 1 – Race
    @State private var goalRace: RaceType = .halfMarathon
    /// Pre-filled with the goal's name, as first-run onboarding does, so Continue is not
    /// disabled until the runner types one.
    @State private var raceName = RaceType.halfMarathon.displayName
    @State private var raceDate = Date().startOfWeek.adding(weeks: 12)
    /// Canonical custom goal distance in kilometres (used when `goalRace == .custom`).
    @State private var customDistanceKm: Double = 15.0

    // Step 2 – Fitness
    @State private var fitnessLevel: FitnessLevel = .intermediate

    // Step 3 – 5K time
    @State private var fiveKMinutes = 25
    @State private var fiveKSeconds = 0

    // Step 4 – Duration
    private enum ScheduleMode: String, CaseIterable {
        case weeks = "Weeks"
        case endDate = "End date"
    }
    @State private var scheduleMode: ScheduleMode = .weeks
    @State private var selectedWeeks = 12
    @State private var startDate = Date().startOfWeek.adding(days: 7)
    @State private var targetEndDate = Date().startOfWeek.adding(days: 7).adding(weeks: 12)

    // Step 5 – Schedule days
    @State private var selectedDays: Set<Int> = [0, 2, 4, 5]

    // Step 6 – Strength
    @State private var selectedEquipment: Set<StrengthEquipment> = []
    @State private var strengthFocus: StrengthFocus = .runningSpecific

    @State private var isCreatingPlan = false
    @State private var planErrorMessage: String?

    /// Six steps plus the summary, counted 1…7 like first-run onboarding counts 1…8.
    private let totalSteps = 7

    /// Opened from a finished Start Running plan: starts on a 5K for a new runner rather
    /// than on the profile's goal, which for that runner is no race at all.
    private let startsAfterStartRunning: Bool

    /// Opened from a friend's race invite: starts on their race, day and distance.
    private let invite: RaceInvite?

    init(startsAfterStartRunning: Bool = false, invite: RaceInvite? = nil) {
        self.startsAfterStartRunning = startsAfterStartRunning
        self.invite = invite
    }

    private var profile: UserProfile? { profiles.first }

    // MARK: - Computed

    private var fiveKTimeSeconds: Double { Double(fiveKMinutes * 60 + fiveKSeconds) }

    private var vdotValue: Double {
        PaceCalculatorService.vdot(distanceMeters: 5_000, timeSeconds: fiveKTimeSeconds)
    }

    private var paces: TrainingPaces {
        PaceCalculatorService.trainingPaces(forVDOT: vdotValue)
    }

    private var weekRange: ClosedRange<Int> { goalRace.typicalWeeks }

    /// Goal distance in meters, resolving a custom distance when applicable.
    private var effectiveRaceDistanceMeters: Double {
        goalRace.usesCustomDistance ? customDistanceKm * 1_000 : goalRace.distanceMeters
    }

    private var computedEndDate: Date { startDate.adding(weeks: selectedWeeks) }

    private var computedWeeks: Int {
        let days = Calendar.current.dateComponents(
            [.day], from: startDate, to: targetEndDate
        ).day ?? 0
        return max(weekRange.lowerBound, min(weekRange.upperBound, days / 7))
    }

    private var effectiveWeeks: Int {
        if goalRace.isGoalRace {
            return weeksThroughRaceDate(startDate: effectiveStartDate, raceDate: raceDate)
        }
        return scheduleMode == .weeks ? selectedWeeks : computedWeeks
    }

    private var estimatedWorkouts: Int { effectiveWeeks * max(selectedDays.count, 3) }

    /// The runner's recent running in Health, read on each step so it is there once Health
    /// access is granted. Sizes the previews below; the plan itself reads it again at build.
    @State private var recentVolume: RecentRunningVolume?

    /// The weeks the plan would build for `level` with today's choices.
    private func previewWeeks(for level: FitnessLevel) -> [TrainingPlanService.WeekVolume] {
        container.trainingPlanService.previewWeeks(
            fitnessLevel: level,
            goalRace: goalRace,
            raceDistanceMeters: effectiveRaceDistanceMeters,
            numberOfWeeks: effectiveWeeks,
            runDays: max(selectedDays.count, 1),
            recentVolume: recentVolume
        )
    }

    private var planPreview: [TrainingPlanService.WeekVolume] { previewWeeks(for: fitnessLevel) }

    /// Whether the runner's recent running lowered week one below what the level alone gives.
    private var startsFromRecentRunning: Bool {
        guard recentVolume != nil, let first = planPreview.first else { return false }
        let usual = container.trainingPlanService.previewWeeks(
            fitnessLevel: fitnessLevel,
            goalRace: goalRace,
            raceDistanceMeters: effectiveRaceDistanceMeters,
            numberOfWeeks: effectiveWeeks,
            runDays: max(selectedDays.count, 1),
            recentVolume: nil
        ).first
        return first.scheduledKm < (usual?.scheduledKm ?? 0) - 0.5
    }

    private var goalFinishTimeSeconds: Double {
        PaceCalculatorService.predictedTime(vdot: vdotValue, distanceMeters: effectiveRaceDistanceMeters)
    }

    private var minEndDate: Date { startDate.adding(weeks: weekRange.lowerBound) }
    private var maxEndDate: Date { startDate.adding(weeks: weekRange.upperBound) }
    private var minimumRaceDate: Date { Date().startOfDay.adding(days: 1) }
    private var effectiveStartDate: Date {
        goalRace.isGoalRace && raceDate.startOfDay < startDate.startOfDay ? Date().startOfDay : startDate.startOfDay
    }
    private var raceGoalReady: Bool {
        !goalRace.isGoalRace || !raceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Steps slide the way the runner is going; under Reduce Motion they cross-fade.
    private var stepTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .move(edge: goingForward ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: goingForward ? .leading : .trailing).combined(with: .opacity)
        )
    }

    // MARK: - Body

    var body: some View {
        ZStack {
            currentStep
                .id(step)
                .transition(stepTransition)
        }
        .adaptiveAnimation(AppAnimation.bouncy, value: step)
        .ignoresSafeArea()
        .onAppear { loadFromProfile() }
        .task {
            recentVolume = await container.healthKitRepository.recentRunningVolume()
        }
        .alert(
            "Couldn't build your plan",
            isPresented: Binding(
                get: { planErrorMessage != nil },
                set: { if !$0 { planErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { planErrorMessage = nil }
        } message: {
            Text(planErrorMessage ?? "")
        }
    }

    @ViewBuilder
    private var currentStep: some View {
        switch step {
        case 0:
            OBShell(
                stepIndex: 1, total: totalSteps,
                kicker: "Goal",
                title: "Pick your goal.",
                subtitle: "Choose a race or maintain fitness. You can change this anytime.",
                ctaLabel: "Continue",
                onBack: { dismiss() },
                onCTA: advance
            ) { raceContent }

        case 1:
            OBShell(
                stepIndex: 2, total: totalSteps,
                kicker: "Fitness",
                title: "Where are you now?",
                subtitle: "Be honest — your plan's volume scales up from here.",
                ctaLabel: "Continue",
                onBack: retreat,
                onCTA: advance
            ) { levelContent }

        case 2:
            OBShell(
                stepIndex: 3, total: totalSteps,
                kicker: "Pace",
                title: "Your recent 5K time?",
                subtitle: "Your VDOT — and every training pace — comes from this number.",
                ctaLabel: "Continue",
                onBack: retreat,
                onCTA: advance
            ) { timeContent }

        case 3:
            OBShell(
                stepIndex: 4, total: totalSteps,
                kicker: goalRace.isGoalRace ? "Race day" : "Duration",
                title: goalRace.isGoalRace ? "When is race day?" : "How long to train?",
                subtitle: goalRace.isGoalRace
                    ? "Your plan will finish on the goal race date."
                    : "Choose a plan length that suits your schedule.",
                ctaLabel: "Continue",
                ctaEnabled: raceGoalReady,
                onBack: retreat,
                onCTA: advance
            ) { durationContent }

        case 4:
            OBShell(
                stepIndex: 5, total: totalSteps,
                kicker: "Schedule",
                title: "When can you run?",
                subtitle: "Pick the days you'll train. We'll build your plan around them.",
                ctaLabel: "Continue",
                ctaEnabled: !selectedDays.isEmpty,
                onBack: retreat,
                onCTA: advance
            ) { scheduleContent }

        case 5:
            OBShell(
                stepIndex: 6, total: totalSteps,
                kicker: "Strength",
                title: "What equipment do you have?",
                subtitle: "We'll add strength sessions on your off days, tailored to your gear.",
                ctaLabel: "Build my plan",
                secondaryLabel: "Skip strength training",
                onSecondary: { selectedEquipment.removeAll(); advance() },
                onBack: retreat,
                onCTA: advance
            ) { strengthContent }

        default:
            OBReady(
                goalRace: goalRace,
                planWeeks: effectiveWeeks,
                progressTotal: totalSteps,
                goalTimeSeconds: goalFinishTimeSeconds,
                estimatedWorkouts: estimatedWorkouts,
                weeks: planPreview,
                startsFromRecentRunning: startsFromRecentRunning,
                isCreatingPlan: isCreatingPlan,
                onBack: retreat,
                onViewPlan: {
                    guard !isCreatingPlan else { return }
                    isCreatingPlan = true
                    // Health first, so a runner coming back from a break starts from what
                    // they have actually been running (`RecentRunningVolume`).
                    Task {
                        let recentVolume = await container.healthKitRepository.recentRunningVolume()
                        generatePlan(recentVolume: recentVolume)
                    }
                }
            )
        }
    }

    // MARK: - Navigation

    private func advance() {
        goingForward = true
        withAnimation(reduceMotion ? AppAnimation.reduced : AppAnimation.bouncy) { step += 1 }
    }
    private func retreat() {
        goingForward = false
        withAnimation(reduceMotion ? AppAnimation.reduced : AppAnimation.bouncy) { step -= 1 }
    }

    // MARK: - Step content

    private var raceContent: some View {
        VStack(spacing: AppSpacing.smPlus) {
            ForEach(RaceType.allCases, id: \.self) { race in
                OBRaceCard(race: race, isSelected: goalRace == race) {
                    goalRace = race
                    clampWeeks()
                    recalibrateRaceName()
                }
            }
            if goalRace.usesCustomDistance {
                OBCustomDistanceCard(distanceKm: $customDistanceKm)
                    .onChange(of: customDistanceKm) { _, _ in recalibrateRaceName() }
            }
            // The race's name and date are asked once, on the race-day step.
        }
    }

    private var levelContent: some View {
        VStack(spacing: AppSpacing.smPlus) {
            ForEach(FitnessLevel.allCases, id: \.self) { level in
                OBLevelRow(
                    level: level,
                    startingKm: previewWeeks(for: level).first?.scheduledKm ?? 0,
                    isSelected: fitnessLevel == level
                ) {
                    fitnessLevel = level
                }
            }
        }
    }

    private var timeContent: some View {
        VStack(spacing: 18) {
            VStack(spacing: AppSpacing.md) {
                Text("5K FINISH TIME")
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)

                HStack(spacing: 0) {
                    Picker("Minutes", selection: $fiveKMinutes) {
                        ForEach(14...99, id: \.self) {
                            Text(String(format: "%02d", $0)).tag($0)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(width: 80)

                    Text(":")
                        .font(.dsLargeTitle.monospacedDigit())
                        .foregroundStyle(.brandText)

                    Picker("Seconds", selection: $fiveKSeconds) {
                        ForEach(stride(from: 0, through: 55, by: 5).map { $0 }, id: \.self) {
                            Text(String(format: "%02d", $0)).tag($0)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(width: 80)
                }

                // A label, not a control: the shared brand tag.
                StrideTag(String(format: "VDOT %.0f", vdotValue) + " · " + vdotLabel, tone: .brand)
            }
            .padding(AppSpacing.xl)
            .strideCard(cornerRadius: AppRadius.lg)

            VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
                Text("YOUR TRAINING PACES (\(appSettings.unitPreference.paceLabel.uppercased()))")
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    OBPaceCell(zone: "Easy", color: .zoneEasy, pace: easyLabel)
                    OBPaceCell(zone: "Marathon", color: .zoneMarathon, pace: marathonLabel)
                    OBPaceCell(zone: "Tempo", color: .zoneTempo, pace: tempoLabel)
                    OBPaceCell(zone: "Interval", color: .zoneInterval, pace: intervalLabel)
                }
            }

            HStack(spacing: AppSpacing.smPlus) {
                StrideIcon(name: .timer, size: 16, color: .secondary)
                Text("Don't know your 5K time? Estimate from a recent run or use your current fitness level as a guide.")
                    .font(.dsCaption)
                    .foregroundStyle(.textSecondary)
            }
            .padding(AppSpacing.mdPlus)
            .background(.surfaceTertiary, in: RoundedRectangle(cornerRadius: AppRadius.md))
        }
    }

    private var durationContent: some View {
        VStack(spacing: AppSpacing.lg) {
            if goalRace.isGoalRace {
                OBRaceDetailsCard(
                    raceName: $raceName,
                    raceDate: $raceDate,
                    race: goalRace,
                    minimumDate: minimumRaceDate
                )
                .onChange(of: raceDate) { _, _ in recalibrateDates() }
            }

            VStack(spacing: AppSpacing.mdPlus) {
                if goalRace.isGoalRace {
                    LabeledContent("Duration") {
                        Text("\(effectiveWeeks) weeks")
                            .foregroundStyle(.textSecondary)
                    }

                    if raceDate.startOfDay < startDate.startOfDay {
                        LabeledContent("Start date") {
                            Text(Date().startOfDay, style: .date)
                                .foregroundStyle(.textSecondary)
                        }
                    } else {
                        DatePicker("Start date", selection: $startDate, displayedComponents: .date)
                            .onChange(of: startDate) { _, _ in recalibrateDates() }
                    }
                } else {
                    StrideSegmentedControl(
                        selection: $scheduleMode,
                        options: ScheduleMode.allCases
                    ) { Text($0.rawValue) }
                    .onChange(of: scheduleMode) { _, _ in recalibrateDates() }

                    if scheduleMode == .weeks {
                        Stepper("\(selectedWeeks) weeks", value: $selectedWeeks, in: weekRange)
                            .onChange(of: selectedWeeks) { _, _ in targetEndDate = computedEndDate }
                        LabeledContent("End date") {
                            Text(computedEndDate, style: .date)
                                .foregroundStyle(.textSecondary)
                        }
                    } else {
                        DatePicker(
                            "End date",
                            selection: $targetEndDate,
                            in: minEndDate...maxEndDate,
                            displayedComponents: .date
                        )
                        LabeledContent("Duration") {
                            Text("\(computedWeeks) weeks")
                                .foregroundStyle(.textSecondary)
                        }
                    }

                    Divider()

                    DatePicker("Start date", selection: $startDate, displayedComponents: .date)
                        .onChange(of: startDate) { _, _ in recalibrateDates() }
                }
            }
            .padding(AppSpacing.lg)
            .strideCard(cornerRadius: AppRadius.lg)

            HStack(spacing: AppSpacing.smPlus) {
                StrideIcon(name: .calendar, size: 16, color: .secondary)
                Text(goalRace.isGoalRace
                     ? "Race plans can target any future date."
                     : "\(goalRace.typicalWeeks.lowerBound)–\(goalRace.typicalWeeks.upperBound) weeks recommended for \(goalRace.localizedName).")
                    .font(.dsCaption)
                    .foregroundStyle(.textSecondary)
            }
            .padding(AppSpacing.mdPlus)
            .background(.surfaceTertiary, in: RoundedRectangle(cornerRadius: AppRadius.md))
        }
    }

    private var scheduleContent: some View {
        VStack(spacing: AppSpacing.lg) {
            VStack(spacing: AppSpacing.md) {
                // The shared day picker (route on, card off), with this week's dates.
                DayOfWeekPicker(selectedDays: $selectedDays, showsDates: true)

                HStack(spacing: AppSpacing.smPlus) {
                    Text("\(selectedDays.count)")
                        .font(.dsTitle2.monospacedDigit())
                        .foregroundStyle(.brandText)
                    VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                        Text("Days per week").font(.dsCaption.weight(.semibold))
                        Text(recommendedDaysLabel).font(.dsCaption).foregroundStyle(.textSecondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, AppSpacing.mdPlus)
                .padding(.vertical, AppSpacing.md)
                // The same well as this flow's other notes, not a brand-tinted box.
                .background(.surfaceTertiary, in: RoundedRectangle(cornerRadius: AppRadius.md))
            }
            .padding(AppSpacing.lg)
            .strideCard(cornerRadius: AppRadius.lg)

            if selectedDays.isEmpty {
                // The problem shows in the glyph; the words and the well stay neutral.
                HStack(spacing: AppSpacing.smPlus) {
                    StrideIcon(name: .flag, size: 16, color: .destructive)
                    Text("Select at least one run day to continue.")
                        .font(.dsCaption)
                        .foregroundStyle(.primary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(AppSpacing.mdPlus)
                .background(.surfaceTertiary, in: RoundedRectangle(cornerRadius: AppRadius.md))
            }
        }
    }

    private var strengthContent: some View {
        VStack(spacing: AppSpacing.lg) {
            OBEquipmentGrid(selectedEquipment: $selectedEquipment)
            OBStrengthFocusPicker(focus: $strengthFocus)
                .opacity(selectedEquipment.isEmpty ? 0.4 : 1)
                .disabled(selectedEquipment.isEmpty)
        }
    }

    // MARK: - Helpers

    private var vdotLabel: String {
        switch vdotValue {
        case ..<30: return "beginner"
        case 30..<40: return "base fitness"
        case 40..<50: return "intermediate"
        case 50..<60: return "advanced"
        default: return "elite"
        }
    }

    private var recommendedDaysLabel: String {
        switch goalRace {
        case .maintainFitness: return "Recommended for Maintain Fitness"
        case .fiveK: return "Recommended for 5K"
        case .tenK: return "Recommended for 10K"
        case .halfMarathon: return "Recommended for Half Marathon"
        case .marathon: return "Recommended for Marathon"
        case .custom: return "Recommended for your distance"
        }
    }

    /// Auto-generated race name for the current goal, as first-run onboarding uses. Custom
    /// distances use a unit-aware distance label so the field is never blank.
    private var defaultRaceName: String {
        guard goalRace.usesCustomDistance else { return goalRace.displayName }
        return appSettings.unitPreference == .imperial
            ? String(format: "%.1f mi Race", customDistanceKm * 0.621371)
            : String(format: "%.1f km Race", customDistanceKm)
    }

    /// Keeps the race name in step with the chosen goal while it still looks
    /// auto-generated; a name the user typed is left untouched.
    private func recalibrateRaceName() {
        guard goalRace.isGoalRace else { return }
        let trimmed = raceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let generatedRaceNames = Set(RaceType.allCases.map(\.displayName))
        let looksAutoGenerated = trimmed.isEmpty
            || generatedRaceNames.contains(trimmed)
            || (trimmed.hasSuffix(" Race") && (trimmed.first?.isNumber ?? false))
        if looksAutoGenerated {
            raceName = defaultRaceName
        }
    }

    private func shortPace(_ secsPerKm: Double) -> String {
        guard secsPerKm > 0, secsPerKm.isFinite else { return "--:--" }
        let s = appSettings.unitPreference == .imperial ? secsPerKm * 1.60934 : secsPerKm
        return String(format: "%d:%02d", Int(s) / 60, Int(s) % 60)
    }

    private var easyLabel: String {
        "\(shortPace(paces.easyRange.lowerBound))–\(shortPace(paces.easyRange.upperBound))"
    }
    private var marathonLabel: String { shortPace(paces.marathon) }
    private var tempoLabel: String { shortPace(paces.threshold) }
    private var intervalLabel: String { shortPace(paces.interval) }

    private func loadFromProfile() {
        guard let profile else { return }
        goalRace = profile.goalRace
        raceName = profile.raceName ?? ""
        raceDate = profile.raceDate ?? raceDate
        if let custom = profile.customDistanceMeters, custom > 0 {
            customDistanceKm = custom / 1_000
        }
        fitnessLevel = profile.fitnessLevel
        if !profile.preferredRunDayIndices.isEmpty {
            selectedDays = Set(profile.preferredRunDayIndices)
        }
        if let t = profile.currentEstimated5KTimeSeconds, t > 0 {
            fiveKMinutes = max(14, min(99, Int(t) / 60))
            let rem = Int(t) % 60
            fiveKSeconds = (rem / 5) * 5
        }
        selectedEquipment = Set(profile.selectedEquipment)
        strengthFocus = profile.strengthFocus
        if startsAfterStartRunning {
            applyStartRunningGraduate(hasFiveKTime: (profile.currentEstimated5KTimeSeconds ?? 0) > 0)
        }
        if let invite {
            applyInvite(invite)
        }
        clampWeeks()
        recalibrateRaceName()
    }

    /// The friend's race replaces whatever goal the profile had. Their pace, days and
    /// fitness stay this runner's own: only the race travels in the link.
    private func applyInvite(_ invite: RaceInvite) {
        goalRace = invite.raceType
        raceName = invite.name
        if let date = invite.raceDate() { raceDate = date }
        if let meters = invite.customDistanceMeters { customDistanceKm = meters / 1_000 }
    }

    /// A 5K at "New to running" for someone who has just run 30 minutes without stopping.
    /// With no 5K time on file the time step starts at 35:00, about what 30 minutes of
    /// steady running at a talking pace covers 5 km in; the runner can change it.
    private func applyStartRunningGraduate(hasFiveKTime: Bool) {
        goalRace = .fiveK
        // Any name or date on the profile belongs to an older goal, not this first 5K.
        raceName = ""
        raceDate = Date().startOfWeek.adding(weeks: 12)
        fitnessLevel = .beginner
        if !hasFiveKTime {
            fiveKMinutes = 35
            fiveKSeconds = 0
        }
    }

    private func clampWeeks() {
        selectedWeeks = max(weekRange.lowerBound, min(weekRange.upperBound, selectedWeeks))
        recalibrateDates()
    }

    private func recalibrateDates() {
        if goalRace.isGoalRace {
            if raceDate < minimumRaceDate { raceDate = minimumRaceDate }
        } else if scheduleMode == .weeks {
            targetEndDate = computedEndDate
        } else {
            if targetEndDate < minEndDate { targetEndDate = minEndDate }
            if targetEndDate > maxEndDate { targetEndDate = maxEndDate }
        }
    }

    private func weeksThroughRaceDate(startDate: Date, raceDate: Date) -> Int {
        let days = Calendar.current.dateComponents(
            [.day],
            from: startDate.startOfDay,
            to: raceDate.startOfDay
        ).day ?? 0
        return max(1, Int(ceil(Double(max(days, 0) + 1) / 7.0)))
    }

    // MARK: - Plan generation

    private func generatePlan(recentVolume: RecentRunningVolume?) {
        // Without a profile there is nothing to build a plan from. Clear the spinner
        // and tell the user instead of leaving "Build my plan" wedged forever.
        guard let profile else {
            isCreatingPlan = false
            planErrorMessage = "We couldn't find your runner profile. Close this screen and try again."
            return
        }

        let sortedDays = selectedDays.sorted()

        profile.goalRace = goalRace
        profile.customDistanceMeters = goalRace.usesCustomDistance ? effectiveRaceDistanceMeters : nil
        profile.raceName = goalRace.isGoalRace ? raceName.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        profile.raceDate = goalRace.isGoalRace ? raceDate.startOfDay : nil
        profile.fitnessLevel = fitnessLevel
        profile.goalFinishTime = goalFinishTimeSeconds
        profile.weeklyRunDays = sortedDays.count
        profile.preferredRunDayIndices = sortedDays
        profile.currentEstimated5KTimeSeconds = fiveKTimeSeconds
        profile.selectedEquipment = Array(selectedEquipment)
        profile.strengthFocus = strengthFocus
        profile.updatedAt = Date()

        let plan: TrainingPlan
        if goalRace.isGoalRace {
            plan = container.trainingPlanService.generateRacePlan(
                profile: profile,
                startDate: effectiveStartDate,
                raceDate: raceDate,
                raceName: raceName.trimmingCharacters(in: .whitespacesAndNewlines),
                runDayIndices: sortedDays,
                recentVolume: recentVolume,
                unitPreference: appSettings.unitPreference
            )
        } else {
            plan = container.trainingPlanService.generatePlan(
                profile: profile,
                startDate: startDate,
                numberOfWeeks: effectiveWeeks,
                runDayIndices: sortedDays,
                recentVolume: recentVolume,
                unitPreference: appSettings.unitPreference
            )
        }
        // Retires every existing plan so there is only ever one active plan per user, and
        // keeps each of them as history (deactivated) rather than deleting it — the Plan
        // History screen keeps a record even of plans the runner never logged a workout in.
        // Deletion stays a deliberate, user-initiated swipe in that list (H3). The Watch
        // entries and the reminders follow behind the dismissal so a slow scheduler cannot
        // hold this screen on its spinner.
        do {
            try container.planLifecycle.activateNewPlan(
                plan,
                context: context,
                morningRemindersEnabled: appSettings.morningReminderEnabled,
                unitPreference: appSettings.unitPreference
            )
        } catch {
            isCreatingPlan = false
            planErrorMessage = "Your plan couldn't be saved. Please try again.\n\n\(error.localizedDescription)"
            AppLogger.log("Failed to save generated plan: \(error)", label: "onboarding", level: .error)
            return
        }

        isCreatingPlan = false
        dismiss()
    }
}
