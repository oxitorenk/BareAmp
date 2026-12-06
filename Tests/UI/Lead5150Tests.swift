import XCTest

final class Lead5150Tests: XCTestCase {
    func testFaceOrderDefaultsAndLandscapeAlignment() {
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchEnvironment["BAREAMP_TOP_STRIP_FIXTURE"] = "lead"
        app.launchEnvironment["BAREAMP_UI_TEST_SETTINGS_SUITE"] = "Lead5150Tests.\(UUID())"
        app.launch()
        let selector = app.buttons["amp-menu"]
        XCTAssertTrue(selector.waitForExistence(timeout: 8))
        app.buttons["amp-right"].tap()
        XCTAssertTrue(selector.wait(for: \.label, toEqual: "5150 Lead", timeout: 5))
        let knobs = ["volume", "low", "mid", "high", "mix"].map {
            app.descendants(matching: .any)["lead-\($0)"].firstMatch
        }
        XCTAssertEqual(knobs.compactMap { $0.value as? String }, ["5.0", "0 dB", "0 dB", "0 dB", "0.0"])
        for (left, right) in zip(knobs, knobs.dropFirst()) {
            XCTAssertLessThan(left.frame.maxX, right.frame.minX)
        }
        XCTAssertFalse(app.switches["toggle-ts9-enabled"].exists)
        let reverb = app.staticTexts["REVERB"]
        XCTAssertEqual(reverb.frame.midX, knobs[4].frame.midX, accuracy: 2)
        attachScreenshot("5150 landscape left")
        XCUIDevice.shared.orientation = .landscapeRight
        XCTAssertEqual(reverb.frame.midX, knobs[4].frame.midX, accuracy: 2)
        attachScreenshot("5150 landscape right")

        let mix = knobs[4]
        let center = mix.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        center.press(forDuration: 0.08, thenDragTo: center.withOffset(CGVector(dx: 0, dy: -50)))
        XCTAssertNotEqual(mix.value as? String, "0.0")
        center.doubleTap()
        XCTAssertEqual(mix.value as? String, "0.0")
        app.buttons["amp-right"].tap()
        XCTAssertTrue(selector.wait(for: \.label, toEqual: "’65 Twin Reverb", timeout: 5))
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
