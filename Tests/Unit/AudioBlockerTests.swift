import XCTest
@testable import BareAmp

final class AudioBlockerTests: XCTestCase {
    func testBlockingStateCopyAndAllowedActions() {
        let fixtures: [(AudioHostState, String, String, AudioBlocker.Action?)] = [
            (.waitingForUSB, "Connect an audio interface", "Connect a USB audio interface to your iPad to play.", nil),
            (.waitingForUSBOutput(inputName: "MiniFuse"), "Select your audio output",
             "Open Control Center and select your USB audio interface as the output.", nil),
            (.permissionDenied, "Microphone access is off",
             "Allow microphone access in Settings so BareAmp can receive your instrument signal.", .openSettings),
            (.interrupted, "Audio interrupted", "Waiting for the system interruption to end.", nil),
            (.resumeRequired, "Audio paused", "Retry audio to reconnect your instrument.", .retry),
            (.failed("Device unavailable"), "Audio unavailable", "Device unavailable", nil),
            (.failed("Device busy", retryable: true), "Audio unavailable", "Device busy", .retry),
            (.modelUnavailable("Twin needs its model."), "Audio unavailable", "Twin needs its model.", .chooseAmplifier),
        ]
        for (state, title, message, action) in fixtures {
            let blocker = AudioBlocker.next(for: state, previous: .connection)
            XCTAssertEqual(blocker?.title, title)
            XCTAssertEqual(blocker?.message, message)
            XCTAssertEqual(blocker?.action(hasAlternative: true), action)
        }
        XCTAssertNil(AudioBlocker.model("Twin needs its model.").action(hasAlternative: false))
        XCTAssertEqual(AudioBlocker.catalog("Invalid definition").title, "No amplifier available")
        XCTAssertEqual(AudioBlocker.catalog("Invalid definition").message, "Invalid definition")
        XCTAssertNil(AudioBlocker.catalog("Invalid definition").action(hasAlternative: true))
    }

    func testPreparingKeepsAnExistingBlockerAndDoesNotCreateOneOnHealthyLaunchOrInputChange() {
        let active = AudioHostState.active(AudioInputRoute(
            inputID: "usb", inputName: "MiniFuse", inputChannels: 2, selectedChannel: 2,
            sampleRate: 48_000, bufferDuration: 128 / 48_000
        ))
        XCTAssertNil(AudioBlocker.next(for: .preparing, previous: nil))
        XCTAssertNil(AudioBlocker.next(for: active, previous: nil))

        var blocker = AudioBlocker.next(for: .waitingForUSB, previous: nil)
        XCTAssertEqual(blocker, .connection)
        blocker = AudioBlocker.next(for: .preparing, previous: blocker)
        XCTAssertEqual(blocker, .preparing)
        XCTAssertNil(blocker?.action(hasAlternative: true))
        blocker = AudioBlocker.next(for: .waitingForUSBOutput(inputName: "MiniFuse"), previous: blocker)
        XCTAssertEqual(blocker, .output)
        blocker = AudioBlocker.next(for: .preparing, previous: blocker)
        XCTAssertEqual(blocker, .preparing)
        blocker = AudioBlocker.next(for: active, previous: blocker)
        XCTAssertNil(blocker)
        XCTAssertNil(AudioBlocker.next(for: .preparing, previous: blocker))
    }
}
