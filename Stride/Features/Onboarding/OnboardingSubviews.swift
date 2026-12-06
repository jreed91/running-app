import SwiftUI
import SwiftData
import AuthenticationServices
import CloudKit
import CoreData

@MainActor
private final class CloudKitImportWaitState {
    var didResume = false
    var observer: NSObjectProtocol?
    var timeoutTimer: Timer?
    var continuation: CheckedContinuation<Bool, Never>?

    func finish(_ didImport: Bool) {
        guard !didResume else { return }
        didResume = true
        if let observer {
            NotificationCenter.default.removeObserver(observer)
            self.observer = nil
        }
        timeoutTimer?.invalidate()
        timeoutTimer = nil
        continuation?.resume(returning: didImport)
        continuation = nil
    }
}

// MARK: - OBWelcome

struct OBWelcome: View {
    let onStart: () -> Void
    let onSignIn: (String) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    /// The mark and the welcome copy, above the buttons.
    private var copy: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: 90)

            StrideAppMark(size: 120, drawsOn: true)
                // Grows into place; under Reduce Motion it only fades in.
                .scaleEffect(appeared || reduceMotion ? 1 : 0.55)
                .opacity(appeared ? 1 : 0)
                .adaptiveAnimation(AppAnimation.entrance, value: appeared)

            Spacer(minLength: 40)

            Text("WELCOME TO STRIDE")
                .strideEyebrow()
                .foregroundStyle(.brandText)
                .strideEntrance(appeared, delay: AppAnimation.stagger, rise: 10)

            Spacer().frame(height: 10)

            Text("Training plans that\nadapt to your pace.")
                .font(.dsLargeTitle.weight(.heavy))
                .kerning(-0.95)
                .multilineTextAlignment(.center)
                .foregroundStyle(.primary)
                .lineSpacing(-4)
                .strideEntrance(appeared, delay: AppAnimation.stagger * 2, rise: 16)

            Spacer().frame(height: 14)

            Text("VDOT-based pace zones. Adaptive weekly plans. Built for iPhone and Apple Watch.")
                .font(.dsSubhead)
                .foregroundStyle(.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, AppSpacing.md)
                .lineSpacing(2)
                .strideEntrance(appeared, delay: AppAnimation.stagger * 3, rise: 14)
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            // The map, as on the icon: daylight paper in light, the night map in dark.
            // Its glow is an `EllipticalGradient`, whose radii are fractions of the
            // frame, so it needs no `GeometryReader` (U7).
            MapBackdrop()
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // At accessibility text sizes the copy outgrows the screen; it scrolls then,
                // so the two buttons below stay pinned and reachable.
                ViewThatFits(in: .vertical) {
                    copy
                    ScrollView(showsIndicators: false) { copy.frame(maxWidth: .infinity) }
                }

                Spacer(minLength: 30)

                Button(action: onStart) {
                    HStack(spacing: AppSpacing.smPlus) {
                        Text("Get started")
                        StrideIcon(name: .chevronRight, size: 15, color: .onFill, strokeWeight: 2.6)
                    }
                }
                .buttonStyle(.strideButton())
                .accessibilityIdentifier("onboarding.getStarted")
                .strideEntrance(appeared, delay: AppAnimation.stagger * 4)

                SignInWithAppleButton(.signIn) { request in
                    request.requestedScopes = []
                } onCompletion: { result in
                    if case .success(let auth) = result,
                       let credential = auth.credential as? ASAuthorizationAppleIDCredential {
                        Task { @MainActor in onSignIn(credential.user) }
                    }
                }
                // Black on daylight paper, white on the night map, as Apple's guidelines
                // pair them.
                .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                .frame(height: 50)
                // The same radius as the strideButton above it.
                .clipShape(RoundedRectangle(cornerRadius: AppRadius.lg))
                .padding(.top, AppSpacing.md)
                .strideEntrance(appeared, delay: AppAnimation.stagger * 5, rise: 0)

                // The step ignores the safe area, so this has to clear the home indicator
                // (34pt) itself. At exactly 34 the button sat on the indicator's line.
                Spacer().frame(height: 34 + AppSpacing.lg)
            }
            .padding(.horizontal, AppSpacing.xxl)
        }
        .onAppear { appeared = true }
    }
}

// MARK: - OBWelcomeBack

struct OBWelcomeBack: View {
    @Environment(AuthService.self) private var authService
    @Environment(AppSettings.self) private var appSettings
    @Query private var profiles: [UserProfile]

    let onStartFresh: () -> Void
    private let restoreCoordinator = WelcomeBackRestoreCoordinator()

    @State private var iCloudIssue: String?
    // Set once the initial-sync wait concludes. `syncOutcome` records *how* it
    // concluded: a definitive finish (`imported`/`noRemoteData`) lets an empty
    // store fall through to fresh onboarding, whereas a `timedOut` result keeps
    // the user on the restore screen so late-arriving iCloud data isn't lost.
    @State private var initialSyncFinished = false
    @State private var syncOutcome: WelcomeBackRestoreCoordinator.InitialSyncOutcome?

    init(onStartFresh: @escaping () -> Void) {
        self.onStartFresh = onStartFresh
        _profiles = Query()
    }

    private var hasData: Bool { !profiles.isEmpty }

    var body: some View {
        ZStack(alignment: .bottom) {
            // The same map as `OBWelcome`.
            MapBackdrop()
                .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer().frame(height: 90)
                StrideAppMark(size: 120)
                Spacer(minLength: 40)

                Text("WELCOME BACK")
                    .strideEyebrow()
                    .foregroundStyle(.brandText)
                Spacer().frame(height: 10)
                Text(hasData ? "Your training plan\nis ready." : "Checking\niCloud…")
                    .font(.dsLargeTitle.weight(.heavy))
                    .kerning(-0.95)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.primary)
                    .adaptiveAnimation(AppAnimation.quick, value: hasData)
                Spacer().frame(height: 14)
                if !hasData {
                    Text("Looking for your training data in iCloud.\nThis can take a few minutes on a new device.")
                        .font(.dsSubhead)
                        .foregroundStyle(.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, AppSpacing.md)
                        .lineSpacing(2)
                    if let iCloudIssue {
                        Spacer().frame(height: 12)
                        Text(iCloudIssue)
                            .font(.dsCaption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, AppSpacing.md)
                    }
                    Spacer().frame(height: 28)
                    ProgressView().tint(.brand).scaleEffect(1.2)
                }

                Spacer(minLength: 30)
            }
            .padding(.horizontal, AppSpacing.xxl)

