import SwiftUI
import SwiftData

struct AICoachChatView: View {
    private let workoutContext: RunWorkout?
    private let initialPrompt: String?

    @Environment(AppSettings.self) private var appSettings
    @Environment(AppContainer.self) private var container
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    /// How many recent runs the coach prompt summarises. Also the fetch limit below —
    /// the prompt is the only consumer of more than the newest run.
    private static let promptRunCount = 8

    /// Newest runs only. This used to fetch the entire runs table on every open of the
    /// chat, for a prompt that reads eight of them (D6).
    ///
    /// Nothing here needs a true total: the header's "Runs" count is only rendered when
    /// there is no latest run at all, which means this fetch came back empty.
    static var recentRunsDescriptor: FetchDescriptor<RunWorkout> {
        // Runs only (N38): the coach is being asked about training, and a walk taking one
        // of the eight prompt slots costs the model a run it would otherwise have read.
        // `light`: the prompt reads numbers, the feel and the planned session, never a
        // route or a sample series (PR #593).
        RunWorkout.light(RunWorkout.runsOnlyDescriptor(
            sortBy: [SortDescriptor(\RunWorkout.date, order: .reverse)],
            fetchLimit: promptRunCount
        ))
    }

    @Query(AICoachChatView.recentRunsDescriptor)
    private var recentRuns: [RunWorkout]

    @Query(
        filter: #Predicate<TrainingPlan> { $0.isActive },
        sort: \TrainingPlan.createdAt, order: .reverse
    )
    private var activePlans: [TrainingPlan]

    /// The newest strength sessions, for the coach's strength block
    /// (`StrengthCoachContext`): enough to cover its four-week lookback.
    @Query(AICoachChatView.recentStrengthDescriptor)
    private var recentStrength: [StrengthWorkout]

    static var recentStrengthDescriptor: FetchDescriptor<StrengthWorkout> {
        var descriptor = FetchDescriptor<StrengthWorkout>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = 12
        return descriptor
    }

    /// Read for the runner's experience, which sets how plainly or technically the coach
    /// words its replies (`CoachVoice`). Newest first, the order the app root reads.
    @Query(sort: \UserProfile.updatedAt, order: .reverse)
    private var profiles: [UserProfile]

    @State private var messages: [AICoachChatMessage] = []
    @State private var draft = ""
    /// The coach's reply as it is written, shown in a live bubble until the finished
    /// message is appended to `messages`. `.waiting` while the model has produced nothing
    /// yet, which is the only stretch the typing dots still cover. See `CoachReplyStream`.
    @State private var replyStream: CoachReplyStream = .idle
    @State private var didSendInitialPrompt = false
    /// This morning's readiness (B7), so "should I rest tomorrow?" is answered from the
    /// runner's HRV, resting heart rate and sleep, not only from their run log. `nil`
    /// until the Health read returns, and when there is nothing in Health to score.
    @State private var readiness: RecoveryReadiness?
    @FocusState private var isComposerFocused: Bool

    init(workout: RunWorkout? = nil, initialPrompt: String? = nil) {
        self.workoutContext = workout
        self.initialPrompt = initialPrompt
    }

