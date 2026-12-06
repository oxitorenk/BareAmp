import Combine
import XCTest
@testable import BareAmp

@MainActor
final class RigSessionTests: XCTestCase {
    private let volume = ParameterAddress(blockID: "volume", parameterID: .volume)
    private let drive = ParameterAddress(blockID: "ts9", parameterID: .drive)

    func testFreshInstallStartsOnceWithSoundDefaults() throws {
        let (rig, host, _) = try makeRig()
        XCTAssertEqual(rig.selectedAmp?.id, AmpDefinition.twinID)
        XCTAssertEqual(rig.globals, GlobalSettings())
        XCTAssertEqual(rig.rememberedInput, .firstAvailable)
        XCTAssertEqual(rig.ampParameter(at: volume), .number(5))
        XCTAssertEqual(rig.ampParameter(at: drive), .number(2.5))
        XCTAssertEqual(rig.ampParameter(at: ParameterAddress(blockID: "ts9", parameterID: .enabled)), .toggle(false))
        XCTAssertEqual(rig.ampParameter(at: ParameterAddress(blockID: "spring", parameterID: .mix)), .number(1.5))
        XCTAssertTrue(host.starts.isEmpty)

        rig.start()
        XCTAssertEqual(host.starts.count, 1)
        XCTAssertEqual(host.starts.first?.amp.definition.id, AmpDefinition.twinID)
        XCTAssertEqual(host.starts.first?.amp.values[volume], .number(5))
    }

    func testSavedSettingsAreRestoredBeforeTheHostStarts() throws {
        let catalog = try AmpCatalog(amps: [.twin, amp("second")])
        let (rig, host, store) = try makeRig(catalog: catalog, json: """
        {
          "version": 1,
          "ampID": "second",
          "usbInput": {"portID":"interface-a","channel":2},
          "globals": {"inputGainDB": 3, "gate": -80, "outputGainDB": -4},
          "ampValues": {"second":{"volume":{"volume":7}}},
          "listeningEnabled": true
        }
        """)

        XCTAssertEqual(rig.selectedAmp?.id, "second")
        XCTAssertEqual(rig.ampParameter(at: volume), .number(7))
        rig.start()
        rig.start()

        let started = try XCTUnwrap(host.starts.first)
        XCTAssertEqual(host.starts.count, 1)
        XCTAssertEqual(started.amp.definition.id, "second")
        XCTAssertEqual(started.input, USBInputSelection(portID: "interface-a", channel: 2))
        XCTAssertEqual(started.globals.inputGainDB, 3)
        XCTAssertEqual(started.globals.outputGainDB, -4)
        XCTAssertEqual(started.globals.gate, .thresholdDB(-80))
        rig.finishParameterEdit()
        XCTAssertEqual(store.load().ampID, "second")
    }

    func testLegacyAndInvalidFieldsRestoreIndependently() throws {
        let (rig, _, store) = try makeRig(json: """
        {
          "ampID": "twin",
          "usbInput": {"channel":-9},
          "globals": {"inputGainDB": 100, "outputGainDB": -5, "gate": -100},
          "ampValues": {
            "twin": {
              "old-block":{"volume":9},
              "volume":{"volume":25,"old-param":3},
              "ts9":{"enabled":"invalid","drive":3.5},
              "eq":{"treble": 2,"mid":true,"bass":-25}
            },
            "removed-amp":{"volume":{"volume":8}}
          },
          "ignoredFlag": true
        }
        """)

        XCTAssertEqual(rig.selectedAmp?.id, AmpDefinition.twinID)
        XCTAssertEqual(rig.rememberedInput, .firstAvailable)
        XCTAssertEqual(rig.globals.inputGainDB, 0)
        XCTAssertEqual(rig.globals.outputGainDB, -5)
        XCTAssertEqual(rig.globals.gate, .off)
        XCTAssertEqual(rig.ampParameter(at: volume), .number(5))
        XCTAssertEqual(rig.ampParameter(at: drive), .number(3.5))
        XCTAssertEqual(rig.ampParameter(at: ParameterAddress(blockID: "ts9", parameterID: .enabled)), .toggle(false))
        XCTAssertEqual(rig.ampParameter(at: ParameterAddress(blockID: "eq", parameterID: .treble)), .number(2))
        XCTAssertEqual(rig.ampParameter(at: ParameterAddress(blockID: "eq", parameterID: .mid)), .number(0))

        rig.appDidEnterBackground()
        let saved = store.load()
        XCTAssertEqual(saved.version, 1)
        XCTAssertNil(saved.ampValues["removed-amp"])
        XCTAssertNil(saved.ampValues[AmpDefinition.twinID]?["old-block"])
        XCTAssertNil(saved.ampValues[AmpDefinition.twinID]?["volume"]?["old-param"])
    }

