import XCTest

final class TopStripTests: XCTestCase {
    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    func testMenusUseCurrentRouteAndKeepGlobalsAcrossAmpSwitches() {
        let app = launch(fixture: "controls")
        let input = app.buttons["input-menu"]
        XCTAssertTrue(input.waitForExistence(timeout: 8))
        input.tap()
        XCTAssertTrue(app.buttons["Input 1"].exists)
        XCTAssertTrue(app.buttons["Input 2"].exists)
        XCTAssertFalse(app.buttons["Resume listening"].exists)
        XCTAssertFalse(app.buttons["Stop listening"].exists)
        app.buttons["Input 2"].tap()
        XCTAssertEqual(input.label, "Input 2")
        input.tap()
        app.buttons["Input 1"].tap()
        XCTAssertEqual(input.label, "Input 1")
        input.tap()
        app.buttons["Input 2"].tap()

        let globalKnobs = ["input", "gate", "output"].map {
            app.descendants(matching: .any)["knob-\($0)"].firstMatch
        }
        for knob in globalKnobs {
            let center = knob.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            center.press(forDuration: 0.08, thenDragTo: center.withOffset(CGVector(dx: 0, dy: -66)))
        }
        let values = globalKnobs.map { $0.value as? String }
        for (actual, initial) in zip(values, ["0 dB", "Off", "0 dB"]) {
            XCTAssertNotNil(actual)
            XCTAssertNotEqual(actual, initial)
        }

        let amp = app.buttons["amp-menu"]
        amp.tap()
        app.buttons["British Crunch"].tap()
        XCTAssertTrue(amp.wait(for: \.label, toEqual: "British Crunch", timeout: 5))
        XCTAssertEqual(globalKnobs.map { $0.value as? String }, values)
        XCTAssertTrue(app.staticTexts["BRITISH CRUNCH"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["knob-spring-mix"].exists)
        let crunchKnobs = ["gain", "tone", "presence", "volume"].map {
            app.descendants(matching: .any)["crunch-\($0)"].firstMatch
        }
        XCTAssertEqual(crunchKnobs.compactMap { $0.value as? String }, ["4.0", "0 dB", "0 dB", "5.0"])
        let gain = crunchKnobs[0].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        gain.press(forDuration: 0.08, thenDragTo: gain.withOffset(CGVector(dx: 0, dy: -140)))
        XCTAssertEqual(crunchKnobs[0].value as? String, "10.0")

        app.buttons["amp-right"].tap()
        XCTAssertTrue(amp.wait(for: \.label, toEqual: "’65 Twin Reverb", timeout: 5))
        app.buttons["amp-left"].tap()
        XCTAssertTrue(amp.wait(for: \.label, toEqual: "British Crunch", timeout: 5))
        XCTAssertEqual(crunchKnobs[0].value as? String, "10.0")
        XCTAssertEqual(globalKnobs.map { $0.value as? String }, values)

        XCTAssertEqual(input.label, "Input 2")
        XCTAssertFalse(app.staticTexts["Listening stopped."].exists)
    }

    func testOneInputRouteOnlyOffersInputOne() {
        let app = launch(fixture: "oneInput")
        let input = app.buttons["input-menu"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        XCTAssertTrue(app.buttons["Input 1"].exists)
        XCTAssertFalse(app.buttons["Input 2"].exists)
        XCTAssertFalse(app.buttons["Stop listening"].exists)
    }

    func testFailedAmpSelectionShowsErrorAndKeepsCurrentTitle() {
        let app = launch(fixture: "failure")
        let amp = app.buttons["amp-menu"]
        XCTAssertTrue(amp.waitForExistence(timeout: 8))
        app.buttons["amp-right"].tap()
        XCTAssertTrue(app.staticTexts["amp-switch-error"].waitForExistence(timeout: 5))
        XCTAssertEqual(amp.label, "’65 Twin Reverb")
        XCTAssertFalse(app.staticTexts["audio-status-heading"].exists)
        app.buttons["fixture-next-route"].tap()
        XCTAssertTrue(app.staticTexts["Connect an audio interface"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["amp-switch-error"].exists)
        for _ in 0..<4 { app.buttons["fixture-next-route"].tap() }
        XCTAssertTrue(amp.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["amp-switch-error"].exists)
    }

    func testLandscapeReferenceSnapshots() {
        XCUIDevice.shared.orientation = .landscapeLeft
        let two = launch(fixture: "snapshot")
        XCTAssertTrue(two.buttons["amp-menu"].waitForExistence(timeout: 8))
        attachLandscapeScreenshot(name: "Two amp landscape")
        two.terminate()

        let one = launch(fixture: "activeSingle")
        XCTAssertTrue(one.staticTexts["amp-title"].waitForExistence(timeout: 8))
        attachLandscapeScreenshot(name: "One amp landscape")
        XCTAssertEqual(one.staticTexts["amp-title"].frame.midX, one.frame.midX, accuracy: 1)
    }

    private func launch(fixture: String? = nil) -> XCUIApplication {
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchEnvironment["BAREAMP_TOP_STRIP_FIXTURE"] = fixture
        app.launchEnvironment["BAREAMP_UI_TEST_SETTINGS_SUITE"] = "TopStripTests.\(UUID())"
        app.launch()
        return app
    }

    private func attachLandscapeScreenshot(name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        XCTAssertGreaterThan(screenshot.image.size.width, screenshot.image.size.height)
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
