import Foundation

// Home's coach tip, written by the AI Coach. See `HomeCoachTip` for the rules and checks.

extension AICoachService {

    /// A checked coach tip for Home, or nil when no model answered with one that passes
    /// `HomeCoachTip`'s checks (Home then shows the rules' own tip), with every failure on
    /// the way for the log.
    ///
    /// Apple Intelligence, following the runner's AI Coach choice: Private Cloud Compute
    /// unless they chose on-device, and on-device once the daily allowance is used up.
    func writeHomeCoachTip(
        facts: HomeLayoutFacts,
        findings: [SmartCoachCard],
        unit: UnitPreference,
        provider: AIProvider
    ) async -> (tip: HomeCoachTip?, problems: [String]) {
        let prompt = HomeCoachTip.prompt(facts: facts, findings: findings, unit: unit)
        var problems: [String] = []

        guard let apple = onDeviceBackend, await apple.isAvailable() else {
            problems.append("Apple Intelligence: not available on this device")
            return (nil, problems)
        }
        let name = "Apple Intelligence"
        let useServer = provider != .appleOnDevice
        do {
            let draft: HomeCoachTipDraft
            do {
                draft = try await apple.generateHomeCoachTip(
                    instructions: HomeCoachTip.instructions,
                    prompt: prompt,
                    useServerModel: useServer
                )
            } catch OnDeviceCoachError.serverQuotaExceeded(_) {
                draft = try await apple.generateHomeCoachTip(
                    instructions: HomeCoachTip.instructions,
                    prompt: prompt,
                    useServerModel: false
                )
            }
            let tip = HomeCoachTip.validated(draft, facts: facts, findings: findings, unit: unit, modelName: name)
            if tip == nil { problems.append("\(name): its tip failed the checks") }
            return (tip, problems)
        } catch {
            problems.append("\(name): \(error)")
            return (nil, problems)
        }
    }
}
