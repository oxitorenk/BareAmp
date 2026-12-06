import XCTest

final class TunerTests: XCTestCase {
    func testChromaticReadingsMuteAndTransientExit() {
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchEnvironment["BAREAMP_TOP_STRIP_FIXTURE"] = "tuner"
        app.launchEnvironment["BAREAMP_UI_TEST_SETTINGS_SUITE"] = "TunerTests.\(UUID())"
        app.launch()

        let open = app.buttons["tuner-open"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        XCTAssertEqual(open.label, "Tuner")
        let amp = app.buttons["amp-menu"]
        let nextAmp = app.buttons["amp-right"]
        let output = app.descendants(matching: .any)["knob-output"].firstMatch
        XCTAssertEqual(open.frame.midY, amp.frame.midY, accuracy: 2)
        XCTAssertEqual(open.frame.height, amp.frame.height, accuracy: 2)
        XCTAssertEqual(open.frame.width / app.frame.width, 128.0 / 1194, accuracy: 0.01)
        XCTAssertGreaterThan(open.frame.minX, nextAmp.frame.maxX)
        XCTAssertLessThan(open.frame.maxX, output.frame.minX)
        capture("Tuner button")
        open.tap()
        let close = app.buttons["tuner-close"]
        let mute = app.buttons["tuner-mute"]
        let reading = app.descendants(matching: .any)["tuner-reading"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertEqual(reading.label, "Play a string")
        XCTAssertEqual(mute.label, "Mute guitar")
        XCTAssertFalse(app.buttons["input-menu"].exists)
        capture("Tuner waiting")
        let next = app.buttons["fixture-next-reading"]
        for direction in ["Flat", "In tune", "Sharp"] {
            next.tap()
            XCTAssertTrue(reading.wait(for: \.label, toEqual: "E, octave 2", timeout: 5))
            let expected = NSPredicate(format: "value BEGINSWITH %@", direction)
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: expected, object: reading)], timeout: 5),
                           .completed)
            capture("Tuner \(direction)")
        }
        mute.tap()
        XCTAssertEqual(mute.label, "Unmute guitar")
        XCTAssertEqual(reading.label, "E, octave 2")
        capture("Tuner muted")
        close.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))

        for _ in 0..<4 {
            open.tap()
            XCTAssertTrue(close.waitForExistence(timeout: 5))
            XCTAssertEqual(mute.label, "Mute guitar")
            XCTAssertEqual(reading.label, "Play a string")
            mute.tap()
            close.tap()
        }

        open.tap()
        mute.tap()
        app.buttons["fixture-next-route"].tap()
        XCTAssertTrue(app.staticTexts["Connect an audio interface"].waitForExistence(timeout: 5))
        XCTAssertFalse(close.exists)
        for _ in 0..<4 { app.buttons["fixture-next-route"].tap() }
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        XCTAssertFalse(close.exists)
        open.tap()
        XCTAssertEqual(mute.label, "Mute guitar")
        XCTAssertEqual(reading.label, "Play a string")
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
