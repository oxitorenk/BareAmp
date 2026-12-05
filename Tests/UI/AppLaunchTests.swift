import XCTest

final class AppLaunchTests: XCTestCase {
    func testLaunchWithoutUSBShowsCenteredConnectionBlockerAndDoesNotRequestPermission() {
        let app = makeApp()
        app.launch()
        app.resetAuthorizationStatus(for: .microphone)
        app.launch()

        let title = app.staticTexts["audio-status-heading"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "Connect an audio interface")
        XCTAssertEqual(app.staticTexts["audio-status-message"].label, "Connect a USB audio interface to your iPad to play.")
        XCTAssertFalse(app.buttons["input-menu"].exists)
        XCTAssertFalse(app.staticTexts["amp-title"].exists)
        XCTAssertFalse(app.buttons["audio-status-retry"].exists)
        assertCenteredPanel(in: app)
        attachScreenshot("USB disconnected")
        XCUIDevice.shared.orientation = .landscapeRight
        assertCenteredPanel(in: app)

        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deny = system.buttons.matching(
            NSPredicate(format: "label IN %@", ["Don’t Allow", "Don't Allow", "İzin Verme"])
        ).firstMatch
        XCTAssertFalse(deny.waitForExistence(timeout: 2))
    }

    func testMicrophoneDenialOffersOnlySettings() {
        let app = makeApp(fixture: "denied")
        app.launch()
        XCTAssertTrue(app.buttons["audio-status-settings"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["audio-status-heading"].label, "Microphone access is off")
        XCTAssertFalse(app.buttons["audio-status-retry"].exists)
        XCTAssertFalse(app.buttons["audio-status-choose-amp"].exists)
        assertCenteredPanel(in: app)
        attachScreenshot("Microphone denied")
    }

    func testInterruptionAndMissingModelOnlyShowAppropriateRecovery() {
        for (fixture, text, canRetry) in [
            ("interrupted", "Audio interrupted", false),
            ("paused", "Audio paused", true),
            ("missingSingle", "Audio unavailable", false),
        ] {
            let app = makeApp(fixture: fixture)
            app.launch()
            let title = app.staticTexts["audio-status-heading"]
            XCTAssertTrue(title.waitForExistence(timeout: 5))
            XCTAssertEqual(title.label, text)
            XCTAssertEqual(app.buttons["audio-status-retry"].exists, canRetry)
            XCTAssertFalse(app.buttons["input-menu"].exists)
            XCTAssertFalse(app.buttons["audio-status-choose-amp"].exists)
            if canRetry {
                app.buttons["audio-status-retry"].tap()
                XCTAssertTrue(title.wait(for: \.label, toEqual: "Connect an audio interface", timeout: 5))
                XCTAssertFalse(app.buttons["audio-status-retry"].exists)
            }
            app.terminate()
        }
    }

    func testBlockerPersistsAcrossRecoveryAndConsumesRigGestures() {
        let app = makeApp(fixture: "transitions")
        app.launch()
        let input = app.buttons["input-menu"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        app.buttons["Input 2"].tap()
        let knob = app.descendants(matching: .any)["knob-input"].firstMatch
        let knobCenter = knob.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        let inputPosition = input.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).screenPoint
        let knobPosition = knobCenter.screenPoint
        let initialValue = knob.value as? String
        let routeEvent = app.buttons["fixture-next-route"]
        let title = app.staticTexts["audio-status-heading"]

        routeEvent.tap()
        XCTAssertTrue(title.wait(for: \.label, toEqual: "Connect an audio interface", timeout: 5))
        XCTAssertFalse(input.exists)
        let screenOrigin = app.coordinate(withNormalizedOffset: .zero)
        let knobPoint = screenOrigin.withOffset(CGVector(dx: knobPosition.x - app.frame.minX, dy: knobPosition.y - app.frame.minY))
        knobPoint.doubleTap()
        knobPoint.press(forDuration: 0.08, thenDragTo: knobPoint.withOffset(CGVector(dx: 0, dy: -55)))
        screenOrigin.withOffset(CGVector(dx: inputPosition.x - app.frame.minX, dy: inputPosition.y - app.frame.minY)).tap()
        XCTAssertEqual(title.label, "Connect an audio interface")
        XCTAssertFalse(app.buttons["Input 1"].exists)

        for heading in ["Preparing audio", "Select your audio output", "Preparing audio"] {
            routeEvent.tap()
            XCTAssertTrue(title.wait(for: \.label, toEqual: heading, timeout: 5))
            XCTAssertEqual(app.staticTexts.matching(identifier: "audio-status-heading").count, 1)
            XCTAssertFalse(app.buttons["audio-status-retry"].exists)
            XCTAssertFalse(input.exists)
        }
        routeEvent.tap()
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        XCTAssertFalse(title.exists)
        XCTAssertEqual(input.label, "Input 2")
        XCTAssertEqual(knob.value as? String, initialValue)
    }

    func testMissingModelAllowsExplicitAlternativeAndRecovers() {
        let app = makeApp(fixture: "missingModel")
        app.launch()
        let choose = app.buttons["audio-status-choose-amp"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["audio-status-retry"].exists)
        choose.tap()
        app.buttons["British Crunch"].tap()
        XCTAssertTrue(app.staticTexts["BRITISH CRUNCH"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["audio-status-heading"].exists)
        attachScreenshot("Recovered rig")
    }

    func testFailedRetryKeepsOneCurrentBlockerAndCatalogFailureHasNoActions() {
        let app = makeApp(fixture: "retryFailure")
        app.launch()
        let retry = app.buttons["audio-status-retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        retry.tap()
        let message = app.staticTexts["audio-status-message"]
        XCTAssertTrue(message.wait(for: \.label, toEqual: "The audio session is still busy.", timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(identifier: "audio-status-heading").count, 1)
        app.terminate()

        for fixture in ["failedCatalog", "emptyCatalog"] {
            let catalog = makeApp(fixture: fixture)
            catalog.launch()
            XCTAssertTrue(catalog.staticTexts["No amplifier available"].waitForExistence(timeout: 5))
            XCTAssertFalse(catalog.buttons["audio-status-retry"].exists)
            XCTAssertFalse(catalog.buttons["audio-status-settings"].exists)
            XCTAssertFalse(catalog.buttons["input-menu"].exists)
            assertCenteredPanel(in: catalog)
            catalog.terminate()
        }
    }

    private func assertCenteredPanel(in app: XCUIApplication) {
        let panel = app.descendants(matching: .any)["audio-status-panel"].firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        let marker = app.staticTexts["fixture-safe-area-center"]
        XCTAssertTrue(marker.exists)
        let center = marker.label.split(separator: "|").compactMap { Double($0) }
        guard center.count == 2 else { return XCTFail("Invalid safe-area center: \(marker.label)") }
        XCTAssertEqual(panel.frame.midX, center[0], accuracy: 2)
        XCTAssertEqual(panel.frame.midY, center[1], accuracy: 2)
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func makeApp(fixture: String? = nil) -> XCUIApplication {
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchEnvironment["BAREAMP_UI_TEST_SETTINGS_SUITE"] = "AppLaunchTests.\(UUID())"
        app.launchEnvironment["BAREAMP_TOP_STRIP_FIXTURE"] = fixture
        app.launchEnvironment["BAREAMP_TEST_MODAL_GEOMETRY"] = "1"
        return app
    }
}
