import Foundation
import SwiftData
import StrideCore

// MARK: - SavedRoute

/// A user-saved running route produced by Route Genius.
///
/// Route coordinates and turn-by-turn steps are stored as JSON blobs on the row
/// store. They are not marked `@Attribute(.externalStorage)`, and that is fine for
/// sync: Core Data generates a companion `CD_<field>_ckAsset` field for every
/// variable-length attribute and, per Apple, "if a field's value grows too large to
/// store within the record size limit of 1MB, Core Data automatically converts the
/// value to an external asset", transitioning between the two transparently. A long
/// route syncs as an asset rather than failing.
///
/// This comment used to claim the opposite — that a long route would "silently stop
/// syncing" without external storage — and deferred the change behind a CloudKit
/// migration it does not need (F3). `.externalStorage` remains a reasonable *local*
/// optimisation, keeping large blobs out of the SQLite row; it is simply not a
/// sync-correctness fix. `RunWorkout`'s five blob fields are in the same position.
@Model
public final class SavedRoute {
    #Index<SavedRoute>([\.id], [\.createdAt])

    // MARK: Scalar fields

    public var id: UUID = UUID()
    public var name: String = ""
    public var createdAt: Date = Date()
    /// Raw-backed storage for `routeType` to keep CloudKit fields primitive.
    public var routeTypeRaw: String = RouteType.loop.rawValue
    /// Absorbs the old CloudKit `routeType` field so migration can recover it.
    @Attribute(originalName: "routeType")
    public var routeTypeLegacy: String? = nil
    /// Distance the user originally requested, in metres.
    public var requestedDistanceMeters: Double = 0
    /// Actual route distance returned by the routing service, in metres.
    public var actualDistanceMeters: Double = 0
    /// Estimated running duration in seconds.
    public var estimatedDurationSeconds: Double = 0

    // MARK: Start coordinate (scalar to avoid another blob for a single point)

    public var startLatitude: Double = 0
    public var startLongitude: Double = 0

    // MARK: Large payload

    public var coordinatesData: Data?

    public var stepsData: Data?

    // MARK: Init

    public init(
        name: String,
        routeType: RouteType,
        requestedDistanceMeters: Double,
        actualDistanceMeters: Double,
        estimatedDurationSeconds: Double,
        startLatitude: Double,
        startLongitude: Double,
        coordinates: [Coordinate],
        steps: [RouteStep]
    ) {
        self.id = UUID()
        self.name = name
        self.createdAt = Date()
        self.routeTypeRaw = routeType.rawValue
        self.requestedDistanceMeters = requestedDistanceMeters
        self.actualDistanceMeters = actualDistanceMeters
        self.estimatedDurationSeconds = estimatedDurationSeconds
        self.startLatitude = startLatitude
        self.startLongitude = startLongitude
        self.coordinates = coordinates
        self.steps = steps
    }
}

// MARK: - Computed helpers

extension SavedRoute {

    /// Decode/encode the route path as ``Coordinate`` array.
    public var coordinates: [Coordinate] {
        get { coordinatesData?.decode([Coordinate].self) ?? [] }
        set { coordinatesData = .encoded(newValue, keeping: coordinatesData) }
    }

    /// Decode/encode the turn-by-turn step list.
    public var steps: [RouteStep] {
        get { stepsData?.decode([RouteStep].self) ?? [] }
        set { stepsData = .encoded(newValue, keeping: stepsData) }
    }

    /// Convenience accessor for the starting coordinate.
    public var startCoordinate: Coordinate {
        Coordinate(latitude: startLatitude, longitude: startLongitude)
    }

    public var routeType: RouteType {
        get { RouteType(rawValue: routeTypeRaw) ?? .loop }
        set { routeTypeRaw = newValue.rawValue }
    }
}
