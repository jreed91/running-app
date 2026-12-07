import CloudKit
import Foundation

// MARK: - WatchContextCloudPublisher

/// Where the phone keeps a copy of the ``WatchContext`` for the Watch to read without the
/// phone nearby (``WatchContextRelay``). `WatchSyncService` calls it; nothing reads it back
/// on the phone.
protocol WatchContextCloudPublisher: Sendable {
    /// Replaces the iCloud copy. Failures are logged and left for the next publish: the
    /// WatchConnectivity copy still goes out, and the next plan change writes again.
    func publish(_ payload: Data, publishedAt: Date) async
}

// MARK: - CloudKitWatchContextPublisher

/// The runner's private database, zone ``WatchContextRelay/zoneName``, one record named
/// ``WatchContextRelay/recordName``.
///
/// Never made under test: an unsigned test build has no iCloud entitlement and
/// `CKContainer(identifier:)` traps (`AppContainer` leaves `WatchSyncService.cloudPublisher`
/// `nil` there). An actor only so the zone is created once per launch.
actor CloudKitWatchContextPublisher: WatchContextCloudPublisher {

    private let containerID: String
    private var zoneIsKnown = false

    init(containerID: String = StrideSchema.cloudKitContainerID) {
        self.containerID = containerID
    }

    private var zoneID: CKRecordZone.ID {
        CKRecordZone.ID(zoneName: WatchContextRelay.zoneName, ownerName: CKCurrentUserDefaultName)
    }

    func publish(_ payload: Data, publishedAt: Date) async {
        // Made here, not stored, like `CloudKitWatchRunRelaySource`.
        let container = CKContainer(identifier: containerID)
        guard (try? await container.accountStatus()) == .available else { return }
        let database = container.privateCloudDatabase
        do {
            if !zoneIsKnown {
                // Saving a zone that exists is a no-op, so this is safe on every launch.
                _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])
                zoneIsKnown = true
            }
            let record = CKRecord(
                recordType: WatchContextRelay.recordType,
                recordID: CKRecord.ID(recordName: WatchContextRelay.recordName, zoneID: zoneID)
            )
            record[WatchContextRelay.payloadField] = payload as NSData
            record[WatchContextRelay.publishedAtField] = publishedAt as NSDate
            // `.allKeys`: overwrite whatever is there without fetching it first for its etag.
            let (saved, _) = try await database.modifyRecords(
                saving: [record], deleting: [], savePolicy: .allKeys, atomically: true
            )
            for (_, result) in saved {
                if case .failure(let error) = result { throw error }
            }
        } catch {
            if let ckError = error as? CKError, ckError.code == .zoneNotFound { zoneIsKnown = false }
            AppLogger.log(
                "Watch plan not saved to iCloud: \(error.localizedDescription)",
                label: "Watch",
                level: .debug
            )
        }
    }
}
