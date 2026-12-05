import XCTest

/// Captures for an adaptation review: the main screens in landscape. Stride doesn't
/// restrict orientations, so a runner who turns the phone sideways gets these, and on
/// iPhone Duo's inner display landscape is where the split views and two-column pages
/// switch on. Runs on every capture shard, so it is seen on iPhone and on the Duo.
extension UXCaptureTests {

    func testAdaptLandscape() throws {
        skipOnboarding()
        XCUIDevice.shared.orientation = .landscapeLeft
        // Back to portrait whatever happens, so a later test in the same app starts upright.
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        sleep(2)
        capture("adapt-landscape-home")
        for tab in ["Plan", "History", "Progress"] {
            guard tapTab(tab) else {
                capture("missing-adapt-landscape-\(tab.lowercased())")
                XCTFail("No \(tab) tab button in landscape")
                continue
            }
            sleep(2)
            capture("adapt-landscape-\(tab.lowercased())")
        }

        // A run summary: the run detail page goes two-column at wide widths.
        if tapTab("History") {
            sleep(1)
            let firstRun = app.buttons["history.run"].firstMatch
            if firstRun.waitForExistence(timeout: 10) {
                firstRun.tap()
                sleep(3)
                capture("adapt-landscape-run-summary")
            } else {
                capture("missing-adapt-landscape-run-summary")
            }
        }
    }

    /// The tab bar's own button, by label. `selectTab` taps fixed portrait positions,
    /// which land somewhere else once the phone is on its side.
    private func tapTab(_ name: String) -> Bool {
        let button = app.tabBars.buttons[name].firstMatch
        if button.waitForExistence(timeout: 3), button.isHittable {
            button.tap()
            return true
        }
        let any = app.buttons[name].firstMatch
        guard any.exists, any.isHittable else { return false }
        any.tap()
        return true
    }
}
