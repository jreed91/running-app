import SwiftUI

// Edit Home's canvas: a small picture of Home. On top, the living header as one locked
// block holding what the runner doesn't arrange: the alerts, the day card (it follows the
// day picked on the header's calendar, so it always shows) and the "Sometimes" cards. Then,
// set apart under "Your cards", the runner's cards as tiles in the rows Home draws them in
// (full width, or two half-width cards to a row). Hold and drag a tile to move it; tap it
// to select it for the bar underneath (size, Preview, Move up, Move down, Remove).
//
// A placed card with nothing to show today is a slim dashed strip in its place ("Hidden
// today"). It still drags, selects and removes, so the order stays the runner's. The
// occasional cards (race countdown, training break, year in running) sit in the header
// block (`CustomHomeSometimesShelf`), can't be moved, and show under the day card when they
// wake. See Route Loop › HomeLayout › "Visual editor".

struct CustomHomeCanvas: View {
    let model: CustomHomeModel
    /// The cards with something to show today; the rest are hidden today.
    let available: [HomeCardKind]
    @Binding var selected: HomeCardKind?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: AppSpacing.sm) {
            headerBlock
            HStack {
                Text("Your cards")
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
                Spacer(minLength: 0)
                Text("Hold to move")
                    .font(.dsCaption2)
                    .foregroundStyle(.textSecondary)
            }
            .padding(.top, AppSpacing.xs)
            .padding(.horizontal, AppSpacing.xxs)
            .accessibilityElement(children: .combine)
            if model.layout.ordered.isEmpty {
                Text("No cards yet. Add one below.")
                    .font(.dsSubhead)
                    .foregroundStyle(.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 72)
            }
            ForEach(rows, id: \.self) { row in
                switch row {
                case .cards(let kinds):
                    HStack(spacing: AppSpacing.sm) {
                        ForEach(kinds, id: \.self) { kind in
                            tile(kind)
                        }
                    }
                case .asleep(let kind):
                    sleepingStrip(kind)
                }
            }
            // Drop here to move a card to the end.
            Color.clear
                .frame(height: AppSpacing.lg)
                .contentShape(Rectangle())
                .dropDestination(for: String.self) { items, _ in
                    drop(items, before: nil)
                }
        }
        .padding(AppSpacing.md)
        .background {
            RoundedRectangle(cornerRadius: AppRadius.xl)
                .fill(.surfaceSecondary)
        }
        .contentShape(Rectangle())
        .onTapGesture { select(nil) }
        .animation(motion, value: model.layout)
        .animation(motion, value: selected)
        .sensoryFeedback(.selection, trigger: model.layout.cards)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("customHome.canvas")
    }

    private var motion: Animation {
        reduceMotion ? AppAnimation.reduced : AppAnimation.gentle
    }

    /// Home's rows, one tile per row at accessibility text sizes.
    private var rows: [CustomHomeLayout.EditorRow] {
        let rows = model.layout.editorRows(available: available)
        guard dynamicTypeSize.isAccessibilitySize else { return rows }
        return rows.flatMap { row -> [CustomHomeLayout.EditorRow] in
            if case .cards(let kinds) = row { return kinds.map { .cards([$0]) } }
            return [row]
        }
    }

    // MARK: Header block

    /// The living header and everything fixed inside it, locked.
    private var headerBlock: some View {
        VStack(spacing: AppSpacing.sm) {
            HStack(spacing: AppSpacing.sm) {
                StrideIcon(name: .cloud, size: 14, color: .textSecondary, strokeWeight: 2)
                Text("Living header")
                    .font(.captionStrong)
                    .foregroundStyle(.textSecondary)
                Spacer(minLength: 0)
                Image(systemName: "lock.fill")
                    .font(.dsCaption2)
                    .foregroundStyle(.textSecondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Living header with the week, always at the top. Fixed:"))
            alertsPill
            dayTile
            CustomHomeSometimesShelf(model: model, available: available)
        }
        .padding(AppSpacing.sm)
        .background {
            RoundedRectangle(cornerRadius: AppRadius.lg)
                .fill(LinearGradient.route.opacity(0.18))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("customHome.headerBlock")
    }

    /// Today: the session for the day picked on the header's calendar. Always on Home.
    private var dayTile: some View {
        HStack(spacing: AppSpacing.sm) {
            CustomHomeTileSketch(kind: .today)
            Text(HomeCardKind.today.editorTitle)
                .font(.captionStrong)
            Spacer(minLength: 0)
            Text("Follows the calendar")
                .font(.dsCaption2)
                .foregroundStyle(.textSecondary)
            Image(systemName: "lock.fill")
                .font(.dsCaption2)
                .foregroundStyle(.textSecondary)
        }
        .padding(.horizontal, AppSpacing.md)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background {
            RoundedRectangle(cornerRadius: AppRadius.md)
                .fill(.surfaceTertiary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Today, the day picked on the calendar. Always shows."))
        .accessibilityIdentifier("customHome.dayTile")
    }

    private var alertsPill: some View {
        HStack(spacing: AppSpacing.xs) {
            StrideIcon(name: .warning, size: 12, color: .textSecondary, strokeWeight: 2)
            Text("Alerts when there are any")
                .font(.dsCaption2)
                .foregroundStyle(.textSecondary)
        }
        .padding(.horizontal, AppSpacing.md)
        .frame(maxWidth: .infinity, minHeight: 24)
        .background {
            Capsule()
                .strokeBorder(Color.cardStroke, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Alerts, when there are any"))
    }

    // MARK: Tiles

    private func tile(_ kind: HomeCardKind) -> some View {
        let isSelected = selected == kind
        return VStack(alignment: .leading, spacing: AppSpacing.xs) {
            CustomHomeTileSketch(kind: kind)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            Text(kind.editorTitle)
                .font(.captionStrong)
                .lineLimit(1)
        }
        .padding(AppSpacing.smPlus)
        .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: AppRadius.md)
                .fill(.surfaceTertiary)
        }
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.md)
                .strokeBorder(Color.brand, lineWidth: isSelected ? 2 : 0)
        }
        .contentShape(RoundedRectangle(cornerRadius: AppRadius.md))
        .onTapGesture { select(isSelected ? nil : kind) }
        .modifier(CanvasDragDrop(kind: kind, drop: drop))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(kind, asleep: false))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .modifier(CanvasActions(kind: kind, model: model, available: available))
        .accessibilityIdentifier("customHome.tile.\(kind.rawValue)")
    }

    private func sleepingStrip(_ kind: HomeCardKind) -> some View {
        let isSelected = selected == kind
        return HStack(spacing: AppSpacing.sm) {
            StrideIcon(name: kind.editorIcon, size: 14, color: .textSecondary, strokeWeight: 2)
                .opacity(0.45)
            Text(kind.editorTitle)
                .font(.captionStrong)
                .foregroundStyle(.textSecondary)
                .lineLimit(1)
            Spacer(minLength: AppSpacing.xs)
            Text("Hidden today")
                .font(.dsCaption2)
                .foregroundStyle(.textSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, AppSpacing.md)
        .frame(maxWidth: .infinity, minHeight: 32)
        .background {
            RoundedRectangle(cornerRadius: AppRadius.sm)
                .fill(.surfaceSecondary)
        }
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.sm)
                .strokeBorder(
                    isSelected ? Color.brand : Color.cardStroke,
                    style: StrokeStyle(lineWidth: isSelected ? 2 : 1, dash: isSelected ? [] : [4, 4])
                )
        }
        .contentShape(RoundedRectangle(cornerRadius: AppRadius.sm))
        .onTapGesture { select(isSelected ? nil : kind) }
        .modifier(CanvasDragDrop(kind: kind, drop: drop))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(kind, asleep: true))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .modifier(CanvasActions(kind: kind, model: model, available: available))
        .accessibilityIdentifier("customHome.sleeping.\(kind.rawValue)")
    }

    private func select(_ kind: HomeCardKind?) {
        selected = kind
    }

    private func drop(_ items: [String], before target: HomeCardKind?) -> Bool {
        guard let raw = items.first, let kind = HomeCardKind(rawValue: raw) else { return false }
        var moved = false
        withAnimation(motion) {
            model.update { moved = $0.move(kind, before: target) }
        }
        return moved
    }

    /// "Weekly distance, card 4 of 9, half width", or "Up next, hidden today, shows when
    /// a session is coming up, card 3 of 9".
    private func accessibilityLabel(_ kind: HomeCardKind, asleep: Bool) -> Text {
        let cards = model.layout.ordered
        let position = (cards.firstIndex(of: kind) ?? 0) + 1
        let title = Text(kind.editorTitle)
        if asleep {
            return Text("\(title), hidden today, \(Text(kind.editorWaitsFor)), card \(position) of \(cards.count)")
        }
        if model.layout.isSmall(kind) {
            return Text("\(title), card \(position) of \(cards.count), half width")
        }
        return Text("\(title), card \(position) of \(cards.count)")
    }
}

