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

    public init(phase: Phase, condition: Condition, arc: Double, temperatureCelsius: Double? = nil) {
        self.phase = phase
        self.condition = condition
        self.arc = min(max(arc, 0), 1)
        self.temperatureCelsius = temperatureCelsius
    }

    /// What the header's runner wears for this weather.
    public var outfit: RunnerOutfit {
        RunnerOutfit(condition: condition, temperatureCelsius: temperatureCelsius, sunUp: phase == .day)
    }

    /// The sun is up from 6:00 to 20:00; outside that the moon is.
    public var showsSun: Bool { phase != .night }

    /// Stars only on a clear night.
    public var showsStars: Bool { phase == .night && condition == .clear }

    /// The sky at `date`.
    public static func at(
        _ date: Date,
        condition: Condition,
        temperatureCelsius: Double? = nil,
        calendar: Calendar = .current
    ) -> HomeSky {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minutes = (parts.hour ?? 12) * 60 + (parts.minute ?? 0)
        return HomeSky(
            phase: phase(minutes: minutes),
            condition: condition,
            arc: arc(minutes: minutes),
            temperatureCelsius: temperatureCelsius
        )
    }

    static let sunrise = 6 * 60
    static let sunset = 20 * 60

    static func phase(minutes: Int) -> Phase {
        switch minutes {
        case sunrise..<9 * 60: return .dawn
        case 9 * 60..<17 * 60: return .day
        case 17 * 60..<sunset: return .dusk
        default: return .night
        }
    }

    static func arc(minutes: Int) -> Double {
        if minutes >= sunrise, minutes < sunset {
            return Double(minutes - sunrise) / Double(sunset - sunrise)
        }
        let night = 24 * 60 - (sunset - sunrise)
        let sinceSunset = (minutes - sunset + 24 * 60) % (24 * 60)
        return Double(sinceSunset) / Double(night)
    }
}
