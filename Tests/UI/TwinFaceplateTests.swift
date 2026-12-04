import XCTest

final class TwinFaceplateTests: XCTestCase {
    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    func testLandscapeReferenceState() {
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = launchSnapshot()
        let knobs = ["ts9-drive", "ts9-level", "volume-volume", "eq-treble", "eq-mid", "eq-bass", "spring-mix"]
            .map { knob($0, in: app) }
        XCTAssertEqual(knobs.compactMap { $0.value as? String }, ["2.5", "5.0", "5.0", "0 dB", "0 dB", "0 dB", "2.0"])
        let driveSwitch = app.switches["toggle-ts9-enabled"]
        XCTAssertEqual(driveSwitch.value as? String, "1")
        for (left, right) in zip(knobs, knobs.dropFirst()) {
            XCTAssertLessThan(left.frame.maxX, right.frame.minX)
            XCTAssertEqual(left.frame.midY, right.frame.midY, accuracy: 1)
        }
        XCTAssertEqual(knobs[0].frame.midX / app.frame.width, 120.0 / 1194, accuracy: 0.01)
        XCTAssertEqual(knobs[6].frame.midX / app.frame.width, 1070.0 / 1194, accuracy: 0.01)
        attachScreenshot("Twin landscape")
    }

    func testPortraitPutsTheSelectorAboveGlobalsAndUsesTwoColumns() {
        XCUIDevice.shared.orientation = .portrait
        let app = launchSnapshot()
        let selector = app.buttons["amp-menu"]
        let gate = knob("gate", in: app)
        let volume = knob("volume-volume", in: app)
        let treble = knob("eq-treble", in: app)
        let mid = knob("eq-mid", in: app)
        let bass = knob("eq-bass", in: app)
        XCTAssertLessThan(selector.frame.maxY, gate.frame.minY)
        XCTAssertEqual(selector.frame.midX, app.frame.midX, accuracy: 1)
        XCTAssertEqual(volume.frame.midY, treble.frame.midY, accuracy: 1)
        XCTAssertEqual(mid.frame.midY, bass.frame.midY, accuracy: 1)
        XCTAssertEqual(volume.frame.midX, mid.frame.midX, accuracy: 1)
        XCTAssertEqual(treble.frame.midX, bass.frame.midX, accuracy: 1)
        XCTAssertLessThan(volume.frame.maxY, mid.frame.minY)
        XCTAssertLessThan(bass.frame.maxY, knob("spring-mix", in: app).frame.minY)
        attachScreenshot("Twin portrait")
    }

    private func launchSnapshot() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["BAREAMP_TOP_STRIP_FIXTURE"] = "snapshot"
        app.launchEnvironment["BAREAMP_UI_TEST_SETTINGS_SUITE"] = "TwinFaceplateTests.\(UUID())"
        app.launch()
        XCTAssertTrue(app.buttons["amp-menu"].waitForExistence(timeout: 8))
        return app
    }

    private func knob(_ id: String, in app: XCUIApplication) -> XCUIElement {
        let knob = app.descendants(matching: .any)["knob-\(id)"].firstMatch
        XCTAssertTrue(knob.waitForExistence(timeout: 5))
        return knob
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
