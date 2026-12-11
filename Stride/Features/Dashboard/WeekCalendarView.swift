import SwiftUI
import SwiftData

// MARK: - WeekCalendarView

struct WeekCalendarView: View {
    let activePlan: TrainingPlan?
    @Binding var selectedDate: Date
    /// Drawn on the living header's ground band (customizable Home) rather than in a card
    /// of its own: no card, and the dark appearance's colours, since the ground is dark in
    /// every sky. See `LivingHeaderView`.
    let onScene: Bool

    @State private var weekStart: Date

    @Environment(AppContainer.self) private var container
    @Environment(\.modelContext) private var context
    /// The page's own appearance, read outside the strip's dark override, so the month
    /// sheet opened from the strip on the header still follows the phone.
    @Environment(\.colorScheme) private var pageScheme

    private let cal = Calendar.current

    init(activePlan: TrainingPlan?, selectedDate: Binding<Date>, onScene: Bool = false) {
        self.activePlan = activePlan
        self.onScene = onScene
        self._selectedDate = selectedDate
        self._weekStart = State(initialValue: selectedDate.wrappedValue.startOfWeek)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerRow
            dayStrip
        }
        // The design system's DayCell strip sits in a card, like every other block on
        // Home; on the bare page ground it read as loose text above the first card. On the
        // living header the scene's ground is its card.
        .modifier(WeekStripSurface(onScene: onScene))
        .onChange(of: selectedDate) { _, newDate in
            let target = newDate.startOfWeek
            guard !cal.isDate(target, inSameDayAs: weekStart) else { return }
            incomingEdge = target > weekStart ? .trailing : .leading
            withAnimation(AppAnimation.bouncy) {
                weekStart = target
            }
        }
    }

    @State private var isMonthCalendarPresented = false

    private var headerRow: some View {
        HStack {
            // The month opens the whole month: the strip only steps a week at a time.
            Button {
                isMonthCalendarPresented = true
            } label: {
                HStack(spacing: AppSpacing.xs) {
                    Text(monthRangeLabel)
                        .strideEyebrow()
                        .foregroundStyle(.primary)
                    StrideIcon(name: .chevronDown, size: 9, color: .secondary, strokeWeight: 2.2)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(String(localized: "Shows the whole month"))
            .accessibilityIdentifier("home.monthCalendar")
            .sheet(isPresented: $isMonthCalendarPresented) {
                MonthCalendarView(activePlan: activePlan, selectedDate: $selectedDate)
                    .strideSheet()
                    .environment(\.colorScheme, pageScheme)
            }
            Spacer()
            if let label = planWeekLabel {
                Text(label)
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
            }
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.top, AppSpacing.xs)
    }

    private var dayStrip: some View {
        HStack(spacing: 0) {
            navChevron(icon: .chevronLeft, label: "Previous week") { step(weeks: -1) }

            // The seven days swipe as one page: a new `id` per week lets the old week
            // slide out the way the finger went while the next one slides in.
            // The ZStack holds both weeks while they cross, so the row's width never
            // doubles mid-swipe.
            ZStack {
                weekDays
                    .id(weekStart)
                    .transition(weekTransition)
            }
            .frame(maxWidth: .infinity)
            .clipped()
                // Simultaneous so a vertical drag that starts on the strip still scrolls
                // the page; only a clearly sideways drag turns the week.
                .simultaneousGesture(
                    DragGesture(minimumDistance: 24).onEnded { value in
                        let dx = value.translation.width
                        guard abs(dx) > 44, abs(dx) > abs(value.translation.height) * 1.5 else { return }
                        step(weeks: dx < 0 ? 1 : -1)
                    }
                )

            navChevron(icon: .chevronRight, label: "Next week") { step(weeks: 1) }
        }
        .padding(.bottom, AppSpacing.sm)
        // Seven day columns plus two chevrons across the screen width — the other
        // layout that can't reflow, so it scales up to accessibility1 and stops (U2).
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityScrollAction { edge in
            switch edge {
            case .leading: step(weeks: -1)
            case .trailing: step(weeks: 1)
            default: break
            }
        }
    }

    /// Which side the next week slides in from: the trailing side going forward.
    @State private var incomingEdge: Edge = .trailing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var weekTransition: AnyTransition {
        reduceMotion ? .opacity : .push(from: incomingEdge)
    }

    private func step(weeks: Int) {
        incomingEdge = weeks > 0 ? .trailing : .leading
        withAnimation(AppAnimation.bouncy) {
            weekStart = weekStart.adding(weeks: weeks)
        }
    }

    private var weekDays: some View {
        HStack(spacing: 0) {
            // Day cells were `.onTapGesture` on a `Rectangle` content shape, so they
            // were not buttons to assistive tech and exposed no label — `StrideIcon`
            // is a raw `Canvas` and the date/indicator read as loose fragments (N18).
            ForEach(0..<7, id: \.self) { offset in
                let date = weekStart.adding(days: offset)
                Button {
                    withAnimation(AppAnimation.bouncy) {
                        selectedDate = date
                    }
                } label: {
                    DayCell(
                        date: date,
                        workouts: workouts(on: date),
                        isSelected: cal.isDate(date, inSameDayAs: selectedDate)
                    )
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu { moveMenu(for: date) }
            }
        }
    }

    private func navChevron(
        icon: StrideIconName,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            withAnimation(AppAnimation.bouncy) { action() }
        } label: {
            StrideIcon(name: icon, size: 13, color: .secondary, strokeWeight: 2)
                // 28pt wide was under the 44pt minimum target — and this is the
                // control that moves the calendar a week at a time (U10). The glyph
                // is unchanged; only the tappable area grew.
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    private var monthRangeLabel: String {
        let end = weekStart.adding(days: 6)
        if cal.component(.month, from: weekStart) == cal.component(.month, from: end) {
            return weekStart.formatted(.dateTime.month(.wide).year())
        }
        // The system's own interval format: "Oct – Nov 2026", or both years across December.
        return (weekStart..<end).formatted(.interval.month(.abbreviated).year())
    }

    private var planWeekLabel: String? {
        guard let plan = activePlan else { return nil }
        let match = (plan.weeks ?? []).first { cal.isDate($0.startDate, inSameDayAs: weekStart) }
        guard let week = match else { return nil }
        return "Week \(week.weekNumber) of \(plan.totalWeeks)"
    }

    // MARK: Move to…

    /// Long-press a day to move its session to another day of the same plan week. The
    /// rules are Plan's drag rules (`WorkoutReorderPlanner`): past, completed and fixed
    /// race-day sessions stay put, and the two days swap so the week keeps its shape.
    @ViewBuilder
    private func moveMenu(for date: Date) -> some View {
        let sessions = workouts(on: date).filter { $0.workoutType != .rest }
        ForEach(sessions) { session in
            let targets = WorkoutReorderPlanner.moveTargets(for: session.id, in: weekSlots(for: session))
            if !targets.isEmpty {
                Menu {
                    ForEach(targets, id: \.self) { day in
                        Button(moveTargetLabel(day, in: session)) { move(session, to: day) }
                    }
                } label: {
                    Label(
                        sessions.count > 1
                            ? String(localized: "Move \(session.workoutType.localizedName) to…")
                            : String(localized: "Move to…"),
                        systemImage: "calendar"
                    )
                }
            }
        }
    }

    private var hasFixedRaceDate: Bool { activePlan?.raceDate != nil }

    private func weekSlots(for session: ScheduledWorkout) -> [WorkoutReorderPlanner.Slot] {
        WorkoutReorderPlanner.slots(for: session.week?.workouts ?? [], hasFixedRaceDate: hasFixedRaceDate)
    }

    /// "Thursday 30 · Rest": the day and what it holds now, which is what it will swap.
    private func moveTargetLabel(_ day: Date, in session: ScheduledWorkout) -> String {
        let held = (session.week?.workouts ?? [])
            .filter { cal.isDate($0.scheduledDate, inSameDayAs: day) }
            .map(\.workoutType.localizedName)
            .joined(separator: " + ")
        let dayText = day.formatted(.dateTime.weekday(.wide).day())
        return held.isEmpty ? dayText : "\(dayText) · \(held)"
    }

    /// Same save path as Plan's drag: write the dates, roll back if the store refuses,
    /// then rebuild the 8 AM reminders, which are addressed to dates.
    @MainActor
    private func move(_ session: ScheduledWorkout, to day: Date) {
        let weekWorkouts = session.week?.workouts ?? []
        let changes = WorkoutReorderPlanner.move(session.id, toDay: day, slots: weekSlots(for: session))
        guard !changes.isEmpty else { return }

        withAnimation(AppAnimation.snappy) {
            for workout in weekWorkouts {
                if let newDate = changes[workout.id] {
                    workout.scheduledDate = newDate
                }
            }
            selectedDate = day
        }

        do {
            try context.save()
        } catch {
            context.rollback()
            AppLogger.log("Moving a session failed to save: \(error)", label: "Home", level: .error)
            return
        }

        if let plan = activePlan, plan.isActive {
            Task { @MainActor in
                await container.notificationService.scheduleMorningReminders(for: plan)
            }
        }
    }

    /// Every session the plan schedules on `date`. A day can hold a run *and* a gym
    /// session, so the strip resolves all of them rather than the arbitrary first
    /// match an unordered relationship happened to yield (N12).
    private func workouts(on date: Date) -> [ScheduledWorkout] {
        ScheduledDayResolver.workouts(on: date, in: activePlan, calendar: cal)
    }
}

// MARK: - DayCell

private struct DayCell: View {
    let date: Date
    /// Every session scheduled on this day, runs first (N12).
    let workouts: [ScheduledWorkout]
    let isSelected: Bool

    /// The week strip encodes workout type as colour and nothing else, so with
    /// Differentiate Without Color switched on a tempo day and an interval day were
    /// the same 6×6 dot (U3d). The glyph below is the fallback; the colour stays,
    /// because the setting means "don't rely on colour alone", not "remove colour".
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    private let cal = Calendar.current
    private var isToday: Bool { cal.isDateInToday(date) }

    /// The day's real sessions — an explicit rest day gets no indicator.
    private var sessions: [ScheduledWorkout] {
        workouts.filter { $0.workoutType != .rest }
    }

    var body: some View {
        VStack(spacing: AppSpacing.xs) {
            // Weekday in plain caption: only today's disc carries the brand, so the
            // letter above it stays secondary like the rest.
            Text(date.formatted(.dateTime.weekday(.narrow)))
                .font(.dsCaption)
                .foregroundStyle(.textSecondary)

            ZStack {
                Circle()
                    .fill(circleFill)
                    .frame(width: 32, height: 32)
                    .adaptiveAnimation(AppAnimation.snappy, value: isSelected)
                // Rounded tabular digits, the face the design system gives every number.
                Text(date.formatted(.dateTime.day()))
                    .font(
                        .system(.subheadline, design: .rounded, weight: isToday || isSelected ? .bold : .semibold)
                            .monospacedDigit()
                    )
                    .foregroundStyle(numberForeground)
                    .adaptiveAnimation(AppAnimation.snappy, value: isSelected)
            }

            indicatorArea
                .frame(height: 10)
        }
        .padding(.vertical, AppSpacing.xs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityDescription)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    /// One indicator per session, so a paired run + gym day is visible instead of
    /// showing whichever of the two the relationship happened to return first (N12).
    @ViewBuilder
    private var indicatorArea: some View {
        if sessions.isEmpty {
            Color.clear
        } else {
            HStack(spacing: 3) {
                ForEach(sessions.prefix(2)) { session in
                    indicator(for: session)
                }
            }
        }
    }

    @ViewBuilder
    private func indicator(for workout: ScheduledWorkout) -> some View {
        if workout.isCompleted {
            StrideIcon(name: .check, size: 8, color: workout.workoutType.color, strokeWeight: 2.5)
        } else if MissedWorkoutDetector.isMissed(workout) {
            // Hollow: the session was set and the day went by. The outline is a shape
            // change, not a colour one, so it reads with Differentiate Without Color too.
            let isLong = workout.workoutType == .longRun && sessions.count == 1
            RoundedRectangle(cornerRadius: AppRadius.micro)
                .strokeBorder(workout.workoutType.color, lineWidth: 1.5)
                .frame(width: isLong ? 12 : 6, height: 6)
        } else if differentiateWithoutColor {
            // Each type's own glyph, so the day is identifiable without reading the
            // colour. Sized to the strip's 10pt indicator row.
            StrideIcon(
                name: workout.workoutType.strideIcon,
                size: 9,
                color: workout.workoutType.color,
                strokeWeight: 2.2
            )
        } else {
            // Long run gets a wider pill indicator — unless the day is shared, where
            // two full-width pills wouldn't fit under a 32pt date circle.
            let isLong = workout.workoutType == .longRun && sessions.count == 1
            RoundedRectangle(cornerRadius: AppRadius.micro)
                .fill(workout.workoutType.color)
                .frame(width: isLong ? 12 : 6, height: 6)
        }
    }

    /// Spoken description of the day: its date, then each session and whether it is
    /// done. Without it VoiceOver read a bare day number and a decorative dot (N18).
    private var accessibilityDescription: String {
        let day = date.formatted(.dateTime.weekday(.wide).month(.wide).day())
        guard !sessions.isEmpty else {
            let isRestDay = workouts.contains { $0.workoutType == .rest }
            return "\(day), \(isRestDay ? "rest day" : "nothing scheduled")"
        }
        let list = sessions
            .map { "\($0.workoutType.localizedName)\(statusSuffix(for: $0))" }
            .joined(separator: ", ")
        return "\(day), \(list)"
    }

    private func statusSuffix(for workout: ScheduledWorkout) -> String {
        if workout.isCompleted { return ", completed" }
        if MissedWorkoutDetector.isMissed(workout) { return ", missed" }
        return ""
    }

    /// Today is the route gradient — "you are here" in the Route Loop language — with
    /// `onFill` digits (6:1). White on orange was 3.1:1.
    private var circleFill: AnyShapeStyle {
        if isToday { return AnyShapeStyle(.route) }
        if isSelected { return AnyShapeStyle(Color.brand.opacity(0.12)) }
        return AnyShapeStyle(Color.clear)
    }

    private var numberForeground: Color {
        // The selected day's tint carries the state; orange digits on it would be
        // about 2.8:1, so the number stays `.primary` (bold) like any other day.
        if isToday { return .onFill }
        return .primary
    }
}

/// The strip's surface: its own card on the classic Home; on the living header's ground,
/// no card, in the ground's appearance (light by day, dark at night, set by
/// `LivingHeaderView`).
private struct WeekStripSurface: ViewModifier {
    let onScene: Bool

    func body(content: Content) -> some View {
        if onScene {
            content
        } else {
            content.strideCard()
        }
    }
}
