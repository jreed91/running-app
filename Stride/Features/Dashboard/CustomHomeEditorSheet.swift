import SwiftUI

/// Pick a preset or a saved layout (or save this one), then arrange Home on a small
/// picture of it (`CustomHomeCanvas`): hold and drag a tile to move it, tap it to resize,
/// move or remove it, tap a tile under Add a card to add it. Opens at half height so Home shows behind it and the cards
/// move there as the runner edits.
struct CustomHomeEditorSheet: View {
    let model: CustomHomeModel
    /// The cards with something to show now, to mark the ones that would be hidden today.
    let available: [HomeCardKind]
    /// Closes the editor and opens the header debug panel over Home (test builds).
    var onHeaderDebug: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The name field's alert: saving the current layout, or renaming a saved one.
    @State private var naming: Naming?
    @State private var showsNaming = false
    @State private var name = ""
    /// The tile selected on the canvas, for the bar under it.
    @State private var selected: HomeCardKind?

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
                    HomeSceneryPicker()
                } footer: {
                    Text("Automatic draws the land where you last ran outdoors. Worked out on your iPhone.")
                }
                if AppSettings.isTestBuild {
                    Section {
                        Button("Header debug") {
                            onHeaderDebug()
                            dismiss()
                        }
                            .accessibilityIdentifier("customHome.headerDebug")
                    } footer: {
                        Text("TestFlight only: force the sky, weather, scenery, day and runner.")
                    }
                }
                Section {
                    CustomHomeCanvas(model: model, available: available, selected: $selected)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    if let selected, model.layout.ordered.contains(selected) {
                        CustomHomeSelectionBar(
                            model: model,
                            kind: selected,
                            isAsleep: !available.contains(selected),
                            selected: $selected
                        )
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .transition(.opacity)
                    }
                } header: {
                    Text("On your Home")
                } footer: {
                    Text(
                        "The header keeps what always has a place: alerts, today and the Sometimes cards. "
                            + "Tap one of your cards to change its size, move or remove it."
                    )
                }
                if !model.layout.hidden.isEmpty {
                    Section("Add a card") {
                        CustomHomeAddGrid(kinds: model.layout.hidden) { kind in
                            withAnimation(motion) {
                                model.add(kind)
                                // An occasional card goes to the header's Sometimes list.
                                selected = kind.isOccasional ? nil : kind
                            }
                        }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }
                }
            }
            .animation(motion, value: selected)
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
