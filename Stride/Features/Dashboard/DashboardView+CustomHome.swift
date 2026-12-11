import SwiftUI
import SwiftData

// MARK: - Customizable Home

/// The customizable Home (experiment, TestFlight and Debug): the runner's cards in the
/// runner's order under today's session, the living header above it, and the editor. The cards
/// are `HomeCardKind`'s catalog, drawn by `homeCard`. See `CustomHomeLayout`.
extension DashboardView {

    /// On when the runner chose it in Settings, in a build that offers it. Needs no AI.
    /// Never in UI tests, whose screenshots need the classic Home.
    var customHomeActive: Bool {
        customHomeEnabled && AppSettings.isTestBuild
            && !UITestingSupport.isEnabled && !UITestingSupport.isHostingUnitTests
    }

    /// The runner's cards that have something to show now, in their order.
    func customHomeCards(tip: ShownCoachTip) -> [HomeCardKind] {
        customHomeModel.layout.cardsToShow(
            available: availableHomeCards(weather: homeFactsModel.weather, hasCoachTip: tip.isShown)
        )
    }

    /// Cards fade and rise into their new places; under Reduce Motion they cross-fade.
    var customHomeMotion: Animation {
        reduceMotion ? AppAnimation.reduced : AppAnimation.gentle
    }

