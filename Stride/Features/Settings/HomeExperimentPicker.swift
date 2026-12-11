import SwiftUI

/// Which Home a test build shows: the classic one, the AI-arranged one or the one the
/// runner arranges (`HomeExperiment`). One control for both experiments, so turning one
/// on turns the other off and a tester always knows which Home they are comparing.
/// TestFlight and Debug builds only; SettingsView draws it in its own card.
struct HomeExperimentPicker: View {
    @Environment(AppSettings.self) private var appSettings
    /// Read here so the control redraws when either switch changes; written through
    /// `HomeExperiment.select`, which keeps the two exclusive.
    @AppStorage(HomeLayoutStore.enabledKey) private var aiHomeEnabled = false
    @AppStorage(CustomHomeStore.enabledKey) private var customHomeEnabled = false

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            StrideSegmentedControl(
                selection: selection,
                options: HomeExperiment.allCases,
                title: { Text(title(for: $0)) },
                subtitle: { Text(subtitle(for: $0)) }
            )
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Home layout")
            .accessibilityIdentifier("settings.homeExperiment")
            Text(footnote)
                .font(.dsCaption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, AppSpacing.xs)
        }
        .padding(AppSpacing.lg)
    }

    private var current: HomeExperiment {
        if customHomeEnabled { return .customizable }
        if aiHomeEnabled { return .aiArranged }
        return .classic
    }

    private var selection: Binding<HomeExperiment> {
        Binding(
            get: { current },
            set: { HomeExperiment.select($0) }
        )
    }

    private func title(for experiment: HomeExperiment) -> LocalizedStringKey {
        switch experiment {
        case .classic: return "Classic"
        case .aiArranged: return "AI"
        case .customizable: return "Yours"
        }
    }

    private func subtitle(for experiment: HomeExperiment) -> LocalizedStringKey {
        switch experiment {
        case .classic: return "As shipped"
        case .aiArranged: return "Arranged daily"
        case .customizable: return "You arrange"
        }
    }

    private var footnote: LocalizedStringKey {
        switch current {
        case .classic:
            return "Try a Home the AI Coach arranges each day, or one you arrange yourself."
        case .aiArranged:
            return appSettings.aiInsightsEnabled
                ? "The AI Coach picks and orders Home's cards each morning and when your training changes."
                : "Turn on the AI Coach above to use the AI-arranged Home. Until then Home stays classic."
        case .customizable:
            return "Use Edit Home at the top of Home, or long-press a card to move or remove it."
        }
    }
}