            VStack(spacing: AppSpacing.mdPlus) {
                if hasData {
                    Button {
                        authService.welcomeBackPending = false
                    } label: {
                        HStack(spacing: AppSpacing.smPlus) {
                            Text("Continue to dashboard")
                            StrideIcon(name: .chevronRight, size: 15, color: .onFill, strokeWeight: 2.6)
                        }
                    }
                    .buttonStyle(.strideButton())
                }

                OBTextLink("Start fresh instead", action: onStartFresh)
            }
            .padding(.horizontal, AppSpacing.xxl)
            .padding(.bottom, 44)
        }
        .task { await checkICloudStatus() }
        .task { await waitForInitialSync() }
        .onChange(of: initialSyncFinished) { _, finished in
            guard finished else { return }
            // CloudKit imports arrive in batches; the first completed-import event
            // fires `initialSyncFinished` but the UserProfile record may still be
            // in a later batch. Wait an additional 3 seconds so any remaining
            // batches can land in the store and surface through @Query before we
            // decide there is nothing to restore.
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                // A timed-out wait is inconclusive: keep the returning user on the
                // restore screen (with its manual "Start fresh" button) instead of
                // dropping them into new-user onboarding while data may still sync.
                let outcome = syncOutcome ?? .timedOut
                if restoreCoordinator.shouldStartFresh(outcome: outcome, hasData: hasData) {
                    onStartFresh()
                }
            }
        }
    }

    private func checkICloudStatus() async {
        let container = CKContainer(identifier: StrideSchema.cloudKitContainerID)
        let status = await withCheckedContinuation { (continuation: CheckedContinuation<CKAccountStatus, Never>) in
            container.accountStatus { status, _ in
                continuation.resume(returning: status)
            }
        }
        let presentation = restoreCoordinator.presentation(for: status)
        iCloudIssue = presentation.issueMessage
        if presentation.shouldAutoTransition {
            scheduleUnavailableICloudTransition()
        }
    }

    /// CloudKit can't deliver records when the account isn't usable. Give the
    /// user a few seconds to read the diagnostic, then advance so they aren't
    /// stuck staring at "Checking iCloud…" indefinitely.
    private func scheduleUnavailableICloudTransition() {
        Task { @MainActor in
            await restoreCoordinator.waitBeforeAutoTransition()
            // The account is unusable, so no CloudKit records will arrive — a
            // definitive "no remote data" conclusion, not a timeout.
            syncOutcome = .noRemoteData
            initialSyncFinished = true
        }
    }

    /// Waits for a definitive "initial sync done" signal so we can tell new
    /// users apart from returning users whose data is still arriving.
    ///
    /// Three possible signals, whichever comes first wins:
    /// 1. iCloud sync is disabled — nothing will ever sync, so transition right away.
    /// 2. `NSPersistentCloudKitContainer` posts an import event with `endDate` set —
    ///    SwiftData uses NSPersistentCloudKitContainer under the hood, so this
    ///    fires once CloudKit has finished pulling the current set of changes.
    /// 3. A 60s fallback timeout — defensive for devices where the notification
    ///    never arrives (e.g. CloudKit container failed to initialise).
    @MainActor
    private func waitForInitialSync() async {
        let outcome = await restoreCoordinator.waitForInitialSync(
            iCloudSyncEnabled: appSettings.iCloudSyncEnabled,
            waitForImport: waitForCloudKitImportEvent(timeoutNanoseconds:)
        )
        // Preserve a definitive conclusion reached earlier (e.g. the unusable-iCloud
        // auto-transition) rather than letting a later timeout overwrite it.
        if syncOutcome == nil || outcome != .timedOut {
            syncOutcome = outcome
        }
        initialSyncFinished = true
    }

    @MainActor
    private func waitForCloudKitImportEvent(timeoutNanoseconds: UInt64) async -> Bool {
        await withCheckedContinuation { continuation in
            let state = CloudKitImportWaitState()
            state.continuation = continuation

            state.observer = NotificationCenter.default.addObserver(
                forName: NSPersistentCloudKitContainer.eventChangedNotification,
                object: nil,
                queue: .main
            ) { note in
                guard
                    let event = note.userInfo?[
                        NSPersistentCloudKitContainer.eventNotificationUserInfoKey
                    ] as? NSPersistentCloudKitContainer.Event,
                    event.type == .import,
                    event.endDate != nil
                else { return }
                Task { @MainActor in
                    state.finish(true)
                }
            }

            state.timeoutTimer = Timer.scheduledTimer(withTimeInterval: Double(timeoutNanoseconds) / 1_000_000_000, repeats: false) { _ in
                Task { @MainActor in
                    state.finish(false)
                }
            }
        }
    }
}

// MARK: - OBShell

