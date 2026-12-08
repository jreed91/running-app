import Foundation

// The AI-arranged Home (experiment): a model picks, orders and headlines Home's cards and
// writes one note. See `HomeLayout` for the rules and checks.

extension AICoachService {

    /// A checked Home layout for `facts`, or none when no model answered with anything
    /// usable (Home keeps its cached layout or the classic one), with every failure on
    /// the way, so Home can say why rather than show nothing.
    ///
    /// Claude first when `tryClaude` (TestFlight and Debug builds, `AppSettings.isClaudeAvailable`),
    /// then Apple Intelligence: Private Cloud Compute, on-device once the daily allowance
    /// is used up. Unlike the coach's own Claude path this one falls back, because nobody
    /// is waiting on an error here and a layout from Apple's model is still a layout.
    func writeHomeLayout(
        for facts: HomeLayoutFacts,
        unit: UnitPreference,
        tryClaude: Bool
    ) async -> HomeLayoutAttempt {
        let prompt = HomeLayout.prompt(for: facts, unit: unit)
        var problems: [String] = []
        if tryClaude, let claude = claudeBackend, await claude.isAvailable() {
            let name = "Claude \(ClaudeCoachModel.current.shortName)"
            do {
                let draft = try await claude.generateHomeLayout(
                    instructions: HomeLayout.instructions,
                    prompt: prompt,
                    useServerModel: true
                )
                if let layout = HomeLayout.validated(draft, facts: facts, unit: unit, modelName: name) {
                    return HomeLayoutAttempt(layout: layout, problems: problems)
                }
                problems.append("\(name): its answer had no usable cards")
            } catch {
                problems.append("\(name): \(error)")
            }
        } else if tryClaude {
            problems.append("Claude: not available in this build")
        }

        guard let apple = onDeviceBackend, await apple.isAvailable() else {
            problems.append("Apple Intelligence: not available on this device")
            return HomeLayoutAttempt(layout: nil, problems: problems)
        }
        let name = "Apple Intelligence"
        do {
            let draft: HomeLayoutDraft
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
            let layout = HomeLayout.validated(draft, facts: facts, unit: unit, modelName: name)
            if layout == nil { problems.append("\(name): its answer had no usable cards") }
            return HomeLayoutAttempt(layout: layout, problems: problems)
        } catch {
            problems.append("\(name): \(error)")
            return HomeLayoutAttempt(layout: nil, problems: problems)
        }
    }
}

/// What one request for a Home layout came to: the layout, if any model wrote a usable
/// one, and what went wrong along the way, for Home's status line and the debug sheet.
struct HomeLayoutAttempt: Sendable {
    let layout: HomeLayout?
    let problems: [String]
}
