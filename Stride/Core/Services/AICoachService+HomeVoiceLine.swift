import Foundation

// The living header's line, written by the AI Coach in the runner's voice. See
// `HomeVoiceLine` for the rules and checks.

extension AICoachService {

    /// A checked headline and line for the living header, or nil when no model answered with one that
    /// passes `HomeVoiceLine`'s checks (the header then shows the rules' own line), with
    /// every failure on the way for the log.
    ///
    /// Apple Intelligence, following the runner's AI Coach choice: Private Cloud Compute
    /// unless they chose on-device, and on-device once the daily allowance is used up.
    func writeHomeVoiceLine(
        facts: HomeFacts,
        greeting: HomeGreeting,
        voice: HomeVoice,
        unit: UnitPreference,
        provider: AIProvider
    ) async -> (line: HomeVoiceLine?, problems: [String]) {
        let instructions = HomeVoiceLine.instructions(for: voice)
        let prompt = HomeVoiceLine.prompt(facts: facts, greeting: greeting, unit: unit)
        guard let apple = onDeviceBackend, await apple.isAvailable() else {
            return (nil, ["Apple Intelligence: not available on this device"])
        }
        let name = "Apple Intelligence"
        do {
            let draft: HomeVoiceLineDraft
            do {
                draft = try await apple.generateHomeVoiceLine(
                    instructions: instructions,
                    prompt: prompt,
                    useServerModel: provider != .appleOnDevice
                )
            } catch OnDeviceCoachError.serverQuotaExceeded(_) {
                draft = try await apple.generateHomeVoiceLine(
                    instructions: instructions,
                    prompt: prompt,
                    useServerModel: false
                )
            }
            let line = HomeVoiceLine.validated(
                draft, facts: facts, greeting: greeting, voice: voice, unit: unit, modelName: name
            )
            var problems: [String] = []
            if line == nil {
                problems.append("\(name): its line failed the checks: \(draft.line)")
            } else if line?.title == nil {
                problems.append("\(name): its headline failed the checks: \(draft.title)")
            }
            return (line, problems)
        } catch {
            return (nil, ["\(name): \(error)"])
        }
    }
}
