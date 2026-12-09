import Foundation

/// Abstraction over Apple's generative models so `AICoachService` can stay free of any
/// `FoundationModels` import and remain testable with a fake backend.
///
/// Implementations produce the *same* structured value types the cloud path parses
/// out of JSON (`AICoachStructuredResponse`, `AIWorkoutAdaptationResponse`, …), so all
/// of `AICoachService`'s downstream mapping and validation is reused unchanged. The
/// only thing that differs between the on-device and Private Cloud Compute models is
/// which model backs the session; the prompts, the `@Generable` schemas and every
/// downstream mapping are identical (Apple ships one unified API for both).
///
/// **Partial text is cumulative.** Every `onPartialText` closure below receives the
/// whole text generated so far, not the delta since the previous call, because that is
/// what `LanguageModelSession.streamResponse` yields: each element is a snapshot of the
/// growing value, not the tokens added to it. Callers assign the value they are given;
/// appending it would repeat the reply once per snapshot.
///
/// **And it is delivered on the main actor, awaited.** The closures are `@MainActor` and
/// the backend `await`s each one before pulling the next snapshot, so a caller writes
/// view state directly inside it — no `Task { @MainActor in … }` wrapper. That wrapper is
/// what the first version of this used, and it is why the text still arrived in one jump:
/// it made each update an *independent* main-actor task rather than a step of the stream,
/// so the updates queued up and SwiftUI coalesced them into a single render instead of
/// one per snapshot. Awaiting the update keeps them ordered and gives each one its own
/// pass, which is also the shape of Apple's own streaming sample.
protocol OnDeviceCoachGenerating: Sendable {

    /// Whether a model is currently usable (eligible device, Apple Intelligence enabled,
    /// model downloaded and ready). True when *either* the on-device or the Private Cloud
    /// Compute model can serve a request.
    func isAvailable() async -> Bool

    /// A short, user-facing reason no model is available, or `nil` when one is.
    func unavailableReason() async -> String?

    /// Availability and daily-quota state of the Private Cloud Compute model, or `nil`
    /// when this build/OS has no server model at all.
    ///
    /// Apple asks apps not to surface quota as a dismissible alert but as visible status,
    /// so Settings renders this rather than waiting for a request to fail.
    func serverModelStatus() async -> ServerModelStatus?

    /// Presents the system flow that lets the runner raise their daily PCC allowance
    /// (an iCloud+ upgrade). Only meaningful when
    /// `ServerModelStatus.canRequestLimitIncrease` is true.
    @MainActor
    func presentLimitIncrease()

    /// - Parameter onPartialText: the coach's summary **as written so far**, delivered
    ///   repeatedly while the model generates. Each call supersedes the last, so a UI
    ///   assigns it rather than appending — see the note on `OnDeviceCoachGenerating`.
    func generateCoachInsight(
        instructions: String,
        prompt: String,
        useServerModel: Bool,
        onPartialText: @escaping @MainActor @Sendable (String) -> Void
    ) async throws -> AICoachStructuredResponse

    func generateWorkoutAdaptation(
        instructions: String,
        prompt: String,
        useServerModel: Bool
    ) async throws -> AIWorkoutAdaptationResponse

    /// - Parameter onPartialText: every per-workout explanation completed so far, one
    ///   per line, superseded on each call.
    func generatePlanAdaptation(
        instructions: String,
        prompt: String,
        useServerModel: Bool,
        onPartialText: @escaping @MainActor @Sendable (String) -> Void
    ) async throws -> AIWorkoutPlanAdaptationResponse

    /// - Parameter onPartialText: the reply as written so far, superseded on each call.
    ///   The chat bubble renders this directly, which is the whole point of streaming it:
    ///   a coaching answer takes seconds to generate and the runner is watching.
    func generateChatReply(
        instructions: String,
        context: String,
        messages: [AIProviderChatMessage],
        useServerModel: Bool,
        onPartialText: @escaping @MainActor @Sendable (String) -> Void
    ) async throws -> String

    /// `generateCoachInsight` with read-only tools over `lookup`, so the read can compare
    /// this run with older ones the prompt does not carry. Nil `lookup` means no tools.
    func generateCoachInsight(
        instructions: String,
        prompt: String,
        lookup: CoachLookup?,
        useServerModel: Bool,
        onPartialText: @escaping @MainActor @Sendable (String) -> Void
    ) async throws -> AICoachStructuredResponse