    func testUnreadableOrFuturePayloadRestoresDefaults() throws {
        for json in ["{ broken data", #"{"version":99,"globals":{"inputGainDB":7}}"#] {
            let (rig, _, _) = try makeRig(json: json)
            XCTAssertEqual(rig.selectedAmp?.id, AmpDefinition.twinID)
            XCTAssertEqual(rig.globals, GlobalSettings())
        }
    }

    func testFailedAmpSwitchKeepsActiveAndSavedAmp() async throws {
        let catalog = try AmpCatalog(amps: [.twin, amp("second")])
        let (rig, host, store) = try makeRig(catalog: catalog)
        rig.start()
        rig.setAmpParameter(volume, to: .number(6.4))
        rig.finishParameterEdit()

        host.prepareAmp = { _ in throw TestFailure.modelUnavailable }
        await rig.selectAmp("second")

        XCTAssertEqual(rig.selectedAmp?.id, AmpDefinition.twinID)
        XCTAssertEqual(rig.ampParameter(at: volume), .number(6.4))
        XCTAssertEqual(store.load().ampID, AmpDefinition.twinID)
        XCTAssertEqual(host.activeAmpID, AmpDefinition.twinID)
        XCTAssertNotNil(rig.ampSwitchError)
        XCTAssertNil(rig.pendingAmpID)
    }

    func testEachAmpKeepsItsOwnParameterValues() async throws {
        let catalog = try AmpCatalog(amps: [.twin, amp("second")])
        let (rig, host, store) = try makeRig(catalog: catalog)
        rig.start()

        rig.setAmpParameter(volume, to: .number(7))
        await rig.selectAmp("second")
        XCTAssertEqual(rig.ampParameter(at: volume), .number(5))
        rig.setAmpParameter(volume, to: .number(2))

        await rig.selectAmp(AmpDefinition.twinID)
        XCTAssertEqual(rig.ampParameter(at: volume), .number(7))
        XCTAssertEqual(host.activeAmpID, AmpDefinition.twinID)
        XCTAssertEqual(store.load().ampValues["second"]?["volume"]?["volume"], .number(2))
        XCTAssertEqual(store.load().ampValues[AmpDefinition.twinID]?["volume"]?["volume"], .number(7))
    }

    func testNewerAmpSelectionCancelsAnOlderPreparation() async throws {
        let catalog = try AmpCatalog(amps: [.twin, amp("second"), amp("third")])
        let (rig, host, store) = try makeRig(catalog: catalog)
        rig.start()

        let preparing = expectation(description: "Second amp preparing")
        var release: CheckedContinuation<Void, Never>?
        host.prepareAmp = { configuration in
            if configuration.definition.id == "second" {
                await withCheckedContinuation { continuation in
                    release = continuation
                    preparing.fulfill()
                }
            }
        }

        let first = Task { await rig.selectAmp("second") }
        await fulfillment(of: [preparing], timeout: 2)
        XCTAssertEqual(rig.pendingAmpID, "second")
        XCTAssertEqual(rig.selectedAmp?.id, AmpDefinition.twinID)

        await rig.selectAmp("third")
        release?.resume()
        await first.value

        XCTAssertEqual(rig.selectedAmp?.id, "third")
        XCTAssertEqual(host.activeAmpID, "third")
        XCTAssertEqual(store.load().ampID, "third")
        XCTAssertNil(rig.pendingAmpID)
        XCTAssertNil(rig.ampSwitchError)
    }

