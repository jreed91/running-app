import Foundation
import Observation

/// Home's AI-written coach tip: the cached tip and the refresh that asks for a new one.
/// See `HomeCoachTip` for the rules and checks.
///
/// The cached tip shows at once. A refresh runs when Home appears and the runner's
/// situation changed (a run, a plan edit, a finding changing) or the day turned, and
/// always on pull to refresh. A failure leaves the cached tip, or the rules' own tip.
@Observable
@MainActor
final class HomeCoachTipModel {

    private(set) var tip: HomeCoachTip? = HomeCoachTipStore.load()
    private(set) var isRefreshing = false

    /// Asks for a new tip when the cached one is stale (or always, with `force`).
    func refresh(
        force: Bool,
        service: AICoachService,
        provider: AIProvider,
        unit: UnitPreference,
        facts: HomeFacts,
        findings: [SmartCoachCard]
    ) async {
        guard !isRefreshing else { return }
        let now = facts.now
        let fingerprint = HomeCoachTip.fingerprint(facts: facts, findings: findings, unit: unit)
        guard force || (HomeCoachTip.needsRefresh(tip, fingerprint: fingerprint, now: now)
            && HomeCoachTipStore.mayAttempt(fingerprint: fingerprint, now: now)) else { return }

        HomeCoachTipStore.recordAttempt(fingerprint: fingerprint, at: now)
        isRefreshing = true
        defer { isRefreshing = false }
        // Its own task, not the caller's: pull to refresh and Home's `.task(id:)` are
        // both cancelled as Home redraws mid-request, which cancelled the model's request
        // with it ("CancellationError", 2026-12-10). Same fix as `HomeFactsModel.loadWeatherIfNeeded`.
        let result = await Task {
            await service.writeHomeCoachTip(facts: facts, findings: findings, unit: unit, provider: provider)
        }.value
        for problem in result.problems {
            AppLogger.log("Home coach tip: \(problem)", label: "ai-home", level: .error)
        }
        guard let fresh = result.tip else { return }
        HomeCoachTipStore.save(fresh)
        tip = fresh
    }
}
