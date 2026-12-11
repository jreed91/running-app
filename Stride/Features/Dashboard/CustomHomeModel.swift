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
}
