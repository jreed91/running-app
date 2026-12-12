import XCTest

/// Screens the main walk never opens: one level further into Plan, Home, Progress and
/// Settings, plus a new user's empty app, the Start Running onboarding and What's New.
///
/// Each is its own test, so it starts from a fresh launch (`setUpWithError`) rather than
/// from wherever the screen before it left the app. A sheet or cover with no obvious way
/// out is simply left open; the next test relaunches.
extension UXCaptureTests {

    // MARK: - Plan

    /// A planned session's page, and the route planner it opens.
    func testCaptureWorkoutDetailAndRoutePlanner() throws {
        skipOnboarding()
        selectTab("Plan")
        sleep(2)
        let week = app.buttons["plan.weekRow"].firstMatch
        _ = week.waitForExistence(timeout: 5)
        guard scrollIntoView(week) else {
            capture("missing-workout-detail")
            return XCTFail("Plan has no week row to expand")
        }
        week.tap()
        sleep(1)
        // The week opens with its first session under the navigation bar, where it is
        // not hittable, and `scrollIntoView` only scrolls down the page. Take the first
        // session row that sits fully on screen instead (CI runs 47385632420, 47393422403).
        guard let session = firstOnScreen(identifier: "plan.workout")
            ?? firstOnScreen(label: "Easy") else {
            capture("missing-workout-detail")
            return XCTFail("The expanded week shows no sessions on screen")
        }
        session.tap()
        let planRoute = app.buttons["workoutDetail.planRoute"]
        guard app.buttons["workoutDetail.start"].waitForExistence(timeout: 8)
            || planRoute.waitForExistence(timeout: 2) else {
            capture("missing-workout-detail")
            return XCTFail("The session did not open its detail page")
        }
        sleep(2)
        captureScrollingScreen(named: "workout-detail")
        scrollToTop()

        _ = planRoute.waitForExistence(timeout: 3)
        guard scrollIntoView(planRoute) else {
            capture("missing-route-planner")
            return XCTFail("The session has no Plan a route button")
        }
        planRoute.tap()
        sleep(3)
        captureScrollingScreen(named: "route-planner", screens: 2)
    }

    /// "Not feeling your best?": the training break sheet.
    func testCaptureTrainingBreak() throws {
        skipOnboarding()
        selectTab("Plan")
        sleep(2)
        let row = app.buttons["plan.trainingBreakRow"]
        _ = row.waitForExistence(timeout: 5)
        guard scrollIntoView(row) else {
            capture("missing-training-break")
            return XCTFail("Plan has no Not feeling your best? row")
        }
        row.tap()
        sleep(2)
        captureScrollingScreen(named: "training-break", screens: 2)
    }

    /// A friends group's own page, where race invites and cheers live.
    func testCaptureFriendsGroup() throws {
        skipOnboarding()
        selectTab("Plan")
        sleep(2)
        let friends = app.buttons["plan.friendsRow"]
        _ = friends.waitForExistence(timeout: 5)
        guard scrollIntoView(friends) else {
            capture("missing-friends-group")
            return XCTFail("Could not reach Train with friends")
        }
        friends.tap()
        let group = app.buttons["friends.group"].firstMatch
        guard group.waitForExistence(timeout: 8) else {
            capture("missing-friends-group")
            return XCTFail("The demo friends list has no group")
        }
        group.tap()
        sleep(2)
        captureScrollingScreen(named: "friends-group")
    }

    // MARK: - Home

    /// An unplanned strength session, from Home.
    func testCaptureStrengthSession() throws {
        skipOnboarding()
        let start = app.buttons["dashboard.startUnplannedStrength"]
        _ = start.waitForExistence(timeout: 5)
        guard scrollIntoView(start) else {
            capture("missing-strength")
            return XCTFail("Home has no Start a strength session button")
        }
        start.tap()
        sleep(3)
        captureScrollingScreen(named: "strength-session", screens: 2)
    }

