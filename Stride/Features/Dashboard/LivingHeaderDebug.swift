import SwiftUI
import StrideCore

// MARK: - Header debug (TestFlight)

/// Forces any part of the living header so every combination can be tried on a phone (Jacob,
/// 2026-12-11: "Give me a debug menu in TestFlight for every single combination"): the time of
/// day, the weather, the temperature (the runner's outfit), today's kind of day (which moments
/// come up), the runner's moment and today's loop. Scenery has its own row in Edit Home.
/// Read only in TestFlight and Debug builds (`AppSettings.isTestBuild`); stored on this device.
/// Each field is nil for "live".
struct LivingHeaderDebug: Equatable, RawRepresentable {
    static let key = "debugLivingHeader"

    var isOn = false
    /// Minutes after midnight.
    var minutes: Int?
    /// A `HomeSky.Condition` raw value.
    var condition: String?
    var temperature: Double?
    /// A `DebugDay` raw value.
    var day: String?
    /// A `RunnerMoment` raw value.
    var moment: String?
    /// "none", "planned" or "done".
    var route: String?

    enum DebugDay: String, CaseIterable {
        case speed, tempo, easy, rest, done

        var day: RunnerMoment.Day {
            switch self {
            case .speed: .speed
            case .tempo: .tempo
            case .easy: .easy
            case .rest: .rest
            case .done: .done
            }
        }
    }

    init() {}

    /// The stored form. Not `Codable` on the type itself: a `RawRepresentable` String type's
    /// default `Encodable` encodes `rawValue`, which would call itself.
    private struct Stored: Codable {
        var isOn: Bool
        var minutes: Int?
        var condition: String?
        var temperature: Double?
        var day: String?
        var moment: String?
        var route: String?
    }

    init?(rawValue: String) {
        guard let data = rawValue.data(using: .utf8),
              let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return nil }
        isOn = stored.isOn
        minutes = stored.minutes
        condition = stored.condition
        temperature = stored.temperature
        day = stored.day
        moment = stored.moment
        route = stored.route
    }

    var rawValue: String {
        let stored = Stored(
            isOn: isOn,
            minutes: minutes,
            condition: condition,
            temperature: temperature,
            day: day,
            moment: moment,
            route: route
        )
        let encoder = JSONEncoder()
        // Sorted, so equal settings give equal strings (`==` compares the raw values).
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(stored)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    /// The overrides in force: none outside test builds or while switched off.
    @MainActor var active: Self? { isOn && AppSettings.isTestBuild ? self : nil }

    /// `date` moved to the forced time of day, keeping its seconds so the scene still moves.
    func date(from date: Date, calendar: Calendar = .current) -> Date {
        guard let minutes else { return date }
        let seconds = calendar.component(.second, from: date)
        return calendar.date(
            bySettingHour: minutes / 60, minute: minutes % 60, second: seconds, of: date
        ) ?? date
    }

    var forcedCondition: HomeSky.Condition? { condition.flatMap(HomeSky.Condition.init(rawValue:)) }
    var forcedDay: RunnerMoment.Day? { day.flatMap(DebugDay.init(rawValue:))?.day }
    var forcedMoment: RunnerMoment? { moment.flatMap(RunnerMoment.init(rawValue:)) }
    var forcedRoute: LivingHeaderRoute? {
        switch route {
        case "none": LivingHeaderRoute.none
        case "planned": .planned
        case "done": .done
        default: nil
        }
    }
}

/// The debug menu, from Edit Home in test builds.
struct LivingHeaderDebugView: View {
    @AppStorage(LivingHeaderDebug.key) private var debug = LivingHeaderDebug()

    private static let times: [(String, Int?)] = [
        ("Now", nil), ("Dawn · 7:00", 7 * 60), ("Day · 12:00", 12 * 60),
        ("Dusk · 18:30", 18 * 60 + 30), ("Night · 22:00", 22 * 60)
    ]
    private static let temperatures: [(String, Double?)] = [
        ("Live", nil), ("−5°C · winter kit", -5), ("2°C · tights, beanie", 2),
        ("10°C · long sleeves", 10), ("18°C · tee", 18), ("28°C · singlet, visor", 28)
    ]

    var body: some View {
        Form {
            Section {
                Toggle("Override the header", isOn: $debug.isOn)
            } footer: {
                Text("TestFlight only. Every combination of the living header on Home. Scenery is in Edit Home.")
            }
            Section("Sky") {
                Picker("Time of day", selection: $debug.minutes) {
                    ForEach(Self.times, id: \.0) { Text($0.0).tag($0.1) }
                }
                Picker("Weather", selection: $debug.condition) {
                    Text("Live").tag(String?.none)
                    ForEach(HomeSky.Condition.allCases, id: \.self) {
                        Text($0.rawValue.capitalized).tag(Optional($0.rawValue))
                    }
                }
                Picker("Temperature", selection: $debug.temperature) {
                    ForEach(Self.temperatures, id: \.0) { Text($0.0).tag($0.1) }
                }
            }
            Section("Scenery") {
                HomeSceneryPicker()
            }
            Section {
                Picker("Today", selection: $debug.day) {
                    Text("Live").tag(String?.none)
                    ForEach(LivingHeaderDebug.DebugDay.allCases, id: \.self) {
                        Text($0.rawValue.capitalized).tag(Optional($0.rawValue))
                    }
                }
                Picker("Runner", selection: $debug.moment) {
                    Text("By today").tag(String?.none)
                    ForEach(RunnerMoment.allCases, id: \.self) { Text(Self.title($0)).tag(Optional($0.rawValue)) }
                }
                Picker("Loop", selection: $debug.route) {
                    Text("Live").tag(String?.none)
                    ForEach(["none", "planned", "done"], id: \.self) { Text($0.capitalized).tag(Optional($0)) }
                }
            } header: {
                Text("Runner")
            } footer: {
                Text("Today picks which moments come up; Runner forces one on every crossing.")
            }
        }
        .navigationTitle("Header debug")
    }

    private static func title(_ moment: RunnerMoment) -> String {
        switch moment {
        case .run: "Just run"
        case .strideOut: "Stride-out"
        case .kicks: "Butt kicks"
        case .watch: "Watch check"
        case .wave: "Wave"
        case .quadStretch: "Quad stretch"
        case .reachUp: "Reach up"
        case .sit: "Sit (in place)"
        case .stretch: "Stretch (in place)"
        }
    }
}
