import XCTest

/// Captures the screenshots on the What's New sheet, one per headline feature of the
/// release (`ReleaseFeature.hasScreenshot` in `Stride/Core/Models/ReleaseNotes.swift`),
/// from the demo history.
///
/// Not part of the normal UI-test run: it does nothing unless `WHATS_NEW_CAPTURE_DIR` is
/// set, which only the What's New screenshots workflow does (passed to the runner as
/// `TEST_RUNNER_WHATS_NEW_CAPTURE_DIR`). Each PNG is named by its feature's `id`; the
/// workflow scales them down and writes them into `Stride/Resources/WhatsNew.xcassets`
/// as `whatsnew-<version>-<id>`. A feature added to the release needs a capture here
/// with the same id. `whats-new-sheet.png` is the sheet itself, for review only.
final class WhatsNewScreenshotTests: XCTestCase {

    private var app: XCUIApplication!

    private var outputDirectory: URL? {
        ProcessInfo.processInfo.environment["WHATS_NEW_CAPTURE_DIR"]
            .map { URL(fileURLWithPath: $0) }
    }

    override func setUpWithError() throws {
        try XCTSkipIf(outputDirectory == nil, "WHATS_NEW_CAPTURE_DIR is not set")
        continueAfterFailure = true
        if let outputDirectory {
            try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        }
        app = XCUIApplication()
    }

    override func tearDownWithError() throws {
        app = nil
    }

    // MARK: - Captures

    // One capture per headline feature of the current release only: the workflow writes
    // every PNG as `whatsnew-<current version>-<name>`, so a capture for an older
    // release's feature would only add an unused image set to the app. 1.2's six and
    // 2.0's two are in the catalog already.

    /// 2.1: Edit Home, the canvas of tiles with the presets above it.
    func testCaptureHome() throws {
        launchToHome()
        guard openEditHome() else { return }
        capture("home")
    }

    /// 2.1: the living header at the top of Home, on the demo history's day.
    func testCaptureLivingHeader() throws {
        launchToHome()
        let header = app.descendants(matching: .any)["customHome.livingHeader"]
        guard header.waitForExistence(timeout: 15) else {
            return XCTFail("No living header on Home")
        }
        // The runner settles into its moment and the AI's line replaces the placeholder.
        sleep(4)
        capture("living-header")
    }

    /// 2.1: the Numbers preset's chart cards on Home.
    func testCaptureHomeCharts() throws {
        launchToHome()
        guard openEditHome() else { return }
        let numbers = app.buttons["customHome.preset.numbers"]
        guard numbers.waitForExistence(timeout: 8) else {
            return XCTFail("No Numbers preset in Edit Home")
        }
        numbers.tap()
        app.buttons["Done"].firstMatch.tap()
        let weekly = app.buttons["Weekly distance"].firstMatch
        guard scrollTo(weekly) else {
            return XCTFail("No Weekly distance card on Home after picking Numbers")
        }
        // Bring the three chart cards up under the header.
        app.swipeUp(velocity: .slow)
        capture("home-charts")
    }

    /// The sheet itself, for reviewing the layout. Not bundled.
    func testCaptureSheet() throws {
        launchToHome(extraArguments: ["--show-whats-new"])
        guard app.buttons["whatsNew.next"].waitForExistence(timeout: 10) else {
            return XCTFail("The What's New sheet did not open")
        }
        capture("whats-new-sheet")
    }

    // MARK: - Helpers

    private func capture(_ name: String) {
        // Let entrance animations settle first.
        sleep(2)
        let data = XCUIScreen.main.screenshot().pngRepresentation
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let outputDirectory {
            try? data.write(to: outputDirectory.appendingPathComponent("\(name).png"))
        }
    }

    /// A fresh launch on the demo history, through onboarding on its defaults, to Home.
    private func launchToHome(extraArguments: [String] = []) {
        app.terminate()
        app.launchArguments = ["--uitesting", "--seed-demo-data", "--morning-header"] + extraArguments
        app.launch()
        // The first launch on a freshly booted simulator can fail ("Failed to launch");
        // one more try, so a cold simulator doesn't cost the capture.
        if app.state != .runningForeground {
            app.launch()
        }

        let getStarted = app.buttons["onboarding.getStarted"]
        XCTAssertTrue(getStarted.waitForExistence(timeout: 15), "Onboarding never appeared")
        getStarted.tap()
        for step in 1...6 {
            let button = app.buttons["onboarding.primaryCTA.\(step)"]
            if button.waitForExistence(timeout: 8) { button.tap() }
        }
        let skipPermissions = app.buttons["onboarding.secondaryCTA.7"]
        if skipPermissions.waitForExistence(timeout: 8) { skipPermissions.tap() }
        let startTraining = app.buttons["onboarding.startTraining"]
        if startTraining.waitForExistence(timeout: 8) { startTraining.tap() }
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 20), "Never reached the tabs")
    }

    private func selectTab(_ name: String) {
        let tab = app.tabBars.buttons[name]
        if tab.waitForExistence(timeout: 5) {
            tab.tap()
            sleep(1)
        } else {
            XCTFail("No \(name) tab")
        }
    }

    /// Opens Edit Home from Home's top-left button. Returns whether it opened.
    private func openEditHome() -> Bool {
        let edit = app.buttons["home.editHome"]
        guard edit.waitForExistence(timeout: 15) else {
            XCTFail("No Edit Home button on Home")
            return false
        }
        edit.tap()
        guard app.descendants(matching: .any)["customHome.editor"].waitForExistence(timeout: 8) else {
            XCTFail("Edit Home did not open")
            return false
        }
        return true
    }

    /// Opens a Plan tools tile's page. Returns whether it opened; fails the test if not.
    private func openPlanTool(_ identifier: String, title: String) -> Bool {
        selectTab("Plan")
        let tile = app.buttons[identifier]
        guard scrollTo(tile) else {
            XCTFail("No \(identifier) on Plan")
            return false
        }
        // Clear of the floating tab bar, which would take the tap.
        if tile.frame.maxY > app.windows.firstMatch.frame.height * 0.8 {
            app.swipeUp(velocity: .slow)
            sleep(1)
        }
        tile.tap()
        guard app.navigationBars[title].waitForExistence(timeout: 8) else {
            XCTFail("\(title) did not open")
            return false
        }
        return true
    }

    /// Swipes up until `element` can be tapped. Returns whether it got there.
    @discardableResult
    private func scrollTo(_ element: XCUIElement) -> Bool {
        guard element.waitForExistence(timeout: 10) else { return false }
        for _ in 0..<12 where !element.isHittable {
            app.swipeUp(velocity: .slow)
        }
        return element.isHittable
    }
}
