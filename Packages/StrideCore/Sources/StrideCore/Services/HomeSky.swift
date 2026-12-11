import Foundation

// MARK: - Voice

/// How the living header's coach talks: the runner's dial, like CARROT Weather's
/// personality setting. It changes only the wording of `HomeGreeting`, never the facts.
/// Not the AI Coach's own `CoachVoice`, which follows the runner's fitness level.
public enum HomeVoice: String, CaseIterable, Sendable {
    /// Plain and factual.
    case calm
    /// Encouraging and specific. The default.
    case warm
    /// Dry humour at the couch's expense, never the runner's.
    case cheeky

    public static let standard: HomeVoice = .warm
}

/// The voice, in this device's `UserDefaults` (an `@AppStorage` of `HomeVoice` reads the same key).
public enum HomeVoiceStore {
    public static let key = "homeVoice"

    public static func load(from defaults: UserDefaults = .standard) -> HomeVoice {
        defaults.string(forKey: key).flatMap(HomeVoice.init(rawValue:)) ?? .standard
    }
}

// MARK: - Sky

/// The sky the living header paints: the time of day, where the sun or the moon is on its
/// arc, and the weather. Pure, so the scene's rules are tested; `LivingHeaderView` draws it.
public struct HomeSky: Equatable, Sendable {

    /// The part of the day, for the sky's gradient.
    public enum Phase: String, Sendable, CaseIterable {
        case dawn, day, dusk, night
    }

    /// The weather, from the same WeatherKit reading as the Weather card.
    public enum Condition: String, Sendable, CaseIterable {
        case clear, cloudy, fog, rain, snow

        /// From the reading's SF Symbol name ("cloud.rain.fill", "sun.max"): the only
        /// condition field `WorkoutWeather` carries that isn't localized prose.
        public init(symbol: String) {
            let name = symbol.lowercased()
            if name.contains("snow") || name.contains("sleet") || name.contains("hail") {
                self = .snow
            } else if name.contains("rain") || name.contains("drizzle") || name.contains("bolt") {
                self = .rain
            } else if name.contains("fog") || name.contains("haze") || name.contains("smoke") {
                self = .fog
            } else if name.contains("cloud") {
                self = .cloudy
            } else {
                self = .clear
            }
        }
    }

    public let phase: Phase
    public let condition: Condition
    /// Where the sun (6:00 to 20:00) or the moon (20:00 to 6:00) is on its arc, 0 to 1.
    public let arc: Double
    /// The Weather card's temperature, nil before it lands. Dresses the header's runner.
    public let temperatureCelsius: Double?
    /// Christmas Eve or Day (`isChristmas`): a Santa hat and a sleigh in the sky.
    public var christmas = false

    public init(phase: Phase, condition: Condition, arc: Double, temperatureCelsius: Double? = nil) {
        self.phase = phase
        self.condition = condition
        self.arc = min(max(arc, 0), 1)
        self.temperatureCelsius = temperatureCelsius
    }

    /// What the header's runner wears for this weather.
    public var outfit: RunnerOutfit {
        let kit = RunnerOutfit(condition: condition, temperatureCelsius: temperatureCelsius, sunUp: phase == .day)
        return christmas ? kit.wearing(.santa) : kit
    }

    /// December 24 or 25 in the runner's calendar (Jacob, 2026-12-11: "one more special
    /// surprise for Christmas").
    public static func isChristmas(_ date: Date, calendar: Calendar = .current) -> Bool {
        let parts = calendar.dateComponents([.month, .day], from: date)
        return parts.month == 12 && (parts.day == 24 || parts.day == 25)
    }

    /// The sun is up from 6:00 to 20:00; outside that the moon is.
    public var showsSun: Bool { phase != .night }

    /// Stars only on a clear night.
    public var showsStars: Bool { phase == .night && condition == .clear }

