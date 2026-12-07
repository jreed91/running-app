import CloudKit
import Foundation
import os

// MARK: - WatchContextCloudReader

/// Reads the phone's ``WatchContext`` from the runner's private iCloud database, so a plan
/// change reaches the Watch when the phone is nowhere near it (``WatchContextRelay``).
///
/// One record fetch by name: no query, so no index is needed. Returns `nil` when there is
/// no iCloud account, no network, or nothing written yet (a phone on a build from before
/// the relay, or one with iCloud sync off).
struct WatchContextCloudReader: Sendable {

    private static let log = Logger(subsystem: "com.running.stride.watchkitapp", category: "WatchPlanRelay")

    let containerID: String

    init(containerID: String = "iCloud.com.running.stride") {
        self.containerID = containerID
    }

    func fetch() async -> WatchContext? {
        // Made here, not stored: like `WatchRunRelayUploader`, a container made at launch
        // in a build without the iCloud entitlement traps.
        let container = CKContainer(identifier: containerID)
        guard (try? await container.accountStatus()) == .available else { return nil }
        let zoneID = CKRecordZone.ID(zoneName: WatchContextRelay.zoneName, ownerName: CKCurrentUserDefaultName)
        let recordID = CKRecord.ID(recordName: WatchContextRelay.recordName, zoneID: zoneID)
        do {
            let record = try await container.privateCloudDatabase.record(for: recordID)
            guard let data = record[WatchContextRelay.payloadField] as? Data else { return nil }
            return WatchContextRelay.decode(data)
        } catch let error as CKError where error.code == .unknownItem || error.code == .zoneNotFound {
            return nil
        } catch {
            Self.log.error("Plan fetch failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}

// MARK: - WatchContextCloudCache

/// The last context read from iCloud, kept on the Watch so it is there at the next launch.
/// The WatchConnectivity copy needs no such thing: the system keeps it
/// (`WCSession.receivedApplicationContext`).
enum WatchContextCloudCache {
    private static let key = "watchContextFromCloud"

    static func load(from defaults: UserDefaults = .standard) -> WatchContext? {
        defaults.data(forKey: key).flatMap(WatchContextRelay.decode)
    }

    static func save(_ context: WatchContext, to defaults: UserDefaults = .standard) {
        guard let data = try? WatchContextRelay.encode(context) else { return }
        defaults.set(data, forKey: key)
    }
}