struct OBShell<Content: View>: View {
    let stepIndex: Int
    let total: Int
    let kicker: String
    let title: String
    let subtitle: String
    let ctaLabel: String
    var secondaryLabel: String?
    var onSecondary: (() -> Void)?
    var ctaEnabled: Bool = true
    let onBack: () -> Void
    let onCTA: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack(alignment: .bottom) {
            MapBackdrop().ignoresSafeArea()

            VStack(spacing: 0) {
                // Progress chrome
                VStack(spacing: 0) {
                    Spacer().frame(height: 54)
                    HStack(spacing: AppSpacing.mdPlus) {
                        OBBackButton(identifier: "onboarding.back.\(stepIndex)", action: onBack)

                        // The app's route bar, filled to the step. Hidden from VoiceOver
                        // because the "3/8" counter beside it already says this — the same
                        // call `ProgressRingView` makes next to its stat (U10).
                        StrideProgressBar(value: Double(stepIndex) / Double(max(total, 1)), height: 4)
                            .accessibilityHidden(true)

                        // Steps count 1…total (the welcome screen is step 0, uncounted;
                        // the final "ready" screen is the last step) — so show
                        // `stepIndex` directly rather than `stepIndex + 1`, which used to
                        // start at "2/total" and print the last number twice.
                        Text("\(stepIndex)/\(total)")
                            .font(.dsCaption2.weight(.bold).monospacedDigit())
                            .foregroundStyle(.textSecondary)
                    }
                    .padding(.horizontal, AppSpacing.xxl)
                    .padding(.top, AppSpacing.sm)
                    .padding(.bottom, 18)
                }

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: AppSpacing.xxl) {
                        // Header
                        VStack(alignment: .leading, spacing: AppSpacing.sm) {
                            Text(kicker)
                                .strideEyebrow()
                                .foregroundStyle(.brandText)
                            Text(title)
                                .font(.dsTitle1.weight(.heavy))
                                .kerning(-0.8)
                                .foregroundStyle(.primary)
                            Text(subtitle)
                                .font(.dsSubhead)
                                .foregroundStyle(.secondary)
                                .lineSpacing(2)
                        }

                        content()
                    }
                    .padding(.horizontal, AppSpacing.xxl)
                    .padding(.bottom, AppSpacing.lg)
                }
                // The CTA sits in the scroll view's inset rather than over it, so the last
                // card always scrolls clear of the button and the link under it.
                .safeAreaInset(edge: .bottom, spacing: 0) { ctaStack }
            }
        }
    }

    private var ctaStack: some View {
        VStack(spacing: AppSpacing.smPlus) {
            Button(action: onCTA) {
                HStack(spacing: AppSpacing.smPlus) {
                    Text(ctaLabel)
                    StrideIcon(name: .chevronRight, size: 14, color: .onFill, strokeWeight: 2.6)
                }
            }
            .buttonStyle(.strideButton())
            .disabled(!ctaEnabled)
            .accessibilityIdentifier("onboarding.primaryCTA.\(stepIndex)")

            if let secondaryLabel, let onSecondary {
                OBTextLink(
                    LocalizedStringKey(secondaryLabel),
                    identifier: "onboarding.secondaryCTA.\(stepIndex)",
                    action: onSecondary
                )
            }
        }
        .padding(.horizontal, AppSpacing.xxl)
        .padding(.top, AppSpacing.sm)
        .padding(.bottom, 44)
        // The inset keeps the last card clear at rest, but content scrolling under the
        // button showed through it: at large text "Skip strength training" ran into the
        // Kettlebell and Barbell tiles. A material fading in from the top hides it.
        .background {
            Rectangle()
                .fill(.regularMaterial)
                .mask(
                    LinearGradient(
                        stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.25)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .ignoresSafeArea(edges: .bottom)
        }
    }
}

// MARK: - OBBackButton

/// The chevron that leads every step's progress chrome. A 32pt disc, as drawn, inside a
/// 44pt tap target.
struct OBBackButton: View {
    let identifier: String
    var isDisabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(Color.secondary.opacity(0.1))
                    .frame(width: 32, height: 32)
                StrideIcon(name: .chevronLeft, size: 14, color: .primary, strokeWeight: 2.4)
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Pulls the disc back to the gutter, so the bigger target does not move it.
        .padding(.leading, -6)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.4 : 1)
        .accessibilityLabel("Back")
        .accessibilityIdentifier(identifier)
    }
}

// MARK: - OBTextLink

/// A quiet alternative under a primary button: "Skip", "Start fresh instead". Plain text,
/// not a second button shape, so the route button stays the one thing to tap, with the
/// tap target still 44pt tall.
struct OBTextLink: View {
    let title: LocalizedStringKey
    var identifier: String?
    let action: () -> Void

    init(_ title: LocalizedStringKey, identifier: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.identifier = identifier
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.dsSubhead.weight(.medium))
                .foregroundStyle(.textSecondary)
                .frame(minHeight: 44)
                .padding(.horizontal, AppSpacing.md)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier ?? "")
    }
}

// MARK: - OBRaceCard

struct OBRaceCard: View {
    let race: RaceType
    let isSelected: Bool
    let onSelect: () -> Void

    @Environment(AppSettings.self) private var appSettings

    private var icon: StrideIconName {
        switch race {
        case .maintainFitness: return .heart
        case .fiveK: return .bolt
        case .tenK: return .flame
        case .halfMarathon: return .tempo
        case .marathon: return .run
        case .custom: return .ruler
        }
    }
    private var distanceLabel: String {
        let isImperial = appSettings.unitPreference == .imperial
        switch race {
        case .maintainFitness: return "No race target"
        case .fiveK:         return isImperial ? "3.1 mi"  : "5.0 km"
        case .tenK:          return isImperial ? "6.2 mi"  : "10.0 km"
        case .halfMarathon:  return isImperial ? "13.1 mi" : "21.1 km"
        case .marathon:      return isImperial ? "26.2 mi" : "42.2 km"
        case .custom:        return "Set your own"
        }
    }

