import SwiftUI

/// Which Home a test build shows: the classic one or the one the runner arranges
/// (`HomeExperiment`), so a tester always knows which Home they are comparing.
/// TestFlight and Debug builds only; SettingsView draws it in its own card.
struct HomeExperimentPicker: View {
    /// Read here so the control redraws when the switch changes; written through
    /// `HomeExperiment.select`.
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
            if customHomeEnabled {
                Text("Coach voice")
                    .font(.dsSubhead.weight(.semibold))
                    .padding(.top, AppSpacing.sm)
                HomeVoicePicker()
            }
        }
        .padding(AppSpacing.lg)
    }

    private var current: HomeExperiment {
        customHomeEnabled ? .customizable : .classic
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
        case .customizable: return "Yours"
        }
    }

    private func subtitle(for experiment: HomeExperiment) -> LocalizedStringKey {
        switch experiment {
        case .classic: return "As shipped"
        case .customizable: return "You arrange"
        }
    }

    private var footnote: LocalizedStringKey {
        switch current {
        case .classic:
            return "Try a Home you arrange yourself: pick a preset, then add, remove and reorder its cards."
        case .customizable:
            return """
                Use Edit Home at the top of Home, or long-press a card to move or remove it. \
                With the AI Coach on, it writes the line at the top in the voice below.
                """
        }
    }
}
