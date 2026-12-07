import Foundation

// MARK: - WatchContextRelay

/// The phone's ``WatchContext`` as it is kept in iCloud, so the Watch can pick up a plan
/// change without the phone nearby (Watch plan relay).
///
/// The reverse of ``WatchRunRelay``. WatchConnectivity's application context only moves
/// over the pairing link (Bluetooth, or the same Wi-Fi network), so a plan the runner
/// changed on the phone at work never reached a Watch at home until the two met again. So
/// the phone also writes the same context to one record in its private CloudKit database,
/// and the Watch reads it on its own Wi-Fi or cellular when it comes to the front and from
/// background refresh.
///
/// The two routes carry the same value, and the Watch keeps whichever is newer by
/// ``WidgetSnapshot/generatedAt``, which the phone stamps on every publish (``newer(_:_:)``).
/// Both stamps come from the phone's clock, so the comparison never mixes two devices'.
///
/// Compiled into the app and `StrideWatch`, Foundation only, tested in `StrideCoreTests`.
public enum WatchContextRelay {

    // MARK: CloudKit names

    /// The record type, in `cloudkit/Stride.ckdb`. Written by hand, not by SwiftData, so no
    /// `CD_` prefix.
    public static let recordType = "WatchPlan"
    /// A custom zone in the private database, created by the phone with its first write.
    public static let zoneName = "WatchPlan"
    /// The one record there is: each publish replaces it.
    public static let recordName = "current"
    /// The encoded context, as bytes: a few kilobytes even with ten custom workouts.
    public static let payloadField = "payload"
    /// When the phone built the context, so the record reads sensibly in CloudKit Console.
    public static let publishedAtField = "publishedAt"

    // MARK: Encoding

    /// The context as a binary property list of its application-context dictionary, so
    /// the iCloud copy decodes through exactly the code the WatchConnectivity copy does.
    public static func encode(_ context: WatchContext) throws -> Data {
        try PropertyListSerialization.data(
            fromPropertyList: context.applicationContext(),
            format: .binary,
            options: 0
        )
    }

    /// The context in `data`, or `nil` when it is unreadable.
    public static func decode(_ data: Data) -> WatchContext? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let dictionary = plist as? [String: Any] else { return nil }
        return WatchContext(applicationContext: dictionary)
    }

    // MARK: Choosing between the two routes

    /// `candidate` when it was published after `current` (or there is no `current`),
    /// otherwise `current`. A tie keeps `current`: it is the same publish arriving twice.
    public static func newer(_ current: WatchContext?, _ candidate: WatchContext?) -> WatchContext? {
        guard let candidate else { return current }
        guard let current else { return candidate }
        return candidate.snapshot.generatedAt > current.snapshot.generatedAt ? candidate : current
    }

    /// Whether `lhs` and `rhs` would show the same thing on the Watch: everything but the
    /// publish time. The phone writes to iCloud only when this is false, because it
    /// publishes on every widget refresh and most of those change nothing.
    public static func isEquivalent(_ lhs: WatchContext, _ rhs: WatchContext) -> Bool {
        var normalized = rhs
        normalized.snapshot.generatedAt = lhs.snapshot.generatedAt
        return lhs == normalized
    }
}
