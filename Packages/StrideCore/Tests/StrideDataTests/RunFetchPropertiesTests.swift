import Foundation
import SwiftData
import Testing
@testable import StrideData

/// The partial-fetch property lists keep the heavy blobs out, and miss nothing else.
///
/// A bounded run fetch with no property list reads every run's route, heart-rate samples
/// and distance series. Opening a run did that for its 51 newest runs and every tempo and
/// race ever, on the main thread.
@MainActor
struct RunFetchPropertiesTests {
    private let heavyBlobs: [PartialKeyPath<RunWorkout>] = [
        \.routeData, \.heartRateSamplesData, \.distanceSeriesData,
    ]

    @Test func lightLeavesOutTheThreeHeavyBlobs() {
        for blob in heavyBlobs {
            #expect(!RunWorkout.lightProperties.contains(blob))
        }
    }

    @Test func lightKeepsWhatTheCoachAndHomeRead() {
        let light = RunWorkout.lightProperties
        for kept: PartialKeyPath<RunWorkout> in [\.splitsData, \.weatherData, \.cachedAIInsightData, \.date, \.distanceMeters] {
            #expect(light.contains(kept))
        }
    }

    @Test func lightIsASupersetOfSummary() {
        for property in RunWorkout.summaryProperties {
            #expect(RunWorkout.lightProperties.contains(property))
        }
    }

    @Test func lightDescriptorKeepsPredicateAndLimit() {
        let descriptor = RunWorkout.light(RunWorkout.runsOnlyDescriptor(fetchLimit: 51))
        #expect(descriptor.fetchLimit == 51)
        #expect(descriptor.predicate != nil)
        #expect(descriptor.propertiesToFetch.count == RunWorkout.lightProperties.count)
    }
}