// MARK: - Drag and drop

/// Hold a tile to lift it (the system's lift), drag it, and drop it on another tile to
/// land in front of it.
private struct CanvasDragDrop: ViewModifier {
    let kind: HomeCardKind
    let drop: ([String], HomeCardKind?) -> Bool

    func body(content: Content) -> some View {
        content
            .draggable(kind.rawValue) {
                StrideIcon(name: kind.editorIcon, size: 20, color: .brand, strokeWeight: 2)
                    .padding(AppSpacing.md)
                    .background(RoundedRectangle(cornerRadius: AppRadius.md).fill(.surfaceTertiary))
            }
            .dropDestination(for: String.self) { items, _ in
                drop(items, kind)
            }
    }
}

/// VoiceOver's actions on a tile: Move up, Move down, its size and Remove.
private struct CanvasActions: ViewModifier {
    let kind: HomeCardKind
    let model: CustomHomeModel
    let available: [HomeCardKind]

    func body(content: Content) -> some View {
        content
            .accessibilityAction(named: Text("Move up")) {
                model.update { $0.move(kind, by: -1) }
            }
            .accessibilityAction(named: Text("Move down")) {
                model.update { $0.move(kind, by: 1) }
            }
            .accessibilityAction(
                named: model.layout.isSmall(kind) ? Text("Make full width") : Text("Make half width")
            ) {
                guard kind.canBeSmall else { return }
                model.setSmall(kind, !model.layout.isSmall(kind))
            }
            .accessibilityAction(named: Text("Remove")) {
                model.remove(kind)
            }
    }
}