    private var latestRun: RunWorkout? { workoutContext ?? recentRuns.first }
    private var activePlan: TrainingPlan? { activePlans.first }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: AppSpacing.lg) {
                        contextHeader
                        ForEach(messages) { message in
                            messageRow(message)
                        }
                        switch replyStream {
                        case .idle:
                            EmptyView()
                        case .waiting:
                            typingRow
                        case .streaming(let text):
                            streamingReplyRow(text)
                        }
                    }
                    .padding(.horizontal, AppSpacing.lg)
                    .padding(.top, AppSpacing.smPlus)
                    .padding(.bottom, 18)
                }
                .scrollDismissesKeyboard(.interactively)
                // A transcript follows its newest line, and that is a property of the
                // scroll view rather than an event to react to. This replaces a
                // `ScrollViewReader` and two `onChange` handlers that chased it by hand
                // (U7) — and chased it a step behind, because they fired on the *counts*
                // changing, so a long reply that grew the last bubble after it was
                // appended, or a keyboard that shrank the container, moved the bottom of
                // the transcript out of view with nothing left to trigger a correction.
                // The anchor covers all three, since each one is a size change.
                //
                // `initialOffset` is deliberately left alone: the top of the context
                // header is still what opens, because on a fresh chat it is the only
                // thing there is to read.
                .defaultScrollAnchor(.bottom, for: .sizeChanges)

                quickReplies
                composer
            }
            .background(Color.surfacePrimary)
            .navigationTitle("Coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Image(systemName: "sparkles")
                        .font(.dsSubhead.weight(.bold))
                        .foregroundStyle(.brand)
                        // On-device generation can take a few seconds with no other sign
                        // that anything is happening; the glyph that represents the coach
                        // is the natural place to say "thinking".
                        .symbolEffect(.variableColor.iterative, isActive: replyStream.isActive)
                        .frame(width: 36, height: 36)
                        .background(.surfaceSecondary, in: Circle())
                        // Decoration, not a control — it reads as "sparkles" otherwise.
                        .accessibilityHidden(true)
                }
            }
            .task {
                // Read first so the opening reply already has it.
                await loadReadiness()
                await sendInitialPromptIfNeeded()
            }
        }
    }

    private var contextHeader: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            HStack(spacing: AppSpacing.smPlus) {
                coachAvatar(size: 42)
                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                    Text("AI COACH")
                        .strideEyebrow()
                        .foregroundStyle(.textSecondary)
                    Text(contextSubtitle)
                        .font(.dsFootnote)
                        .foregroundStyle(.textSecondary)
                }
                Spacer()
                readinessBadge
            }

            Text("Ask about your last run, your plan, recovery or pacing, or ask the coach to change this week's plan, like adding an interval run. Answers stay grounded in your recent data.")
                .font(.dsSubhead)
                .foregroundStyle(.textSecondary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(AppSpacing.lg)
        .strideCard(cornerRadius: AppRadius.lg)
    }

    /// The shared tag: the state shows in the glyph and the word stays readable, rather
    /// than warning-coloured capitals on a warning tint.
    private var readinessBadge: some View {
        let isReady = appSettings.aiInsightsEnabled && hasAIKey
        return StrideTag(
            isReady ? String(localized: "Ready") : String(localized: "Set up"),
            systemImage: isReady ? "checkmark.circle.fill" : "exclamationmark.circle.fill",
            iconTint: isReady ? .success : .warning
        )
    }

    private var quickReplies: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AppSpacing.sm) {
                ForEach(quickReplyPrompts, id: \.self) { prompt in
                    Button {
                        Task { await send(prompt) }
                    } label: {
                        Text(prompt)
                            .foregroundStyle(.brandText)
                    }
                    .buttonStyle(.strideChip())
                }
            }
            .padding(.horizontal, AppSpacing.lg)
            .padding(.vertical, AppSpacing.sm)
        }
        .background(Color.surfacePrimary)
    }

    private var composer: some View {
        HStack(spacing: AppSpacing.smPlus) {
            StrideIcon(name: .sparkles, size: 16, color: .brand, strokeWeight: 2.2)

            TextField("Ask your coach...", text: $draft, axis: .vertical)
                .font(.dsSubhead)
                .lineLimit(1...4)
                .focused($isComposerFocused)
                .submitLabel(.send)
                .onSubmit {
                    Task { await send(draft) }
                }

            Button {
                Task { await send(draft) }
            } label: {
                Image(systemName: "arrow.up")
                    .font(.dsSubhead.weight(.bold))
                    .foregroundStyle(canSendDraft ? Color.onFill : Color.secondary)
                    .frame(width: 32, height: 32)
                    .background {
                        if canSendDraft {
                            Circle().fill(.route)
                        } else {
                            Circle().fill(.surfaceTertiary)
                        }
                    }
            }
            .buttonStyle(.plain)
            .disabled(!canSendDraft || replyStream.isActive)
            .accessibilityLabel("Send message")
        }
        .padding(.leading, AppSpacing.lg)
        .padding(.trailing, AppSpacing.smPlus)
        .padding(.vertical, AppSpacing.smPlus)
        .background(.surfaceSecondary, in: Capsule())
        .overlay(Capsule().strokeBorder(.cardStroke, lineWidth: 1))
        .padding(.horizontal, AppSpacing.lg)
        .padding(.bottom, AppSpacing.md)
        .background(Color.surfacePrimary)
    }

    private func messageRow(_ message: AICoachChatMessage) -> some View {
        HStack(alignment: .top, spacing: AppSpacing.smPlus) {
            if message.sender == .coach {
                coachAvatar(size: 36)
            } else {
                Spacer(minLength: 44)
            }

            VStack(alignment: message.sender == .coach ? .leading : .trailing, spacing: AppSpacing.sm) {
                if message.sender == .coach {
                    coachBubbleHeader(message)
                }

                // `CoachText`, not `Text`: a reply with a list in it is a list, and
                // the single-`Text` version showed every marker after the first line
                // as a literal `- ` in the middle of a sentence (see `CoachMarkdown`).
                CoachText(message.text)
                    .font(.dsSubhead)
                    .lineSpacing(3)
                    .foregroundStyle(.primary)

                if !message.metrics.isEmpty {
                    metricGrid(message.metrics)
                }

                if let planChange = message.planChange {
                    CoachPlanChangeCard(change: planChange)
                }

                // The setup and fallback replies both send the runner to Settings; take
                // them there rather than leaving them to find the tab.
                if message.sender == .coach, message.status == .setupNeeded {
                    Button("Open Settings") { openCoachSettings() }
                        .buttonStyle(.strideButton(.secondary, compact: true, fullWidth: false))
                }
            }
            .padding(AppSpacing.mdPlus)
            .background {
                if message.sender == .coach {
                    bubbleShape(for: message).fill(.surfaceSecondary)
                        .overlay(bubbleShape(for: message).strokeBorder(.cardStroke, lineWidth: 1))
                } else {
                    // A brand tint, not the route: the route means progress or go, and
                    // the runner's own words are neither.
                    bubbleShape(for: message).fill(Color.brand.opacity(0.14))
                        .overlay(bubbleShape(for: message).strokeBorder(Color.brand.opacity(0.22), lineWidth: 1))
                }
            }
            .frame(maxWidth: 310, alignment: message.sender == .coach ? .leading : .trailing)

            if message.sender == .coach {
                Spacer(minLength: 20)
            }
        }
    }

    /// The coach's bubble while the reply is still being written.
    ///
    /// Built from `messageRow` rather than duplicating the bubble: the live text and the
    /// finished message are the same thing at two moments, so when the reply lands the
    /// bubble does not visibly change shape, position or typography — the text simply
    /// stops growing. The metrics and status badge are left off here and applied when the
    /// message is appended, because whether this is the opening reply is not known until
    /// it is.
    private func streamingReplyRow(_ text: String) -> some View {
        messageRow(
            AICoachChatMessage(
                sender: .coach,
                text: text,
                metrics: [],
                status: nil
            )
        )
    }

    private var typingRow: some View {
        HStack(alignment: .top, spacing: AppSpacing.smPlus) {
            coachAvatar(size: 36)
            CoachTypingDots()
                .padding(AppSpacing.mdPlus)
                .background(
                    .surfaceSecondary,
                    in: UnevenRoundedRectangle(
                        topLeadingRadius: AppRadius.micro,
                        bottomLeadingRadius: AppRadius.lg,
                        bottomTrailingRadius: AppRadius.lg,
                        topTrailingRadius: AppRadius.lg
                    )
                )
                .accessibilityElement()
                .accessibilityLabel(Text("Coach is writing"))
            Spacer(minLength: 20)
        }
    }

    private func coachBubbleHeader(_ message: AICoachChatMessage) -> some View {
        HStack(spacing: AppSpacing.xsPlus) {
            Text("Coach")
                .font(.dsFootnote.weight(.bold))
            if let status = message.status {
                StrideTag(status.title, systemImage: status.systemImage, iconTint: status.color)
            }
        }
    }

    private func metricGrid(_ metrics: [AICoachMiniMetric]) -> some View {
        HStack(spacing: AppSpacing.xsPlus) {
            ForEach(metrics) { metric in
                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                    Text(metric.label)
                        .strideEyebrow()
                        .foregroundStyle(.textSecondary)
                    HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
                        Text(metric.value)
                            .font(.dsSubhead.weight(.bold).monospacedDigit())
                        if let delta = metric.delta {
                            Text(delta)
                                .font(.dsCaption2.weight(.bold).monospacedDigit())
                                .foregroundStyle(metric.tone)
                        }
                    }
                }
                .padding(.horizontal, AppSpacing.smPlus)
                .padding(.vertical, 7)
                .background(.surfaceTertiary, in: RoundedRectangle(cornerRadius: AppRadius.sm))
            }
        }
    }

    private func coachAvatar(size: CGFloat) -> some View {
        // A brand-tinted disc, not the route: an avatar is decoration, and the route
        // means progress or go.
        ZStack {
            Circle().fill(Color.brand.opacity(0.12))
            StrideIcon(name: .sparkles, size: size * 0.42, color: .brandText, strokeWeight: 2.2)
        }
        .frame(width: size, height: size)
    }

    private func bubbleShape(for message: AICoachChatMessage) -> some InsettableShape {
        UnevenRoundedRectangle(
            topLeadingRadius: message.sender == .coach ? AppRadius.micro : AppRadius.lg,
            bottomLeadingRadius: AppRadius.lg,
            bottomTrailingRadius: message.sender == .coach ? AppRadius.lg : AppRadius.micro,
            topTrailingRadius: AppRadius.lg
        )
    }

    /// Closes the chat and opens Settings, where the AI Coach toggle and model picker live.
    private func openCoachSettings() {
        container.appNavigation.openSettings()
        // The chat can sit on the post-run review sheet; close that too, or Settings opens
        // underneath it.
        container.pendingReviewWorkout = nil
        dismiss()
    }

    @MainActor
    private func send(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !replyStream.isActive else { return }

        withAnimation(AppAnimation.snappy) {
            messages.append(
                AICoachChatMessage(
                    sender: .runner,
                    text: trimmed,
                    metrics: [],
                    status: nil
                )
            )
        }
        draft = ""

        guard appSettings.aiInsightsEnabled, hasAIKey else {
            let setupText = "Turn on AI Coach in Settings to chat with \(appSettings.aiProvider.localizedName)."
            messages.append(
                AICoachChatMessage(
                    sender: .coach,
                    text: setupText,
                    metrics: [],
                    status: .setupNeeded
                )
            )
            return
        }

        replyStream.begin()
        defer { replyStream.finish() }

        // The metric chips and status badge summarize the run the conversation
        // opened on. They belong to the first coach reply only — repeating them on
        // every answer implies each reply is freshly grounded in that same data.
        let isOpeningReply = !messages.contains { $0.sender == .coach }

        // Where the coach leaves a plan change the runner asked for. Only with a plan to
        // change: without one the tool could only ever say no, and costs tokens to say it.
        let planChanges = activePlan.map {
            CoachPlanChangeDesk(plan: PlanChangeApplier.snapshot(of: $0), unit: appSettings.unitPreference)
        }
        var lookup = CoachLookup.make(
            context: modelContext,
            plan: activePlan,
            unit: appSettings.unitPreference
        )
        lookup.planChanges = planChanges

        do {
            let reply = try await container.aiCoachService.chatWithProvider(
                provider: appSettings.aiProvider,
                context: coachContext,
                messages: providerMessages,
                fitnessLevel: profiles.first?.fitnessLevel,
                // The eight runs in `coachContext` answer most questions; the lookup lets
                // the coach fetch the rest ("my last five easy runs") when one needs it.
                lookup: lookup,
                onPartialText: { text in
                    // Assigned directly: the closure is `@MainActor` and the backend
                    // awaits it, so this is a step of the stream rather than a task
                    // racing it.
                    replyStream.receive(text)
                }
            )
            withAnimation(AppAnimation.snappy) {
                messages.append(
                    AICoachChatMessage(
                        sender: .coach,
                        text: reply,
                        metrics: isOpeningReply ? openingMetrics : [],
                        status: isOpeningReply ? openingStatus : nil,
                        planChange: planChanges?.takeProposal()
                    )
                )
            }
        } catch {
            withAnimation(AppAnimation.snappy) {
                messages.append(
                    AICoachChatMessage(
                        sender: .coach,
                        text: Self.failureText(for: error, provider: appSettings.aiProvider),
                        metrics: [],
                        status: .setupNeeded
                    )
                )
            }
        }
    }

    /// Hitting the daily Private Cloud Compute allowance is not a setup problem, and
    /// telling a runner to go and enable Apple Intelligence — which is already on — sends
    /// them somewhere that cannot help. Name the real cause and, when the framework knows
    /// it, when the allowance comes back.
    ///
    /// Only an unavailable model is a setup problem. Anything else (a request the model
    /// turned down, a prompt it could not fit) used to be reported as "make sure Apple
    /// Intelligence is enabled" too, which sent the runner to a setting already on (P2.5).
    private static func failureText(for error: any Error, provider: AIProvider) -> String {
        switch error as? OnDeviceCoachError {
        case .serverQuotaExceeded(let resetDate):
            guard let resetDate else {
                return String(
                    localized: "You have used today's Private Cloud Compute requests. They refresh daily — or switch to the on-device model in Settings to keep going now.",
                    comment: "Coach chat error when the daily Private Cloud Compute allowance is used up"
                )
            }
            let refresh = resetDate.formatted(date: .omitted, time: .shortened)
            return String(
                localized: "You have used today's Private Cloud Compute requests. They refresh at \(refresh) — or switch to the on-device model in Settings to keep going now.",
                comment: "Coach chat error when the daily Private Cloud Compute allowance is used up; the time it refreshes"
            )
        case .unavailable:
            return String(
                localized: "I could not reach \(provider.localizedName). Make sure Apple Intelligence is enabled on this device, then try again.",
                comment: "Coach chat error when the model is unavailable; the model's name"
            )
        default:
            return String(
                localized: "I couldn't answer that one. Try asking again, or in fewer words.",
                comment: "Coach chat error for a failed reply when the model itself is available"
            )
        }
    }

    @MainActor
    private func sendInitialPromptIfNeeded() async {
        guard !didSendInitialPrompt else { return }
        didSendInitialPrompt = true
        guard let prompt = initialPrompt?.trimmingCharacters(in: .whitespacesAndNewlines),
              !prompt.isEmpty else {
            return
        }
        await send(prompt)
    }

    private var canSendDraft: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The recent real exchange, without setup and failure notices (P2.5).
    private var providerMessages: [AIProviderChatMessage] {
        CoachChatTranscript.providerMessages(from: messages.map { message in
            CoachChatTranscript.Entry(
                isCoach: message.sender == .coach,
                text: message.text,
                isNotice: message.status == .setupNeeded
            )
        })
    }

    private var hasAIKey: Bool {
        // Apple's on-device / Private Cloud Compute models need no key.
        appSettings.hasAICredentials
    }

    private var contextSubtitle: String {
        if let latestRun {
            // "After long run", not "After long run run".
            let type = latestRun.intendedWorkoutType
            let name = type.localizedName.lowercased()
            return type == .longRun || type == .race ? "After \(name)" : "After \(name) run"
        } else if let activePlan {
            return "\(activePlan.displayTitle) plan context"
        } else {
            return "Plan and workout context"
        }
    }

    private var quickReplyPrompts: [String] {
        [
            "Add an interval run this week",
            "Adjust this week",
            "Why was effort high?",
            "Show last 5 easy runs",
            "Should I rest tomorrow?"
        ]
    }

    /// Reads last night's recovery from Health and scores it against four weeks of runs.
    ///
    /// Its own fetch rather than `recentRuns`: the load component compares seven days to
    /// twenty-eight, and the eight runs the prompt lists would make an ordinary week look
    /// like a spike.
    private func loadReadiness() async {
        let now = Date()
        let readings = await container.healthKitRepository.fetchRecoveryReadings(
            endingAt: now,
            baselineDays: RecoveryReadiness.baselineDays
        )
        guard !readings.isEmpty else { return }
        let cutoff = now.addingTimeInterval(-Double(RecoveryReadiness.baselineDays) * 86_400)
        // Numbers only: the load ratio reads dates and durations.
        let descriptor = RunWorkout.summary(
            FetchDescriptor<RunWorkout>(predicate: #Predicate { $0.date > cutoff })
        )
        let runs = (try? modelContext.fetch(descriptor)) ?? []
        readiness = RecoveryReadiness.evaluate(readings: readings, runs: runs, now: now)
    }

    private var coachContext: String {
        let unit = appSettings.unitPreference
        let selectedRun = latestRun.map { run in
            """
            Current workout context:
            Date: \(run.date.formatted(date: .abbreviated, time: .shortened))
            Type: \(run.intendedWorkoutType.displayName)
            Distance: \(run.distanceMeters.distanceString(unit: unit))
            Duration: \(run.durationSeconds.durationString)
            Average pace: \(run.averagePaceSecondsPerKm.paceString(unit: unit))
            Average heart rate: \(run.averageHeartRate.map { "\(Int($0.rounded())) bpm" } ?? "n/a")
            Max heart rate: \(run.maxHeartRate.map { "\(Int($0.rounded())) bpm" } ?? "n/a")
            How it felt: \(run.feel?.promptDescription ?? "not rated")
            Notes: \(run.notes ?? "none")
            """
        } ?? "Current workout context: none selected."

        let planContext = activePlan.map { AICoachService.planContext(for: $0) } ?? "Active plan: none."

        let recent = recentRuns
            .prefix(Self.promptRunCount)
            .map { run in
                let hr = run.averageHeartRate.map { "\(Int($0.rounded())) bpm" } ?? "n/a"
                return "\(run.date.formatted(date: .abbreviated, time: .omitted)) | \(run.intendedWorkoutType.displayName) | \(run.distanceMeters.distanceString(unit: unit)) | \(run.averagePaceSecondsPerKm.paceString(unit: unit)) | avg HR \(hr)\(RunFeelSignal.historySuffix(for: run.feel))"
            }
            .joined(separator: "\n")

        let recovery = readiness?.promptSummary ?? "Readiness this morning: no Health data."

        let weekStrength = (activePlan?.currentWeek?.workouts ?? []).filter { $0.workoutType == .strength }
        let strength = StrengthCoachContext.summary(
            sessions: recentStrength.map { $0.sessionLog(unit: unit) },
            plannedThisWeek: weekStrength.count,
            doneThisWeek: weekStrength.filter(\.isCompleted).count,
            unit: unit
        )

        // The chat instructions' examples are in kilometres; the reply is not converted
        // afterwards, so the unit has to be asked for here.
        let units = unit == .imperial
            ? "miles: write every pace per mile and every distance in miles"
            : "kilometres: write every pace per km and every distance in km"

        return """
        Units: \(units).

        \(selectedRun)

        \(planContext)

        \(recovery)

        \(strength)

        Recent runs:
        \(recent.isEmpty ? "No recent runs." : recent)
        """
    }

    private var openingStatus: AICoachCoachStatus {
        // No run history yet: the reply is general guidance, not data-backed.
        guard latestRun != nil else { return .general }
        if (latestRun?.averageHeartRate ?? 0) >= 155 || (latestRun?.maxHeartRate ?? 0) >= 175 {
            return .watchEffort
        }
        return .actionReady
    }

    private var openingMetrics: [AICoachMiniMetric] {
        guard let latestRun else {
            return [
                AICoachMiniMetric(label: "Plan", value: activePlan?.displayTitle ?? "None", delta: nil, tone: .brand),
                AICoachMiniMetric(label: "Runs", value: "\(recentRuns.count)", delta: nil, tone: .secondary)
            ]
        }

        var metrics: [AICoachMiniMetric] = [
            AICoachMiniMetric(
                label: "Distance",
                value: latestRun.distanceMeters.distanceString(unit: appSettings.unitPreference),
                delta: nil,
                tone: .brand
            ),
            AICoachMiniMetric(
                label: "Pace",
                value: latestRun.averagePaceSecondsPerKm.shortPace(unit: appSettings.unitPreference),
                delta: nil,
                tone: .zoneEasy
            )
        ]

        if let averageHeartRate = latestRun.averageHeartRate {
            metrics.append(
                AICoachMiniMetric(
                    label: "HR avg",
                    value: "\(Int(averageHeartRate.rounded()))",
                    delta: averageHeartRate >= 155 ? "hot" : nil,
                    tone: averageHeartRate >= 155 ? .warning : .success
                )
            )
        }

        return metrics
    }
}

