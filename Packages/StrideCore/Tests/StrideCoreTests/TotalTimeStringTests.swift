import Foundation
import Testing
@testable import StrideCore

/// Time summed over a period reads as hours and minutes, never as a clock.
struct TotalTimeStringTests {
    @Test func hoursAndMinutes() {
        let longTotal: Double = 19 * 3_600 + 37 * 60 + 59
        #expect(longTotal.totalTimeString == "19h 38m")
        #expect(3_600.0.totalTimeString == "1h 0m")
    }

    @Test func underAnHourIsMinutesOnly() {
        let shortTotal: Double = 14 * 60 + 7
        #expect(shortTotal.totalTimeString == "14m")
        #expect(60.0.totalTimeString == "1m")
    }

    @Test func nothingIsZeroMinutes() {
        #expect(0.0.totalTimeString == "0m")
        #expect((-5.0).totalTimeString == "0m")
        #expect(Double.nan.totalTimeString == "0m")
    }
}