    /// `generateChatReply` with read-only tools over `lookup`, so the coach can look up
    /// runs, weekly totals and plan sessions a question needs. Nil `lookup` means no tools.
    func generateChatReply(
        instructions: String,
        context: String,
        messages: [AIProviderChatMessage],
        lookup: CoachLookup?,
        useServerModel: Bool,
        onPartialText: @escaping @MainActor @Sendable (String) -> Void
    ) async throws -> String

    /// Rewrites the dashboard's Coach Tips in the model's own words — one draft per tip
    /// in `prompt`, unchecked. `CoachTipRewriter.validated(_:for:)` decides which of them
    /// are safe to show.
    func generateCoachTips(
        instructions: String,
        prompt: String,
        useServerModel: Bool
    ) async throws -> [CoachTipDraft]

    /// Writes the Progress tab's week in review from the facts in `prompt`, unchecked.
    /// `WeekReview.validated(_:for:unit:)` decides whether it is safe to show.
    func generateWeekReview(
        instructions: String,
        prompt: String,
        useServerModel: Bool
    ) async throws -> WeekReviewDraft

    /// Writes the race hub's race plan from the facts in `prompt`, unchecked.
    /// `RaceBriefing.validated(_:for:unit:)` decides whether it is safe to show.
    func generateRaceBriefing(
        instructions: String,
        prompt: String,
        useServerModel: Bool
    ) async throws -> RaceBriefingDraft

    /// Picks, orders and headlines Home's cards and writes its note, unchecked.
    /// `HomeLayout.validated(_:facts:unit:modelName:calendar:)` decides what is shown.
    func generateHomeLayout(
        instructions: String,
        prompt: String,
        useServerModel: Bool
    ) async throws -> HomeLayoutDraft

    /// Writes Home's coach tip from the facts and findings in `prompt`, unchecked.
    /// `HomeCoachTip.validated(_:facts:findings:unit:modelName:calendar:)` decides
    /// whether it is safe to show.
    func generateHomeCoachTip(
        instructions: String,
        prompt: String,
        useServerModel: Bool
    ) async throws -> HomeCoachTipDraft
}

extension OnDeviceCoachGenerating {
    /// Backends without tool calling (test fakes) answer from the prompt alone.
    func generateCoachInsight(
        instructions: String,
        prompt: String,
        lookup: CoachLookup?,
        useServerModel: Bool,
        onPartialText: @escaping @MainActor @Sendable (String) -> Void
    ) async throws -> AICoachStructuredResponse {
        try await generateCoachInsight(
            instructions: instructions,
            prompt: prompt,
            useServerModel: useServerModel,
            onPartialText: onPartialText
        )
    }

    func generateChatReply(
        instructions: String,
        context: String,
        messages: [AIProviderChatMessage],
        lookup: CoachLookup?,
        useServerModel: Bool,
        onPartialText: @escaping @MainActor @Sendable (String) -> Void
    ) async throws -> String {
        try await generateChatReply(
            instructions: instructions,
            context: context,
            messages: messages,
            useServerModel: useServerModel,
            onPartialText: onPartialText
        )
    }

    /// Backends without a server model (older OSes, test fakes) report no status, which
    /// the UI reads as "nothing to say about Private Cloud Compute".
    func serverModelStatus() async -> ServerModelStatus? { nil }

    @MainActor
    func presentLimitIncrease() {}

    /// Backends that do not write tips leave the hard-coded copy in place, which is what
    /// the dashboard shows whenever this throws.
    func generateCoachTips(
        instructions: String,
        prompt: String,
        useServerModel: Bool
    ) async throws -> [CoachTipDraft] {
        throw OnDeviceCoachError.unavailable
    }

    /// Backends that do not write reviews leave the card on its own plain sentence.
    func generateWeekReview(
        instructions: String,
        prompt: String,
        useServerModel: Bool
    ) async throws -> WeekReviewDraft {
        throw OnDeviceCoachError.unavailable
    }

