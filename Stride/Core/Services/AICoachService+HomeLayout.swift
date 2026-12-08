import Foundation

// The AI-arranged Home (experiment): a model picks, orders and headlines Home's cards and
// writes one note. See `HomeLayout` for the rules and checks.

extension AICoachService {

    /// A checked Home layout for `facts`, or nil when no model answered with anything
    /// usable, which leaves Home on its cached layout or the classic one.
    ///
    /// Claude first when `tryClaude` (TestFlight and Debug builds, `AppSettings.isClaudeAvailable`),
    /// then Apple Intelligence: Private Cloud Compute, on-device once the daily allowance
    /// is used up. Unlike the coach's own Claude path this one falls back, because nobody
    /// is waiting on an error here and a layout from Apple's model is still a layout.
    func writeHomeLayout(
        for facts: HomeLayoutFacts,
        unit: UnitPreference,
        tryClaude: Bool
    ) async -> HomeLayout? {
        let prompt = HomeLayout.prompt(for: facts, unit: unit)
        if tryClaude, let claude = claudeBackend, await claude.isAvailable() {
            let name = "Claude \(ClaudeCoachModel.current.shortName)"
            do {
                let draft = try await claude.generateHomeLayout(
                    instructions: HomeLayout.instructions,
                    prompt: prompt,
                    useServerModel: true
                )
                if let layout = HomeLayout.validated(draft, facts: facts, unit: unit, modelName: name) {
                    return layout
                }
                AppLogger.log("Home layout from \(name) failed its checks", label: "ai-home", level: .info)
            } catch {
                AppLogger.log("Home layout from \(name) failed: \(error)", label: "ai-home", level: .error)
            }
        }

        guard let apple = onDeviceBackend, await apple.isAvailable() else { return nil }
        do {
            let draft: HomeLayoutDraft
            let name = "Apple Intelligence"
            do {
                draft = try await apple.generateHomeLayout(
                    instructions: HomeLayout.instructions,
                    prompt: prompt,
                    useServerModel: true
                )
            } catch OnDeviceCoachError.serverQuotaExceeded(_) {
                draft = try await apple.generateHomeLayout(
                    instructions: HomeLayout.instructions,
                    prompt: prompt,
                    useServerModel: false
                )
            }
            return HomeLayout.validated(draft, facts: facts, unit: unit, modelName: name)
        } catch {
            AppLogger.log("Home layout from Apple Intelligence failed: \(error)", label: "ai-home", level: .error)
            return nil
        }
    }
}
