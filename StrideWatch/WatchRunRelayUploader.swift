import CloudKit
import Foundation
import os
import WatchKit

// MARK: - WatchRunRelayUploader

/// Sends finished runs to the runner's private iCloud database, so the phone can import
/// them while it is nowhere near the Watch (see ``WatchRunRelay``).
///
/// Each run is written to the ``WatchRunRelayOutbox`` first, then uploaded whenever the
/// Watch has a network of its own: straight after the run, each time the app comes to the
/// front, and from a background refresh while anything is left. A run is removed from the
/// outbox only once CloudKit has it. Nothing here blocks the run itself: Apple Health is
/// still where the run is saved, and still reaches the phone the usual way.
@MainActor
final class WatchRunRelayUploader {

    static let shared = WatchRunRelayUploader()
    private nonisolated static let log = Logger(subsystem: "com.running.stride.watchkitapp", category: "WatchRunRelay")

    private let outbox: WatchRunRelayOutbox
    private let containerID: String
    private var isUploading = false
    private var zoneIsKnown = false

    /// How long to wait before a background retry, when runs are left in the outbox.
    static let retryInterval: TimeInterval = 15 * 60

    init(
        outbox: WatchRunRelayOutbox = .standard,
        containerID: String = "iCloud.com.running.stride"
    ) {
        self.outbox = outbox
        self.containerID = containerID
    }

    /// Keeps the run for upload. Called once the workout is in Apple Health.
    func enqueue(_ relay: WatchRunRelay) {
        do {
            try outbox.save(relay)
        } catch {
            Self.log.error("Could not save run for upload: \(error.localizedDescription, privacy: .public)")
        }
    }

    var hasPending: Bool { !outbox.pending().isEmpty }

    /// Uploads every waiting run. Returns once CloudKit has answered, or at once when there
    /// is nothing to send, no iCloud account, or an upload already running.
    func uploadPending() async {
        guard !WatchDemo.isEnabled, !isUploading else { return }
        let pending = outbox.pending()
        guard !pending.isEmpty else { return }
        isUploading = true
        defer {
            isUploading = false
            scheduleRetryIfNeeded()
        }

        // Made here, not stored: like the phone's CloudKit services, a container made at
        // launch in a build without the iCloud entitlement traps.
        let container = CKContainer(identifier: containerID)
        guard (try? await container.accountStatus()) == .available else { return }
        let database = container.privateCloudDatabase
        let zoneID = CKRecordZone.ID(zoneName: WatchRunRelay.zoneName, ownerName: CKCurrentUserDefaultName)

        do {
            if !zoneIsKnown {
                // Saving a zone that exists is a no-op, so this is safe on every launch.
                _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])
                zoneIsKnown = true
            }
            let records = pending.map { item -> CKRecord in
                let record = CKRecord(
                    recordType: WatchRunRelay.recordType,
                    recordID: CKRecord.ID(recordName: item.relay.healthKitWorkoutID, zoneID: zoneID)
                )
                record[WatchRunRelay.payloadField] = CKAsset(fileURL: item.fileURL)
                record[WatchRunRelay.startDateField] = item.relay.startDate as NSDate
                return record
            }
            // `.allKeys`: a retry of a run CloudKit already has (an earlier attempt that
            // timed out after it landed) overwrites it rather than failing on the etag.
            let (saved, _) = try await database.modifyRecords(
                saving: records, deleting: [], savePolicy: .allKeys, atomically: false
            )
            for (recordID, result) in saved {
                switch result {
                case .success:
                    outbox.remove(recordID.recordName)
                    Self.log.info("Uploaded a run for the phone")
                case .failure(let error):
                    Self.log.error("Upload of one run failed: \(error.localizedDescription, privacy: .public)")
                }
            }
        } catch {
            // No network yet, or iCloud is busy: the runs stay in the outbox for next time.
            if let ckError = error as? CKError, ckError.code == .zoneNotFound { zoneIsKnown = false }
            Self.log.error("Upload failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Asks watchOS to wake the app to try again, while runs are waiting.
    private func scheduleRetryIfNeeded() {
        guard hasPending else { return }
        // `@Sendable` and touching nothing on the main actor: watchOS calls it on its own
        // queue, and a closure that inherited this type's isolation would trap (#358).
        WKApplication.shared().scheduleBackgroundRefresh(
            withPreferredDate: Date().addingTimeInterval(Self.retryInterval),
            userInfo: nil
        ) { @Sendable error in
            if let error {
                Self.log.error("Could not schedule a retry: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
