import Foundation

/// A layout the runner kept under a name ("Weekday", "Race week"), offered in Edit Home's
/// *Start from* row after the presets. Applying one copies its cards onto Home; editing
/// Home afterwards doesn't change what's saved until the runner updates it.
public struct SavedHomeLayout: Equatable, Sendable, Codable, Identifiable {
    public let id: UUID
    public var name: String
    public var layout: CustomHomeLayout

    public init(id: UUID = UUID(), name: String, layout: CustomHomeLayout) {
        self.id = id
        self.name = name
        self.layout = layout
    }
}

/// The runner's saved layouts, oldest first, with the rules for keeping them: up to
/// `limit`, names trimmed and non-empty, one layout per name (case-insensitive).
public struct SavedHomeLayouts: Equatable, Sendable, Codable {
    public static let limit = 6
    /// Longer names are cut, so a tile's label stays one line.
    public static let nameLimit = 24

    public private(set) var all: [SavedHomeLayout]

    public init(_ all: [SavedHomeLayout] = []) {
        self.all = Array(all.prefix(Self.limit))
    }

    /// The name as it would be kept, nil when nothing is left of it.
    public static func cleaned(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(nameLimit))
    }

    /// The saved layout with this name, ignoring case and surrounding spaces.
    public func named(_ name: String) -> SavedHomeLayout? {
        guard let name = Self.cleaned(name) else { return nil }
        return all.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// Whether `save(_:as:)` would take this name: a valid name that replaces one already
    /// saved, or a new one while there is room.
    public func canSave(as name: String) -> Bool {
        guard Self.cleaned(name) != nil else { return false }
        return named(name) != nil || all.count < Self.limit
    }

    /// Keeps `layout` under `name`, replacing a layout saved under the same name.
    /// Returns the saved entry, or nil for an empty name or when full.
    @discardableResult
    public mutating func save(_ layout: CustomHomeLayout, as name: String) -> SavedHomeLayout? {
        guard let clean = Self.cleaned(name) else { return nil }
        if let existing = named(clean), let index = all.firstIndex(where: { $0.id == existing.id }) {
            all[index].name = clean
            all[index].layout = layout
            return all[index]
        }
        guard all.count < Self.limit else { return nil }
        let saved = SavedHomeLayout(name: clean, layout: layout)
        all.append(saved)
        return saved
    }

    /// Replaces a saved layout's cards with `layout`, keeping its name and place.
    public mutating func update(_ id: UUID, to layout: CustomHomeLayout) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        all[index].layout = layout
    }

    /// Renames a saved layout. Refused (false) for an empty name or one another layout has.
    @discardableResult
    public mutating func rename(_ id: UUID, to name: String) -> Bool {
        guard let clean = Self.cleaned(name), let index = all.firstIndex(where: { $0.id == id }) else { return false }
        if let other = named(clean), other.id != id { return false }
        all[index].name = clean
        return true
    }

    public mutating func delete(_ id: UUID) {
        all.removeAll { $0.id == id }
    }

    /// The saved layout whose cards are on Home now, for the editor's outline.
    public func matching(_ layout: CustomHomeLayout) -> SavedHomeLayout? {
        all.first { $0.layout == layout }
    }
}

/// The saved layouts, in this device's `UserDefaults` beside the layout itself.
public enum SavedHomeLayoutsStore {
    static let key = "customHomeSavedLayouts"

    public static func load(from defaults: UserDefaults = .standard) -> SavedHomeLayouts {
        guard let data = defaults.data(forKey: key),
              let saved = try? JSONDecoder().decode(SavedHomeLayouts.self, from: data) else {
            return SavedHomeLayouts()
        }
        return saved
    }

    public static func save(_ saved: SavedHomeLayouts, in defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(saved) else { return }
        defaults.set(data, forKey: key)
    }
}
