import XCTest

final class AppLaunchTests: XCTestCase {
    func testLaunchShowsAppTitle() {
        let app = XCUIApplication()
        app.launchEnvironment["BAREAMP_UI_TEST_SETTINGS_SUITE"] = "AppLaunchTests.\(UUID())"
        app.launch()

        XCTAssertTrue(app.staticTexts["app-title"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Twin Clean model unavailable"].exists)
        XCTAssertTrue(app.staticTexts["Waiting for USB input"].exists)
    }

    func testMicrophoneDenialOffersSettings() {
        let app = XCUIApplication()
        app.launchEnvironment["BAREAMP_UI_TEST_SETTINGS_SUITE"] = "AppLaunchTests.\(UUID())"
        app.launch()
        app.resetAuthorizationStatus(for: .microphone)
        app.launch()
        app.buttons["Start input"].tap()

        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deny = system.buttons.matching(
            NSPredicate(format: "label IN %@", ["Don’t Allow", "Don't Allow", "İzin Verme"])
        ).firstMatch
        guard deny.waitForExistence(timeout: 8) else {
            return XCTFail("Expected a microphone permission prompt")
        }
        deny.tap()

        XCTAssertTrue(app.buttons["Open Settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Microphone access is required for USB instrument input."].exists)
        app.resetAuthorizationStatus(for: .microphone)
    }
}