    /// The year in running. Home features it in December and keeps a quieter card in
    /// January; the rest of the year it lives on Achievements.
    func testCaptureYearRecap() throws {
        skipOnboarding()
        let homeButton = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'See your'")
        ).firstMatch
        if homeButton.waitForExistence(timeout: 3), scrollIntoView(homeButton) {
            homeButton.tap()
        } else {
            selectTab("Progress")
            sleep(1)
            app.buttons["Achievements"].firstMatch.tap()
            sleep(2)
            let card = app.buttons.matching(
                NSPredicate(format: "label CONTAINS 'Your year in running'")
            ).firstMatch
            guard card.waitForExistence(timeout: 5), scrollIntoView(card) else {
                capture("missing-year-recap")
                return XCTFail("Neither Home nor Achievements offered the year recap")
            }
            card.tap()
        }
        sleep(3)
        // The recap is a horizontal pager of cards, not a scrolling page.
        capture("year-recap-1")
        for card in 2...8 {
            app.swipeLeft(velocity: .slow)
            sleep(1)
            capture("year-recap-\(card)")
        }
    }

    // MARK: - Progress

    /// The full-screen route heatmap.
    func testCaptureHeatmap() throws {
        skipOnboarding()
        selectTab("Progress")
        sleep(2)
        let fullScreen = app.buttons["progress.heatmap.fullScreen"]
        _ = fullScreen.waitForExistence(timeout: 5)
        guard scrollIntoView(fullScreen) else {
            capture("missing-heatmap")
            return XCTFail("Progress has no heatmap Full screen button")
        }
        fullScreen.tap()
        // Map tiles load after the cover appears.
        sleep(5)
        capture("heatmap-full-screen")
    }

    // MARK: - Settings

    /// The two Settings pages with the most to them.
    func testCaptureSettingsPages() throws {
        skipOnboarding()
        let settingsButton = app.buttons["home.settings"]
        guard settingsButton.waitForExistence(timeout: 5) else {
            return XCTFail("Home has no Settings button")
        }
        settingsButton.tap()
        sleep(2)
        for (identifier, name) in [
            ("settings.strengthTraining", "settings-strength"),
            ("settings.routePrivacy", "settings-route-privacy")
        ] {
            let row = app.buttons[identifier]
            _ = row.waitForExistence(timeout: 5)
            guard scrollIntoView(row) else {
                capture("missing-\(name)")
                XCTFail("Settings has no \(identifier) row")
                continue
            }
            row.tap()
            // In CI run 47385632420 the second row's tap landed while the list was still
            // settling from the back navigation and nothing opened; tap again if so.
            // Done belongs to the Settings root only.
            sleep(2)
            if app.buttons["settings.done"].exists, row.isHittable {
                row.tap()
            }
            sleep(2)
            captureScrollingScreen(named: name, screens: 2)
            scrollToTop()
            // The page's own Back button. The first navigation bar's first button can be
            // Home's, under the Settings sheet: since Home's bar got Edit Home (#633), that
            // opened Edit Home over Settings and the next row was never found.
            let systemBack = app.navigationBars.buttons["BackButton"].firstMatch
            let back = systemBack.waitForExistence(timeout: 3) ? systemBack : app.buttons["Back"].firstMatch
            if back.waitForExistence(timeout: 3) {
                back.tap()
            } else {
                XCTFail("No Back button on \(name)")
            }
            sleep(1)
        }
    }

    // MARK: - Other launches

    /// A new user with no runs: what each tab shows before there is anything to show.
    func testCaptureEmptyStates() throws {
        relaunch(["--uitesting"])
        skipOnboarding()
        capture("empty-home")
        for tab in ["Plan", "History", "Progress"] {
            selectTab(tab)
            sleep(2)
            capture("empty-\(tab.lowercased())")
        }
    }

    /// Onboarding down the Start Running path, and the plan it makes.
    func testCaptureStartRunningOnboarding() throws {
        relaunch(["--uitesting"])
        let getStarted = app.buttons["onboarding.getStarted"]
        XCTAssertTrue(getStarted.waitForExistence(timeout: 15), "Onboarding never appeared")
        getStarted.tap()
        let option = app.buttons["onboarding.plan.startRunning"]
        guard option.waitForExistence(timeout: 8), scrollIntoView(option) else {
            capture("missing-start-running")
            return XCTFail("The goal step has no Start Running option")
        }
        option.tap()
        sleep(1)
        for step in 1...8 {
            let next = app.buttons["onboarding.primaryCTA.\(step)"]
            let skip = app.buttons["onboarding.secondaryCTA.\(step)"]
            guard next.waitForExistence(timeout: 4) || skip.exists else { continue }
            capture("start-running-\(step)")
            if step == 7, skip.exists { skip.tap() } else { next.tap() }
            sleep(1)
        }
        let startTraining = app.buttons["onboarding.startTraining"]
        guard startTraining.waitForExistence(timeout: 8) else {
            capture("missing-start-running-ready")
            return XCTFail("Start Running onboarding never reached its last step")
        }
        capture("start-running-ready")
        startTraining.tap()
        XCTAssertTrue(
            app.buttons["dashboard.startFreeRun"].waitForExistence(timeout: 20),
            "Never reached Home"
        )
        sleep(2)
        capture("start-running-home")
        selectTab("Plan")
        sleep(2)
        captureScrollingScreen(named: "start-running-plan", screens: 2)
    }

    /// The What's New sheet a returning user sees after an update.
    func testCaptureWhatsNew() throws {
        relaunch(["--uitesting", "--seed-demo-data", "--show-whats-new"])
        skipOnboarding(expectHome: false)
        let next = app.buttons["whatsNew.next"]
        guard next.waitForExistence(timeout: 10) else {
            capture("missing-whats-new")
            return XCTFail("The What's New sheet did not open")
        }
        sleep(1)
        capture("whats-new-1")
        for page in 2...6 where next.exists && next.label != "Start running" {
            next.tap()
            sleep(1)
            capture("whats-new-\(page)")
        }
    }

    // MARK: - Helpers

    /// The first element matching `identifier` or `label` that is hittable and clear of
    /// the navigation bar and the floating tab bar.
    func firstOnScreen(identifier: String? = nil, label: String? = nil) -> XCUIElement? {
        let query = identifier.map { app.descendants(matching: .any).matching(identifier: $0) }
            ?? app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label ?? ""))
        _ = query.firstMatch.waitForExistence(timeout: 5)
        let top = app.frame.height * 0.15
        let bottom = app.frame.height * 0.82
        for index in 0..<min(query.count, 20) {
            let element = query.element(boundBy: index)
            if element.isHittable, element.frame.minY > top, element.frame.maxY < bottom {
                return element
            }
        }
        return nil
    }

    func relaunch(_ arguments: [String]) {
        app.terminate()
        app.launchArguments = arguments
        app.launch()
    }
}
