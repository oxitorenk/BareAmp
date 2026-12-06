import XCTest

final class SVTClassicTests: XCTestCase {
    func testFourControlsAndBothLandscapeDirections() {
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchEnvironment["BAREAMP_TOP_STRIP_FIXTURE"] = "svt"
        app.launchEnvironment["BAREAMP_UI_TEST_SETTINGS_SUITE"] = "SVTClassicTests.\(UUID())"
        app.launch()
        let selector = app.buttons["amp-menu"]
        XCTAssertTrue(selector.waitForExistence(timeout: 8))
        app.buttons["amp-left"].tap()
        XCTAssertTrue(selector.wait(for: \.label, toEqual: "SVT Classic", timeout: 5))
        let knobs = ["volume", "bass", "mid", "treble"].map {
            app.descendants(matching: .any)["svt-\($0)"].firstMatch
        }
        let defaults = ["5.0", "0 dB", "0 dB", "0 dB"]
        XCTAssertEqual(knobs.compactMap { $0.value as? String }, defaults)
        XCTAssertFalse(app.staticTexts["REVERB"].exists)
        XCTAssertFalse(app.switches["toggle-ts9-enabled"].exists)
        for (left, right) in zip(knobs, knobs.dropFirst()) {
            XCTAssertLessThan(left.frame.maxX, right.frame.minX)
        }
        capture("SVT landscape left")
        XCUIDevice.shared.orientation = .landscapeRight
        XCTAssertEqual(knobs.compactMap { $0.value as? String }, defaults)
        capture("SVT landscape right")
        for (knob, initial) in zip(knobs, defaults) {
            let center = knob.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            center.press(forDuration: 0.08, thenDragTo: center.withOffset(CGVector(dx: 0, dy: -35)))
            XCTAssertNotEqual(knob.value as? String, initial)
            center.doubleTap()
            XCTAssertEqual(knob.value as? String, initial)
        }
        app.buttons["amp-right"].tap()
        XCTAssertTrue(selector.wait(for: \.label, toEqual: "’65 Twin Reverb", timeout: 5))
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
