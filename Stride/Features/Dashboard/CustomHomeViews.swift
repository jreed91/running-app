import SwiftUI

// Pieces of the customizable Home (experiment): the greeting at the top, the footer and
// empty state, and the editor sheet where the runner picks a preset, reorders, adds and
// removes cards. Home's cards themselves are the ones the AI Home draws
// (`DashboardView.aiHomeCard`). See `CustomHomeLayout`.
//
// Interaction ideas from CARROT Weather's layout editor (named presets with a preview,
// add / remove / reorder, changes visible straight away); the look and motion are Route
// Loop's: cards fade and rise, nothing loops, Reduce Motion cross-fades.

// MARK: - Catalog copy

extension HomeCardKind {
    /// The card's name in the editor.
    var editorTitle: LocalizedStringKey {
        switch self {
        case .weekSummary: return "This week"
        case .nextUp: return "Up next"
        case .raceCountdown: return "Race countdown"
        case .coachTip: return "Coach tip"
        case .trainingBreak: return "Training break"
        case .yearRecap: return "Year in running"
        case .weather: return "Weather now"
        case .lastRun: return "Last run"
        case .readiness: return "Readiness"
        case .streak: return "Streak"
        case .month: return "This month"
        case .note: return "Coach note"
        }
    }

    /// One line on what it shows.
    var editorSummary: LocalizedStringKey {
        switch self {
        case .weekSummary: return "Distance against the week's target"
        case .nextUp: return "The session after today's"
        case .raceCountdown: return "Days to your goal race"
        case .coachTip: return "One tip for today"
        case .trainingBreak: return "Your break and how the plan eases back"
        case .yearRecap: return "Your year, ready to share"
        case .weather: return "Conditions where you usually run"
        case .lastRun: return "A recap of your most recent run"
        case .readiness: return "This morning's HRV, resting HR and sleep"
        case .streak: return "Days in a row with a run"
        case .month: return "This month against last month"
        case .note: return "A note the AI Coach writes"
        }
    }

    /// When a placed card has nothing to show, said in the editor so an empty Home
    /// doesn't look broken.
    var editorWaitsFor: LocalizedStringKey {
        switch self {
        case .weekSummary: return "Shows once a plan is running"
        case .nextUp: return "Shows when a session is coming up"
        case .raceCountdown: return "Shows in the weeks before a race"
        case .coachTip: return "Shows when the coach has a tip"
        case .trainingBreak: return "Shows during a training break"
        case .yearRecap: return "Shows in December and January"
        case .weather: return "Shows after an outdoor run"
        case .lastRun: return "Shows after a run in the last 2 weeks"
        case .readiness: return "Shows with last night's Health data"
        case .streak: return "Shows from 2 days in a row"
        case .month: return "Shows after a run this month"
        case .note: return "Shows on the AI Home"
        }
    }

    var editorIcon: StrideIconName {
        switch self {
        case .weekSummary: return .chart
        case .nextUp: return .play
        case .raceCountdown: return .flag
        case .coachTip: return .bolt
        case .trainingBreak: return .moon
        case .yearRecap: return .trophy
        case .weather: return .cloud
        case .lastRun: return .run
        case .readiness: return .heart
        case .streak: return .flame
        case .month: return .calendar
        case .note: return .sparkles
        }
    }
}

extension CustomHomeLayout.Preset {
    var title: LocalizedStringKey {
        switch self {
        case .everyday: return "Everyday"
        case .raceBuild: return "Race build"
        case .numbers: return "Numbers"
        case .justRun: return "Just run"
        }
    }

    var summary: LocalizedStringKey {
        switch self {
        case .everyday: return "The classic Home"
        case .raceBuild: return "Countdown first"
        case .numbers: return "Week, month, streak"
        case .justRun: return "Weather, then go"
        }
    }
}

// MARK: - Greeting

/// "Good morning" and one remark about the day (`HomeGreeting`). The remark cross-fades
/// when it changes: a run lands, the clock turns past noon.
struct CustomHomeGreetingView: View {
    let greeting: HomeGreeting

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text(greeting.title)
                    .font(.dsTitle3)
                Text(greeting.line)
                    .font(.dsSubhead)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                    .id(greeting.line)
                    .transition(AnyTransition.opacity)
            }
            Spacer(minLength: 0)
            StrideIcon(name: icon, size: 18, color: .brand, strokeWeight: 2)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, AppSpacing.xs)
        .animation(reduceMotion ? AppAnimation.reduced : AppAnimation.quick, value: greeting)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("customHome.greeting")
    }

    private var icon: StrideIconName {
        switch greeting.topic {
        case .raceDay, .race: return .flag
        case .done: return .check
        case .today: return .run
        case .streak: return .flame
        case .idle: return .home
        }
    }
}

// MARK: - Footer and empty state

/// "Arranged by you · Edit" under the cards, like the AI Home's footer.
struct CustomHomeFooter: View {
    let onEdit: () -> Void

