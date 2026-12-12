import SwiftUI
import StrideCore

// MARK: - Header debug (TestFlight)

/// Forces any part of the living header so every combination can be tried on a phone (Jacob,
/// 2026-12-11: "Give me a debug menu in TestFlight for every single combination"): the time of
/// day, the weather, the temperature (the runner's outfit), today's kind of day (which moments
/// come up), indoors or out, the runner's moment and today's loop. Scenery has its own row in Edit Home.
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
    /// Today's run indoors (a treadmill) or out; nil for today's plan.
    var indoor: Bool?
    /// Christmas forced on or off; nil for the date.
    var christmas: Bool?

    enum DebugDay: String, CaseIterable {
        case speed, tempo, easy, rest, strength, done

        var day: RunnerMoment.Day {
            switch self {
            case .speed: .speed
            case .tempo: .tempo
            case .easy: .easy
            case .rest: .rest
            case .strength: .strength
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
        var indoor: Bool?
        var christmas: Bool?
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
        indoor = stored.indoor
        christmas = stored.christmas
    }

    var rawValue: String {
        let stored = Stored(
            isOn: isOn,
            minutes: minutes,
            condition: condition,
            temperature: temperature,
            day: day,
            moment: moment,
            route: route,
            indoor: indoor,
            christmas: christmas
        )
        let encoder = JSONEncoder()
        // Sorted, so equal settings give equal strings (`==` compares the raw values).
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(stored)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    /// The overrides in force: none outside test builds or while switched off.
    @MainActor var active: Self? { isOn && AppSettings.isTestBuild ? self : nil }

    /// Now, at the forced time of day when the debug menu forces one, for the greeting and
    /// the header's time as well as the sky. App Store and What's New captures set it with
    /// a `-debugLivingHeader` launch argument so their Home reads as a morning.
    @MainActor static func now(_ date: Date = Date(), defaults: UserDefaults = .standard) -> Date {
        guard let raw = defaults.string(forKey: key),
              let debug = LivingHeaderDebug(rawValue: raw)?.active else { return date }
        return debug.date(from: date)
    }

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

/// The debug panel, from Edit Home or the bug button on Home in test builds. A short sheet
/// of chip rows that lets Home stay in view and live behind it (Jacob: "Make the debug menu
/// useable as I'm looking at the header"): every tap shows on the header straight away.
struct LivingHeaderDebugView: View {
    @AppStorage(LivingHeaderDebug.key) private var debug = LivingHeaderDebug()
    @AppStorage(HomeSceneryChoice.key) private var scenery: HomeSceneryChoice = .automatic

    private static let times: [(LocalizedStringKey, Int?)] = [
        ("Now", nil), ("Dawn", 7 * 60), ("Day", 12 * 60), ("Dusk", 18 * 60 + 30), ("Night", 22 * 60)
    ]
    private static let temperatures: [(LocalizedStringKey, Double?)] = [
        ("Live", nil), ("−5°", -5), ("2°", 2), ("10°", 10), ("18°", 18), ("28°", 28)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                Toggle("Override the header", isOn: $debug.isOn)
                    .font(.subheadline.weight(.semibold))
                DebugChips(title: "Time", options: Self.times, selection: $debug.minutes)
                DebugChips(
                    title: "Weather",
                    options: [("Live", nil)] + HomeSky.Condition.allCases.map {
                        (LocalizedStringKey($0.rawValue.capitalized), Optional($0.rawValue))
                    },
                    selection: $debug.condition
                )
                DebugChips(title: "Temperature", options: Self.temperatures, selection: $debug.temperature)
                DebugChips(
                    title: "Scenery",
                    options: HomeSceneryChoice.allCases.map { (HomeSceneryPicker.title(for: $0), $0) },
                    selection: $scenery
                )
                DebugChips(
                    title: "Today",
                    options: [("Live", nil)] + LivingHeaderDebug.DebugDay.allCases.map {
                        (LocalizedStringKey($0.rawValue.capitalized), Optional($0.rawValue))
                    },
                    selection: $debug.day
                )
                DebugChips(
                    title: "Season",
                    options: [("By the date", nil), ("Any day", false), ("Christmas", true)],
                    selection: $debug.christmas
                )
                DebugChips(
                    title: "Where",
                    options: [("Live", nil), ("Outdoors", false), ("Indoors", true)],
                    selection: $debug.indoor
                )
                DebugChips(
                    title: "Runner",
                    options: [("By today", nil)] + RunnerMoment.allCases.map {
                        (Self.title($0), Optional($0.rawValue))
                    },
                    selection: $debug.moment
                )
                DebugChips(
                    title: "Loop",
                    options: [("Live", nil), ("None", "none"), ("Planned", "planned"), ("Done", "done")],
                    selection: $debug.route
                )
            }
            .padding(AppSpacing.lg)
        }
        .accessibilityIdentifier("customHome.headerDebugPanel")
        // Tapping any chip switches the override on, so a tap always shows.
        .onChange(of: debug) { old, new in
            if old.isOn == new.isOn, !new.isOn { debug.isOn = true }
        }
    }

    private static func title(_ moment: RunnerMoment) -> LocalizedStringKey {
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
        case .strength: "Strength (in place)"
        }
    }
}

/// One row of the debug panel: a label over chips that scroll sideways.
private struct DebugChips<Value: Hashable>: View {
    let title: LocalizedStringKey
    let options: [(LocalizedStringKey, Value)]
    @Binding var selection: Value

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.textSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: AppSpacing.xs) {
                    ForEach(options.indices, id: \.self) { index in
                        let option = options[index]
                        if option.1 == selection {
                            Button(option.0) { selection = option.1 }
                                .buttonStyle(.borderedProminent)
                        } else {
                            Button(option.0) { selection = option.1 }
                                .buttonStyle(.bordered)
                        }
                    }
                }
            }
            .controlSize(.small)
        }
    }
}
