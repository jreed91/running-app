import CloudKit
import Foundation

// MARK: - WatchRunRelaySource

/// Where the phone reads the runs the Watch uploaded to iCloud (``WatchRunRelay``), and
/// clears them once they are imported. `WorkoutSyncService` does the importing.
protocol WatchRunRelaySource: Sendable {
    /// Every run waiting in iCloud. Empty when there is no iCloud account or none waiting.
    func fetchRelays() async throws -> [WatchRunRelay]
    /// Removes runs the phone has imported, or already had. Failures are left for the next
    /// pass, which finds the run already stored and tries again.
    func delete(healthKitWorkoutIDs: [String]) async
}

/// No iCloud: under test (an unsigned test build has no iCloud entitlement, and making a
/// `CKContainer` there traps) and in UI tests.
struct OfflineWatchRunRelaySource: WatchRunRelaySource {
    func fetchRelays() async throws -> [WatchRunRelay] { [] }
    func delete(healthKitWorkoutIDs: [String]) async {}
}

// MARK: - CloudKitWatchRunRelaySource

/// The runner's private database, zone ``WatchRunRelay/zoneName``. The Watch creates the
/// zone with its first upload, so a runner who never records on the Watch has none and
/// every read returns at once.
struct CloudKitWatchRunRelaySource: WatchRunRelaySource {

    private let containerID: String

    init(containerID: String = StrideSchema.cloudKitContainerID) {
        self.containerID = containerID
    }

    // Made on each call rather than stored, like `CloudKitTrainingGroupService`.
    private var container: CKContainer { CKContainer(identifier: containerID) }

    private var zoneID: CKRecordZone.ID {
        CKRecordZone.ID(zoneName: WatchRunRelay.zoneName, ownerName: CKCurrentUserDefaultName)
    }

    func fetchRelays() async throws -> [WatchRunRelay] {
        guard try await container.accountStatus() == .available else { return [] }
        let database = container.privateCloudDatabase
        var relays: [WatchRunRelay] = []
        // From the start of the zone every time, not from a saved token: imported runs are
        // deleted, so the zone only ever holds the few still waiting.
        var token: CKServerChangeToken?
        var moreComing = true
        do {
            while moreComing {
                let changes = try await database.recordZoneChanges(inZoneWith: zoneID, since: token)
                for (_, result) in changes.modificationResultsByID {
                    guard let record = try? result.get().record,
                          record.recordType == WatchRunRelay.recordType,
                          let asset = record[WatchRunRelay.payloadField] as? CKAsset,
                          let url = asset.fileURL,
                          let data = try? Data(contentsOf: url),
                          let relay = WatchRunRelay.decode(data) else { continue }
                    relays.append(relay)
                }
                token = changes.changeToken
                moreComing = changes.moreComing
            }
        } catch let error as CKError where error.code == .zoneNotFound {
            return []
        }
        return relays
    }

    func delete(healthKitWorkoutIDs: [String]) async {
        guard !healthKitWorkoutIDs.isEmpty else { return }
        let ids = healthKitWorkoutIDs.map { CKRecord.ID(recordName: $0, zoneID: zoneID) }
        do {
            _ = try await container.privateCloudDatabase.modifyRecords(
                saving: [], deleting: ids, savePolicy: .changedKeys, atomically: false
            )
        } catch {
            AppLogger.log(
                "Could not clear \(ids.count) imported Watch run(s) from iCloud: \(error.localizedDescription)",
                label: "WatchRelay",
                level: .warning
            )
        }
    }
}
