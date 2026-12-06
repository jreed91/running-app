import Foundation

extension Data {
    /// Decodes this data as a JSON-encoded value of the given type.
    /// Returns `nil` on failure; callers supply their own fallback.
    public func decode<T: Decodable>(_ type: T.Type) -> T? {
        try? JSONDecoder().decode(type, from: self)
    }

    /// JSON-encodes a value into `Data`. Returns `nil` on failure.
    public static func encoded<T: Encodable>(_ value: T) -> Data? {
        try? JSONEncoder().encode(value)
    }

    /// JSON-encodes a value into `Data`, falling back to `current` (the data already
    /// stored) when encoding fails. `JSONEncoder` rejects non-conforming floats
    /// (`NaN`/`±inf`) by default, so a single bad coordinate or split would otherwise
    /// make the setter assign `nil` and silently **wipe** previously stored data.
    /// Preserving `current` keeps the last good blob intact on a transient failure.
    public static func encoded<T: Encodable>(_ value: T, keeping current: Data?) -> Data? {
        (try? JSONEncoder().encode(value)) ?? current
    }

    /// Whether `data` holds a JSON array with anything in it, judged by its length
    /// alone, without decoding it.
    ///
    /// `JSONEncoder` writes an empty array as `[]`, two bytes, and any element makes it
    /// longer. A run's route or distance series is thousands of points, and asking "is
    /// there one?" by decoding the whole blob cost as much as drawing it, on the main
    /// thread, on every open of a run.
    public static func holdsJSONArrayElements(_ data: Data?) -> Bool {
        (data?.count ?? 0) > 2
    }
}
