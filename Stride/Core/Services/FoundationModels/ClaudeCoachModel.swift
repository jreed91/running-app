import Foundation

/// Which Claude model `AIProvider.claude` runs on.
///
/// A tester's choice while Claude is being compared with Apple's models, so it lives in
/// this device's `UserDefaults` and is not synced through iCloud like the rest of
/// `AppSettings`. Read at every request, so a change in Settings applies to the next one.
///
/// Prices are Anthropic's list prices per million tokens (input / output), as of
/// 2026-12: Opus 5.5 $4 / $20, Sonnet 5.5 $2 / $10, Haiku 5.5 $0.10 / $0.50.
enum ClaudeCoachModel: String, CaseIterable, Sendable {
    case opus = "claude-opus-5-5"
    case sonnet = "claude-sonnet-5-5"
    case haiku = "claude-haiku-5-5"

    static let defaultsKey = "claudeCoachModel"

    static var current: ClaudeCoachModel {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(ClaudeCoachModel.init(rawValue:)) ?? .opus
    }

    var shortName: String {
        switch self {
        case .opus: return "Opus 5.5"
        case .sonnet: return "Sonnet 5.5"
        case .haiku: return "Haiku 5.5"
        }
    }

    /// The App Attest client ID of the "Stride" app integration in the Claude Console
    /// (workspace Default, team VMNPGK3Q29, bundle com.running.stride). Public by design:
    /// it names the integration, and only a genuine signed build of this app can turn it
    /// into a token. Revoking the integration in the Console cuts every install off.
    static let appAttestClientID = "clid_01VYak2dcdkGXF1EvvHDVjbA"
}