    func testParameterAndGlobalEditsPersistAtDragEndAndInBackgroundWithoutStopping() throws {
        let (rig, host, store) = try makeRig()
        rig.start()
        host.emit(.active(route("interface-a", channel: 1)))

        rig.setAmpParameter(volume, to: .number(6.5))
        rig.setGlobal(.inputGainDB(3))
        rig.setAmpParameter(volume, to: .number(.infinity))
        rig.setGlobal(.outputGainDB(.nan))
        XCTAssertEqual(store.load().ampValues[AmpDefinition.twinID]?["volume"]?["volume"], nil)
        XCTAssertEqual(store.load().globals.inputGainDB, 0)

        rig.finishParameterEdit()
        XCTAssertEqual(store.load().ampValues[AmpDefinition.twinID]?["volume"]?["volume"], .number(6.5))
        XCTAssertEqual(store.load().globals.inputGainDB, 3)
        XCTAssertEqual(store.load().globals.outputGainDB, 0)

        rig.setGlobal(.gate(.thresholdDB(-80)))
        rig.appDidEnterBackground()
        rig.appDidBecomeActive()
        XCTAssertEqual(store.load().globals.gate, .thresholdDB(-80))
        XCTAssertEqual(host.appliedCount, 3)
        XCTAssertEqual(host.starts.count, 1)
        XCTAssertEqual(host.foregroundEvents, 1)
    }

    func testRouteLossAndFallbackDoNotOverwriteTheRememberedChoice() throws {
        let (rig, host, store) = try makeRig()
        rig.start()
        host.emit(.active(route("interface-a", channel: 1)))
        rig.selectInputChannel(2)
        let selected = USBInputSelection(portID: "interface-a", channel: 2)
        XCTAssertEqual(host.selectedInputs, [selected])
        XCTAssertEqual(store.load().usbInput, selected)

        host.emit(.waitingForUSB)
        host.emit(.active(route("interface-b", channel: 1)))
        rig.appDidEnterBackground()

        XCTAssertEqual(rig.rememberedInput, selected)
        XCTAssertEqual(store.load().usbInput, selected)
    }

    func testFallbackChannelDoesNotReplaceTheRememberedInterface() throws {
        let (rig, host, store) = try makeRig()
        rig.start()
        host.emit(.active(route("interface-a", channel: 1)))
        rig.selectInputChannel(2)
        host.emit(.active(route("interface-b", channel: 1)))
        rig.selectInputChannel(1)

        XCTAssertEqual(host.selectedInputs, [USBInputSelection(portID: "interface-a", channel: 2)])
        XCTAssertEqual(store.load().usbInput, rig.rememberedInput)
        XCTAssertEqual(rig.rememberedInput.channel(on: "interface-a", instrumentChannels: 2), 2)
        XCTAssertEqual(rig.rememberedInput.channel(on: "interface-a", instrumentChannels: 1), 1)
        XCTAssertEqual(rig.rememberedInput.channel(on: "interface-b", instrumentChannels: 2), 1)
    }

    func testPermissionAndRouteRecoveryKeepTheRequestedSession() throws {
        let (rig, host, _) = try makeRig()
        rig.start()
        host.emit(.permissionDenied)
        rig.appDidBecomeActive()
        XCTAssertEqual(host.foregroundEvents, 1)
        XCTAssertEqual(rig.state, .permissionDenied)

        host.emit(.active(route("interface-a", channel: 1)))
        rig.appDidEnterBackground()
        host.emit(.waitingForUSB)
        XCTAssertEqual(rig.state, .waitingForUSB)

        host.emit(.active(AudioInputRoute(inputID: "interface-a", inputName: "interface-a",
                                         inputChannels: 2, selectedChannel: 1, sampleRate: 48_000,
                                         bufferDuration: 128 / 48_000)))
        if case let .active(route) = rig.state {
            XCTAssertEqual(route.sampleRate, 48_000)
        } else {
            XCTFail("Expected the reconfigured route")
        }
        XCTAssertEqual(host.starts.count, 1)
    }

    func testAmpVolumeAndGlobalOutputRemainSeparateAfterRelaunch() throws {
        let (rig, _, store) = try makeRig()
        rig.setAmpParameter(volume, to: .number(6.5))
        rig.setGlobal(.outputGainDB(-6))
        rig.finishParameterEdit()

        let restored = try RigSession(catalog: AmpCatalog.production(), host: TestAudioHost(), store: store)
        XCTAssertEqual(restored.ampParameter(at: volume), .number(6.5))
        XCTAssertEqual(restored.globals.outputGainDB, -6)
    }