// MARK: - Selection bar

/// Under the canvas when a tile is selected: its size, Move up, Move down and Remove.
struct CustomHomeSelectionBar: View {
    let model: CustomHomeModel
    let kind: HomeCardKind
    let isAsleep: Bool
    @Binding var selected: HomeCardKind?

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            HStack(spacing: AppSpacing.xs) {
                Text(kind.editorTitle)
                    .font(.bodyStrong)
                if isAsleep {
                    Text(kind.editorWaitsFor)
                        .font(.dsCaption)
                        .foregroundStyle(.textSecondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: AppSpacing.sm) {
                if kind.canBeSmall {
                    CustomHomeSizePicker(isSmall: model.layout.isSmall(kind)) { small in
                        model.setSmall(kind, small)
                    }
                }
                Spacer(minLength: 0)
                barButton("chevron.up", label: "Move up", enabled: model.layout.canMove(kind, by: -1)) {
                    model.update { $0.move(kind, by: -1) }
                }
                barButton("chevron.down", label: "Move down", enabled: model.layout.canMove(kind, by: 1)) {
                    model.update { $0.move(kind, by: 1) }
                }
                barButton("minus", label: "Remove", enabled: true, tint: .red) {
                    selected = nil
                    model.remove(kind)
                }
            }
        }
        .padding(AppSpacing.md)
        .strideCard(cornerRadius: AppRadius.lg)
        .accessibilityIdentifier("customHome.selectionBar")
    }

    private func barButton(
        _ symbol: String,
        label: LocalizedStringKey,
        enabled: Bool,
        tint: Color = .brand,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.dsCaption.weight(.bold))
                .foregroundStyle(enabled ? tint : Color.secondary)
                .frame(width: 36, height: 32)
                .background(Capsule().fill(.surfaceTertiary))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(Text(label))
    }
}
