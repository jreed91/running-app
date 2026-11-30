import Foundation
import SwiftData
import StrideCore

/// Tombstone that prevents a deleted HealthKit-sourced workout from being re-imported
/// by ``WorkoutSyncService`` on subsequent syncs.
///
/// When a ``RunWorkout`` that has a ``RunWorkout/healthKitWorkoutID`` is deleted, a
/// `DeletedWorkout` record is written with that ID. The sync service excludes any
/// HealthKit workout whose UUID appears in this table.
@Model
public final class DeletedWorkout {
    #Index<DeletedWorkout>([\.healthKitWorkoutID])

    public var id: UUID = UUID()
    /// The HealthKit workout UUID string that must never be re-imported.
    public var healthKitWorkoutID: String = ""
    public var deletedAt: Date = Date()

    public init(healthKitWorkoutID: String) {
        self.id = UUID()
        self.healthKitWorkoutID = healthKitWorkoutID
        self.deletedAt = Date()
    }
}
