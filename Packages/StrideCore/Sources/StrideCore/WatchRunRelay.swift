import Foundation

// MARK: - WatchRunRelay

/// A run recorded on the Watch, as the Watch uploads it to iCloud so the phone can import
/// it without the two being near each other (Watch run relay).
///
/// Apple Health only moves a Watch workout to the iPhone over the pairing link: Bluetooth,
/// or the same Wi-Fi network. A runner who leaves the phone at home (or whose phone is off,
/// or miles away) saw nothing in Stride until the two met again. So the Watch also writes
/// this summary to the runner's private CloudKit database as soon as it has a network of
/// its own (Wi-Fi or cellular), and the phone imports it on its next sync.
///
/// The Health copy still arrives later, with the same HealthKit id (`healthKitWorkoutID`).
/// The phone then fills the run in from it (cadence, Health's own distance samples) instead
/// of importing it twice: see `WorkoutSyncService`.
///
/// Compiled into the app and `StrideWatch`, Foundation only, tested in `StrideCoreTests`.
public struct WatchRunRelay: Codable, Equatable, Sendable {

    // MARK: CloudKit names

    /// The record type, in `cloudkit/Stride.ckdb`. Written by hand, not by SwiftData, so no
    /// `CD_` prefix.
    public static let recordType = "WatchRun"
    /// A custom zone in the private database, so the phone reads it with zone changes and
    /// no field needs a query index.
    public static let zoneName = "WatchRuns"
    /// The encoded relay, as an asset: a long run's route is several hundred kilobytes,
    /// near a record's 1 MB limit.
    public static let payloadField = "payload"
    /// Start of the run, so the record reads sensibly in CloudKit Console.
    public static let startDateField = "startDate"

    /// Bumped when a field changes meaning. The phone skips relays newer than it knows.
    public static let currentVersion = 1

    // MARK: Fields

    public var version: Int
    /// The saved `HKWorkout`'s UUID string, which the Health copy keeps on the phone. Also
    /// the CloudKit record name, so a retried upload replaces rather than adds.
    public var healthKitWorkoutID: String
    public var startDate: Date
    /// Active time, pauses excluded, as HealthKit counts `HKWorkout.duration`.
    public var durationSeconds: Double
    public var distanceMeters: Double
    public var averageHeartRate: Double?
    public var maxHeartRate: Double?
    /// Heart-rate readings at an even interval (``WatchRunRelayRecorder/sampleInterval``),
    /// the shape `RunWorkout.heartRateSamples` and `SplitBucketing` take.
    public var heartRateSamples: [Double]
    /// Cumulative distance against active time, for the splits.
    public var distanceSeries: [SplitBucketing.DistancePoint]
    public var route: [Coordinate]
    /// The plan session or saved workout the run was started from, `nil` for a free run.
    /// The same id the Watch writes into the workout's metadata.
    public var sessionID: UUID?

    public init(
        version: Int = WatchRunRelay.currentVersion,
        healthKitWorkoutID: String,
        startDate: Date,
        durationSeconds: Double,
        distanceMeters: Double,
        averageHeartRate: Double? = nil,
        maxHeartRate: Double? = nil,
        heartRateSamples: [Double] = [],
        distanceSeries: [SplitBucketing.DistancePoint] = [],
        route: [Coordinate] = [],
        sessionID: UUID? = nil
    ) {
        self.version = version
        self.healthKitWorkoutID = healthKitWorkoutID
        self.startDate = startDate
        self.durationSeconds = durationSeconds
        self.distanceMeters = distanceMeters
        self.averageHeartRate = averageHeartRate
        self.maxHeartRate = maxHeartRate
        self.heartRateSamples = heartRateSamples
        self.distanceSeries = distanceSeries
        self.route = route
        self.sessionID = sessionID
    }

    // MARK: Encoding

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return try encoder.encode(self)
    }

    /// The relay in `data`, or `nil` when it is unreadable or from a newer Watch app.
    public static func decode(_ data: Data) -> WatchRunRelay? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let relay = try? decoder.decode(WatchRunRelay.self, from: data),
              relay.version <= currentVersion else { return nil }
        return relay
    }
}

// MARK: - WatchRunRelayRecorder

/// Collects what a ``WatchRunRelay`` needs while the Watch records a run: an even series
/// of heart-rate readings, the distance series, and the route.
///
/// HealthKit keeps all of this too, but reading it back off the saved workout takes a
/// round of queries; the recorder already sees every reading once a second, so it keeps a
/// thinned copy as it goes.
public struct WatchRunRelayRecorder: Sendable {

    /// Seconds between kept readings. Every reading would be ~7 200 points for a two-hour
    /// run; one in five keeps splits and the heart-rate chart as they look from Health.
    public static let sampleInterval: Double = 5

    public private(set) var heartRateSamples: [Double] = []
    public private(set) var distanceSeries: [SplitBucketing.DistancePoint] = []
    public private(set) var route: [Coordinate] = []
    private var lastHeartRateAt: Double?
    private var lastDistanceAt: Double?

    public init() {}

    /// Keeps the reading when ``sampleInterval`` of active time has passed since the last
    /// kept one. Elapsed time stands still while paused, so a pause adds nothing.
    public mutating func record(_ metrics: WatchRunMetrics, altitudeMeters: Double? = nil) {
        let elapsed = metrics.elapsedSeconds
        guard elapsed.isFinite, elapsed >= 0 else { return }

        if let bpm = metrics.heartRateBPM, bpm > 0, bpm.isFinite,
           lastHeartRateAt.map({ elapsed - $0 >= Self.sampleInterval }) ?? true {
            heartRateSamples.append(bpm)
            lastHeartRateAt = elapsed
        }

        if metrics.distanceMeters.isFinite,
           lastDistanceAt.map({ elapsed - $0 >= Self.sampleInterval }) ?? true {
            distanceSeries.append(SplitBucketing.DistancePoint(
                elapsedSeconds: elapsed,
                cumulativeMeters: max(metrics.distanceMeters, distanceSeries.last?.cumulativeMeters ?? 0),
                altitudeMeters: altitudeMeters
            ))
            lastDistanceAt = elapsed
        }
    }

