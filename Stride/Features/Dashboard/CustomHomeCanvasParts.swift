import SwiftUI

// Edit Home's other pieces: the header block's Sometimes list, the Add a card grid and the
// tile sketches. The canvas itself is `CustomHomeCanvas`.

// MARK: - Sometimes

/// The occasional cards on Home (race countdown, training break, year in running), in
/// the canvas's header block in catalog order, with no drag and no size. Each says
/// when it shows and whether it is showing now; its minus takes it off Home. Jacob chose
/// this over sleeping in place (2026-12-11): "Make those not rearrangeable".
struct CustomHomeSometimesShelf: View {
    let model: CustomHomeModel
    let available: [HomeCardKind]

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            if !model.layout.occasional.isEmpty {
                Text("Sometimes")
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
                    .padding(.top, AppSpacing.xxs)
            }
            ForEach(model.layout.occasional, id: \.self) { kind in
                row(kind, awake: available.contains(kind))
            }
        }
        .accessibilityIdentifier("customHome.sometimes")
    }

    private func row(_ kind: HomeCardKind, awake: Bool) -> some View {
        HStack(spacing: AppSpacing.md) {
            StrideIcon(name: kind.editorIcon, size: 16, color: awake ? .brand : .textSecondary, strokeWeight: 2)
                .frame(width: 32, height: 32)
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.xs)
                        .fill(Color.brand.opacity(awake ? 0.12 : 0.04))
                )
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text(kind.editorTitle)
                    .font(.captionStrong)
                Text(awake ? "Showing now" : kind.editorWaitsFor)
                    .font(.dsCaption2)
                    .foregroundStyle(awake ? Color.brand : Color.textSecondary)
            }
            Spacer(minLength: 0)
            Button {
                model.remove(kind)
            } label: {
                Image(systemName: "minus")
                    .font(.dsCaption.weight(.bold))
                    .foregroundStyle(.red)
                    .frame(width: 32, height: 28)
                    .background(Capsule().fill(.surfaceTertiary))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Remove \(Text(kind.editorTitle))"))
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.sm)
        .background {
            RoundedRectangle(cornerRadius: AppRadius.md)
                .fill(.surfaceSecondary)
        }
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.md)
                .strokeBorder(Color.cardStroke, style: StrokeStyle(lineWidth: 1, dash: awake ? [] : [4, 4]))
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("customHome.sometimes.\(kind.rawValue)")
    }
}

// MARK: - Add a card

/// The cards not on Home, as tiles two to a row with a plus badge. A tap adds the card
/// at the end and selects it on the canvas.
struct CustomHomeAddGrid: View {
    let kinds: [HomeCardKind]
    let onAdd: (HomeCardKind) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: AppSpacing.sm),
            count: dynamicTypeSize.isAccessibilitySize ? 1 : 2
        )
        LazyVGrid(columns: columns, spacing: AppSpacing.sm) {
            ForEach(kinds, id: \.self) { kind in
                Button {
                    onAdd(kind)
                } label: {
                    VStack(alignment: .leading, spacing: AppSpacing.xs) {
                        CustomHomeTileSketch(kind: kind)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        Text(kind.editorTitle)
                            .font(.captionStrong)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(kind.editorSummary)
                            .font(.dsCaption2)
                            .foregroundStyle(.textSecondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    .padding(AppSpacing.smPlus)
                    .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
                    .background {
                        RoundedRectangle(cornerRadius: AppRadius.md)
                            .fill(.surfaceSecondary)
                    }
                    .overlay(alignment: .topTrailing) {
                        StrideIcon(name: .plus, size: 12, color: .onFill, strokeWeight: 2.4)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(.route))
                            .padding(AppSpacing.xs)
                    }
                }
                .buttonStyle(BouncyButtonStyle())
                .accessibilityElement(children: .combine)
                .accessibilityHint(Text("Adds it to the bottom of Home"))
                .accessibilityIdentifier("customHome.add.\(kind.rawValue)")
            }
        }
    }
}

// MARK: - Sketches

/// A tiny drawing of what a card shows: its glyph and a hint of its data. Sample shapes,
/// not the runner's numbers.
struct CustomHomeTileSketch: View {
    let kind: HomeCardKind

    var body: some View {
        HStack(alignment: .bottom, spacing: AppSpacing.sm) {
            StrideIcon(name: kind.editorIcon, size: 16, color: .brand, strokeWeight: 2)
            detail
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var detail: some View {
        switch kind {
        case .weeklyDistance, .weekSummary:
            bars([0.4, 0.6, 0.5, 0.8, 0.7, 0.9, 0.6, 1])
        case .runDays:
            dots
        case .easyPace, .lastRun:
            line
        case .raceCountdown:
            figure("24")
        case .streak:
            figure("5")
        case .weather:
            figure("8°")
        case .readiness, .month:
            meter
        case .today, .nextUp, .coachTip:
            lines
        case .startRun:
            Capsule()
                .fill(.route)
                .frame(width: 48, height: 14)
        case .trainingBreak, .yearRecap:
            EmptyView()
        }
    }

    private func bars(_ heights: [CGFloat]) -> some View {
        HStack(alignment: .bottom, spacing: AppSpacing.xxs) {
            ForEach(Array(heights.enumerated()), id: \.offset) { index, height in
                RoundedRectangle(cornerRadius: AppRadius.micro)
                    .fill(
                        index == heights.count - 1
                            ? AnyShapeStyle(.routeBar)
                            : AnyShapeStyle(Color.textSecondary.opacity(0.3))
                    )
                    .frame(width: 5, height: 18 * height)
            }
        }
    }

    private var dots: some View {
        Grid(horizontalSpacing: AppSpacing.xxs, verticalSpacing: AppSpacing.xxs) {
            ForEach(0..<3, id: \.self) { week in
                GridRow {
                    ForEach(0..<7, id: \.self) { day in
                        Circle()
                            .fill((week * 7 + day).isMultiple(of: 3) ? Color.brand : Color.textSecondary.opacity(0.25))
                            .frame(width: 4, height: 4)
                    }
                }
            }
        }
    }

    private var line: some View {
        Path { path in
            path.addLines([
                CGPoint(x: 0, y: 12), CGPoint(x: 12, y: 8), CGPoint(x: 24, y: 10),
                CGPoint(x: 36, y: 4), CGPoint(x: 48, y: 2)
            ])
        }
        .stroke(.route, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        .frame(width: 48, height: 14)
    }

    private func figure(_ value: String) -> some View {
        Text(verbatim: value)
            .font(.dsTitle3)
            .foregroundStyle(.primary)
    }

    private var meter: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Color.textSecondary.opacity(0.25))
            Capsule().fill(.routeBar).frame(width: 30)
        }
        .frame(width: 48, height: 5)
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Capsule().fill(Color.textSecondary.opacity(0.4)).frame(width: 52, height: 4)
            Capsule().fill(Color.textSecondary.opacity(0.25)).frame(width: 36, height: 4)
        }
    }
}
