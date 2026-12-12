import SwiftUI
import Combine

// The living header at the top of the customizable Home (experiment): the sky of the
// moment, the weather, two hills and today's route, with the greeting and the coach's line
// over it and the week strip on its ground. Designed in the Route Loop design system's
// HomeLayout component ("Living header"), where it is a written exception to Motion's
// "nothing loops for decoration": only clouds, rain, snow, stars and the riding pin move,
// slowly, and they stop under Reduce Motion, in Low Power Mode, off screen and in the
// background. The rules are StrideCore's `HomeSky`, `HomeGreeting` and `HomeVoiceLine`.
//
// 2026-12-11: the week calendar moved onto the header's ground (Jacob: the two cards
// "seem to be competing"), and "Tap for another" went: the line is the AI Coach's, one a day.

/// Today's route in the scene.
enum LivingHeaderRoute: Equatable {
    /// Nothing to run today: only the pin, on the hill.
    case none
    /// A session ahead: the loop dashed in white.
    case planned
    /// Today's run landed: the loop draws in the route gradient once, then the pin rides it.
    case done
}

struct LivingHeaderView<Ground: View>: View {
    let title: String
    /// The AI Coach's line in the runner's voice, or the rules' line.
    let line: String
    /// The AI Coach's words are on their way: the headline and line show as a still
    /// placeholder (no shimmer: nothing loops), then the words cross-fade in.
    var isWaiting = false
    let condition: HomeSky.Condition
    /// The Weather card's temperature, nil before it lands: dresses the runner.
    var temperatureCelsius: Double?
    /// Where the runner runs, for the day's real sunrise and sunset (`HomeSky.SunTimes`).
    var sunLocation: Coordinate?
    /// The land behind the runner (`HomeScenery`).
    var scenery: HomeScenery = .hills
    /// Today's kind of day, for the runner's moments.
    var day: RunnerMoment.Day = .easy
    /// Today's run is set to Indoor: the runner is on a treadmill.
    var indoor = false
    /// "9°C Clear", the Weather card's reading; nil before it lands.
    let conditions: String?
    let route: LivingHeaderRoute
    /// The sky's height above the ground (the greeting block), so Home can tell when the
    /// hills have scrolled under the bar and darken its title.
    var onSkyHeight: ((CGFloat) -> Void)?
    /// The week strip and the fixed cards, drawn on the scene's ground band (light by day,
    /// dark at night).
    @ViewBuilder let ground: Ground

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var isVisible = true
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    /// How much of the loop is drawn in the route gradient, 0 to 1.
    @State private var drawn: CGFloat = 0
    /// The ground band's height: the week strip's, measured.
    @State private var groundHeight: CGFloat = 96
    /// TestFlight's header debug menu (`LivingHeaderDebug`).
    @AppStorage(LivingHeaderDebug.key) private var debug = LivingHeaderDebug()

    /// The scene moves only while someone can see it and it costs nothing they'd miss.
    /// Still in UI tests too: a scene that never stops would keep the app from going idle,
    /// which XCUITest waits for, and screenshots need one picture.
    private var animates: Bool {
        !reduceMotion && !lowPower && isVisible && scenePhase == .active && !UITestingSupport.isEnabled
    }

    /// How far the sky's top colour reaches above the header: past the title bar, the
    /// status bar and a pull to refresh.
    private static var skyAbove: CGFloat { 900 }

    /// Reports the sky's height (see `onSkyHeight`).
    func reportingSkyHeight(_ action: @escaping (CGFloat) -> Void) -> Self {
        var copy = self
        copy.onSkyHeight = action
        return copy
    }