    /// Adds GPS fixes the recorder accepted into the route.
    public mutating func record(route points: [Coordinate]) {
        route.append(contentsOf: points)
    }

    /// The relay for the saved workout. `final` is the last reading, taken as the run ended.
    public func relay(
        healthKitWorkoutID: String,
        startDate: Date,
        final: WatchRunMetrics,
        sessionID: UUID?
    ) -> WatchRunRelay {
        var series = distanceSeries
        if final.elapsedSeconds > (series.last?.elapsedSeconds ?? -1), final.distanceMeters.isFinite {
            series.append(SplitBucketing.DistancePoint(
                elapsedSeconds: final.elapsedSeconds,
                cumulativeMeters: max(final.distanceMeters, series.last?.cumulativeMeters ?? 0)
            ))
        }
        let average = heartRateSamples.isEmpty
            ? nil
            : heartRateSamples.reduce(0, +) / Double(heartRateSamples.count)
        return WatchRunRelay(
            healthKitWorkoutID: healthKitWorkoutID,
            startDate: startDate,
            durationSeconds: final.elapsedSeconds,
            distanceMeters: final.distanceMeters,
            averageHeartRate: average,
            maxHeartRate: heartRateSamples.max(),
            heartRateSamples: heartRateSamples,
            distanceSeries: series,
            route: route,
            sessionID: sessionID
        )
    }
}

// MARK: - WatchRunRelayOutbox

/// Relays the Watch has saved but not yet uploaded, one file each, so a run finished with
/// no network is still sent the next time the app runs with one.
///
/// Files, not `UserDefaults`: a long run's route is too big for defaults, and CloudKit
/// uploads an asset from a file anyway.
public struct WatchRunRelayOutbox: Sendable {

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// `Application Support/WatchRunRelays` in the app's container.
    public static var standard: WatchRunRelayOutbox {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return WatchRunRelayOutbox(directory: base.appendingPathComponent("WatchRunRelays", isDirectory: true))
    }

    /// Where the relay with this id is (or would be) kept.
    public func fileURL(for healthKitWorkoutID: String) -> URL {
        directory.appendingPathComponent("\(healthKitWorkoutID).json")
    }

    /// Writes the relay, replacing any earlier copy of the same run.
    @discardableResult
    public func save(_ relay: WatchRunRelay) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = fileURL(for: relay.healthKitWorkoutID)
        try relay.encoded().write(to: url, options: .atomic)
        return url
    }

    /// Every relay still waiting, oldest run first. Unreadable files are deleted: they
    /// would otherwise be retried forever.
    public func pending() -> [(relay: WatchRunRelay, fileURL: URL)] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil
        )) ?? []
        var result: [(relay: WatchRunRelay, fileURL: URL)] = []
        for url in files where url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url), let relay = WatchRunRelay.decode(data) else {
                try? FileManager.default.removeItem(at: url)
                continue
            }
            result.append((relay, url))
        }
        return result.sorted { $0.relay.startDate < $1.relay.startDate }
    }

    public func remove(_ healthKitWorkoutID: String) {
        try? FileManager.default.removeItem(at: fileURL(for: healthKitWorkoutID))
    }
}

// MARK: - WatchRunRelayLedger

/// The phone's note of which runs it imported from a relay and is still waiting to see
/// in Apple Health, by HealthKit id, with when each was imported.
///
/// The HealthKit pass normally skips any workout whose id is already stored. For these it
/// must not: the Health copy is the fuller one, and the pass fills the stored run in from
/// it. An entry older than ``maximumWaitDays`` is dropped, so a Health copy that never
/// comes (Health sync off on the Watch) stops being waited for.
public struct WatchRunRelayLedger: Codable, Equatable, Sendable {

    public static let defaultsKey = "watchRunRelayLedger"
    public static let maximumWaitDays = 14

    public private(set) var importedAt: [String: Date]

    public init(importedAt: [String: Date] = [:]) {
        self.importedAt = importedAt
    }

    public var ids: Set<String> { Set(importedAt.keys) }

    public mutating func add(_ healthKitWorkoutID: String, at date: Date) {
        importedAt[healthKitWorkoutID] = date
    }

    public mutating func remove(_ healthKitWorkoutID: String) {
        importedAt[healthKitWorkoutID] = nil
    }

    /// Drops entries older than ``maximumWaitDays`` and ids no longer in `stored`.
    public mutating func prune(now: Date, keeping stored: Set<String>) {
        let cutoff = now.addingTimeInterval(-Double(Self.maximumWaitDays) * 86_400)
        importedAt = importedAt.filter { stored.contains($0.key) && $0.value >= cutoff }
    }

    /// The ids the HealthKit pass should treat as new, so it can fill them in: imported
    /// from a relay, still stored, and not deleted by the runner since.
    public func awaitingHealthCopy(stored: Set<String>, tombstoned: Set<String>) -> Set<String> {
        ids.intersection(stored).subtracting(tombstoned)
    }

    public func save(to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }

    public static func load(from defaults: UserDefaults = .standard) -> WatchRunRelayLedger {
        defaults.data(forKey: defaultsKey)
            .flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? WatchRunRelayLedger()
    }
}