    /// Whether `distanceLabel` is a measurement or a phrase.
    ///
    /// The monospaced face is the app's *data* face — it exists so digits line up. Two of
    /// the five badges are prose ("No race target", "Set your own"), and monospacing those
    /// made them wide enough to wrap inside the baseline-aligned `HStack`, which then broke
    /// "Custom Distance" onto a second line as well (S3).
    private var distanceLabelIsMeasurement: Bool {
        switch race {
        case .maintainFitness, .custom: return false
        case .fiveK, .tenK, .halfMarathon, .marathon: return true
        }
    }
    private var desc: String {
        switch race {
        case .maintainFitness: return "Balanced fitness, no race block"
        case .fiveK: return "Fast, speed-focused plans"
        case .tenK: return "Speed and stamina, a step up from 5K"
        case .halfMarathon: return "Endurance with tempo work"
        case .marathon: return "Long-run focused, biggest build"
        case .custom: return "Any distance — 15K, 50K, or anything"
        }
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: AppSpacing.mdPlus) {
                // Brand, not a per-race zone colour: zone colours are training-intensity data.
                ZStack {
                    Circle().fill(Color.brand.opacity(0.15)).frame(width: 48, height: 48)
                    StrideIcon(name: icon, size: 22, color: .brand, strokeWeight: 2.2)
                }
                VStack(alignment: .leading, spacing: 3) {
                    // Side by side the tag squeezed the title into "Run- / ning" at
                    // accessibility sizes; there it goes under the title.
                    OBTitleTagLayout {
                        Text(race.localizedName).font(.dsSubhead.weight(.semibold))
                        Text(distanceLabel)
                            .font(distanceLabelIsMeasurement
                                  ? .dsCaption.weight(.semibold).monospacedDigit()
                                  : .dsCaption.weight(.semibold))
                            .foregroundStyle(.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    Text("\(desc) · \(race.typicalWeeks.lowerBound)\u{2060}–\u{2060}\(race.typicalWeeks.upperBound)\u{00A0}wks")
                        .font(.dsCaption).foregroundStyle(.textSecondary)
                }
                Spacer()
                OBRadio(isSelected: isSelected, color: .brand)
            }
            .padding(AppSpacing.lg)
            .strideCard(cornerRadius: AppRadius.lg)
            .overlay(RoundedRectangle(cornerRadius: AppRadius.lg, style: .continuous)
                .strokeBorder(isSelected ? Color.brand : Color.clear, lineWidth: 2))
        }
        .buttonStyle(BouncyButtonStyle()).foregroundStyle(.primary)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - OBCustomDistanceCard

/// Lets the runner dial in an arbitrary goal distance when `RaceType.custom` is selected.
/// The canonical value is stored in kilometres; the display adapts to the unit preference.
struct OBCustomDistanceCard: View {
    @Binding var distanceKm: Double

    @Environment(AppSettings.self) private var appSettings

    private var isImperial: Bool { appSettings.unitPreference == .imperial }

    /// Common goal distances offered as one-tap chips (stored in kilometres). No 10K: that
    /// is a goal of its own on the step above, with its own training style.
    private let quickPicks: [(label: String, km: Double)] = [
        ("15K", 15), ("20K", 20), ("30K", 30), ("50K", 50)
    ]

    private var displayValue: String {
        isImperial
            ? "\((distanceKm * 0.621371).decimalString(fractionDigits: 1)) mi"
            : "\(distanceKm.decimalString(fractionDigits: 1)) km"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.mdPlus) {
            HStack(spacing: AppSpacing.smPlus) {
                StrideIcon(name: .ruler, size: 18, color: .brand)
                Text("RACE DISTANCE")
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
                Spacer()
                Text(displayValue)
                    .font(.dsHeadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(.brandText)
            }

            Slider(value: $distanceKm, in: 1...80, step: 0.1)
                .tint(.brand)
                .accessibilityIdentifier("onboarding.customDistanceSlider")

            HStack(spacing: AppSpacing.sm) {
                ForEach(quickPicks, id: \.label) { pick in
                    let isOn = abs(distanceKm - pick.km) < 0.05
                    Button { distanceKm = pick.km } label: {
                        Text(pick.label)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                    // The shared chip: the route when chosen, a card when not.
                    .buttonStyle(.strideChip(selected: isOn))
                }
            }
        }
        .padding(AppSpacing.lg)
        .strideCard(cornerRadius: AppRadius.lg)
    }
}

// MARK: - OBRaceDetailsCard

struct OBRaceDetailsCard: View {
    @Binding var raceName: String
    @Binding var raceDate: Date

    let race: RaceType
    let minimumDate: Date

    private var trimmedRaceName: String {
        raceName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.mdPlus) {
            HStack(spacing: AppSpacing.smPlus) {
                StrideIcon(name: .flag, size: 18, color: .brand)
                Text("GOAL RACE")
                    .strideEyebrow()
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                Text("Race name")
                    .font(.dsCaption.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField("Austin \(race.displayName)", text: $raceName)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                    .font(.dsSubhead)
                    .padding(.horizontal, AppSpacing.mdPlus)
                    .padding(.vertical, AppSpacing.md)
                    // A field in a card is a well: the page's ground with the hairline,
                    // which turns red while the name is still missing.
                    .background(.surfacePrimary, in: RoundedRectangle(cornerRadius: AppRadius.md))
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.md)
                            .strokeBorder(
                                trimmedRaceName.isEmpty ? Color.destructive.opacity(0.35) : Color.cardStroke,
                                lineWidth: 1
                            )
                    )
            }

            DatePicker(
                "Race date",
                selection: $raceDate,
                in: minimumDate...,
                displayedComponents: .date
            )
            .font(.dsSubhead.weight(.semibold))
        }
        .padding(AppSpacing.lg)
        .strideCard(cornerRadius: AppRadius.lg)
    }
}

// MARK: - OBStartDateCard

struct OBStartDateCard: View {
    @Binding var startDate: Date
    let planWeeks: Int
    let isRacePlan: Bool
    let minimumDate: Date
    let maximumDate: Date?

    private var dateRange: ClosedRange<Date> {
        let upper = maximumDate ?? minimumDate.adding(days: 365)
        let lower = min(minimumDate, upper)
        return lower...upper
    }

