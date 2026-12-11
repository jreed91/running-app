import Foundation

// MARK: - Scenery

/// The land behind the living header's runner, from where they usually run: prairie in
/// Iowa, mountains in Colorado (Jacob, 2026-12-11). Picked on the phone from the start of
/// the most recent outdoor run, the spot Home already uses for the weather; nothing new
/// leaves the device. The near hill the runner is on is the same everywhere, only the land
/// behind it changes. Rough boxes, not a map: a wrong guess is fixed by the override.
public enum HomeScenery: String, CaseIterable, Sendable {
    /// Rolling hills with bushes. The fallback.
    case hills
    /// Long low swells, a barn and wind turbines.
    case prairie
    /// Snow-capped peaks and pines.
    case mountains
    /// Mesas, dunes and cacti.
    case desert
    /// The sea, dunes and a lighthouse.
    case coast
    /// Pine ridges.
    case forest

    /// The scenery for a run's start; hills without one. First match wins.
    public init(at coordinate: Coordinate?) {
        guard let coordinate else {
            self = .hills
            return
        }
        let lat = coordinate.latitude
        let lon = coordinate.longitude
        let altitude = coordinate.altitude
        if let altitude, altitude >= 1_500 {
            self = .mountains
        } else if (36...50).contains(lat), (-104 ... -87).contains(lon) {
            // The Great Plains and the Corn Belt.
            self = .prairie
        } else if (31...37.5).contains(lat), (-118 ... -103).contains(lon) {
            // The Southwest.
            self = .desert
        } else if let altitude, altitude < 15 || (lon < -117 && altitude < 60) {
            // Near sea level, or the Pacific shore, which rises fast.
            self = .coast
        } else if (42...49).contains(lat), (-125 ... -117).contains(lon) {
            // The Pacific Northwest.
            self = .forest
        } else if let altitude, altitude >= 200, (35...48).contains(lat), (-85 ... -67).contains(lon) {
            // Appalachia and the Northeast's hills.
            self = .forest
        } else {
            self = .hills
        }
    }
}

/// The runner's choice in Edit Home: Automatic follows the run location, the rest pin one.
public enum HomeSceneryChoice: String, CaseIterable, Sendable {
    case automatic
    case hills, prairie, mountains, desert, coast, forest

    public static let key = "homeScenery"

    /// The scenery to draw, given where the runner usually runs.
    public func scenery(at coordinate: Coordinate?) -> HomeScenery {
        HomeScenery(rawValue: rawValue) ?? HomeScenery(at: coordinate)
    }
}