    func testLegacyListeningPreferenceDoesNotAffectStartupOrSurviveSaving() throws {
        for legacyKey in ["", ",\"listeningEnabled\":false", ",\"listeningEnabled\":true"] {
            let defaults = try XCTUnwrap(UserDefaults(suiteName: "RigSessionTests.\(UUID())"))
            defaults.set(Data(#"{"version":1,"ampID":"twin","usbInput":{"portID":"interface-a","channel":2}"#.utf8)
                + Data((legacyKey + "}").utf8), forKey: SettingsStore.payloadKey)
            let store = SettingsStore(defaults: defaults)
            let host = TestAudioHost()
            let rig = try RigSession(catalog: AmpCatalog.production(), host: host, store: store)
            rig.setAmpParameter(volume, to: .number(6.5))
            XCTAssertEqual(host.appliedCount, 0)
            rig.start()
            rig.start()
            XCTAssertEqual(host.starts.count, 1)
            XCTAssertEqual(host.starts.first?.input.channel, 2)
            XCTAssertEqual(host.starts.first?.amp.values[volume], .number(6.5))

            rig.setGlobal(.inputGainDB(3))
            rig.setAmpParameter(drive, to: .number(4))
            XCTAssertEqual(host.appliedCount, 2)
            rig.appDidEnterBackground()
            let payload = try XCTUnwrap(defaults.data(forKey: SettingsStore.payloadKey))
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: payload) as? [String: Any])
            XCTAssertNil(object["listeningEnabled"])
            XCTAssertEqual(store.load().usbInput.channel, 2)
            XCTAssertEqual(store.load().ampID, AmpDefinition.twinID)
            XCTAssertEqual(store.load().globals.inputGainDB, 3)
            XCTAssertEqual(store.load().ampValues[AmpDefinition.twinID]?["ts9"]?["drive"], .number(4))
        }
    }

    func testRetryIsOnlyForwardedForRecoverableStates() throws {
        let (rig, host, _) = try makeRig()
        rig.start()
        for state: AudioHostState in [.waitingForUSB, .interrupted, .permissionDenied, .failed("Model unavailable")] {
            host.emit(state)
            rig.retryAudio()
        }
        XCTAssertEqual(host.retries, 0)
        for state: AudioHostState in [.resumeRequired, .failed("Session busy", retryable: true)] {
            host.emit(state)
            rig.retryAudio()
            rig.retryAudio()
            XCTAssertEqual(rig.audioBlocker, .preparing)
        }
        XCTAssertEqual(host.retries, 2)
        XCTAssertEqual(host.starts.count, 1)
    }

    func testBlockedRigOnlyAllowsAnExplicitModelReplacementAndKeepsFailureOnError() async throws {
        let catalog = try AmpCatalog(amps: [.twin, amp("second")])
        let (rig, host, _) = try makeRig(catalog: catalog)
        rig.start()
        host.emit(.modelUnavailable("Twin needs its model."))
        await rig.selectAmp("second")
        XCTAssertEqual(rig.selectedAmp?.id, AmpDefinition.twinID)

        host.prepareAmp = { _ in throw TestFailure.modelUnavailable }
        await rig.selectAmp("second", fromBlocker: true)
        XCTAssertEqual(rig.audioBlocker, .model("Twin needs its model."))
        XCTAssertNotNil(rig.ampSwitchError)
        XCTAssertEqual(rig.selectedAmp?.id, AmpDefinition.twinID)

        host.emit(.waitingForUSB)
        XCTAssertEqual(rig.audioBlocker, .connection)
        XCTAssertNil(rig.ampSwitchError)
        host.emit(.active(route("interface-a", channel: 1)))
        XCTAssertNil(rig.audioBlocker)
        XCTAssertNil(rig.ampSwitchError)
    }

    func testTunerIsTransientAndClosesForABlockerOrBackground() async throws {
        let (rig, host, store) = try makeRig()
        rig.start()
        rig.openTuner()
        XCTAssertFalse(rig.tunerOpen)
        host.emit(.active(route("interface-a", channel: 1)))
        rig.openTuner()
        XCTAssertTrue(rig.tunerOpen)
        XCTAssertFalse(rig.tunerMuted)
        XCTAssertNil(rig.tunerReading)
        rig.toggleTunerMute()
        XCTAssertTrue(rig.tunerMuted)
        host.emit(.waitingForUSB)
        XCTAssertFalse(rig.tunerOpen)
        XCTAssertFalse(rig.tunerMuted)
        XCTAssertNil(rig.tunerReading)
        XCTAssertEqual(rig.audioBlocker, .connection)
        host.emit(.active(route("interface-a", channel: 1)))
        XCTAssertFalse(rig.tunerOpen)
        rig.openTuner()
        XCTAssertFalse(rig.tunerMuted)
        rig.toggleTunerMute()
        rig.appDidEnterBackground()
        XCTAssertFalse(rig.tunerOpen)
        XCTAssertFalse(rig.tunerMuted)
        XCTAssertEqual(host.tunerCommands, ["open", "mute", "close", "open", "mute", "close"])
        XCTAssertEqual(store.load().globals, GlobalSettings())
    }

    func testSoundTaperAndIndependentGateSettings() throws {
        XCTAssertEqual(BlockKind.levelGain(for: 0), 0)
        XCTAssertEqual(BlockKind.levelGain(for: 2.5), 0.25)
        XCTAssertEqual(BlockKind.levelGain(for: 5), 1)
        XCTAssertEqual(try XCTUnwrap(BlockKind.levelGain(for: 10)), pow(10, 12.0 / 20), accuracy: 1e-12)
        XCTAssertNil(BlockKind.levelGain(for: .nan))
        let steps = try (0...100).map { try XCTUnwrap(BlockKind.levelGain(for: Double($0) / 10)) }
        XCTAssertTrue(zip(steps, steps.dropFirst()).allSatisfy { $0 < $1 })

        var globals = GlobalSettings()
        XCTAssertEqual(globals.gate, .off)
        XCTAssertTrue(globals.apply(.gate(.thresholdDB(-80))))
        XCTAssertEqual(globals.gate, .thresholdDB(-80))
        XCTAssertTrue(globals.apply(.inputGainDB(24)))
        XCTAssertTrue(globals.apply(.outputGainDB(-24)))
        XCTAssertFalse(globals.apply(.gate(.thresholdDB(-19))))
        XCTAssertEqual(globals.inputGainDB, 24)
        XCTAssertEqual(globals.outputGainDB, -24)
    }

    private func makeRig(catalog: AmpCatalog? = nil, json: String? = nil) throws -> (RigSession, TestAudioHost, SettingsStore) {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "RigSessionTests.\(UUID())"))
        if let json {
            defaults.set(Data(json.utf8), forKey: SettingsStore.payloadKey)
        }
        let store = SettingsStore(defaults: defaults)
        let host = TestAudioHost()
        let rig = try RigSession(catalog: catalog ?? AmpCatalog.production(), host: host, store: store)
        return (rig, host, store)
    }

    private func amp(_ id: String) -> AmpDefinition {
        AmpDefinition(
            id: id, name: id,
            blocks: [BlockDefinition(id: "volume", kind: .ampVolume, initialValues: [.volume: .number(5)])],
            panel: .standard([])
        )
    }

    private func route(_ id: String, channel: Int) -> AudioInputRoute {
        AudioInputRoute(inputID: id, inputName: id, inputChannels: 2, selectedChannel: channel,
                        sampleRate: 44_100, bufferDuration: 128 / 44_100)
    }

    private enum TestFailure: LocalizedError {
        case modelUnavailable
    }
}

