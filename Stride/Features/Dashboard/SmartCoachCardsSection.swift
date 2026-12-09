import SwiftUI

// MARK: - SmartCoachCardsSection

/// The dashboard's coaching strip: one primary card and up to two supporting ones.
///
/// The hierarchy is the point. Three equally-sized cards made the ranking invisible —
/// nothing told the runner which of them actually mattered, so the scoring in
/// ``SmartCoachCards`` was doing work nobody could see. The top card is now drawn larger,
/// tinted, and carries its derivation line; the rest sit compact underneath.
///
/// Renders whatever the service produced and decides nothing itself: which rules fire, in
/// what order, and in what words all live where they are testable.
struct SmartCoachCardsSection: View {
    let cards: [SmartCoachCard]
    /// A tip the AI Coach wrote about something none of the rules cover (see
    /// `HomeCoachTip`). Drawn as the primary, in place of `cards`.
    var ownTip: (title: String, message: String)? = nil

    private var primary: SmartCoachCard? { cards.first }
    private var supporting: ArraySlice<SmartCoachCard> { cards.dropFirst() }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
            // A plain eyebrow like every other section's. The bolt it carried also marked
            // Plan a Route a few cards down, so one glyph meant two things.
            Text("Coach Tips")
                .strideEyebrow()
                .foregroundStyle(.textSecondary)
                .padding(.horizontal, AppSpacing.xs)

            if let ownTip {
                PrimaryCoachCardView(
                    label: String(localized: "COACH", comment: "Overline of a coach tip the AI Coach wrote itself"),
                    title: ownTip.title,
                    message: ownTip.message,
                    derivation: nil,
                    icon: .sparkles,
                    tint: .brand
                )
            } else if let primary {
                PrimaryCoachCardView(card: primary)
            }
            ForEach(ownTip == nil ? supporting : []) { card in
                SupportingCoachCardView(card: card)
            }
        }
    }
}

// MARK: - Primary

private struct PrimaryCoachCardView: View {
    let label: String
    let title: String
    let message: String
    let derivation: String?
    let icon: StrideIconName
    let tint: Color
    @State private var showsWorking = false

    init(label: String, title: String, message: String, derivation: String?, icon: StrideIconName, tint: Color) {
        self.label = label
        self.title = title
        self.message = message
        self.derivation = derivation
        self.icon = icon
        self.tint = tint
    }

    init(card: SmartCoachCard) {
        self.init(
            label: card.categoryLabel,
            title: card.title,
            message: card.message,
            derivation: card.derivation,
            icon: card.icon,
            tint: card.tint
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
            HStack(alignment: .top, spacing: AppSpacing.mdPlus) {
                CoachCardIcon(icon: icon, tint: tint, size: 44, glyph: 20)
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text(verbatim: label)
                        .strideEyebrow()
                        .foregroundStyle(.textSecondary)
                    Text(title)
                        .font(.dsHeadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            Text(message)
                .font(.dsSubhead)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            // The working is a tap away rather than a standing line: "0.27 fl oz/kg/h ·
            // 186 lb (85 kg)" under every tip read as debug output.
            if let derivation {
                Button {
                    withAnimation(AppAnimation.quick) { showsWorking.toggle() }
                } label: {
                    Text(showsWorking ? "Hide the working" : "How this was worked out")
                        .font(.dsCaption2.weight(.semibold))
                        .foregroundStyle(.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
                if showsWorking {
                    derivationLine(derivation)
                }
            }
        }
        .padding(AppSpacing.lg)
        // A plain card like the rest of Home; the tone shows in the icon tile.
        .strideCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityDescription)
    }

    /// The working behind the card's numbers.
    ///
    /// Shown only on the primary. A computed figure with no visible basis reads as a
    /// guess, and this is the card the runner is actually being asked to act on — the
    /// supporting two are context, and three derivation lines would bury all of them.
    private func derivationLine(_ derivation: String) -> some View {
        Text(verbatim: derivation)
            .font(.dsCaption2)
            .foregroundStyle(.textSecondary)
            .monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, AppSpacing.xxs)
    }

    /// The derivation is read last and only after the advice: it is the reason to trust
    /// the number, not part of the instruction.
    private var accessibilityDescription: String {
        [title, message, derivation]
            .compactMap { $0 }
            .joined(separator: ". ")
    }
}

// MARK: - Supporting

private struct SupportingCoachCardView: View {
    let card: SmartCoachCard

    var body: some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            CoachCardIcon(icon: card.icon, tint: card.tint, size: 32, glyph: 15)
            VStack(alignment: .leading, spacing: 3) {
                Text(card.title)
                    .font(.bodyStrong)
                    .fixedSize(horizontal: false, vertical: true)
                Text(card.message)
                    .font(.dsCaption)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(AppSpacing.md)
        .strideCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(card.title). \(card.message)")
    }
}

// MARK: - Icon

private struct CoachCardIcon: View {
    let icon: StrideIconName
    let tint: Color
    let size: CGFloat
    let glyph: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(tint.opacity(0.15))
                .frame(width: size, height: size)
            StrideIcon(name: icon, size: glyph, color: tint, strokeWeight: 2.2)
        }
    }
}

