import Foundation

// MARK: - Release notes

/// One App Store release as the app tells it: the What's New sheet shows its headline
/// features once, after the update, and Settings → What's new in Stride lists every
/// release so a runner can go back and read them.
///
/// Releases are keyed by their `major.minor` version (`Release.key(forMarketingVersion:)`),
/// so a 1.2.1 bug-fix build reads 1.2's notes rather than showing the sheet again.
struct Release: Identifiable, Hashable, Sendable {
    /// `major.minor`, matching `MARKETING_VERSION` in `ci_scripts/Version.xcconfig`.
    let version: String
    /// The day it went live on the App Store, or `nil` while it is still in TestFlight.
    let releaseDate: DateComponents?
    /// One line under the version on the sheet.
    let headline: String
    /// The marketable features, each a page of the What's New sheet with its screenshot.
    let features: [ReleaseFeature]
    /// Smaller changes, listed on the full release notes only.
    let improvements: [String]
    let fixes: [String]

    var id: String { version }

    /// The `major.minor` key for a marketing version: "1.2.1" → "1.2", "2" → "2.0".
    /// Anything that isn't dotted numbers comes back unchanged.
    static func key(forMarketingVersion version: String) -> String {
        let parts = version.split(separator: ".").map(String.init)
        guard !parts.isEmpty, parts.allSatisfy({ Int($0) != nil }) else { return version }
        return "\(parts[0]).\(parts.count > 1 ? parts[1] : "0")"
    }

    /// Orders two `major.minor` keys numerically, so "1.10" comes after "1.9".
    /// Non-numeric keys compare as text.
    static func isNewer(_ lhs: String, than rhs: String) -> Bool {
        let left = lhs.split(separator: ".").compactMap { Int($0) }
        let right = rhs.split(separator: ".").compactMap { Int($0) }
        guard left.count == lhs.split(separator: ".").count,
              right.count == rhs.split(separator: ".").count else { return lhs > rhs }
        for index in 0..<max(left.count, right.count) {
            let l = index < left.count ? left[index] : 0
            let r = index < right.count ? right[index] : 0
            if l != r { return l > r }
        }
        return false
    }
}

/// A headline feature: a page of the What's New sheet.
struct ReleaseFeature: Identifiable, Hashable, Sendable {
    /// Stable within its release; names the screenshot (`screenshotName`).
    let id: String
    let title: String
    let body: String
    /// Drawn on the page when the release has no screenshot for this feature.
    let icon: StrideIconName
    /// Whether `WhatsNewScreenshotTests` captures this feature. Only 1.2 onwards: older
    /// releases' features no longer look the way they did when they shipped.
    var hasScreenshot = false

    /// The image set in `Stride/Resources/WhatsNew.xcassets` holding this feature's
    /// screenshot, for example `whatsnew-1.2-heatmap`. The What's New screenshots
    /// workflow writes it; until it has run, the page falls back to `icon`.
    func screenshotName(in release: Release) -> String? {
        hasScreenshot ? "whatsnew-\(release.version)-\(id)" : nil
    }
}

// MARK: - The catalog

/// Every release, newest first. Add the next one at the top when its version is bumped;
/// `ReleaseNotesTests` checks the current `MARKETING_VERSION` has an entry, so a release
/// can't ship without one by accident.
enum ReleaseNotes {

    static let all: [Release] = [v2point1, v2point0, v1point2, v1point1, v1point0]

    /// The notes for a marketing version ("1.2.1" finds 1.2), or `nil` if it has none.
    static func release(forMarketingVersion version: String) -> Release? {
        let key = Release.key(forMarketingVersion: version)
        return all.first { $0.version == key }
    }

    // MARK: 2.1

