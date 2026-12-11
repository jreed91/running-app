import Foundation

// Customizable Home (experiment, TestFlight and Debug builds).
//
// The runner arranges Home's cards: picks which ones show, in what order, from the same
// catalog the AI-arranged Home places (`HomeCardKind`), or starts from a preset. Today's
// session, its Start button and the alert slot stay pinned above, as on the AI Home. A
// card the runner placed that has nothing to show right now (no race, no streak) is
// skipped, not drawn empty.
//
// Interaction ideas came from how CARROT Weather lets people arrange its sections (named
// preset layouts, previews before applying, add/remove/reorder); the look is Route Loop's.
//
// Pure: the store is `UserDefaults`, the views are in the app.

// MARK: - Which Home

/// Which Home a test build shows. The two experiments are exclusive: choosing one turns
/// the other off, so a tester always knows which Home they are looking at.
public enum HomeExperiment: String, CaseIterable, Sendable {
    /// The Home everyone on the App Store sees.
    case classic
    /// A model arranges the cards each day (`HomeLayout`). Needs the AI Coach on.
    case aiArranged
    /// The runner arranges the cards (`CustomHomeLayout`).
    case customizable

    /// The experiment switched on in `defaults`. Custom wins if an older build left both on.
    public static func current(in defaults: UserDefaults = .standard) -> HomeExperiment {
        if defaults.bool(forKey: CustomHomeStore.enabledKey) { return .customizable }
        if defaults.bool(forKey: HomeLayoutStore.enabledKey) { return .aiArranged }
        return .classic
    }

    /// Switches to `experiment`, turning the other off.
    public static func select(_ experiment: HomeExperiment, in defaults: UserDefaults = .standard) {
        defaults.set(experiment == .aiArranged, forKey: HomeLayoutStore.enabledKey)
        defaults.set(experiment == .customizable, forKey: CustomHomeStore.enabledKey)
    }
}

// MARK: - Layout

/// The cards the runner put on Home, in their order.
public struct CustomHomeLayout: Equatable, Sendable, Codable {

    /// Every card the runner can place. The note is the AI Home's own (a model writes it),
    /// so it isn't offered here.
    public static let catalog: [HomeCardKind] = HomeCardKind.allCases.filter { $0 != .note }

    /// The cards on Home, top to bottom. Never holds the note or a card twice.
    public private(set) var cards: [HomeCardKind]

    public init(cards: [HomeCardKind]) {
        var seen = Set<HomeCardKind>()
        self.cards = cards.filter { Self.catalog.contains($0) && seen.insert($0).inserted }
    }

    /// What a first switch-on shows: the classic Home's cards in the classic order, so
    /// the experiment starts from something familiar and changes only what the runner moves.
    public static let starter = Preset.everyday.layout

    /// The catalog cards that aren't on Home, in catalog order: the "Add a card" list.
    public var hidden: [HomeCardKind] {
        Self.catalog.filter { !cards.contains($0) }
    }

    /// The preset this layout is exactly, if any; the editor marks it as chosen.
    public var matchingPreset: Preset? {
        Preset.allCases.first { $0.layout == self }
    }

    /// The runner's order, keeping only the cards that have something to show now.
    public func cardsToShow(available: [HomeCardKind]) -> [HomeCardKind] {
        cards.filter { available.contains($0) }
    }

    // MARK: Editing

    /// Adds `kind` at `index` (the end when nil or past it). No change if it is already
    /// on Home or isn't in the catalog.
    public mutating func add(_ kind: HomeCardKind, at index: Int? = nil) {
        guard Self.catalog.contains(kind), !cards.contains(kind) else { return }
        let position = min(max(index ?? cards.count, 0), cards.count)
        cards.insert(kind, at: position)
    }

    /// Takes `kind` off Home.
    public mutating func remove(_ kind: HomeCardKind) {
        cards.removeAll { $0 == kind }
    }

    /// Moves `kind` up (negative) or down (positive) by `offset` places, stopping at the
    /// ends. Returns whether it moved: the context menu's Move up / Move down.
    @discardableResult
    public mutating func move(_ kind: HomeCardKind, by offset: Int) -> Bool {
        guard let from = cards.firstIndex(of: kind) else { return false }
        let to = min(max(from + offset, 0), cards.count - 1)
        guard to != from else { return false }
        cards.remove(at: from)
        cards.insert(kind, at: to)
        return true
    }

