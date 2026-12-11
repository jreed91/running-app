import Foundation
import Observation

/// The living header's AI-written line: the cached line and the refresh that asks for a
/// new one. See `HomeVoiceLine` for the rules and checks.
///
/// The cached line shows at once when it still fits (same day, moment, voice and
/// situation); otherwise the rules' line shows until a new one passes its checks.
@Observable
@MainActor
final class HomeVoiceLineModel {

    private(set) var line: HomeVoiceLine? = HomeVoiceLineStore.load()
    private(set) var isRefreshing = false
    /// The request has run past `slowAfter`: the header gives up waiting and shows the
    /// rules' words; the AI's still cross-fade in if they arrive.
    private(set) var isSlow = false

    /// How long the header shows its placeholder before the rules' words.
    static let slowAfter: Duration = .seconds(8)

    /// What the header draws for `fingerprint` now: the AI's words, the placeholder while
    /// they are on their way, or the rules'. See `HomeVoiceLine.display`.
    func display(fingerprint: String, now: Date = Date()) -> HomeVoiceLineDisplay {
        HomeVoiceLine.display(
            cached: line,
            fingerprint: fingerprint,
            now: now,
            isRefreshing: isRefreshing,
            mayAttempt: HomeVoiceLineStore.mayAttempt(fingerprint: fingerprint, now: now),
            isSlow: isSlow
        )
    }

    /// Asks for a new line when the cached one doesn't fit (or always, with `force`).
    func refresh(
        force: Bool,
        service: AICoachService,
        provider: AIProvider,
        unit: UnitPreference,
        voice: HomeVoice,
        facts: HomeFacts,
        greeting: HomeGreeting
    ) async {
        guard !isRefreshing else { return }
        let now = facts.now
        let fingerprint = HomeVoiceLine.fingerprint(facts: facts, greeting: greeting, voice: voice, unit: unit)
        guard force || (HomeVoiceLine.needsRefresh(line, fingerprint: fingerprint, now: now)
            && HomeVoiceLineStore.mayAttempt(fingerprint: fingerprint, now: now)) else { return }

        HomeVoiceLineStore.recordAttempt(fingerprint: fingerprint, at: now)
        isRefreshing = true
        isSlow = false
        defer { isRefreshing = false }
        let slowTimer = Task { [weak self] in
            try? await Task.sleep(for: Self.slowAfter)
            guard !Task.isCancelled, let self, self.isRefreshing else { return }
            self.isSlow = true
        }
        defer { slowTimer.cancel() }
        // Its own task, not the caller's: SwiftUI cancels Home's `.task(id:)` and pull to
        // refresh as Home redraws, which would cancel the model's request with it. Same
        // fix as `HomeCoachTipModel.refresh`.
        let result = await Task {
            await service.writeHomeVoiceLine(
                facts: facts, greeting: greeting, voice: voice, unit: unit, provider: provider
            )
        }.value
        for problem in result.problems {
            AppLogger.log("Home voice line: \(problem)", label: "ai-home", level: .error)
        }
        guard let fresh = result.line else { return }
        HomeVoiceLineStore.save(fresh)
        line = fresh
    }
}
