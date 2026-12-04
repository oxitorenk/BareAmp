import XCTest

final class AppLaunchTests: XCTestCase {
    func testLaunchShowsTheSingleAmpAndUSBRecovery() {
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchEnvironment["BAREAMP_UI_TEST_SETTINGS_SUITE"] = "AppLaunchTests.\(UUID())"
        app.launch()

        XCTAssertTrue(app.staticTexts["amp-title"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Connect a USB audio interface."].exists)
        XCTAssertFalse(app.buttons["amp-left"].exists)
        XCTAssertFalse(app.buttons["amp-right"].exists)
        XCTAssertFalse(app.buttons["amp-menu"].exists)
        app.buttons["input-menu"].tap()
        XCTAssertTrue(app.buttons["Resume listening"].exists)
        XCTAssertFalse(app.buttons["Input 2"].exists)
    }

    func testMicrophoneDenialOffersSettings() {
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchEnvironment["BAREAMP_UI_TEST_SETTINGS_SUITE"] = "AppLaunchTests.\(UUID())"
        app.launch()
        app.resetAuthorizationStatus(for: .microphone)
        app.launch()
        app.buttons["input-menu"].tap()
        app.buttons["Resume listening"].tap()

        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deny = system.buttons.matching(
            NSPredicate(format: "label IN %@", ["Don’t Allow", "Don't Allow", "İzin Verme"])
        ).firstMatch
        guard deny.waitForExistence(timeout: 8) else {
            return XCTFail("Expected a microphone permission prompt")
        }
        deny.tap()

        XCTAssertTrue(app.buttons["Open Settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Allow microphone access for instrument input."].exists)
        app.resetAuthorizationStatus(for: .microphone)
    }
}
