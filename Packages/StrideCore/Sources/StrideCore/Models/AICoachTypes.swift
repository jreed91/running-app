import Foundation

// The coach insight types a run stores (RunWorkout.aiInsightData, aiReaction). In StrideCore
// because the SwiftData models in StrideData persist them; the coach service stays in the app.

/// A runner's thumbs-up/down on a coach insight.
///
/// Lives here rather than inside the run-summary view because it is persisted on the
/// run (N22): the row used to write to view state that nothing read, so the rating
/// vanished the moment the screen was dismissed.
public enum AICoachReaction: String, Codable, Sendable {
    case up
    case down
}

public struct AICoachInsight: Codable, Sendable {
    public let headline: String
    public let summary: String
    public let fullAnalysis: String?
    public let confidence: Int
    public let evidence: [AICoachEvidenceItem]
    public let actionItems: [AICoachActionItem]
    public let focusAreas: [String]
    public let nextWorkoutSuggestion: String
    public let nextWorkoutRationale: String?
    public let apiReady: Bool

    public init(
        headline: String,
        summary: String,
        fullAnalysis: String?,
        confidence: Int,
        evidence: [AICoachEvidenceItem],
        actionItems: [AICoachActionItem],
        focusAreas: [String],
        nextWorkoutSuggestion: String,
        nextWorkoutRationale: String?,
        apiReady: Bool
    ) {
        self.headline = headline
        self.summary = summary
        self.fullAnalysis = fullAnalysis
        self.confidence = confidence
        self.evidence = evidence
        self.actionItems = actionItems
        self.focusAreas = focusAreas
        self.nextWorkoutSuggestion = nextWorkoutSuggestion
        self.nextWorkoutRationale = nextWorkoutRationale
        self.apiReady = apiReady
    }
}

public struct AICoachEvidenceItem: Codable, Hashable, Sendable {
    public let label: String
    public let value: String
    public let delta: String?
    public let tone: String

    public init(label: String, value: String, delta: String?, tone: String) {
        self.label = label
        self.value = value
        self.delta = delta
        self.tone = tone
    }
}

extension AICoachEvidenceItem {
    /// This item without its delta when the delta only repeats the value's numbers.
    ///
    /// The instructions already say never to repeat the value as its delta, and the model
    /// still wrote "4 seconds" over "-4s" for a pace-vs-usual stat, so the tile showed the
    /// same figure twice. Compared on the digits alone, so "4 seconds" and "-4s" match while
    /// "5:10/km" and "-0:12" do not.
    public func droppingEchoedDelta() -> AICoachEvidenceItem {
        guard let delta else { return self }
        let deltaNumbers = Self.numbers(in: delta)
        guard !deltaNumbers.isEmpty, deltaNumbers == Self.numbers(in: value) else { return self }
        return AICoachEvidenceItem(label: label, value: value, delta: nil, tone: tone)
    }

    private static func numbers(in text: String) -> [String] {
        text
            .split { !($0.isNumber || $0 == ":" || $0 == ".") }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ":.")) }
            .filter { !$0.isEmpty }
    }
}

public struct AICoachActionItem: Codable, Hashable, Sendable {
    public let title: String
    public let detail: String
    public let priority: String
    public let metric: String?
    public let tone: String?

    public init(title: String, detail: String, priority: String, metric: String?, tone: String?) {
        self.title = title
        self.detail = detail
        self.priority = priority
        self.metric = metric
        self.tone = tone
    }
}