@MainActor
private final class TestAudioHost: AudioHosting {
    private let updates = CurrentValueSubject<AudioHostState, Never>(.waitingForUSB)
    var stateUpdates: AnyPublisher<AudioHostState, Never> { updates.eraseToAnyPublisher() }
    let inputLevel = 0.0
    let outputLevel = 0.0
    var starts: [RigAudioConfiguration] = []
    var selectedInputs: [USBInputSelection] = []
    var retries = 0
    var tunerCommands: [String] = []
    var appliedCount = 0
    var foregroundEvents = 0
    var activeAmpID: String?
    var prepareAmp: ((AmpAudioConfiguration) async throws -> Void)?

    func emit(_ state: AudioHostState) { updates.send(state) }

    func start(configuration: RigAudioConfiguration) {
        starts.append(configuration)
        activeAmpID = configuration.amp.definition.id
    }

    func replaceAmp(with configuration: AmpAudioConfiguration) async throws {
        try await prepareAmp?(configuration)
        try Task.checkCancellation()
        activeAmpID = configuration.definition.id
    }

    func retryAudio() { retries += 1 }
    func setTuner(open: Bool, muted: Bool) {
        tunerCommands.append(open ? (muted ? "mute" : "open") : "close")
    }
    func selectInputChannel(_ selection: USBInputSelection) { selectedInputs.append(selection) }
    func apply(_ change: RigAudioChange) { appliedCount += 1 }
    func appDidBecomeActive() { foregroundEvents += 1 }
}
