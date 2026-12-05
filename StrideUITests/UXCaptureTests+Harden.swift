import XCTest

/// Captures for a hardening review: the same screens under inputs the main pass never
/// uses. Each test relaunches with its own arguments, so the rest of the pass is
/// untouched.
///
/// - A German region: metric units, a decimal comma, 24-hour times and day-first dates.
/// - Every string doubled (`-NSDoubleLocalizedStrings`), as a stand-in for the 30–40%
///   longer text a translation brings. Stride ships in English only, so this is about
///   headroom, not a real language.
/// - Long, accented, CJK and emoji names in the places runners type them.
extension UXCaptureTests {

    /// Metric units, decimal commas and 24-hour times from the region alone, as a runner
    /// in Germany gets on first launch.
    func testHardenGermanRegion() throws {
        relaunch(["--uitesting", "--seed-demo-data", "-AppleLocale", "de_DE"])
        skipOnboarding()
        capture("harden-de-home")
        for tab in ["Plan", "History", "Progress"] {
            selectTab(tab)
            sleep(2)
            capture("harden-de-\(tab.lowercased())")
        }
        selectTab("History")
        sleep(1)
        let firstRun = app.buttons["history.run"].firstMatch
        if firstRun.waitForExistence(timeout: 10) {
            firstRun.tap()
            sleep(3)
            captureScrollingScreen(named: "harden-de-run-summary", screens: 2)
        } else {
            capture("missing-harden-de-run-summary")
            XCTFail("The demo history has no runs to open")
        }
    }

    /// Every localized string twice over, to show where text has no room to grow.
    func testHardenDoubledStrings() throws {
        relaunch(["--uitesting", "--seed-demo-data", "-NSDoubleLocalizedStrings", "YES"])
        if app.buttons["onboarding.getStarted"].waitForExistence(timeout: 15) {
            capture("harden-double-welcome")
        }
        skipOnboarding()
        capture("harden-double-home")
        for tab in ["Plan", "History", "Progress"] {
            selectTab(tab)
            sleep(2)
            captureScrollingScreen(named: "harden-double-\(tab.lowercased())", screens: 2)
        }
        selectTab("Home")
        sleep(1)
        let settings = app.buttons["home.settings"]
        if settings.waitForExistence(timeout: 5) {
            settings.tap()
            sleep(2)
            captureScrollingScreen(named: "harden-double-settings", screens: 2)
        }
    }

    /// Long, accented, CJK and emoji names: saved workouts, friends and the group.
    func testHardenLongNames() throws {
        relaunch(["--uitesting", "--seed-demo-data", "--seed-long-names"])
        skipOnboarding()

        selectTab("Plan")
        sleep(2)
        let myWorkouts = app.buttons["plan.myWorkoutsRow"]
        _ = myWorkouts.waitForExistence(timeout: 5)
        if scrollIntoView(myWorkouts) {
            myWorkouts.tap()
            sleep(2)
            capture("harden-long-my-workouts")
            app.navigationBars.firstMatch.buttons.element(boundBy: 0).tap()
            sleep(1)
        } else {
            capture("missing-harden-long-my-workouts")
        }

        selectTab("Plan")
        sleep(2)
        let friends = app.buttons["plan.friendsRow"]
        _ = friends.waitForExistence(timeout: 5)
        guard scrollIntoView(friends) else {
            capture("missing-harden-long-friends")
            return XCTFail("Could not reach Train with friends")
        }
        friends.tap()
        sleep(2)
        capture("harden-long-friends")
        let group = app.buttons["friends.group"].firstMatch
        guard group.waitForExistence(timeout: 8) else {
            capture("missing-harden-long-group")
            return XCTFail("The demo friends list has no group")
        }
        group.tap()
        sleep(2)
        captureScrollingScreen(named: "harden-long-group", screens: 2)
    }
}