    /// Whether `kind` can move by `offset` (a disabled Move up on the top card).
    public func canMove(_ kind: HomeCardKind, by offset: Int) -> Bool {
        guard let from = cards.firstIndex(of: kind) else { return false }
        let to = from + offset
        return to >= 0 && to < cards.count && to != from
    }

    /// Moves `kind` past `offset` of the cards Home is *showing* (`shown`, from
    /// ``cardsToShow(available:)``), so Move up on Home always visibly moves it even when
    /// a card between the two has nothing to show today and is skipped.
    @discardableResult
    public mutating func move(_ kind: HomeCardKind, by offset: Int, among shown: [HomeCardKind]) -> Bool {
        guard offset != 0, let at = shown.firstIndex(of: kind) else { return false }
        let target = at + offset
        guard shown.indices.contains(target), cards.contains(kind), cards.contains(shown[target]) else { return false }
        let neighbor = shown[target]
        cards.removeAll { $0 == kind }
        guard let position = cards.firstIndex(of: neighbor) else { return false }
        cards.insert(kind, at: offset < 0 ? position : position + 1)
        return true
    }

    /// Whether ``move(_:by:among:)`` would move `kind`.
    public func canMove(_ kind: HomeCardKind, by offset: Int, among shown: [HomeCardKind]) -> Bool {
        guard offset != 0, let at = shown.firstIndex(of: kind) else { return false }
        return shown.indices.contains(at + offset)
    }

    /// A list's drag reorder: the rows at `source` land before the row that was at
    /// `destination`, as SwiftUI's `onMove` reports it. Foundation has no `Array.move`.
    public mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.sorted().filter { $0 < cards.count }.map { cards[$0] }
        guard !moving.isEmpty else { return }
        let before = source.filter { $0 < destination }.count
        var rest = cards
        for index in source.sorted(by: >) where index < rest.count {
            rest.remove(at: index)
        }
        let at = min(max(destination - before, 0), rest.count)
        rest.insert(contentsOf: moving, at: at)
        cards = rest
    }

    // MARK: Codable

    // Raw strings, not `HomeCardKind` values: a layout saved by a newer build with a card
    // this build doesn't know still loads, without that card, instead of failing whole.
    private enum CodingKeys: String, CodingKey { case cards }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try container.decode([String].self, forKey: .cards)
        self.init(cards: raw.compactMap(HomeCardKind.init(rawValue:)))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(cards.map(\.rawValue), forKey: .cards)
    }
}

// MARK: - Presets

extension CustomHomeLayout {
    /// Ready-made arrangements, the starting points the editor offers along its top.
    public enum Preset: String, CaseIterable, Sendable {
        /// The classic Home's cards in the classic order.
        case everyday
        /// Training for a race: the countdown, what's next, how the body is coping.
        case raceBuild
        /// For the runner who wants the numbers.
        case numbers
        /// As little as possible between the runner and the door.
        case justRun

        public var layout: CustomHomeLayout {
            switch self {
            case .everyday:
                return CustomHomeLayout(cards: [
                    .yearRecap, .trainingBreak, .raceCountdown, .nextUp, .weekSummary, .coachTip
                ])
            case .raceBuild:
                return CustomHomeLayout(cards: [
                    .raceCountdown, .nextUp, .readiness, .weekSummary, .coachTip, .trainingBreak
                ])
            case .numbers:
                return CustomHomeLayout(cards: [
                    .weekSummary, .month, .streak, .lastRun, .readiness, .trainingBreak
                ])
            case .justRun:
                return CustomHomeLayout(cards: [.weather, .nextUp, .trainingBreak])
            }
        }
    }
}

// MARK: - Store

/// The runner's layout and the Settings switch, in this device's `UserDefaults`. Device-local
/// like the AI Home's cache: an experiment, not something to sync through CloudKit.
public enum CustomHomeStore {
    /// The Settings switch (TestFlight and Debug builds only). Read through `HomeExperiment`.
    public static let enabledKey = "customHomeLayoutEnabled"
    static let layoutKey = "customHomeLayout"

    /// The saved layout, or the starter one before the runner has changed anything.
    public static func load(from defaults: UserDefaults = .standard) -> CustomHomeLayout {
        guard let data = defaults.data(forKey: layoutKey),
              let layout = try? JSONDecoder().decode(CustomHomeLayout.self, from: data) else {
            return .starter
        }
        return layout
    }

    public static func save(_ layout: CustomHomeLayout, in defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(layout) else { return }
        defaults.set(data, forKey: layoutKey)
    }

    public static func clear(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: layoutKey)
    }
}
