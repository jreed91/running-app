import AppIntents
import SwiftData
import SwiftUI

/// "What should I eat before my run?" — the coach's top card, spoken.
///
/// Answers from `SmartCoachCards`, the same selection the dashboard's Coach Tips strip
/// and the Home Screen widget use. Intents open the app's own store, so this one calls it
/// directly rather than reading a published snapshot the way the widget extension must.
// Siri AI Developer Preview: Siri may call this intent as a tool. The macro and
// `ToolIntent` exist only in the iOS 27.3 SDK; `SiriEvaluations` ships in that same SDK,
// so its presence switches the attribute on and older Xcodes compile as before. See
// docs/siri-ai-developer-preview.md.
#if canImport(SiriEvaluations)
@AppIntent(.tool)
#endif
struct CoachTipIntent: AppIntent {
    static let title: LocalizedStringResource = "Coach Tip"
    static let description = IntentDescription(
        "Gives the coach's top tip for the next run, from the plan and recent runs, including what to eat first."
    )
    static let openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        // `AppSettings` is `@MainActor`, and so is this static read of it; `perform()` is
        // not. Hopping is what the other intents do — see `WeeklySummaryIntent` and
        // `RunWorkoutEntity` — and it is cheap: the value comes from UserDefaults.
        let unit = await MainActor.run { AppSettings.syncedUnitPreference() }
        let container = try IntentDataProvider.makeContainer()
        let actor = IntentModelActor(modelContainer: container)
        let card = try await actor.coachTip(unit: unit)

        return .result(dialog: IntentDialog(stringLiteral: Self.dialogText(for: card))) {
            CoachTipIntentView(card: card)
        }
    }

    /// The spoken answer.
    ///
    /// Uses the card's `glance` rather than its `message` for the same reason the widget
    /// does: the dashboard's copy runs to three or four sentences, which is a paragraph
    /// to read aloud, and its wording can carry a clock ("about 30 minutes ago") that
    /// would be wrong by the time Siri got to it. The title is dropped — it is a heading
    /// for a card, and spoken before the advice it just delays the answer.
    static func dialogText(for card: SmartCoachCard?) -> String {
        guard let card else {
            return String(
                localized: "Nothing to flag right now — log a run or build a plan and I'll have more to say.",
                comment: "Siri answer when the coach has no card to offer"
            )
        }
        return card.glance
    }
}

// MARK: - Snippet

struct CoachTipIntentView: View {
    let card: SmartCoachCard?

    var body: some View {
        HStack(alignment: .top, spacing: AppSpacing.lg) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.15))
                    .frame(width: 52, height: 52)
                Image(systemName: symbolName)
                    .font(.dsTitle2)
                    .foregroundStyle(tint)
            }
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(verbatim: overline)
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
                Text(verbatim: title)
                    .font(.dsHeadline)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: CoachTipIntent.dialogText(for: card))
                    .font(.dsSubhead)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding()
    }

    // MARK: Presentation
    //
    // Reuses the widget's SF Symbol and tone mappings rather than a third set: a snippet
    // is closer to a widget card than to the dashboard's `StrideIcon` canvas glyphs, and
    // three mappings of the same eleven kinds is two too many.

    private var overline: String {
        card?.category.label ?? String(localized: "COACH", comment: "Siri snippet overline with no card")
    }

    private var title: String {
        card?.title ?? String(localized: "Nothing to flag", comment: "Siri snippet title with no card")
    }

    private var symbolName: String {
        card.map { WidgetSnapshotBuilder.symbolName(for: $0.kind) } ?? "figure.run"
    }

    private var tint: Color {
        switch card?.tone {
        case .positive: return .success
        case .caution:  return .warning
        case .neutral:  return .brand
        case nil:       return .brand
        }
    }
}