    /// 2.1: Home becomes the runner's own, under a living header that shows the day,
    /// the weather and where they run. `releaseDate` stays nil until it is live.
    static let v2point1 = Release(
        version: "2.1",
        releaseDate: nil,
        headline: "A Home that's yours, under a sky that knows your day.",
        features: [
            ReleaseFeature(
                id: "home",
                title: "Make Home yours",
                body: "Tap Edit Home to pick the cards you want, drag them into your order, and set them side by side or full width. Save a few layouts and switch between them.",
                icon: .home,
                hasScreenshot: true
            ),
            ReleaseFeature(
                id: "living-header",
                title: "A sky that knows your day",
                body: "Home's header follows the real sun and the weather where you run, from prairie to mountains to coast. Your runner heads out on run days, sits it out on rest days and hits the mat on strength days. Your week sits right in the sky.",
                icon: .cloud,
                hasScreenshot: true
            ),
            ReleaseFeature(
                id: "home-charts",
                title: "Your numbers at a glance",
                body: "Weekly distance, run days and easy pace cards on Home. Tap one for a full-screen graph you can drag through.",
                icon: .chart,
                hasScreenshot: true
            ),
            ReleaseFeature(
                id: "coach-voice",
                title: "A coach line written for today",
                body: "Apple Intelligence writes Home's headline and coach tip from your training. Pick a Calm, Warm or Cheeky voice, and pull down to refresh.",
                icon: .sparkles
            ),
        ],
        improvements: [
            "Runs from your Watch reach your iPhone through iCloud, even when it wasn't nearby.",
            "Your plan reaches your Watch through iCloud too, so today's run is there without your phone.",
            "Opening a run is much faster with a long run history.",
            "Clearer text in light mode, and new Stride icons across the app.",
        ],
        fixes: [
            "The Watch shows today's run, not a missed strength session from earlier.",
            "The run page and the coach agree on how hard a run was.",
            "Pace reads min/mi everywhere.",
        ]
    )

    // MARK: 2.0

    /// The three 2.0 headliners: runs on the Watch alone, training groups with friends and
    /// workouts the runner builds. The Watch pages have no screenshot here, because
    /// `WhatsNewScreenshotTests` captures the iPhone; the App Store's Watch set shows them.
    static let v2point0 = Release(
        version: "2.0",
        releaseDate: DateComponents(year: 2026, month: 12, day: 3),
        headline: "Run with just your Watch, train with friends, and build your own workouts.",
        features: [
            ReleaseFeature(
                id: "watch-runs",
                title: "Leave your phone at home",
                body: "Start today's run in Stride on Apple Watch. Time, distance, pace and heart rate zone on your wrist, saved to Apple Health and ticked off in your plan.",
                icon: .run
            ),
            ReleaseFeature(
                id: "friends",
                title: "Train with friends",
                body: "Start a group, send the link, and see each other's training weeks: what was planned and what got done. Cheer a friend's run, or train for their race too. Routes, heart rate and times of day stay on your phone.",
                icon: .person,
                hasScreenshot: true
            ),
            ReleaseFeature(
                id: "custom-workouts",
                title: "Build your own workouts",
                body: "Intervals, tempo blocks, pyramids or fartlek, step by step, or start from a classic. Run one from your iPhone or Watch, swap it onto a plan day, or send it to the Workout app.",
                icon: .bolt,
                hasScreenshot: true
            ),
            ReleaseFeature(
                id: "watch-steps",
                title: "Intervals on your wrist",
                body: "Your Watch walks you through warm-up, reps, recoveries and cool-down, with a tap at each step and your target pace in green when you're on it. Splits and steps are spoken through your AirPods or the Watch speaker.",
                icon: .timer
            ),
        ],
        improvements: [
            "Runs on the Watch pause when you stop at a crossing and carry on when you do.",
            "If the Watch restarts mid-run, the run picks up where it left off.",
            "Water Lock and a low-battery warning while you run on the Watch.",
            "Plan tools: Smart Adapt, insights, friends and your workouts in one grid on Plan.",
            "Your year in running on Home through December.",
            "Progress opens faster with a long run history.",
        ],
        fixes: [
            "The week's target counts the full length of interval sessions.",
            "The heart-rate zones card on Progress reads clearly and says which max heart rate it uses.",
        ]
    )

    // MARK: 1.2

