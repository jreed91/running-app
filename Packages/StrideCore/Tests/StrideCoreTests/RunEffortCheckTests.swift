import Foundation
import Testing
@testable import StrideCore

/// The one heart-rate effort rule the run's coach page and the AI Home note share.
struct RunEffortCheckTests {

    /// Zones for a run with `hard` seconds in Z4 and `easy` seconds in Z2.
    private func zones(hard: Double, easy: Double) -> [HRZoneSlice] {
        [
            HRZoneSlice(zone: .z1, seconds: 0),
            HRZoneSlice(zone: .z2, seconds: easy),
            HRZoneSlice(zone: .z3, seconds: 0),
            HRZoneSlice(zone: .z4, seconds: hard),
            HRZoneSlice(zone: .z5, seconds: 0)
        ]
    }

    @Test func anEasyRunMostlyAtAHardEffortRanTooHard() throws {
        let check = try #require(RunEffortCheck.check(
            type: .easy, zones: zones(hard: 870, easy: 130), maxHRIsEstimated: false
        ))
        #expect(check.hardEffortPercent == 87)
        #expect(check.ranTooHard)
    }

    @Test func longRunsAreCheckedToo() {
        let check = RunEffortCheck.check(type: .longRun, zones: zones(hard: 300, easy: 700), maxHRIsEstimated: false)
        #expect(check?.ranTooHard == true)
    }

    @Test func underTheLineSaysNothing() {
        #expect(RunEffortCheck.check(type: .easy, zones: zones(hard: 100, easy: 900), maxHRIsEstimated: false) == nil)
    }

    @Test func hardSessionsAreMeantToBeHard() {
        #expect(RunEffortCheck.check(type: .tempo, zones: zones(hard: 900, easy: 100), maxHRIsEstimated: false) == nil)
        #expect(RunEffortCheck.check(type: .interval, zones: zones(hard: 900, easy: 100), maxHRIsEstimated: false) == nil)
    }

    @Test func noZoneDataSaysNothing() {
        #expect(RunEffortCheck.check(type: .easy, zones: zones(hard: 0, easy: 0), maxHRIsEstimated: false) == nil)
    }

    @Test func ageEstimatedZonesReportTheShareButDontCallItTooHard() throws {
        let check = try #require(RunEffortCheck.check(
            type: .easy, zones: zones(hard: 870, easy: 130), maxHRIsEstimated: true
        ))
        #expect(check.hardEffortPercent == 87)
        #expect(!check.ranTooHard)
    }
}