    private var weeksLabel: String {
        guard isRacePlan else { return "Plan starts on this date" }
        return "\(planWeeks)-week plan ends on race day"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.mdPlus) {
            HStack(spacing: AppSpacing.smPlus) {
                StrideIcon(name: .calendar, size: 18, color: .brand)
                Text("START DATE")
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
            }

            DatePicker(
                "Start date",
                selection: $startDate,
                in: dateRange,
                displayedComponents: .date
            )
            .font(.dsSubhead.weight(.semibold))

            Text(weeksLabel)
                .font(.dsCaption)
                .foregroundStyle(.textSecondary)
        }
        .padding(AppSpacing.lg)
        .strideCard(cornerRadius: AppRadius.lg)
    }
}

// MARK: - OBLevelRow

enum OBFitnessSelection: CaseIterable, Sendable {
    case newToRunning
    case recreational
    case experienced
    case competitive

    /// Read from `FitnessLevel` rather than restated here, so the word on this card and the
    /// word Settings shows for the same answer cannot drift apart again (S9).
    var title: String { fitnessLevel.localizedName }

    var subtitle: String {
        switch self {
        // Not "run/walk": a race or fitness plan starts at continuous running. Run/walk is
        // the Start Running plan, which the level step offers beside this answer.
        case .newToRunning: return "Just getting started, or back after a long break."
        case .recreational: return "Run weekly. Casual but consistent."
        case .experienced:  return "Consistent training week to week."
        case .competitive:  return "Racing regularly with structured training."
        }
    }

    /// One level per option. `.experienced` and `.competitive` both mapped to `.advanced`
    /// until `FitnessLevel.competitive` existed, which made two of the four cards produce an
    /// identical plan — and say so, both reading "Plan starts ~25 mi/week" (S10).
    var fitnessLevel: FitnessLevel {
        switch self {
        case .newToRunning: return .beginner
        case .recreational: return .intermediate
        case .experienced:  return .advanced
        case .competitive:  return .competitive
        }
    }

    var barCount: Int {
        switch self {
        case .newToRunning: return 1
        case .recreational: return 2
        case .experienced: return 3
        case .competitive: return 4
        }
    }
}

struct OBFitnessRow: View {
    let selection: OBFitnessSelection
    /// Week one of the plan this level would build, in km, from
    /// `TrainingPlanService.previewWeeks`: the goal's training style, the run days and the
    /// runner's recent running in Health. `nil` hides the line, as for plans prescribed in
    /// minutes, which have no starting weekly distance to promise.
    let startingKm: Double?
    let isSelected: Bool
    let onSelect: () -> Void

    @Environment(AppSettings.self) private var appSettings

    private let barHeights: [CGFloat] = [8, 12, 16, 22]

