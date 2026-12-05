import XCTest

final class RotaryKnobTests: XCTestCase {
    func testGateAndTrimsFollowVerticalDragsAndPersist() {
        let app = launch()
        let gate = knob("gate", in: app)
        let input = knob("input", in: app)
        let output = knob("output", in: app)
        XCTAssertEqual(gate.label, "Gate")
        XCTAssertTrue(gate.isEnabled)
        XCTAssertEqual(gate.value as? String, "Off")
        XCTAssertEqual(input.value as? String, "0 dB")
        XCTAssertEqual(output.value as? String, "0 dB")

        drag(gate, points: -70, velocity: .slow)
        drag(gate, points: -70, velocity: .fast)
        XCTAssertEqual(gate.value as? String, "-20 dB")
        drag(gate, points: 140, velocity: .fast)
        XCTAssertEqual(gate.value as? String, "Off")

        drag(gate, points: -70, velocity: .slow)
        XCTAssertEqual(gate.value as? String, "-50 dB")
        gate.doubleTap()
        XCTAssertEqual(gate.value as? String, "Off")
        drag(input, points: 140, velocity: .fast)
        XCTAssertEqual(input.value as? String, "-24 dB")
        drag(output, points: -75, velocity: .fast)
        XCTAssertEqual(output.value as? String, "24 dB")

        app.terminate()
        app.launch()
        XCTAssertEqual(input.value as? String, "-24 dB")
        XCTAssertEqual(output.value as? String, "24 dB")
        output.doubleTap()
        XCTAssertEqual(output.value as? String, "0 dB")
    }

    func testAmpKnobsUseDeclaredDefaultsAndKeepDriveWhenBypassed() {
        let app = launch()
        let drive = knob("ts9-drive", in: app)
        let level = knob("ts9-level", in: app)
        let mid = knob("eq-mid", in: app)
        XCTAssertEqual(drive.value as? String, "2.5")
        XCTAssertEqual(level.value as? String, "5.0")
        XCTAssertEqual(mid.value as? String, "0 dB")

        drag(drive, points: -140, velocity: .fast)
        drag(level, points: 140, velocity: .slow)
        XCTAssertEqual(drive.value as? String, "10.0")
        XCTAssertEqual(level.value as? String, "0.0")

        let driveSwitch = app.switches["toggle-ts9-enabled"]
        driveSwitch.tap()
        driveSwitch.tap()
        XCTAssertEqual(drive.value as? String, "10.0")
        XCTAssertEqual(level.value as? String, "0.0")

        drag(mid, points: -140, velocity: .fast)
        XCTAssertEqual(mid.value as? String, "12 dB")
        mid.doubleTap()
        XCTAssertEqual(mid.value as? String, "0 dB")
        drive.doubleTap()
        XCTAssertEqual(drive.value as? String, "2.5")
    }

    private func launch() -> XCUIApplication {
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchEnvironment["BAREAMP_TOP_STRIP_FIXTURE"] = "activeSingle"
        app.launchEnvironment["BAREAMP_UI_TEST_SETTINGS_SUITE"] = "RotaryKnobTests.\(UUID())"
        app.launch()
        return app
    }

    private func knob(_ id: String, in app: XCUIApplication) -> XCUIElement {
        let element = app.descendants(matching: .any)["knob-\(id)"].firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 5))
        return element
    }

    private func drag(_ element: XCUIElement, points: CGFloat, velocity: XCUIGestureVelocity) {
        let start = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        let finish = start.withOffset(CGVector(dx: 0, dy: points))
        start.press(forDuration: 0.08, thenDragTo: finish, withVelocity: velocity, thenHoldForDuration: 0)
    }
}
