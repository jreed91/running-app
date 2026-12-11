import SwiftUI

/// Pick a preset or a saved layout (or save this one), drag to reorder, swipe or tap minus
/// to remove, tap plus to add. Opens at half height so Home shows behind it and the cards
/// move there as the runner edits.
struct CustomHomeEditorSheet: View {
    let model: CustomHomeModel
    /// The cards with something to show now, to mark the ones that would be hidden today.
    let available: [HomeCardKind]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The name field's alert: saving the current layout, or renaming a saved one.
    @State private var naming: Naming?
    @State private var showsNaming = false
    @State private var name = ""

    private enum Naming {
        case save
        case rename(SavedHomeLayout)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    presets
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                } header: {
                    Text("Start from")
                } footer: {
                    if !model.saved.all.isEmpty {
                        Text("Hold one of your layouts to update, rename or delete it.")
                    }
                }
                Section {
                    HomeVoicePicker()
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                } header: {
                    Text("Coach voice")
                } footer: {
                    Text("How the line at the top of Home talks. The AI Coach writes it in this voice.")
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
                    if model.layout.cards.contains(.today) {
                        Text("Alerts always stay on top.")
                    } else {
                        Text("Alerts always stay on top. Today's session is only on Plan now.")
                    }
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
        .alert(alertTitle, isPresented: $showsNaming, presenting: naming) { naming in
            TextField("Name", text: $name)
                .textInputAutocapitalization(.words)
            Button("Cancel", role: .cancel) {}
            Button("Save") { commitName(naming) }
                .disabled(!canCommit(naming))
        } message: { naming in
            if case .save = naming {
                Text("Keeps Home's cards in this order, to come back to from Start from.")
            }
        }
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
                ForEach(model.saved.all) { entry in
                    savedTile(entry)
                }
                if model.saved.all.count < SavedHomeLayouts.limit {
                    saveTile
                }
            }
            .padding(.vertical, AppSpacing.xs)
        }
    }

    /// A saved layout: applies on tap; its long press updates, renames or deletes it.
    private func savedTile(_ entry: SavedHomeLayout) -> some View {
        CustomHomePresetTile(
            cards: entry.layout.cards,
            title: Text(verbatim: entry.name),
            summary: Text("Yours · \(entry.layout.cards.count) cards"),
            identifier: "customHome.saved",
            isSelected: model.layout.matchingPreset == nil && model.saved.matching(model.layout)?.id == entry.id
        ) {
            withAnimation(motion) { model.apply(entry) }
        }
        .contextMenu {
            Button("Update to current") { model.updateSaved(entry) }
            Button("Rename") { askForName(.rename(entry), prefill: entry.name) }
            Button("Delete", role: .destructive) {
                withAnimation(motion) { model.delete(entry) }
            }
        }
    }

    /// "Save as…": keeps Home's current cards under a name.
    private var saveTile: some View {
        Button {
            askForName(.save, prefill: "")
        } label: {
            VStack(spacing: AppSpacing.sm) {
                StrideIcon(name: .plus, size: 18, color: .brand, strokeWeight: 2.2)
                Text("Save as…")
                    .font(.captionStrong)
                    .foregroundStyle(.brand)
            }
            .frame(width: 104, height: 112)
            .background {
                RoundedRectangle(cornerRadius: AppRadius.md)
                    .strokeBorder(Color.cardStroke, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
        }
        .buttonStyle(BouncyButtonStyle())
        .accessibilityLabel(Text("Save this layout"))
        .accessibilityIdentifier("customHome.saveLayout")
    }

    private func askForName(_ kind: Naming, prefill: String) {
        name = prefill
        naming = kind
        showsNaming = true
    }

    private var alertTitle: Text {
        if case .rename = naming { return Text("Rename layout") }
        return Text("Save this layout")
    }

    private func canCommit(_ naming: Naming) -> Bool {
        switch naming {
        case .save:
            return model.saved.canSave(as: name)
        case .rename(let entry):
            guard SavedHomeLayouts.cleaned(name) != nil else { return false }
            return model.saved.named(name).map { $0.id == entry.id } ?? true
        }
    }

    private func commitName(_ naming: Naming) {
        switch naming {
        case .save: withAnimation(motion) { _ = model.saveCurrent(as: name) }
        case .rename(let entry): model.rename(entry, to: name)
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
            // Room for the size picker, which sits over the row's end.
            .padding(.trailing, placed && kind.canBeSmall ? 76 : 0)
            Spacer(minLength: 0)
            if !placed {
                StrideIcon(name: .plus, size: 16, color: .brand, strokeWeight: 2.2)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("customHome.row.\(kind.rawValue)")
        .overlay(alignment: .trailing) {
            if placed && kind.canBeSmall {
                CustomHomeSizePicker(isSmall: model.layout.isSmall(kind)) { small in
                    withAnimation(motion) { model.setSmall(kind, small) }
                }
            }
        }
    }
}

// MARK: - Size

/// Wide or small, for a card that can sit two to a row. Two small glyph buttons rather
/// than a segmented control: it sits at the end of a list row in edit mode.
struct CustomHomeSizePicker: View {
    let isSmall: Bool
    let onChange: (Bool) -> Void

    var body: some View {
        HStack(spacing: AppSpacing.xxs) {
            option(small: false, symbol: "rectangle", label: "Full width")
            option(small: true, symbol: "square.split.2x1", label: "Half width")
        }
        .padding(AppSpacing.xxs)
        .background(Capsule().fill(.surfaceTertiary))
    }

    private func option(small: Bool, symbol: String, label: LocalizedStringKey) -> some View {
        let selected = small == isSmall
        return Button {
            onChange(small)
        } label: {
            Image(systemName: symbol)
                .font(.dsCaption.weight(.semibold))
                .foregroundStyle(selected ? Color.onFill : Color.secondary)
                .frame(width: 32, height: 26)
                .background {
                    if selected { Capsule().fill(.route) }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: isSmall)
    }
}