    private func planStartLabel(_ km: Double) -> String {
        switch appSettings.unitPreference {
        case .metric:
            return String(format: "Plan starts ~%.0f km/week", km)
        case .imperial:
            return String(format: "Plan starts ~%.0f mi/week", km * 0.621371)
        }
    }

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: AppSpacing.xsPlus) {
                HStack(spacing: AppSpacing.smPlus) {
                    HStack(alignment: .bottom, spacing: 3) {
                        ForEach(0..<4, id: \.self) { index in
                            RoundedRectangle(cornerRadius: AppRadius.micro)
                                .fill(index < selection.barCount ? Color.brand : Color.secondary.opacity(0.12))
                                .frame(width: 5, height: barHeights[index])
                        }
                    }
                    .frame(width: 28, height: 22)

                    Text(selection.title)
                        .font(.dsHeadline.weight(.bold))
                        .kerning(-0.3)
                        .foregroundStyle(.primary)

                    Spacer()
                    OBRadio(isSelected: isSelected, color: .brand)
                }

                Text(selection.subtitle)
                    .font(.dsFootnote)
                    .kerning(-0.1)
                    .foregroundStyle(.textSecondary)
                    .padding(.leading, 38)

                if let startingKm {
                    Text(planStartLabel(startingKm))
                        .font(.dsCaption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary.opacity(0.75))
                        .padding(.leading, 38)
                }
            }
            .padding(AppSpacing.mdPlus)
            .strideCard(cornerRadius: AppRadius.md)
            .overlay(
                RoundedRectangle(cornerRadius: AppRadius.md, style: .continuous)
                    .strokeBorder(isSelected ? Color.brand : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(BouncyButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct OBLevelRow: View {
    let level: FitnessLevel
    /// Week one of the plan this level would build, in km (`TrainingPlanService.previewWeeks`).
    let startingKm: Double
    let isSelected: Bool
    let onSelect: () -> Void

    @Environment(AppSettings.self) private var appSettings

    private var desc: String {
        switch level {
        case .beginner: return "New to running or returning"
        case .intermediate: return "Comfortable running 3× per week"
        case .advanced: return "Consistent weekly mileage"
        case .competitive: return "Racing regularly with structured training"
        }
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: AppSpacing.md) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(level.localizedName).font(.dsSubhead.weight(.semibold))
                    Text(desc)
                        .font(.dsCaption).foregroundStyle(.textSecondary)
                    Text({
                        if appSettings.unitPreference == .imperial {
                            return String(format: "Starts ~%.0f mi/wk", startingKm * 0.621371)
                        }
                        return String(format: "Starts ~%.0f km/wk", startingKm)
                    }())
                        .font(.dsCaption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.textSecondary)
                }
                Spacer()
                OBRadio(isSelected: isSelected, color: .brand)
            }
            .padding(.horizontal, 18).padding(.vertical, AppSpacing.lg)
            .strideCard(cornerRadius: AppRadius.md)
            .overlay(RoundedRectangle(cornerRadius: AppRadius.md, style: .continuous)
                .strokeBorder(isSelected ? Color.brand : Color.clear, lineWidth: 2))
        }
        .buttonStyle(BouncyButtonStyle()).foregroundStyle(.primary)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - OBTimeWheelColumn

struct OBTimeWheelColumn: View {
    let label: String
    @Binding var value: Int
    let range: [Int]
    var isMuted = false

    var body: some View {
        VStack(spacing: AppSpacing.xsPlus) {
            Text(label)
                .strideEyebrow()
                .foregroundStyle(.textSecondary)

            Picker(label, selection: $value) {
                ForEach(range, id: \.self) { option in
                    Text(String(format: "%02d", option))
                        .font(.dsTitle1.monospacedDigit())
                        .foregroundStyle(isMuted ? .secondary : .primary)
                        .tag(option)
                }
            }
            .pickerStyle(.wheel)
            .frame(maxWidth: .infinity)
            .frame(height: 116)
            .clipped()
            .background(.surfaceTertiary, in: RoundedRectangle(cornerRadius: AppRadius.md))
            .overlay(
                RoundedRectangle(cornerRadius: AppRadius.xs)
                    .strokeBorder(Color.brand.opacity(0.32), lineWidth: 1.5)
                    .padding(.horizontal, AppSpacing.sm)
                    .frame(height: 42),
                alignment: .center
            )
        }
        .frame(maxWidth: .infinity)
    }
}

struct OBWheelColumnStyle: ViewModifier {
    let label: String

    func body(content: Content) -> some View {
        VStack(spacing: AppSpacing.xsPlus) {
            Text(label)
                .strideEyebrow()
                .foregroundStyle(.textSecondary)

            content
                .pickerStyle(.wheel)
                .frame(maxWidth: .infinity)
                .frame(height: 116)
                .clipped()
                .background(.surfaceTertiary, in: RoundedRectangle(cornerRadius: AppRadius.md))
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.xs)
                        .strokeBorder(Color.brand.opacity(0.32), lineWidth: 1.5)
                        .padding(.horizontal, AppSpacing.sm)
                        .frame(height: 42),
                    alignment: .center
                )
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - OBPaceCell

struct OBPaceCell: View {
    let zone: String
    let color: Color
    let pace: String

    var body: some View {
        HStack(spacing: AppSpacing.smPlus) {
            Circle().fill(color).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                // The zone colour stays on the dot; as small text it fails contrast.
                Text(zone)
                    .strideEyebrow()
                    .foregroundStyle(.textSecondary)
                Text(pace)
                    .font(.dsSubhead.weight(.semibold).monospacedDigit())
            }
            Spacer()
        }
        .padding(.horizontal, AppSpacing.md).padding(.vertical, AppSpacing.smPlus)
        .strideCard(cornerRadius: AppRadius.md)
    }
}

// MARK: - OBPermissionRow

struct OBPermissionRow: View {
    let icon: StrideIconName
    let label: String
    let desc: String
    let tint: Color
    let isOn: Bool
    var isActive: Bool = false

    var body: some View {
        HStack(spacing: AppSpacing.mdPlus) {
            ZStack {
                RoundedRectangle(cornerRadius: AppRadius.md)
                    .fill(tint.opacity(isActive ? 0.25 : 0.15))
                    .frame(width: 40, height: 40)
                StrideIcon(name: icon, size: 20, color: tint, strokeWeight: 2.2)
            }
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text(label).font(.dsSubhead.weight(.semibold))
                Text(isActive ? "Requesting access…" : desc)
                    .font(.dsCaption).foregroundStyle(isActive ? Color.brandText : Color.secondary)
                    .adaptiveAnimation(AppAnimation.quick, value: isActive)
            }
            Spacer()
            // Status, not a control. This row has no tap target — the CTA at the bottom
            // requests all three in sequence — but an empty stroked circle is the standard
            // unchecked-checkbox shape, so on a row with an icon, a title and a subtitle it
            // read as "tap me to grant this" (S14). "Not yet" says the same thing without
            // promising an interaction that isn't there.
            Group {
                if isActive {
                    ProgressView().tint(tint)
                        .frame(height: 28)
                } else if isOn {
                    HStack(spacing: AppSpacing.xsPlus) {
                        ZStack {
                            Circle().fill(Color.success)
                                .frame(width: 22, height: 22)
                            StrideIcon(name: .check, size: 11, color: .onFill, strokeWeight: 3)
                        }
                        Text("Allowed")
                            .font(.dsCaption.weight(.semibold))
                            .foregroundStyle(Color.successText)
                    }
                    .frame(height: 28)
                } else {
                    Text("Not yet")
                        .font(.dsCaption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(height: 28)
                }
            }
            .adaptiveAnimation(AppAnimation.quick, value: isActive)
            .adaptiveAnimation(AppAnimation.bouncy, value: isOn)
        }
        .padding(.vertical, AppSpacing.md)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isActive ? "Requesting" : isOn ? "Allowed" : "Not yet granted")
    }
}

// MARK: - OBRadio

struct OBRadio: View {
    let isSelected: Bool
    let color: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The fill grows in; under Reduce Motion it only fades.
    private var fillTransition: AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.4).combined(with: .opacity)
    }

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(isSelected ? color : Color.secondary.opacity(0.35), lineWidth: 2)
                .frame(width: 22, height: 22)
            if isSelected {
                Circle().fill(color).frame(width: 22, height: 22)
                    .transition(fillTransition)
                StrideIcon(name: .check, size: 12, color: .onFill, strokeWeight: 3)
                    .transition(fillTransition)
            }
        }
        .adaptiveAnimation(AppAnimation.snappy, value: isSelected)
    }
}

// MARK: - OBReady

struct OBReady: View {
    let goalRace: RaceType
    let planWeeks: Int
    var progressTotal = 8
    let goalTimeSeconds: Double
    let estimatedWorkouts: Int
    /// The plan's weeks as it will build them (`TrainingPlanService.previewWeeks`), so the
    /// peak and the chart are the plan's own numbers rather than an approximation of them.
    let weeks: [TrainingPlanService.WeekVolume]
    /// True when the runner's recent running in Health lowered the plan's first weeks, so
    /// the screen can say why week one is smaller than the level they picked suggests.
    var startsFromRecentRunning = false
    let isCreatingPlan: Bool
    /// This screen used to draw the progress bar without the chevron every other step has,
    /// which made the one screen most likely to prompt a change of mind — the first sight of
    /// peak mileage, week count and the phase breakdown — the only one you could not go back
    /// from (S16).
    let onBack: () -> Void
    let onViewPlan: () -> Void

