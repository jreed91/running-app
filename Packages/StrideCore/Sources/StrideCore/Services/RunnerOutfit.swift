import Foundation

/// What the living header's runner wears, dressed for the weather the way a runner would
/// (Jacob, 2026-12-11: "change his outfit based on the weather"). Pure, so the rules are
/// tested; `RunnerFigure` draws it.
///
/// By temperature: a singlet and a visor from 24°C, a tee and shorts from 13°C, long
/// sleeves and shorts from 4°C, and below that tights, a beanie and gloves. Rain puts on a
/// jacket (long sleeves) and a cap; snow is the full winter kit. Sunglasses on a clear day.
/// With no reading yet the runner wears the mild kit.
public struct RunnerOutfit: Equatable, Sendable {

    public enum Sleeves: String, Sendable {
        case none, short, long
    }

    public enum Head: String, Sendable {
        case headband, visor, cap, beanie
        /// Christmas Eve and Day, whatever the weather (`HomeSky.christmas`).
        case santa
    }

    public let sleeves: Sleeves
    public let tights: Bool
    public let head: Head
    public let gloves: Bool
    public let sunglasses: Bool

    /// The temperature the mild kit stands for, when there's no reading.
    static let mildCelsius = 16.0

    /// The same kit with other headwear.
    public func wearing(_ head: Head) -> RunnerOutfit {
        RunnerOutfit(sleeves: sleeves, tights: tights, head: head, gloves: gloves, sunglasses: sunglasses)
    }

    public init(sleeves: Sleeves, tights: Bool, head: Head, gloves: Bool, sunglasses: Bool) {
        self.sleeves = sleeves
        self.tights = tights
        self.head = head
        self.gloves = gloves
        self.sunglasses = sunglasses
    }

    public init(condition: HomeSky.Condition, temperatureCelsius: Double?, sunUp: Bool) {
        let temperature = temperatureCelsius ?? Self.mildCelsius
        let cold = temperature < 4
        var sleeves: Sleeves = temperature >= 24 ? .none : temperature >= 13 ? .short : .long
        var head: Head = temperature >= 24 ? .visor : cold ? .beanie : .headband
        var tights = cold
        var gloves = cold
        switch condition {
        case .rain:
            // A rain jacket, unless it's hot enough to just get wet.
            if temperature < 24 { sleeves = .long }
            head = .cap
            tights = temperature < 8
        case .snow:
            sleeves = .long
            head = .beanie
            tights = true
            gloves = true
        case .clear, .cloudy, .fog:
            break
        }
        self.init(
            sleeves: sleeves,
            tights: tights,
            head: head,
            gloves: gloves,
            sunglasses: sunUp && condition == .clear
        )
    }
}
