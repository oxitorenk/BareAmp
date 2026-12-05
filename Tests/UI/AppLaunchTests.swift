import XCTest

final class AppLaunchTests: XCTestCase {
    func testLaunchWithoutUSBShowsSingleAmpAndDoesNotRequestPermission() {
        let app = makeApp()
        app.launch()
        app.resetAuthorizationStatus(for: .microphone)
        app.launch()

        XCTAssertTrue(app.staticTexts["amp-title"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Connect a USB audio interface."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["amp-left"].exists)
        XCTAssertFalse(app.buttons["amp-right"].exists)
        XCTAssertFalse(app.buttons["amp-menu"].exists)
        XCTAssertTrue(app.staticTexts["input-menu"].exists)
        XCTAssertFalse(app.buttons["input-menu"].exists)
        XCTAssertFalse(app.buttons["Retry audio"].exists)
        XCTAssertFalse(app.buttons["Input 2"].exists)
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deny = system.buttons.matching(
            NSPredicate(format: "label IN %@", ["Don’t Allow", "Don't Allow", "İzin Verme"])
        ).firstMatch
        XCTAssertFalse(deny.waitForExistence(timeout: 2))
    }

    func testMicrophoneDenialOffersSettings() {
        let app = makeApp(fixture: "denied")
        app.launch()
        XCTAssertTrue(app.buttons["Open Settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Allow microphone access for instrument input."].exists)
        XCTAssertFalse(app.buttons["Retry audio"].exists)
    }

    func testInterruptionAndMissingModelOnlyShowAppropriateRecovery() {
        for (fixture, text, canRetry) in [
            ("interrupted", "Audio interrupted.", false),
            ("paused", "Audio paused after an interruption.", true),
            ("missingModel", "Twin model unavailable.", false),
        ] {
            let app = makeApp(fixture: fixture)
            app.launch()
            XCTAssertTrue(app.staticTexts[text].waitForExistence(timeout: 5))
            XCTAssertEqual(app.buttons["Retry audio"].exists, canRetry)
            XCTAssertFalse(app.buttons["input-menu"].exists)
            if canRetry {
                app.buttons["Retry audio"].tap()
                XCTAssertTrue(app.staticTexts["Connect a USB audio interface."].waitForExistence(timeout: 5))
                XCTAssertFalse(app.buttons["Retry audio"].exists)
            }
            app.terminate()
        }
    }

    private func makeApp(fixture: String? = nil) -> XCUIApplication {
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchEnvironment["BAREAMP_UI_TEST_SETTINGS_SUITE"] = "AppLaunchTests.\(UUID())"
        app.launchEnvironment["BAREAMP_TOP_STRIP_FIXTURE"] = fixture
        return app
    }
}