    @Environment(AppSettings.self) private var appSettings

    /// Peak weekly volume, expressed in the user's preferred unit.
    private var peakMiles: Int {
        let peakKm = weeks.map(\.scheduledKm).max() ?? 0
        return appSettings.unitPreference == .imperial
            ? max(1, Int((peakKm * 0.621371).rounded()))
            : max(1, Int(peakKm.rounded()))
    }

    /// Shares `durationString` with the Plan tab rather than reimplementing it.
    ///
    /// This used to round where `durationString` truncates, so the same plan's finish time
    /// read 26:24 here and 26:23 one screen later (S11).
    private var goalTimeLabel: String { goalTimeSeconds.durationString }

    var body: some View {
        ZStack(alignment: .bottom) {
            MapBackdrop().ignoresSafeArea()

            VStack(spacing: 0) {
                // Chrome: the progress bar full, with the counter at total/total
                Spacer().frame(height: 54)
                HStack(spacing: AppSpacing.mdPlus) {
                    OBBackButton(
                        identifier: "onboarding.back.\(progressTotal)",
                        isDisabled: isCreatingPlan,
                        action: onBack
                    )

                    // The same bar as the step chrome, full (U7). The `GeometryReader` this
                    // replaces was measuring a width only to fill all of it.
                    StrideProgressBar(value: 1, height: 4)
                        .accessibilityHidden(true)
                    Text("\(progressTotal)/\(progressTotal)")
                        .font(.dsCaption2.weight(.bold).monospacedDigit())
                        .foregroundStyle(.textSecondary)
                }
                .padding(.horizontal, AppSpacing.xxl)
                .padding(.top, AppSpacing.sm)
                .padding(.bottom, 22)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: AppSpacing.lg) {
                        // Header
                        VStack(alignment: .leading, spacing: AppSpacing.sm) {
                            Text("Your plan")
                                .strideEyebrow()
                                .foregroundStyle(.brandText)
                            Text("\(planWeeks)-week \(goalRace.localizedName) plan\nbuilt for you.")
                                .font(.dsTitle1.weight(.heavy))
                                .kerning(-0.7)
                                .foregroundStyle(.primary)
                                .lineSpacing(-2)
                        }

                        // Summary card: the screen's one hero.
                        HStack(spacing: 0) {
                            // "PROJECTED", not "GOAL": `goalTimeSeconds` is
                            // `predictedTime(vdot:)` for the runner's *current* VDOT, so
                            // labelling it a goal told them their goal was to run exactly as
                            // fast as they already do (S12).
                            OBSummaryStat(label: "PROJECTED", value: goalTimeLabel)
                            Rectangle().fill(Color.secondary.opacity(0.2)).frame(width: 1, height: 36)
                            OBSummaryStat(label: "WEEKS", value: "\(planWeeks)")
                            Rectangle().fill(Color.secondary.opacity(0.2)).frame(width: 1, height: 36)
                            OBSummaryStat(
                                label: appSettings.unitPreference == .imperial ? "PEAK MI" : "PEAK KM",
                                value: "\(peakMiles)"
                            )
                        }
                        .padding(AppSpacing.lg)
                        .heroCard()

                        // Weekly mileage chart
                        WeeklyMileageChart(weeks: weeks, unit: appSettings.unitPreference)

                        if startsFromRecentRunning {
                            Text(
                                "Week one starts from your last four weeks of running in Health, then builds about 10% a week.",
                                comment: "Onboarding plan summary: why the first weeks are lighter than usual"
                            )
                            .font(.dsFootnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, AppSpacing.xxl)
                    .padding(.top, AppSpacing.sm)
                    .padding(.bottom, AppSpacing.lg)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) { cta }
            }
        }
    }

    private var cta: some View {
        Button(action: onViewPlan) {
            Group {
                if isCreatingPlan {
                    ProgressView().tint(.onFill)
                } else {
                    HStack(spacing: AppSpacing.smPlus) {
                        Text("Start training")
                        StrideIcon(name: .chevronRight, size: 15, color: .onFill, strokeWeight: 2.6)
                    }
                }
            }
        }
        .buttonStyle(.strideButton())
        .disabled(isCreatingPlan)
        .accessibilityIdentifier("onboarding.startTraining")
        .padding(.horizontal, AppSpacing.xxl)
        .padding(.top, AppSpacing.sm)
        .padding(.bottom, 44)
    }
}

// MARK: - OBSummaryStat

private struct OBSummaryStat: View {
    let label: String
    let value: String