private struct AICoachChatMessage: Identifiable {
    enum Sender {
        case coach
        case runner
    }

    let id = UUID()
    let sender: Sender
    let text: String
    let metrics: [AICoachMiniMetric]
    let status: AICoachCoachStatus?
    /// A change to the plan this reply proposed, shown as a card the runner confirms.
    var planChange: PlanChangePlanner.Change?
}

private struct AICoachMiniMetric: Identifiable {
    let id = UUID()
    let label: String
    let value: String
    let delta: String?
    let tone: Color
}

private enum AICoachCoachStatus {
    case watchEffort
    case actionReady
    case general
    case setupNeeded

    var title: String {
        switch self {
        case .watchEffort: String(localized: "Watch effort")
        case .actionReady: String(localized: "Action ready")
        case .general: String(localized: "Coach")
        case .setupNeeded: String(localized: "Set up")
        }
    }

    /// The glyph that carries the status colour in the tag.
    var systemImage: String {
        switch self {
        case .watchEffort: "exclamationmark.circle.fill"
        case .actionReady: "checkmark.circle.fill"
        case .general: "sparkles"
        case .setupNeeded: "gearshape.fill"
        }
    }

    var color: Color {
        switch self {
        case .watchEffort: .warning
        case .actionReady: .success
        case .general: .secondary
        case .setupNeeded: .secondary
        }
    }
}

private extension Double {
    func shortPace(unit: UnitPreference) -> String {
        paceString(unit: unit)
            .replacingOccurrences(of: " min/km", with: "")
            .replacingOccurrences(of: " min/mi", with: "")
    }
}
