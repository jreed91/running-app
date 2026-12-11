import Foundation

// Customizable Home (experiment, TestFlight and Debug builds).
//
// The runner arranges Home's cards: picks which ones show, in what order, from the same
// catalog (`HomeCardKind`), or starts from a preset. Today's session, its Start button
// and the alert slot stay pinned above. A card the runner placed that has nothing to
// show right now (no race, no streak) is skipped, not drawn empty.
//
// Interaction ideas came from how CARROT Weather lets people arrange its sections (named
// preset layouts, previews before applying, add/remove/reorder); the look is Route Loop's.
//
// Pure: the store is `UserDefaults`, the views are in the app.

// MARK: - Which Home

/// Which Home a test build shows: the classic one or the one the runner arranges.
public enum HomeExperiment: String, CaseIterable, Sendable {
    /// The Home everyone on the App Store sees.
    case classic
    /// The runner arranges the cards (`CustomHomeLayout`).
    case customizable

    public static func current(in defaults: UserDefaults = .standard) -> HomeExperiment {
        defaults.bool(forKey: CustomHomeStore.enabledKey) ? .customizable : .classic
    }

    public static func select(_ experiment: HomeExperiment, in defaults: UserDefaults = .standard) {
        defaults.set(experiment == .customizable, forKey: CustomHomeStore.enabledKey)
    }

    /// The AI-arranged Home experiment's switch, cached layout and last attempt, left in
    /// testers' defaults when it was removed (2026-12-11).
    static let retiredAIHomeKeys = ["aiHomeLayoutEnabled", "aiHomeLayout", "aiHomeLayoutAttempt"]

    /// Clears what the removed AI-arranged Home left behind. Cheap; safe to call each launch.
    public static func removeRetiredAIHome(from defaults: UserDefaults = .standard) {
        for key in retiredAIHomeKeys where defaults.object(forKey: key) != nil {
            defaults.removeObject(forKey: key)
        }
    }
}

// MARK: - Layout

/// The cards the runner put on Home, in their order.
public struct CustomHomeLayout: Equatable, Sendable, Codable {

    /// Every card the runner can place.
    public static let catalog: [HomeCardKind] = HomeCardKind.allCases

    /// The cards on Home, top to bottom. Never holds a card twice.
    public private(set) var cards: [HomeCardKind]

    /// The cards drawn half width (`HomeCardKind.canBeSmall`); the rest are full width.
    /// Two small cards next to each other share a row (``rows(for:)``).
    public private(set) var small: Set<HomeCardKind>