    var body: some View {
        VStack(spacing: AppSpacing.xsPlus) {
            Text(label)
                .strideEyebrow()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(value)
                .font(.dsTitle2.monospacedDigit())
                .kerning(-0.5)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .padding(.horizontal, AppSpacing.xs)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - WeeklyMileageChart

private struct WeeklyMileageChart: View {
    let weeks: [TrainingPlanService.WeekVolume]
    let unit: UnitPreference

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var barsVisible = false

    /// Bars: (week number, distance in the runner's unit, phase), the plan's own weeks.
    private var bars: [(n: Int, mi: Int, phase: TrainingPhase)] {
        weeks.enumerated().map { index, week in
            let distance = unit == .imperial ? week.scheduledKm * 0.621371 : week.scheduledKm
            return (index + 1, max(1, Int(distance.rounded())), week.phase)
        }
    }

    private var peakMiles: Int { bars.map(\.mi).max() ?? 1 }

    private func barHeight(_ miles: Int) -> CGFloat {
        max(6, CGFloat(miles) / CGFloat(peakMiles) * 72)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
            Text("WEEKLY \(unit == .imperial ? "MILEAGE" : "KILOMETRES")")
                .strideEyebrow()
                .foregroundStyle(.textSecondary)

            HStack(alignment: .bottom, spacing: AppSpacing.xsPlus) {
                ForEach(Array(bars.enumerated()), id: \.element.n) { index, bar in
                    VStack(spacing: AppSpacing.xs) {
                        Text("\(bar.mi)")
                            .font(.dsCaption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.textSecondary)
                            .opacity(barsVisible ? 1 : 0)
                        RoundedRectangle(cornerRadius: AppRadius.micro)
                            .fill(bar.phase.tint)
                            .frame(height: barsVisible || reduceMotion ? barHeight(bar.mi) : 2)
                            // Grow in like a progress bar, staggering only the first six;
                            // under Reduce Motion they are there from the start.
                            .animation(
                                reduceMotion
                                    ? AppAnimation.reduced
                                    : AppAnimation.gentle.delay(Double(min(index, 6)) * AppAnimation.stagger),
                                value: barsVisible
                            )
                        Text("W\(bar.n)")
                            .font(.dsCaption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 104)
            .task { barsVisible = true }

            // Legend. Driven off the same `tint` the bars use, rather than a second list of
            // colours that has to be kept in step with the first by hand.
            HStack(spacing: AppSpacing.md) {
                ForEach([TrainingPhase.base, .build, .peak, .taper], id: \.self) { phase in
                    let name = phase.localizedName
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: AppRadius.micro)
                            .fill(phase.tint)
                            .frame(width: 8, height: 8)
                        Text(name)
                            .font(.dsCaption2.weight(.semibold))
                            .foregroundStyle(.textSecondary)
                    }
                }
            }
            .padding(.top, AppSpacing.xs)
        }
        .padding(AppSpacing.lg)
        .strideCard(cornerRadius: AppRadius.lg)
    }
}

// MARK: - OBTitleTagLayout

/// A card title with its short tag ("Start Running  Run/walk"): on one baseline, or the tag
/// under the title at accessibility sizes, where side by side split the title mid-word.
struct OBTitleTagLayout<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: AppSpacing.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: AppSpacing.sm))
        layout(content)
    }
}

// MARK: - OBEquipmentGrid

struct OBEquipmentGrid: View {
    @Binding var selectedEquipment: Set<StrengthEquipment>
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Two columns, or one at accessibility sizes, where two split "Body- / weight".
    private var columns: [GridItem] {
        typeSize.isAccessibilitySize
            ? [GridItem(.flexible())]
            : [GridItem(.flexible()), GridItem(.flexible())]
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: AppSpacing.smPlus) {
            ForEach(StrengthEquipment.allCases, id: \.self) { item in
                OBEquipmentCard(
                    equipment: item,
                    isSelected: selectedEquipment.contains(item)
                ) {
                    if selectedEquipment.contains(item) {
                        selectedEquipment.remove(item)
                    } else {
                        selectedEquipment.insert(item)
                    }
                }
            }
        }
    }
}

// MARK: - OBEquipmentCard

struct OBEquipmentCard: View {
    let equipment: StrengthEquipment
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        // The same selection as every other onboarding card: a card, a brand stroke and
        // `OBRadio`, rather than a brand-tinted fill and a system checkmark.
        Button(action: onTap) {
            // Icon and radio on a row above the name, so the name gets the card's full
            // width: beside them, "Bodyweight", "Dumbbells" and "Kettlebell" broke
            // mid-word and "Resistance Bands" shrank to fit.
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                HStack {
                    iconView
                    Spacer(minLength: 0)
                    OBRadio(isSelected: isSelected, color: .brand)
                }
                labelView
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, AppSpacing.mdPlus)
            .padding(.vertical, AppSpacing.md)
            .strideCard(cornerRadius: AppRadius.md)
            .overlay(
                RoundedRectangle(cornerRadius: AppRadius.md, style: .continuous)
                    .strokeBorder(isSelected ? Color.brand : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(BouncyButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var iconView: some View {
        Image(systemName: equipment.systemImage)
            .font(.dsBody.weight(.medium))
            .foregroundStyle(isSelected ? Color.brand : Color.secondary)
    }

    /// Two lines reserved on every card, so "Resistance Bands" wraps at its space and the
    /// grid's cards stay one height. No scale factor: every name is set at one size.
    private var labelView: some View {
        Text(equipment.localizedName)
            .font(.dsSubhead.weight(.semibold))
            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
            .multilineTextAlignment(.leading)
            .lineLimit(2, reservesSpace: true)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - OBStrengthFocusPicker

struct OBStrengthFocusPicker: View {
    @Binding var focus: StrengthFocus

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
            Text("Training focus")
                .strideEyebrow()
                .foregroundStyle(.textSecondary)
                .padding(.horizontal, AppSpacing.xs)

            VStack(spacing: AppSpacing.sm) {
                ForEach(StrengthFocus.allCases, id: \.self) { option in
                    OBStrengthFocusRow(
                        option: option,
                        isSelected: focus == option,
                        onTap: { focus = option }
                    )
                }
            }
        }
    }
}

private struct OBStrengthFocusRow: View {
    let option: StrengthFocus
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: AppSpacing.md) {
                OBRadio(isSelected: isSelected, color: .brand)
                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                    Text(option.localizedName)
                        .font(.dsSubhead.weight(.semibold))
                        .foregroundStyle(Color.primary)
                    Text(option.subtitle)
                        .font(.dsCaption)
                        .foregroundStyle(Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            .padding(.horizontal, AppSpacing.mdPlus)
            .padding(.vertical, AppSpacing.md)
            .strideCard(cornerRadius: AppRadius.md)
            .overlay(
                RoundedRectangle(cornerRadius: AppRadius.md, style: .continuous)
                    .strokeBorder(isSelected ? Color.brand : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