    /// Backends that do not write Home's tip leave the rules' own tip on screen.
    func generateHomeCoachTip(
        instructions: String,
        prompt: String,
        useServerModel: Bool
    ) async throws -> HomeCoachTipDraft {
        throw OnDeviceCoachError.unavailable
    }

    /// Backends that do not arrange Home leave it on its cached or classic layout.
    func generateHomeLayout(
        instructions: String,
        prompt: String,
        useServerModel: Bool
    ) async throws -> HomeLayoutDraft {
        throw OnDeviceCoachError.unavailable
    }

    /// Backends that do not write briefings leave the race hub without the card.
    func generateRaceBriefing(
        instructions: String,
        prompt: String,
        useServerModel: Bool
    ) async throws -> RaceBriefingDraft {
        throw OnDeviceCoachError.unavailable
    }
}

// MARK: - Server model status

/// A snapshot of the Private Cloud Compute model's availability and daily quota, in
/// plain value types so views and `AICoachService` never import `FoundationModels`.
struct ServerModelStatus: Sendable, Equatable {

    /// Mirrors `PrivateCloudComputeLanguageModel.Availability`. PCC only runs on devices
    /// that support Apple Intelligence, and `systemNotReady` additionally covers the
    /// entitlement not being granted to the signing account.
    enum Availability: Sendable, Equatable {
        case available
        case deviceNotEligible
        case systemNotReady
        case unknownReason
    }

    /// Mirrors `PrivateCloudComputeLanguageModel.QuotaUsage.Status`. The daily allowance
    /// is Apple's, not the app's — there is no token cost to the developer.
    enum Quota: Sendable, Equatable {
        case belowLimit(approachingLimit: Bool)
        case limitReached
    }

    var availability: Availability
    var quota: Quota
    /// When the daily allowance refreshes. `nil` when unknown, or when the runner is well
    /// below their limit.
    var resetDate: Date?
    /// Whether the system offers an upgrade path worth surfacing a button for.
    var canRequestLimitIncrease: Bool

    // Deliberately no `contextSize`: `PrivateCloudComputeLanguageModel.contextSize` is
    // `nonisolated(nonsending) var { get async throws }`, so reading it needs an isolated
    // caller plus `try await`. Nothing here shows a token count to a runner, so carrying
    // it would mean threading async-throws through this whole snapshot for a number that
    // never reaches the screen.

    var isAvailable: Bool { availability == .available }

    var isLimitReached: Bool { quota == .limitReached }

    var isApproachingLimit: Bool {
        if case .belowLimit(let approaching) = quota { return approaching }
        return false
    }

    /// A short status line, or `nil` when there is nothing a runner needs to know.
    var quotaMessage: String? {
        switch quota {
        case .limitReached:
            return String(
                localized: "Daily Private Cloud Compute limit reached",
                comment: "AI coach quota status"
            )
        case .belowLimit(let approaching):
            guard approaching else { return nil }
            return String(
                localized: "Nearing today's Private Cloud Compute limit",
                comment: "AI coach quota status"
            )
        }
    }
}

enum OnDeviceCoachError: Error {
    case unavailable
    case emptyResponse
    case malformedResponse
    /// The runner used up their daily Private Cloud Compute allowance. Carries the refresh
    /// date when the framework knows it. Deliberately *not* folded into `unavailable`:
    /// the on-device model is still there, but the runner asked for the server model and
    /// should be told why they did not get it.
    case serverQuotaExceeded(resetDate: Date?)
}

/// Builds the default backend when the framework is present, otherwise `nil`.
/// `AICoachService` treats `nil` as "Apple Intelligence unsupported" and falls back.
enum OnDeviceCoachFactory {
    static func makeDefault() -> (any OnDeviceCoachGenerating)? {
        #if canImport(FoundationModels)
        return FoundationModelsCoachBackend()
        #else
        return nil
        #endif
    }

    /// The backend for `AIProvider.claude`: the same Foundation Models backend, with every
    /// request on Claude. `nil` where the framework is missing, like `makeDefault()`.
    static func makeClaude() -> (any OnDeviceCoachGenerating)? {
        #if canImport(FoundationModels)
        return FoundationModelsCoachBackend(usesClaude: true)
        #else
        return nil
        #endif
    }
}
