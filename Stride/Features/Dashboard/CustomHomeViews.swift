import SwiftUI

// Pieces of the customizable Home (experiment): the coach voice picker, the footer and
// empty state, and the editor sheet where the runner picks a preset, reorders, adds and
// removes cards. Home's cards themselves are drawn by `DashboardView.homeCard`. See `CustomHomeLayout`.
//
// Interaction ideas from CARROT Weather's layout editor (named presets with a preview,
// add / remove / reorder, changes visible straight away); the look and motion are Route
// Loop's: cards fade and rise, nothing loops, Reduce Motion cross-fades.

// MARK: - Catalog copy

extension HomeCardKind {
    /// The card's name in the editor.
    var editorTitle: LocalizedStringKey {
        switch self {
        case .today: return "Today"
        case .startRun: return "Start a run"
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
        case .weeklyDistance: return "Weekly distance"
        case .runDays: return "Run days"
        case .easyPace: return "Easy pace"
        }
    }

    /// One line on what it shows.
    var editorSummary: LocalizedStringKey {
        switch self {
        case .today: return "Today's session and its Start button"
        case .startRun: return "Free run, plan a route, strength"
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
        case .weeklyDistance: return "A chart of your last 8 weeks"
        case .runDays: return "The days you ran, last 4 weeks"
        case .easyPace: return "Your easy-run pace, week by week"
        }
    }

    /// When a placed card has nothing to show, said in the editor so an empty Home
    /// doesn't look broken.
    var editorWaitsFor: LocalizedStringKey {
        switch self {
        case .today: return "Always shows"
        case .startRun: return "Always shows"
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
        case .weeklyDistance: return "Shows after 3 weeks of runs"
        case .runDays: return "Shows after a run in the last 4 weeks"
        case .easyPace: return "Shows after easy runs in 3 weeks"
        }
    }

    var editorIcon: StrideIconName {
        switch self {
        case .today: return .calendar
        case .startRun: return .run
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
        case .weeklyDistance: return .ruler
        case .runDays: return .history
        case .easyPace: return .timer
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

// MARK: - Coach voice

/// Calm, Warm or Cheeky: how the living header's coach talks (`HomeVoice`). In the Edit
/// Home sheet and in Settings → Home layout; stored on this device.
struct HomeVoicePicker: View {
    @AppStorage(HomeVoiceStore.key) private var voice: HomeVoice = .standard

    var body: some View {
        StrideSegmentedControl(
            selection: $voice,
            options: HomeVoice.allCases,
            title: { Text(Self.title(for: $0)) },
            subtitle: { Text(Self.subtitle(for: $0)) }
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Coach voice")
        .accessibilityIdentifier("customHome.voice")
    }

    static func title(for voice: HomeVoice) -> LocalizedStringKey {
        switch voice {
        case .calm: return "Calm"
        case .warm: return "Warm"
        case .cheeky: return "Cheeky"
        }
    }

    static func subtitle(for voice: HomeVoice) -> LocalizedStringKey {
        switch voice {
        case .calm: return "Just the facts"
        case .warm: return "Encouraging"
        case .cheeky: return "Dry humour"
        }
    }
}

// MARK: - Scenery

/// The land behind the header's runner: Automatic follows where the runner usually runs
/// (`HomeScenery`), the rest pin one. In the Edit Home sheet; stored on this device.
struct HomeSceneryPicker: View {
    @AppStorage(HomeSceneryChoice.key) private var choice: HomeSceneryChoice = .automatic

    var body: some View {
        Picker("Scenery", selection: $choice) {
            ForEach(HomeSceneryChoice.allCases, id: \.self) { option in
                Text(Self.title(for: option)).tag(option)
            }
        }
        .accessibilityIdentifier("customHome.scenery")
    }

    static func title(for choice: HomeSceneryChoice) -> LocalizedStringKey {
        switch choice {
        case .automatic: return "Automatic"
        case .hills: return "Rolling hills"
        case .prairie: return "Prairie"
        case .mountains: return "Mountains"
        case .desert: return "Desert"
        case .coast: return "Coast"
        case .forest: return "Forest"
        }
    }
}

// MARK: - Footer and empty state

/// "Arranged by you · Edit" under the cards, so the runner can see why Home looks the way it does.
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

/// A preset or a saved layout with a little picture of its layout: one bar per card, the
/// first in the brand colour. The chosen one takes the route's outline, like a chip turning on.
struct CustomHomePresetTile: View {
    let cards: [HomeCardKind]
    let title: Text
    let summary: Text
    let identifier: String
    let isSelected: Bool
    let action: () -> Void

    init(preset: CustomHomeLayout.Preset, isSelected: Bool, action: @escaping () -> Void) {
        self.init(
            cards: preset.layout.cards,
            title: Text(preset.title),
            summary: Text(preset.summary),
            identifier: "customHome.preset.\(preset.rawValue)",
            isSelected: isSelected,
            action: action
        )
    }

    init(
        cards: [HomeCardKind],
        title: Text,
        summary: Text,
        identifier: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) {
        self.cards = cards
        self.title = title
        self.summary = summary
        self.identifier = identifier
        self.isSelected = isSelected
        self.action = action
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                VStack(spacing: 3) {
                    ForEach(Array(cards.prefix(5).enumerated()), id: \.offset) { index, _ in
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
                    title
                        .font(.captionStrong)
                        .lineLimit(1)
                    summary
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
        .accessibilityIdentifier(identifier)
    }
}