    var body: some View {
        VStack(spacing: 0) {
            text
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onSkyHeight?($0) }
            // On the page's own background, in the app's appearance.
            ground
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { groundHeight = $0 }
        }
        // Full width: the scene runs edge to edge and its content keeps Home's margin.
        .padding(.horizontal, AppSpacing.lg)
        .background {
            // Sixty frames a second while moving (thirty looked stepped on the runner's legs,
            // Jacob: "more fluid"); once a minute when still, so the sky follows the clock.
            // Low Power Mode already stops it (`animates`).
            TimelineView(.animation(minimumInterval: animates ? 1.0 / 60 : 60)) { timeline in
                let force = debug.active
                let date = force?.date(from: timeline.date) ?? timeline.date
                let time = animates ? timeline.date.timeIntervalSinceReferenceDate : 0
                let sky = HomeSky.at(
                    date,
                    condition: force?.forcedCondition ?? condition,
                    temperatureCelsius: force?.temperature ?? temperatureCelsius,
                    // UI tests: the fallback 6:00–20:00, since the simulator's location and the
                    // CI runner's UTC clock put a Californian sunrise at 15:00.
                    sun: UITestingSupport.isEnabled ? .fallback : sunLocation.flatMap {
                        HomeSky.SunTimes.on(date, latitude: $0.latitude, longitude: $0.longitude)
                    } ?? .fallback,
                    christmas: force?.christmas
                )
                LivingHeaderScene(
                    sky: sky,
                    time: time,
                    ground: groundHeight,
                    scenery: scenery,
                    day: force?.forcedDay ?? day,
                    moment: force?.forcedMoment,
                    indoor: force?.indoor ?? indoor
                )
                    .overlay { routeLayer(time: time) }
                    // The sky carries on up behind the title bar and the status bar, and
                    // past the top when the page is pulled down.
                    .background(alignment: .top) {
                        LivingHeaderScene.skyTop(sky)
                            .frame(height: Self.skyAbove)
                            .offset(y: -Self.skyAbove)
                    }
            }
            .accessibilityHidden(true)
        }
        .accessibilityIdentifier("customHome.livingHeader")
        .onScrollVisibilityChange(threshold: 0.05) { isVisible = $0 }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .onAppear { drawn = route == .done ? 1 : 0 }
        .onChange(of: route) { _, newRoute in
            guard newRoute == .done else {
                drawn = 0
                return
            }
            // The run just landed: the loop draws itself once.
            withAnimation(reduceMotion ? AppAnimation.reduced : AppAnimation.routeDraw) { drawn = 1 }
        }
    }

    // MARK: Text

    private var text: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xxs) {
            TimelineView(.everyMinute) { timeline in
                Text(eyebrow(at: debug.active?.date(from: timeline.date) ?? timeline.date))
                    .font(.dsCaption2.weight(.semibold))
                    .tracking(0.6)
                    .foregroundStyle(.white.opacity(0.75))
            }
            Group {
                Text(title)
                    .font(.dsTitle2)
                    .foregroundStyle(.white)
                    .id(isWaiting ? "waiting-title" : title)
                    .transition(.opacity)
                Text(line)
                    .font(.dsSubhead)
                    .foregroundStyle(.white.opacity(0.88))
                    .fixedSize(horizontal: false, vertical: true)
                    .id(isWaiting ? "waiting-line" : line)
                    .transition(.opacity)
            }
            .redacted(reason: isWaiting ? .placeholder : [])
            .accessibilityHidden(isWaiting)
        }
        // A new headline or line (the AI Coach's arriving over the rules') cross-fades.
        .animation(reduceMotion ? AppAnimation.reduced : AppAnimation.quick, value: line)
        .animation(reduceMotion ? AppAnimation.reduced : AppAnimation.quick, value: title)
        .animation(reduceMotion ? AppAnimation.reduced : AppAnimation.quick, value: isWaiting)
        // The trailing column is the sky's: the sun or moon, and today's loop.
        .padding(.trailing, 104)
        .padding([.horizontal, .top], AppSpacing.lg)
        // Room for the hills and the runner (about 48pt tall) under the words.
        .padding(.bottom, AppSpacing.xxl * 3)
        .frame(maxWidth: .infinity, minHeight: 148, alignment: .topLeading)
        .sceneTextShadow()
        .accessibilityElement(children: .combine)
    }

    private func eyebrow(at date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        guard let conditions else { return time.uppercased() }
        return "\(time) · \(conditions)".uppercased()
    }

    // MARK: Route

    /// The loop on the trailing hill, and the start pin: at the start before the run,
    /// riding the loop after it (once round every 45 seconds), alone on the hill on a
    /// day with nothing to run.
    private func routeLayer(time: TimeInterval) -> some View {
        GeometryReader { proxy in
            let side: CGFloat = 84
            // On the far hill, just above the ground band.
            let rect = CGRect(
                x: proxy.size.width - side - AppSpacing.md,
                y: proxy.size.height - groundHeight - side + 8,
                width: side,
                height: side
            )
            let loop = RouteLoopShape().path(in: rect)
            ZStack(alignment: .topLeading) {
                switch debug.active?.forcedRoute ?? route {
                case .none:
                    StartPin(diameter: 14)
                        .position(x: rect.midX, y: rect.maxY - AppSpacing.md)
                case .planned:
                    loop.stroke(
                        Color.white.opacity(0.85),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [4, 5])
                    )
                    StartPin(diameter: 14).position(pinPoint(on: loop, progress: 0))
                case .done:
                    let drawn = debug.active?.forcedRoute == .done ? 1 : drawn
                    loop.trimmedPath(from: 0, to: drawn)
                        .stroke(.route, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                    let ride = drawn < 1 ? 0 : (time / 45).truncatingRemainder(dividingBy: 1)
                    StartPin(diameter: 14).position(pinPoint(on: loop, progress: ride))
                }
            }
        }
    }

    private func pinPoint(on loop: Path, progress: Double) -> CGPoint {
        let start = loop.trimmedPath(from: 0, to: 0.0001).currentPoint ?? .zero
        guard progress > 0.0001 else { return start }
        return loop.trimmedPath(from: 0, to: progress).currentPoint ?? start
    }
}
