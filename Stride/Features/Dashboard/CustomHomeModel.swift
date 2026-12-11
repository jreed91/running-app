import Foundation
import Observation

/// The customizable Home's layout (experiment): the runner's cards in the runner's order,
/// saved on this device as they change. See `CustomHomeLayout` for the rules.
///
/// One instance lives on Home and is handed to the editor sheet, so every change in the
/// sheet moves the cards on Home behind it while it is open.
@Observable
@MainActor
final class CustomHomeModel {

    private(set) var layout: CustomHomeLayout = CustomHomeStore.load()
    /// Layouts the runner kept under a name, offered after the presets in Edit Home.
    private(set) var saved: SavedHomeLayouts = SavedHomeLayoutsStore.load()
    /// The card added last, so the editor and Home can mark it for a moment.
    private(set) var lastAdded: HomeCardKind?

    /// Applies `change` and saves the result when it changed something.
    func update(_ change: (inout CustomHomeLayout) -> Void) {
        var edited = layout
        change(&edited)
        guard edited != layout else { return }
        let added = edited.cards.first { !layout.cards.contains($0) }
        layout = edited
        lastAdded = added
        CustomHomeStore.save(edited)
    }

    func apply(_ preset: CustomHomeLayout.Preset) {
        update { $0 = preset.layout }
    }

    func apply(_ entry: SavedHomeLayout) {
        update { $0 = entry.layout }
    }

    /// Keeps Home's current cards under `name`; false when the name is empty or all
    /// `SavedHomeLayouts.limit` places are taken by other names.
    @discardableResult
    func saveCurrent(as name: String) -> Bool {
        changeSaved { $0.save(layout, as: name) != nil }
    }

    func updateSaved(_ entry: SavedHomeLayout) {
        changeSaved { $0.update(entry.id, to: layout); return true }
    }

    @discardableResult
    func rename(_ entry: SavedHomeLayout, to name: String) -> Bool {
        changeSaved { $0.rename(entry.id, to: name) }
    }

    func delete(_ entry: SavedHomeLayout) {
        changeSaved { $0.delete(entry.id); return true }
    }

    private func changeSaved(_ change: (inout SavedHomeLayouts) -> Bool) -> Bool {
        var edited = saved
        guard change(&edited) else { return false }
        saved = edited
        SavedHomeLayoutsStore.save(edited)
        return true
    }

    func add(_ kind: HomeCardKind) {
        update { $0.add(kind) }
    }

    func remove(_ kind: HomeCardKind) {
        update { $0.remove(kind) }
    }

    /// Move up / Move down from Home's context menu, among the cards Home is showing.
    func move(_ kind: HomeCardKind, by offset: Int, among shown: [HomeCardKind]) {
        update { $0.move(kind, by: offset, among: shown) }
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        update { $0.move(fromOffsets: source, toOffset: destination) }
    }

    /// Half width or full width.
    func setSmall(_ kind: HomeCardKind, _ isSmall: Bool) {
        update { $0.setSmall(kind, isSmall) }
    }
}