    /// A card arriving or leaving: fades and rises like a screen's sections; a
    /// cross-fade under Reduce Motion.
    var customHomeTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 18))
    }

    /// The rules' greeting for now, in the runner's voice: the header's fallback line and
    /// the AI Coach's brief. See `HomeGreeting`.
    var customHomeGreeting: HomeGreeting {
        let now = Date()
        let today = workoutOnDay(now)
        return HomeGreeting.make(
            now: now,
            today: today?.workoutType,
            todayDone: customHomeTodayDone(today, now: now),
            streak: HomeFactsModel.streak(runs: recentWorkouts, now: now),
            race: racePlan.flatMap { plan in plan.phase.daysOut.map { (name: plan.raceName, daysOut: $0) } },
            voice: homeVoice
        )
    }

    private func customHomeTodayDone(_ today: ScheduledWorkout?, now: Date) -> Bool {
        let ranToday = recentWorkouts.first.map { Calendar.current.isDate($0.date, inSameDayAs: now) } ?? false
        return (today?.isCompleted ?? false) || ranToday
    }

    /// The living header: the sky of the moment over the greeting, the coach's line in the
    /// runner's voice (the AI Coach's when it has one for now, else the rules'), and the
    /// week strip on the scene's ground. See `LivingHeaderView`.
    func customHomeHeader(tip: ShownCoachTip) -> some View {
        let now = Date()
        let today = workoutOnDay(now)
        let greeting = customHomeGreeting
        let weather = homeFactsModel.weather
        let unit = appSettings.unitPreference
        let route: LivingHeaderRoute
        if customHomeTodayDone(today, now: now) {
            route = .done
        } else if let type = today?.workoutType, type != .rest {
            route = .planned
        } else {
            route = .none
        }
        var title = greeting.title
        var line = greeting.line
        var isWaiting = false
        switch homeVoiceLineDisplay(for: greeting) {
        case .written(let written):
            title = written.title ?? greeting.title
            line = written.line
        case .waiting:
            // Placeholder bars the size of the rules' words.
            isWaiting = true
        case .rules:
            break
        }
        return LivingHeaderView(
            title: title,
            line: line,
            isWaiting: isWaiting,
            condition: weather.map { HomeSky.Condition(symbol: $0.conditionSymbol) } ?? .clear,
            temperatureCelsius: weather?.temperatureCelsius,
            scenery: homeSceneryChoice.scenery(at: homeFactsModel.runLocation),
            day: RunnerMoment.Day(workout: today?.workoutType, done: customHomeTodayDone(today, now: now)),
            indoor: today?.workoutLocation == .indoor,
            conditions: weather.map { "\($0.temperatureString(unit: unit)) \($0.conditionDescription)" },
            route: route
        ) {
            VStack(spacing: AppSpacing.md) {
                WeekCalendarView(activePlan: activePlan, selectedDate: $selectedDate, onScene: true)
                customHomeFixed(tip: tip)
            }
        }
        .reportingSkyHeight { customHomeSkyHeight = $0 }
    }

    /// The part of Home the runner doesn't arrange, on the living header's ground under the
    /// week strip: the alert slot, the day card (it follows the day picked on the strip, so
    /// it always shows) and the occasional cards that are awake (race countdown, training
    /// break, year in running). Jacob, 2026-12-11: fixed items set apart from the ones he
    /// moves, and fitted into the header.
    @ViewBuilder
    private func customHomeFixed(tip: ShownCoachTip) -> some View {
        let fixed = customHomeCards(tip: tip).filter { $0.isFixed || $0.isOccasional }
        VStack(spacing: AppSpacing.md) {
            alertSlot
            ForEach(fixed, id: \.self) { kind in
                homeCard(kind, tip: tip.content, small: false)
                    .contextMenu { customHomeMenu(kind, shown: fixed) }
                    .transition(customHomeTransition)
            }
        }
        .padding(.bottom, AppSpacing.sm)
        .animation(customHomeMotion, value: fixed)
        .strideEntrance(dashboardAppeared)
    }

    // MARK: AI-written line

    /// On with the customizable Home and the AI Coach; never in tests.
    var homeVoiceLineActive: Bool {
        customHomeActive && appSettings.aiInsightsEnabled
            && !UITestingSupport.isEnabled && !UITestingSupport.isHostingUnitTests
    }

    private func homeVoiceLineFingerprint(for greeting: HomeGreeting) -> String {
        HomeVoiceLine.fingerprint(
            facts: aiCoachTipFacts, greeting: greeting, voice: homeVoice, unit: appSettings.unitPreference
        )
    }

    /// The AI Coach's headline and line, the placeholder while they're on their way, or
    /// the rules' words. Always the rules' with the AI Coach off.
    private func homeVoiceLineDisplay(for greeting: HomeGreeting) -> HomeVoiceLineDisplay {
        guard homeVoiceLineActive else { return .rules }
        return homeVoiceLineModel.display(fingerprint: homeVoiceLineFingerprint(for: greeting))
    }

    /// Changes when the line should be asked for again: the moment, the voice, the
    /// runner's situation or the day. Empty while off.
    var homeVoiceLineRefreshKey: String {
        guard homeVoiceLineActive else { return "" }
        let day = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        return "\(day)|" + homeVoiceLineFingerprint(for: customHomeGreeting)
    }

    func refreshHomeVoiceLine(force: Bool) async {
        guard homeVoiceLineActive else { return }
        await homeVoiceLineModel.refresh(
            force: force,
            service: container.aiCoachService,
            provider: appSettings.aiProvider,
            unit: appSettings.unitPreference,
            voice: homeVoice,
            facts: aiCoachTipFacts,
            greeting: customHomeGreeting
        )
    }

    /// The runner's own cards, under the living header, in rows: two small cards next to
    /// each other share one. Each card's long press offers Move up, Move down, its size,
    /// Remove and Edit Home. The alerts, the day card and the occasional cards are in the
    /// header (`customHomeFixed`).
    @ViewBuilder
    func customHomeLeading(tip: ShownCoachTip) -> some View {
        let cards = customHomeCards(tip: tip).filter { !$0.isFixed && !$0.isOccasional }
        let layout = customHomeModel.layout
        // Small cards stack full width at accessibility sizes.
        let rows = dynamicTypeSize.isAccessibilitySize ? cards.map { [$0] } : layout.rows(for: cards)
        VStack(spacing: AppSpacing.lg) {
            if layout.ordered.isEmpty {
                CustomHomeEmptyCard(hasCards: false) {
                    showsCustomHomeEditor = true
                }
                .transition(.opacity)
            }
            ForEach(Array(rows.enumerated()), id: \.element) { index, row in
                HStack(alignment: .top, spacing: AppSpacing.lg) {
                    ForEach(row, id: \.self) { kind in
                        homeCard(kind, tip: tip.content, small: row.count > 1)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                            .contextMenu { customHomeMenu(kind, shown: cards) }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .transition(customHomeTransition)
                .strideEntrance(dashboardAppeared, delay: AppAnimation.stagger * Double(min(index + 1, 6)))
            }
        }
        .animation(customHomeMotion, value: rows)
        .sensoryFeedback(.selection, trigger: customHomeModel.layout)
    }

    /// Under the cards: the footer. The run buttons are a card now (`startRun`).
    @ViewBuilder
    var customHomeTrailing: some View {
        CustomHomeFooter {
            showsCustomHomeEditor = true
        }
    }

    @ViewBuilder
    private func customHomeMenu(_ kind: HomeCardKind, shown: [HomeCardKind]) -> some View {
        let layout = customHomeModel.layout
        // The day card and the occasional cards have fixed places.
        if !kind.isFixed && !kind.isOccasional {
            Button {
                withAnimation(customHomeMotion) { customHomeModel.move(kind, by: -1, among: shown) }
            } label: {
                Label("Move up", systemImage: "arrow.up")
            }
            .disabled(!layout.canMove(kind, by: -1, among: shown))
            Button {
                withAnimation(customHomeMotion) { customHomeModel.move(kind, by: 1, among: shown) }
            } label: {
                Label("Move down", systemImage: "arrow.down")
            }
            .disabled(!layout.canMove(kind, by: 1, among: shown))
        }
        if kind.canBeSmall {
            let small = layout.isSmall(kind)
            Button {
                withAnimation(customHomeMotion) { customHomeModel.setSmall(kind, !small) }
            } label: {
                if small {
                    Label("Make full width", systemImage: "rectangle")
                } else {
                    Label("Make small", systemImage: "square.split.2x1")
                }
            }
        }
        if !kind.isFixed {
            Button(role: .destructive) {
                withAnimation(customHomeMotion) { customHomeModel.remove(kind) }
            } label: {
                Label("Remove from Home", systemImage: "minus.circle")
            }
            Divider()
        }
        Button {
            showsCustomHomeEditor = true
        } label: {
            Label("Edit Home…", systemImage: "slider.horizontal.3")
        }
    }

    /// The editor, at half height first so Home stays in view and its cards move as the
    /// runner edits.
    func customHomeEditor() -> some View {
        CustomHomeEditorSheet(
            model: customHomeModel,
            available: availableHomeCards(
                weather: homeFactsModel.weather,
                hasCoachTip: shownCoachTip().isShown
            )
        ) {
            opensHeaderDebug = true
        }
        .presentationDetents([.medium, .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .strideSheet()
    }

    /// After Edit Home closes from its Header debug row, open the panel.
    func openHeaderDebugIfAsked() {
        if opensHeaderDebug { showsHeaderDebug = true }
        opensHeaderDebug = false
    }

    /// The header debug panel: short, see-through to Home and live behind it, so the header
    /// stays in view while chips change it (test builds).
    func headerDebugPanel() -> some View {
        LivingHeaderDebugView()
            .presentationDetents([.height(260), .medium])
            .presentationBackgroundInteraction(.enabled)
            .presentationBackground(.thinMaterial)
            .presentationDragIndicator(.visible)
    }

    /// The conditions for the living header's sky and the weather card. At most once an
    /// hour (`HomeFactsModel`), and again on each return to the app after that.
    func loadCustomHomeWeather() async {
        guard customHomeActive else { return }
        await homeFactsModel.loadWeatherIfNeeded(container: container, runs: recentWorkouts)
    }
}