    public init(cards: [HomeCardKind], small: Set<HomeCardKind> = []) {
        var seen = Set<HomeCardKind>()
        // The fixed day card is always on Home, first.
        let cards = [.today] + cards.filter { !$0.isFixed && Self.catalog.contains($0) && seen.insert($0).inserted }
        self.cards = cards
        self.small = small.filter { $0.canBeSmall && cards.contains($0) }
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

    /// The cards the runner places, in their order: everything on Home but the fixed day
    /// card and the occasional ones.
    public var ordered: [HomeCardKind] {
        cards.filter { !$0.isOccasional && !$0.isFixed }
    }

    /// The occasional cards on Home (``HomeCardKind/isOccasional``), in catalog order:
    /// Edit Home's "Sometimes" shelf.
    public var occasional: [HomeCardKind] {
        Self.catalog.filter { $0.isOccasional && cards.contains($0) }
    }

    /// What Home shows now, under the alerts: the day card, always; the occasional cards
    /// that are awake; then the runner's order, keeping only the cards that have something
    /// to show.
    public func cardsToShow(available: [HomeCardKind]) -> [HomeCardKind] {
        [.today] + occasional.filter { available.contains($0) } + ordered.filter { available.contains($0) }
    }

    // MARK: Sizes

    public func isSmall(_ kind: HomeCardKind) -> Bool {
        small.contains(kind)
    }

    /// Makes `kind` half width or full width. No change for a card that is always full
    /// width or isn't on Home.
    public mutating func setSmall(_ kind: HomeCardKind, _ isSmall: Bool) {
        guard kind.canBeSmall, cards.contains(kind) else { return }
        if isSmall { small.insert(kind) } else { small.remove(kind) }
    }

    /// The cards Home is showing (`shown`), as rows: two small cards next to each other
    /// share a row; a small card without a small neighbour gets a row of its own, drawn
    /// full width, so there's never a hole.
    public func rows(for shown: [HomeCardKind]) -> [[HomeCardKind]] {
        var rows: [[HomeCardKind]] = []
        var index = 0
        while index < shown.count {
            let card = shown[index]
            if isSmall(card), index + 1 < shown.count, isSmall(shown[index + 1]) {
                rows.append([card, shown[index + 1]])
                index += 2
            } else {
                rows.append([card])
                index += 1
            }
        }
        return rows
    }

    /// A row of the Edit Home canvas: cards drawn as Home draws them today, or a card
    /// with nothing to show today, asleep in its place.
    public enum EditorRow: Hashable, Sendable {
        case cards([HomeCardKind])
        case asleep(HomeCardKind)
    }

    /// The editor's canvas: Home's rows for the placed cards that are awake (`available`),
    /// with each sleeping one as its own row where it sits in the runner's order. The
    /// occasional cards aren't on the canvas; they're on the "Sometimes" shelf. A sleeping
    /// card between two small cards doesn't split them, as on Home, so it comes after
    /// their row.
    public func editorRows(available: [HomeCardKind]) -> [EditorRow] {
        let homeRows = rows(for: ordered.filter { available.contains($0) })
        var result: [EditorRow] = []
        var next = 0
        for card in ordered {
            if !available.contains(card) {
                result.append(.asleep(card))
            } else if next < homeRows.count, homeRows[next].first == card {
                result.append(.cards(homeRows[next]))
                next += 1
            }
        }
        return result
    }

    // MARK: Editing

    /// Adds `kind` at `index` (the end when nil or past it). No change if it is already
    /// on Home or isn't in the catalog.
    public mutating func add(_ kind: HomeCardKind, at index: Int? = nil) {
        guard Self.catalog.contains(kind), !cards.contains(kind) else { return }
        let position = min(max(index ?? cards.count, 0), cards.count)
        cards.insert(kind, at: position)
    }

    /// Takes `kind` off Home. The fixed day card stays.
    public mutating func remove(_ kind: HomeCardKind) {
        guard !kind.isFixed else { return }
        cards.removeAll { $0 == kind }
        small.remove(kind)
    }

    /// Moves `kind` up (negative) or down (positive) by `offset` places among the placed
    /// cards (``ordered``), stopping at the ends. Returns whether it moved. Occasional cards
    /// don't move.
    @discardableResult
    public mutating func move(_ kind: HomeCardKind, by offset: Int) -> Bool {
        let placed = ordered
        guard let from = placed.firstIndex(of: kind) else { return false }
        let to = min(max(from + offset, 0), placed.count - 1)
        guard to != from else { return false }
        return move(kind, before: offset < 0 ? placed[to] : placed.indices.contains(to + 1) ? placed[to + 1] : nil)
    }

    /// Whether `kind` can move by `offset` (a disabled Move up on the top card).
    public func canMove(_ kind: HomeCardKind, by offset: Int) -> Bool {
        guard let from = ordered.firstIndex(of: kind) else { return false }
        let to = from + offset
        return to >= 0 && to < ordered.count && to != from
    }

    /// Moves `kind` past `offset` of the cards Home is *showing* (`shown`, from
    /// ``cardsToShow(available:)``), so Move up on Home always visibly moves it even when
    /// a card between the two has nothing to show today and is skipped.
    @discardableResult
    public mutating func move(_ kind: HomeCardKind, by offset: Int, among shown: [HomeCardKind]) -> Bool {
        let shown = shown.filter { !$0.isOccasional && !$0.isFixed }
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
        let shown = shown.filter { !$0.isOccasional && !$0.isFixed }
        guard offset != 0, let at = shown.firstIndex(of: kind) else { return false }
        return shown.indices.contains(at + offset)
    }

    /// A drag on the editor's canvas: `kind` lands just before `target`, or at the end
    /// when `target` is nil. Returns whether anything moved. Occasional cards don't move.
    @discardableResult
    public mutating func move(_ kind: HomeCardKind, before target: HomeCardKind?) -> Bool {
        guard kind != target, !kind.isOccasional, !kind.isFixed,
              target?.isOccasional != true, target?.isFixed != true,
              let from = cards.firstIndex(of: kind) else { return false }
        var rest = cards
        rest.remove(at: from)
        let position: Int
        if let target {
            guard let at = rest.firstIndex(of: target) else { return false }
            position = at
        } else {
            position = rest.count
        }
        rest.insert(kind, at: position)
        guard rest != cards else { return false }
        cards = rest
        return true
    }

    // MARK: Codable

    // Raw strings, not `HomeCardKind` values: a layout saved by a newer build with a card
    // this build doesn't know still loads, without that card, instead of failing whole.
    // `small` arrived later (2026-12-11): a layout saved before it loads with every card
    // full width.
    //
    // `version` 2 (2026-12-11): Today and Start a run became cards. A layout saved before
    // gets them added at the top, where they used to be pinned, so nobody's Home moves.
    private enum CodingKeys: String, CodingKey { case cards, small, version }

    static let currentVersion = 2

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try container.decode([String].self, forKey: .cards)
        let small = try container.decodeIfPresent([String].self, forKey: .small) ?? []
        let version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        var cards = raw.compactMap(HomeCardKind.init(rawValue:))
        if version < 2 {
            cards.removeAll { $0 == .today || $0 == .startRun }
            cards.insert(contentsOf: [.today, .startRun], at: 0)
        }
        self.init(cards: cards, small: Set(small.compactMap(HomeCardKind.init(rawValue:))))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.currentVersion, forKey: .version)
        try container.encode(cards.map(\.rawValue), forKey: .cards)
        if !small.isEmpty {
            // Catalog order, so equal layouts encode the same.
            try container.encode(Self.catalog.filter(small.contains).map(\.rawValue), forKey: .small)
        }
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
                    .today, .startRun, .yearRecap, .trainingBreak, .raceCountdown, .nextUp, .weekSummary, .coachTip
                ])
            case .raceBuild:
                return CustomHomeLayout(cards: [
                    .today, .startRun, .raceCountdown, .nextUp, .readiness, .weekSummary, .coachTip, .trainingBreak
                ])
            case .numbers:
                return CustomHomeLayout(
                    cards: [
                        .today, .startRun, .weekSummary, .weeklyDistance, .runDays, .easyPace, .month, .streak,
                        .trainingBreak
                    ],
                    small: [.runDays, .easyPace, .month, .streak]
                )
            case .justRun:
                return CustomHomeLayout(cards: [.startRun, .weather, .today, .nextUp, .trainingBreak])
            }
        }
    }
}

// MARK: - Store

/// The runner's layout and the Settings switch, in this device's `UserDefaults`. Device-local
/// because it is an experiment, not something to sync through CloudKit.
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