    /// The sky at `date`. `sun` is the day's real sunrise and sunset where the runner runs
    /// (`SunTimes.on`); without a location, 6:00 and 20:00. Night starts at sunset, when an
    /// iPhone on automatic appearance turns dark (Jacob, 2026-12-11: "My system went dark
    /// but it's still day time": a fixed 20:00 sunset kept a December sky blue past 16:40).
    public static func at(
        _ date: Date,
        condition: Condition,
        temperatureCelsius: Double? = nil,
        sun: SunTimes = .fallback,
        christmas: Bool? = nil,
        calendar: Calendar = .current
    ) -> HomeSky {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minutes = (parts.hour ?? 12) * 60 + (parts.minute ?? 0)
        var sky = HomeSky(
            phase: phase(minutes: minutes, sun: sun),
            condition: condition,
            arc: arc(minutes: minutes, sun: sun),
            temperatureCelsius: temperatureCelsius
        )
        // Nil: from the date. A value forces it (Header debug).
        sky.christmas = christmas ?? isChristmas(date, calendar: calendar)
        return sky
    }

    /// Sunrise and sunset, minutes after local midnight.
    public struct SunTimes: Equatable, Sendable {
        public var sunrise: Int
        public var sunset: Int

        public init(sunrise: Int, sunset: Int) {
            self.sunrise = sunrise
            self.sunset = sunset
        }

        public static let fallback = SunTimes(sunrise: 6 * 60, sunset: 20 * 60)

        /// The day's sunrise and sunset at `latitude`, `longitude` (NOAA's solar equations,
        /// within a few minutes), in `calendar`'s time zone. Nil where the sun doesn't rise or
        /// set that day (polar), so the caller keeps the fallback.
        public static func on(
            _ date: Date,
            latitude: Double,
            longitude: Double,
            calendar: Calendar = .current
        ) -> SunTimes? {
            let day = Double(calendar.ordinality(of: .day, in: .year, for: date) ?? 1)
            let gamma = 2 * Double.pi / 365 * (day - 1)
            let equation = 229.18 * (0.000075 + 0.001868 * cos(gamma) - 0.032077 * sin(gamma)
                - 0.014615 * cos(2 * gamma) - 0.040849 * sin(2 * gamma))
            let declination = 0.006918 - 0.399912 * cos(gamma) + 0.070257 * sin(gamma)
                - 0.006758 * cos(2 * gamma) + 0.000907 * sin(2 * gamma)
                - 0.002697 * cos(3 * gamma) + 0.00148 * sin(3 * gamma)
            let lat = latitude * .pi / 180
            let cosine = cos(90.833 * .pi / 180) / (cos(lat) * cos(declination)) - tan(lat) * tan(declination)
            guard cosine > -1, cosine < 1 else { return nil }
            let hourAngle = acos(cosine) * 180 / .pi
            let offset = Double(calendar.timeZone.secondsFromGMT(for: date)) / 60
            let rise = 720 - 4 * (longitude + hourAngle) - equation + offset
            let set = 720 - 4 * (longitude - hourAngle) - equation + offset
            return SunTimes(sunrise: Int(rise.rounded()), sunset: Int(set.rounded()))
        }
    }

    /// Dawn and dusk each take 15% of the daylight: about 1¼ hours on a summer day, 1⅓ on a
    /// December one in Iowa.
    static func phase(minutes: Int, sun: SunTimes = .fallback) -> Phase {
        let edge = (sun.sunset - sun.sunrise) * 15 / 100
        switch minutes {
        case sun.sunrise..<(sun.sunrise + edge): return .dawn
        case (sun.sunrise + edge)..<(sun.sunset - edge): return .day
        case (sun.sunset - edge)..<sun.sunset: return .dusk
        default: return .night
        }
    }

    static func arc(minutes: Int, sun: SunTimes = .fallback) -> Double {
        if minutes >= sun.sunrise, minutes < sun.sunset {
            return Double(minutes - sun.sunrise) / Double(sun.sunset - sun.sunrise)
        }
        let night = 24 * 60 - (sun.sunset - sun.sunrise)
        let sinceSunset = (minutes - sun.sunset + 24 * 60) % (24 * 60)
        return Double(sinceSunset) / Double(night)
    }
}