    var body: some View {
        Button(action: onEdit) {
            HStack(spacing: AppSpacing.sm) {
                StrideIcon(name: .filter, size: 12, color: .secondary, strokeWeight: 2)
                Text("Arranged by you · Edit Home")
            }
            .font(.dsCaption2)
            .foregroundStyle(.textSecondary)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("customHome.footer")
    }
}

/// Every card the runner placed is off Home, or has nothing to show today.
struct CustomHomeEmptyCard: View {
    let hasCards: Bool
    let onEdit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text(hasCards ? "Quiet day on Home" : "Your Home is empty")
                .font(.bodyStrong)
            Text(hasCards
                 ? "Your cards have nothing to show right now. Add one that does."
                 : "Add the cards you want to see each day.")
                .font(.dsBody)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Edit Home", action: onEdit)
                .buttonStyle(.strideButton(.secondary, compact: true, fullWidth: false))
                .padding(.top, AppSpacing.xs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppSpacing.lg)
        .strideCard()
        .accessibilityIdentifier("customHome.empty")
    }
}

// MARK: - Editor

/// Pick a preset, drag to reorder, swipe or tap minus to remove, tap plus to add. Opens
/// at half height so Home shows behind it and the cards move there as the runner edits.
struct CustomHomeEditorSheet: View {
    let model: CustomHomeModel
    /// The cards with something to show now, to mark the ones that would be hidden today.
    let available: [HomeCardKind]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            List {
                Section {
                    presets
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                } header: {
                    Text("Start from")
                }
                Section {
                    if model.layout.cards.isEmpty {
                        Text("No cards yet. Add one below.")
                            .font(.dsSubhead)
                            .foregroundStyle(.textSecondary)
                    }
                    ForEach(model.layout.cards, id: \.self) { kind in
                        row(kind, placed: true)
                    }
                    .onMove { source, destination in
                        withAnimation(motion) { model.move(fromOffsets: source, toOffset: destination) }
                    }
                    .onDelete { offsets in
                        let kinds = offsets.map { model.layout.cards[$0] }
                        withAnimation(motion) { for kind in kinds { model.remove(kind) } }
                    }
                } header: {
                    Text("On your Home")
                } footer: {
                    Text("Today's session, its Start button and alerts always stay on top.")
                }
                if !model.layout.hidden.isEmpty {
                    Section("Add a card") {
                        ForEach(model.layout.hidden, id: \.self) { kind in
                            Button {
                                withAnimation(motion) { model.add(kind) }
                            } label: {
                                row(kind, placed: false)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint(Text("Adds it to the bottom of Home"))
                        }
                    }
                }
            }
            // Always editing: the drag handles and remove buttons are the point of the sheet.
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Edit Home")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .accessibilityIdentifier("customHome.editor")
    }

    private var motion: Animation {
        reduceMotion ? AppAnimation.reduced : AppAnimation.gentle
    }

    private var presets: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AppSpacing.md) {
                ForEach(CustomHomeLayout.Preset.allCases, id: \.self) { preset in
                    CustomHomePresetTile(
                        preset: preset,
                        isSelected: model.layout.matchingPreset == preset
                    ) {
                        withAnimation(motion) { model.apply(preset) }
                    }
                }
            }
            .padding(.vertical, AppSpacing.xs)
        }
    }

    private func row(_ kind: HomeCardKind, placed: Bool) -> some View {
        HStack(spacing: AppSpacing.md) {
            ZStack {
                RoundedRectangle(cornerRadius: AppRadius.xs)
                    .fill(Color.brand.opacity(placed ? 0.12 : 0.06))
                    .frame(width: 32, height: 32)
                StrideIcon(name: kind.editorIcon, size: 16, color: placed ? .brand : .secondary, strokeWeight: 2)
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text(kind.editorTitle)
                    .font(.bodyStrong)
                Text(placed && !available.contains(kind) ? kind.editorWaitsFor : kind.editorSummary)
                    .font(.dsCaption)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if !placed {
                StrideIcon(name: .plus, size: 16, color: .brand, strokeWeight: 2.2)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("customHome.row.\(kind.rawValue)")
    }
}

/// A preset with a little picture of its layout: one bar per card, the first in the
/// brand colour. The chosen one takes the route's outline, like a chip turning on.
struct CustomHomePresetTile: View {
    let preset: CustomHomeLayout.Preset
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                VStack(spacing: 3) {
                    ForEach(Array(preset.layout.cards.prefix(5).enumerated()), id: \.offset) { index, _ in
                        RoundedRectangle(cornerRadius: AppRadius.micro)
                            .fill(index == 0 ? Color.brand.opacity(0.7) : Color.secondary.opacity(0.25))
                            .frame(height: index == 0 ? 12 : 7)
                    }
                    Spacer(minLength: 0)
                }
                .frame(width: 88, height: 60)
                .padding(AppSpacing.sm)
                .background(Color.surfacePrimary, in: RoundedRectangle(cornerRadius: AppRadius.sm))
                VStack(alignment: .leading, spacing: 0) {
                    Text(preset.title)
                        .font(.captionStrong)
                    Text(preset.summary)
                        .font(.dsCaption2)
                        .foregroundStyle(.textSecondary)
                        .lineLimit(1)
                }
            }
            .padding(AppSpacing.sm)
            .background {
                RoundedRectangle(cornerRadius: AppRadius.md)
                    .fill(Color.surfaceSecondary)
                    .overlay {
                        RoundedRectangle(cornerRadius: AppRadius.md)
                            .strokeBorder(isSelected ? Color.brand : Color.cardStroke, lineWidth: isSelected ? 2 : 1)
                    }
            }
        }
        .buttonStyle(BouncyButtonStyle())
        .animation(reduceMotion ? AppAnimation.reduced : AppAnimation.bouncy, value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("customHome.preset.\(preset.rawValue)")
    }
}
