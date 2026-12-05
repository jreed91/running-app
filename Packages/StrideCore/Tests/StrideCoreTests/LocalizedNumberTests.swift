import Foundation
import Testing
@testable import StrideCore

/// Distances and elevation follow the runner's region, not a fixed decimal point.
struct LocalizedNumberTests {
    private let us = Locale(identifier: "en_US")
    private let germany = Locale(identifier: "de_DE")

    @Test func decimalUsesTheRegionsSeparators() {
        #expect(370.94.decimalString(fractionDigits: 1, locale: us) == "370.9")
        #expect(370.94.decimalString(fractionDigits: 1, locale: germany) == "370,9")
    }

    @Test func largeNumbersAreGroupedForTheRegion() {
        #expect(1946.0.decimalString(fractionDigits: 0, locale: us) == "1,946")
        #expect(1946.0.decimalString(fractionDigits: 0, locale: germany) == "1.946")
    }

    @Test func fractionDigitsAreExact() {
        #expect(13.0.decimalString(fractionDigits: 2, locale: us) == "13.00")
        #expect(13.784.decimalString(fractionDigits: 2, locale: us) == "13.78")
    }

    @Test func nonFiniteValuesDoNotFormat() {
        #expect(Double.nan.decimalString(fractionDigits: 1, locale: us) == "--")
        #expect(Double.infinity.decimalString(fractionDigits: 1, locale: us) == "--")
    }
}