// MARK: - Card presentation
//
// Kept out of the model: `SmartCoachCard` is Foundation-only so the selection stays
// unit-testable without SwiftUI, the same split `WidgetSnapshot` makes with its `Tint`.

private extension SmartCoachCard {

    /// The overline text. Defined on `Category` in the model rather than here, because
    /// the widget snapshot ships the same string — see `WidgetSnapshot.CoachTip`.
    var categoryLabel: String { category.label }

    var icon: StrideIconName {
        switch kind {
        case .raceDay, .raceWeek:  return .trophy
        case .refuel:              return .heart
        case .longRunFuel:         return .flame
        case .sessionFuel:         return .flame
        case .heat:                return .droplet
        case .restDay:             return .moon
        case .fade:                return .chart
        case .polarization:        return .tortoise
        case .cadence:             return .timer
        case .load:                return .mountain
        case .readiness:           return .moon
        case .comeback:            return .run
        case .prep:                return .check
        case .planStartsSoon:      return .calendar
        case .planFinished:        return .flag
        case .noPlan:              return .plus
        }
    }

    /// Tone drives the colour rather than kind, so a caution reads as one wherever it
    /// came from and the palette stays the app's own.
    var tint: Color {
        switch tone {
        case .positive: return .success
        case .neutral:  return .brand
        case .caution:  return .warning
        }
    }
}

#Preview {
    ScrollView {
        SmartCoachCardsSection(cards: [
            SmartCoachCard(
                kind: .longRunFuel,
                title: "Practise your fuelling",
                message: """
                Tomorrow's Long Run goes past the point where you have to eat on the move. \
                Start it topped up, then take 65 g an hour from about forty-five minutes \
                in, with 450 ml an hour of fluid.
                """,
                glance: "65 g an hour from forty-five minutes in, with 450 ml an hour of fluid.",
                tone: .neutral,
                score: 0.6,
                derivation: "0.9 g/kg/h · 72 kg · ~1.9 h · 123 g total"
            ),
            SmartCoachCard(
                kind: .load,
                title: "Big week — hold it there",
                message: "You've covered 52.0 km in the last seven days, 26% up on the seven before.",
                glance: "Volume is up sharply. Hold it here for a week before adding more.",
                tone: .caution,
                score: 0.42
            ),
            SmartCoachCard(
                kind: .polarization,
                title: "Let the easy days be easy",
                message: "Your easy runs are averaging 5:12 min/km — only 4% slower than your hard ones.",
                glance: "Hold the easy days 30–45 seconds per km further back.",
                tone: .neutral,
                score: 0.31
            ),
        ])
        .padding()
    }
}