    static let v1point2 = Release(
        version: "1.2",
        releaseDate: DateComponents(year: 2026, month: 11, day: 25),
        headline: "See your running like never before, and share it your way.",
        features: [
            ReleaseFeature(
                id: "progress",
                title: "Progress, all on one page",
                body: "Filter by period and run type, tap a week to see its runs, and drag across any chart for the exact number.",
                icon: .chart,
                hasScreenshot: true
            ),
            ReleaseFeature(
                id: "best-efforts",
                title: "Best efforts and fitness",
                body: "Your fastest 1K, mile, 5K and more, found inside every run. Plus fitness, fatigue and form from your training load.",
                icon: .trophy,
                hasScreenshot: true
            ),
            ReleaseFeature(
                id: "heatmap",
                title: "Every route on one map",
                body: "A heatmap of everywhere you run. Open it full screen, filter by year or run type, tap a street to see the runs that went along it, and spot the new ground you broke.",
                icon: .location,
                hasScreenshot: true
            ),
            ReleaseFeature(
                id: "run-analysis",
                title: "Run analysis",
                body: "Pace, heart rate and elevation on one timeline. Scrub through a run to see what happened on that hill.",
                icon: .mountain,
                hasScreenshot: true
            ),
            ReleaseFeature(
                id: "share-studio",
                title: "Share studio",
                body: "Story, post, square and sticker cards for your runs, and a video of your route drawing itself in. Privacy zones hide where you start and finish.",
                icon: .export,
                hasScreenshot: true
            ),
            ReleaseFeature(
                id: "training-break",
                title: "Not feeling your best?",
                body: "Ill, injured or away? Ease off or pause your plan, and Stride brings you back gently. The coach knows you're on a break.",
                icon: .heart,
                hasScreenshot: true
            ),
        ],
        improvements: [
            "Share your goal race with a friend: the invite sets up their plan for the same race.",
            "Plan Replay: a finished plan as story cards to share.",
            "Strength workouts from Apple Health come into Stride, without duplicates, with their heart rate. The coach sees them too.",
            "Plan a route from a planned workout, already set to its distance.",
            "Importing years of runs from Apple Health no longer runs out of memory.",
            "Faster everywhere for people with a long run history.",
        ],
        fixes: [
            "Routes from Apple Watch runs that reach Apple Health late now appear.",
            "Progress charts read clearly over years of runs.",
            "Several Progress dashboard layout fixes.",
        ]
    )

    // MARK: 1.1

    static let v1point1 = Release(
        version: "1.1",
        releaseDate: DateComponents(year: 2026, month: 11, day: 10),
        headline: "Our biggest update yet.",
        features: [
            ReleaseFeature(
                id: "start-running",
                title: "Start Running plans",
                body: "Never run before, or coming back after time off? A run/walk plan builds you to 30 minutes non-stop, with spoken Run and Walk cues.",
                icon: .walk
            ),
            ReleaseFeature(
                id: "strength",
                title: "Strength training",
                body: "Log real weights, see what you lifted last time, and get a suggested load for next time. Rest timer, how-to cues and swaps for every exercise.",
                icon: .dumbbell
            ),
            ReleaseFeature(
                id: "course-pacing",
                title: "Course-aware race pacing",
                body: "Add your race's course GPX in the Race Day hub and Stride paces each split for the hills.",
                icon: .flag
            ),
            ReleaseFeature(
                id: "year-recap",
                title: "Your year in running",
                body: "A swipeable recap of your year with cards to share, in Achievements and on Home in December and January.",
                icon: .calendar
            ),
            ReleaseFeature(
                id: "coach-plan-changes",
                title: "Ask the coach to change your plan",
                body: "Tell the AI coach \"add an interval run this week\" or \"make Friday a rest day\" and confirm the change on a card.",
                icon: .bolt
            ),
        ],
        improvements: [
            "10K is now a goal race with its own training.",
            "New plans start from your recent running in Apple Health.",
            "The AI coach matches your experience: plain language for new runners, more detail for experienced ones.",
            "Redesigned planned workout screen.",
            "The Apple Watch app installs on watchOS 26 and gets your next session the evening before.",
            "Edits you make to a session are kept for a week instead of being overwritten.",
            "Indoor runs keep recording with the phone locked.",
            "More accurate elevation gain.",
        ],
        fixes: [
            "A run in progress is recovered if the app is closed or crashes.",
            "No more duplicate runs when the same run is recorded twice.",
            "Every split is recorded on indoor runs.",
            "The heat tip no longer appears on cold, humid days.",
        ]
    )

    // MARK: 1.0

    static let v1point0 = Release(
        version: "1.0",
        releaseDate: DateComponents(year: 2026, month: 11, day: 4),
        headline: "Stride's first release.",
        features: [
            ReleaseFeature(
                id: "coach",
                title: "An AI running coach",
                body: "Reads every run, answers your questions and keeps your plan on track, on your iPhone.",
                icon: .bolt
            ),
            ReleaseFeature(
                id: "plans",
                title: "Adaptive training plans",
                body: "5K to marathon, built around your days and your pace, and adjusted as you go.",
                icon: .calendar
            ),
            ReleaseFeature(
                id: "tracking",
                title: "Run tracking",
                body: "GPS runs with spoken cues, an Apple Watch app, widgets and Apple Health sync.",
                icon: .run
            ),
        ],
        improvements: [],
        fixes: []
    )
}
