import XCTest
@testable import BareAmp

final class USBAudioRouteTests: XCTestCase {
    private let usb = USBAudioRoute.Port(id: "interface", isUSB: true)
    private let mic = USBAudioRoute.Port(id: "internal microphone", isUSB: false)
    private let speaker = USBAudioRoute.Port(id: "speaker", isUSB: false)
    private let bluetooth = USBAudioRoute.Port(id: "Bluetooth", isUSB: false)

    func testOnlySelectedUSBInputAndUSBOnlyStereoOutputCanStartGraph() {
        func permits(
            _ inputs: [USBAudioRoute.Port], _ outputs: [USBAudioRoute.Port],
            selected: String = "interface", inputChannels: Int = 2, outputChannels: Int = 2,
            inputRate: Double = 48_000, outputRate: Double = 48_000, sessionRate: Double = 48_000
        ) -> Bool {
            USBAudioRoute(inputs: inputs, outputs: outputs).permitsGraph(
                input: selected, inputChannels: inputChannels, outputChannels: outputChannels,
                inputRate: inputRate, outputRate: outputRate, sessionRate: sessionRate
            )
        }
        XCTAssertTrue(permits([usb], [usb], inputChannels: 1))
        XCTAssertFalse(permits([], [usb]))
        XCTAssertFalse(permits([mic], [usb]))
        XCTAssertFalse(permits([usb, mic], [usb]))
        XCTAssertFalse(permits([usb], [usb], selected: "other USB"))
        for invalidOutputs in [[], [speaker], [bluetooth], [usb, speaker]] {
            XCTAssertFalse(permits([usb], invalidOutputs))
        }
        XCTAssertFalse(permits([usb], [usb], inputChannels: 0))
        XCTAssertFalse(permits([usb], [usb], outputChannels: 1))
        XCTAssertFalse(permits([usb], [usb], inputRate: 0))
        XCTAssertFalse(permits([usb], [usb], outputRate: .nan))
        XCTAssertFalse(permits([usb], [usb], sessionRate: 0))
        XCTAssertTrue(permits([usb], [usb]))
    }

    func testColdUSBOutputTriggersOneDiscoveryActivationUntilOutputChanges() {
        var discovery = USBInputDiscovery()
        let coldUSB = USBAudioRoute(inputs: [], outputs: [usb])
        let disconnected = USBAudioRoute(inputs: [mic], outputs: [speaker])

        XCTAssertTrue(discovery.shouldActivate(coldUSB, hasUSBInput: false, sessionActive: false))
        XCTAssertFalse(discovery.shouldActivate(coldUSB, hasUSBInput: false, sessionActive: false))
        XCTAssertFalse(discovery.shouldActivate(disconnected, hasUSBInput: false, sessionActive: false))
        XCTAssertTrue(discovery.shouldActivate(coldUSB, hasUSBInput: false, sessionActive: false))
    }

    func testDiscoverySkipsNonUSBOutputsAndAlreadyKnownInputs() {
        var discovery = USBInputDiscovery()
        for outputs in [[], [speaker], [bluetooth], [usb, speaker]] {
            let route = USBAudioRoute(inputs: [], outputs: outputs)
            XCTAssertFalse(discovery.shouldActivate(route, hasUSBInput: false, sessionActive: false))
        }

        let usbOutput = USBAudioRoute(inputs: [], outputs: [usb])
        XCTAssertFalse(discovery.shouldActivate(usbOutput, hasUSBInput: false, sessionActive: true))
        XCTAssertFalse(discovery.shouldActivate(usbOutput, hasUSBInput: true, sessionActive: false))
        XCTAssertTrue(discovery.shouldActivate(usbOutput, hasUSBInput: false, sessionActive: false))
    }

    func testPermissionPromptNeedsUSBAndForegroundAndRunsOnlyOnce() {
        XCTAssertEqual(USBRecordPermission.undetermined.action(hasUSB: false, foreground: true, requested: false), .waitForUSB)
        XCTAssertEqual(USBRecordPermission.undetermined.action(hasUSB: true, foreground: false, requested: false), .waitForPermission)
        XCTAssertEqual(USBRecordPermission.undetermined.action(hasUSB: true, foreground: true, requested: false), .requestPermission)
        XCTAssertEqual(USBRecordPermission.undetermined.action(hasUSB: true, foreground: true, requested: true), .waitForPermission)
        XCTAssertEqual(USBRecordPermission.denied.action(hasUSB: true, foreground: true, requested: true), .showSettings)
        XCTAssertEqual(USBRecordPermission.granted.action(hasUSB: false, foreground: true, requested: true), .waitForUSB)
        XCTAssertEqual(USBRecordPermission.granted.action(hasUSB: true, foreground: true, requested: true), .checkRoute)
    }
}
