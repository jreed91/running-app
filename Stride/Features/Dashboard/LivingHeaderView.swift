import SwiftUI
import Combine

// The living header at the top of the customizable Home (experiment): the sky of the
// moment, the weather, two hills and today's route, with the greeting and one coach line
// over it. A tap shows the coach's next line. Designed in the Route Loop design system's
// HomeLayout component ("Living header"), where it is a written exception to Motion's
// "nothing loops for decoration": only clouds, rain, snow, stars and the riding pin move,
// slowly, and they stop under Reduce Motion, in Low Power Mode, off screen and in the
// background. The rules (the sky, the lines) are StrideCore's `HomeSky` and `HomeGreeting`.

/// Today's route in the scene.
enum LivingHeaderRoute: Equatable {
    /// Nothing to run today: only the pin, on the hill.
    case none
    /// A session ahead: the loop dashed in white.
    case planned
    /// Today's run landed: the loop draws in the route gradient once, then the pin rides it.
    case done
}

struct LivingHeaderView: View {
    let greeting: HomeGreeting
    let condition: HomeSky.Condition
    /// "9°C Clear", the Weather card's reading; nil before it lands.
    let conditions: String?
    let route: LivingHeaderRoute

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var lineIndex = 0
    @State private var isVisible = true
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    /// How much of the loop is drawn in the route gradient, 0 to 1.
    @State private var drawn: CGFloat = 0

    /// The scene moves only while someone can see it and it costs nothing they'd miss.
    private var animates: Bool {
        !reduceMotion && !lowPower && isVisible && scenePhase == .active
    }

    var body: some View {
        Button(action: nextLine) {
            ZStack(alignment: .topLeading) {
                // Thirty frames a second while moving; once a minute when still, so the
                // sky still follows the clock.
                TimelineView(.animation(minimumInterval: animates ? 1.0 / 30 : 60)) { timeline in
                    let date = timeline.date
                    let sky = HomeSky.at(date, condition: condition)
                    let time = animates ? date.timeIntervalSinceReferenceDate : 0
                    LivingHeaderScene(sky: sky, time: time)
                        .overlay { routeLayer(time: time) }
                }
                .accessibilityHidden(true)
                text
            }
            .frame(maxWidth: .infinity, minHeight: 168)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.lg, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: AppRadius.lg, style: .continuous))
        }
        .buttonStyle(LivingHeaderPressStyle(reduceMotion: reduceMotion))
        .sensoryFeedback(.selection, trigger: lineIndex)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Coach greeting"))
        .accessibilityValue(Text("\(greeting.title). \(greeting.line(at: lineIndex))"))
        .accessibilityHint(Text("Tap for another line"))
        .accessibilityIdentifier("customHome.livingHeader")
        .onScrollVisibilityChange(threshold: 0.05) { isVisible = $0 }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .onChange(of: greeting.lines) { lineIndex = 0 }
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

    private func nextLine() {
        withAnimation(reduceMotion ? AppAnimation.reduced : AppAnimation.entrance) { lineIndex += 1 }
    }

    // MARK: Text

    private var text: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xxs) {
            TimelineView(.everyMinute) { timeline in
                Text(eyebrow(at: timeline.date))
                    .font(.dsCaption2.weight(.semibold))
                    .tracking(0.6)
                    .foregroundStyle(.white.opacity(0.75))
            }
            Text(greeting.title)
                .font(.dsTitle2)
                .foregroundStyle(.white)
            Text(greeting.line(at: lineIndex))
                .font(.dsSubhead)
                .foregroundStyle(.white.opacity(0.88))
                .fixedSize(horizontal: false, vertical: true)
                .id(lineIndex)
                .transition(
                    reduceMotion
                        ? .opacity
                        : .asymmetric(insertion: .opacity.combined(with: .offset(y: 8)), removal: .opacity)
                )
            Spacer(minLength: AppSpacing.sm)
            Text("Tap for another")
                .font(.dsCaption2)
                .foregroundStyle(.white.opacity(0.7))
        }
        // Room on the trailing side for today's loop.
        .padding(.trailing, 96)
        .padding(AppSpacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sceneTextShadow()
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
            let side: CGFloat = 92
            let rect = CGRect(
                x: proxy.size.width - side - AppSpacing.lg,
                y: proxy.size.height - side - AppSpacing.sm,
                width: side,
                height: side
            )
            let loop = RouteLoopShape().path(in: rect)
            ZStack(alignment: .topLeading) {
                switch route {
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

/// The header presses to 98% with `snappy`, like a card.
private struct LivingHeaderPressStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? AppAnimation.reduced : AppAnimation.snappy, value: configuration.isPressed)
    }
}
