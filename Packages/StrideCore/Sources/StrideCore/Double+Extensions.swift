import Foundation

extension Double {
    // MARK: Pace formatting

    /// Formats seconds-per-km into "M:SS min/km", e.g. "5:30 min/km".
    public var paceString: String {
        guard self > 0 && self.isFinite else { return "--:-- min/km" }
        let totalSeconds = Int(self)
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%d:%02d min/km", minutes, seconds)
    }

    /// Formats seconds-per-km into "M:SS min/mi".
    public var paceStringImperial: String {
        guard self > 0 && self.isFinite else { return "--:-- min/mi" }
        let secsPerMile = self * 1.60934
        let totalSeconds = Int(secsPerMile)
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%d:%02d min/mi", minutes, seconds)
    }

    // MARK: Distance formatting

    /// Formats meters as kilometres with one decimal, e.g. "10.5 km".
    public var distanceKmString: String {
        "\((self / 1000).decimalString(fractionDigits: 1)) km"
    }

    /// The number with exactly `fractionDigits` decimals, in the runner's region's
    /// separators: "1,946.5" in the US, "1.946,5" in Germany.
    ///
    /// `String(format:)` always writes a decimal point and no grouping, so a runner in
    /// Germany or France saw "370.9 km" beside dates and times in their own format.
    public func decimalString(fractionDigits: Int, locale: Locale = .current) -> String {
        guard isFinite else { return "--" }
        return formatted(
            .number.precision(.fractionLength(fractionDigits)).locale(locale)
        )
    }

    // MARK: Duration formatting

    /// Formats a duration in seconds as "H:MM:SS" or "M:SS".
    public var durationString: String {
        guard self > 0 && self.isFinite else { return "0:00" }
        let total = Int(self)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    /// Seconds as a long total, "34h 49m" or "14m": time summed over days or weeks,
    /// where "14:07" could be read as hours or minutes.
    public var totalTimeString: String {
        guard self > 0 && self.isFinite else { return "0m" }
        let minutes = Int((self / 60).rounded())
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }

    // MARK: Unit conversion

    public var metersToKm: Double { self / 1000 }
    public var kmToMeters: Double { self * 1000 }

    // MARK: Unit-aware formatting

    /// Formats a value already in kilometres as a distance string in the given unit.
    public func distanceStringFromKm(unit: UnitPreference) -> String {
        (self * 1_000).distanceString(unit: unit)
    }

    /// Converts metres to the user's preferred distance unit (kilometres or miles).
    ///
    /// The numeric sibling of ``distanceString(unit:)``, for chart values that are
    /// plotted rather than printed — the same split ``elevationValue(unit:)`` makes.
    public func distanceValue(unit: UnitPreference) -> Double {
        switch unit {
        case .metric:   return self / 1_000
        case .imperial: return self / 1_609.344
        }
    }

    /// Formats meters as a distance string in the given unit, e.g. "10.5 km" or "6.5 mi".
    public func distanceString(unit: UnitPreference) -> String {
        switch unit {
        case .metric:
            return "\((self / 1_000).decimalString(fractionDigits: 1)) km"
        case .imperial:
            return "\((self / 1_609.344).decimalString(fractionDigits: 1)) mi"
        }
    }

    /// Formats seconds-per-km pace into the given unit, e.g. "5:30 /km" or "8:51 /mi".
    public func paceString(unit: UnitPreference) -> String {
        switch unit {
        case .metric: return paceString
        case .imperial: return paceStringImperial
        }
    }

    /// Formats seconds-per-km as a bare "M:SS" in the given unit, with no unit label.
    /// For compact metric cells that carry their own label.
    public func paceValueString(unit: UnitPreference) -> String {
        guard self > 0, isFinite else { return "--:--" }
        let perUnit = unit == .metric ? self : self * 1.60934
        let total = Int(perUnit)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// Converts a seconds-per-kilometre figure into seconds per the display unit, for
    /// comparing or differencing paces without formatting them. Uses the same factor as
    /// ``paceStringImperial`` so a delta always agrees with the paces shown beside it.
    public func paceSecondsValue(unit: UnitPreference) -> Double {
        unit == .metric ? self : self * 1.60934
    }

    /// Formats a weekly distance in km into the given unit for display.
    public func weeklyDistanceString(unit: UnitPreference) -> String {
        switch unit {
        case .metric:
            return "\(decimalString(fractionDigits: 0)) km"
        case .imperial:
            return "\((self / 1.60934).decimalString(fractionDigits: 0)) mi"
        }
    }

    // MARK: Elevation formatting

    /// Converts metres to the user's preferred elevation unit (metres or feet).
    public func elevationValue(unit: UnitPreference) -> Double {
        unit == .metric ? self : self * 3.28084
    }

    /// Formats metres as an elevation string including the unit label, e.g. "42 m" or "138 ft".
    public func elevationString(unit: UnitPreference) -> String {
        switch unit {
        case .metric:   return "\(decimalString(fractionDigits: 0)) m"
        case .imperial: return "\((self * 3.28084).decimalString(fractionDigits: 0)) ft"
        }
    }
}
