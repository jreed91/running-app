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

    /// The living header: the sky of the moment over "Good morning" and the coach's lines
    /// about the day, in the runner's voice, from the app's own numbers. See `LivingHeaderView`.
    var customHomeHeader: some View {
        let now = Date()
        let today = workoutOnDay(now)
        let ranToday = recentWorkouts.first.map { Calendar.current.isDate($0.date, inSameDayAs: now) } ?? false
        let todayDone = (today?.isCompleted ?? false) || ranToday
        let race = racePlan.flatMap { plan in plan.phase.daysOut.map { (name: plan.raceName, daysOut: $0) } }
        let weather = homeFactsModel.weather
        let condition = weather.map { HomeSky.Condition(symbol: $0.conditionSymbol) } ?? .clear
        let unit = appSettings.unitPreference
        let greeting = HomeGreeting.make(
            now: now,
            today: today?.workoutType,
            todayDone: todayDone,
            streak: HomeFactsModel.streak(runs: recentWorkouts, now: now),
            race: race,
            weather: weather.map { (condition: condition, temperature: $0.temperatureString(unit: unit)) },
            voice: homeVoice
        )
        let route: LivingHeaderRoute
        if todayDone {
            route = .done
        } else if let type = today?.workoutType, type != .rest {
            route = .planned
        } else {
            route = .none
        }
        return LivingHeaderView(
            greeting: greeting,
            condition: condition,
            conditions: weather.map { "\($0.temperatureString(unit: unit)) \($0.conditionDescription)" },
            route: route
        )
    }

    /// The alert slot, pinned, then the runner's cards. Each card's long press offers
    /// Move up, Move down, Remove and Edit Home.
    @ViewBuilder
    func customHomeLeading(tip: ShownCoachTip) -> some View {
        let cards = customHomeCards(tip: tip)
        alertSlot
            .strideEntrance(dashboardAppeared, delay: AppAnimation.stagger)
        VStack(spacing: AppSpacing.lg) {
            if cards.isEmpty {
                CustomHomeEmptyCard(hasCards: !customHomeModel.layout.cards.isEmpty) {
                    showsCustomHomeEditor = true
                }
                .transition(.opacity)
            }
            ForEach(Array(cards.enumerated()), id: \.element) { index, kind in
                homeCard(kind, tip: tip.content)
                    .contextMenu { customHomeMenu(kind, shown: cards) }
                    .transition(customHomeTransition)
                    .strideEntrance(dashboardAppeared, delay: AppAnimation.stagger * Double(min(index + 2, 6)))
            }
        }
        .animation(customHomeMotion, value: cards)
        .sensoryFeedback(.selection, trigger: customHomeModel.layout)
    }

    /// Under the cards: the run buttons when today's Start is above, then the footer.
    @ViewBuilder
    var customHomeTrailing: some View {
        if scheduledStartIsShowing {
            runButtons
                .strideEntrance(dashboardAppeared, delay: AppAnimation.stagger * 6)
        }
        CustomHomeFooter {
            showsCustomHomeEditor = true
        }
    }

    @ViewBuilder
    private func customHomeMenu(_ kind: HomeCardKind, shown: [HomeCardKind]) -> some View {
        let layout = customHomeModel.layout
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
        Button(role: .destructive) {
            withAnimation(customHomeMotion) { customHomeModel.remove(kind) }
        } label: {
            Label("Remove from Home", systemImage: "minus.circle")
        }
        Divider()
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
        )
        .presentationDetents([.medium, .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .strideSheet()
    }

    /// The conditions for the living header's sky and the weather card. At most once an
    /// hour (`HomeFactsModel`), and again on each return to the app after that.
    func loadCustomHomeWeather() async {
        guard customHomeActive else { return }
        await homeFactsModel.loadWeatherIfNeeded(container: container, runs: recentWorkouts)
    }
}
