import XCTest
@testable import BareAmp

final class AmpCatalogTests: XCTestCase {
    private let volumeAddress = ParameterAddress(blockID: "volume", parameterID: .volume)

    func testCatalogPreservesRegistrationOrderAndWraps() throws {
        let catalog = try AmpCatalog(amps: [minimalAmp(id: "z"), minimalAmp(id: "a"), minimalAmp(id: "m")])

        XCTAssertEqual(catalog.amps.map(\.id), ["z", "a", "m"])
        XCTAssertEqual(catalog.amp(id: "a")?.id, "a")
        XCTAssertEqual(catalog.neighbor(of: "z", direction: .next)?.id, "a")
        XCTAssertEqual(catalog.neighbor(of: "m", direction: .next)?.id, "z")
        XCTAssertEqual(catalog.neighbor(of: "z", direction: .previous)?.id, "m")
        XCTAssertNil(catalog.amp(id: "unknown"))
        XCTAssertNil(catalog.neighbor(of: "unknown", direction: .next))
    }

    func testSingleAmpWrapsInBothDirections() throws {
        let catalog = try AmpCatalog(amps: [minimalAmp()])

        XCTAssertEqual(catalog.neighbor(of: "test_amp", direction: .next)?.id, "test_amp")
        XCTAssertEqual(catalog.neighbor(of: "test_amp", direction: .previous)?.id, "test_amp")
        XCTAssertNil(try AmpCatalog(amps: []).neighbor(of: "test_amp", direction: .next))
    }

    func testProductionRegistersTwinAndLeadWithDistinctPanels() throws {
        let catalog = try AmpCatalog.production()
        let twin = try XCTUnwrap(catalog.amp(id: AmpDefinition.twinID))
        let lead = try XCTUnwrap(catalog.amp(id: Lead5150.id))
        let svt = try XCTUnwrap(catalog.amp(id: SVTClassic.id))
        XCTAssertEqual(svt.blocks.map(\.kind), [.nam, .threeBandEQ, .ampVolume])
        XCTAssertTrue(svt.fillsCabinet)
        XCTAssertEqual(catalog.neighbor(of: svt.id, direction: .next)?.id, twin.id)
        XCTAssertTrue(lead.fillsCabinet)
        XCTAssertEqual(lead.blocks.map(\.kind), [.nam, .threeBandEQ, .spring, .ampVolume])
        XCTAssertEqual(lead.blocks.first { $0.kind == .spring }?.initialValues[.mix], .number(0))
        XCTAssertEqual(catalog.neighbor(of: lead.id, direction: .next)?.id, SVTClassic.id)
        XCTAssertEqual(catalog.amps.map(\.id), [AmpDefinition.twinID, Lead5150.id, SVTClassic.id])
        XCTAssertEqual(twin.blocks.map(\.kind), [.ts9, .nam, .threeBandEQ, .spring, .ampVolume])
        XCTAssertEqual(twin.blocks.first?.initialValues[.enabled], .toggle(false))

        guard case let .standard(groups) = twin.panel else {
            return XCTFail("Expected a standard panel for Twin")
        }
        XCTAssertEqual(groups.map(\.label), ["Drive", "Amp", "Reverb"])
        XCTAssertEqual(groups[1].controls.first?.address, volumeAddress)
        XCTAssertEqual(twin.parameter(at: volumeAddress)?.control, .knob)
        XCTAssertEqual(twin.parameter(at: volumeAddress)?.displayText(for: .number(5)), "5.0")
        XCTAssertEqual(twin.parameter(at: ParameterAddress(blockID: "ts9", parameterID: .enabled))?.control, .toggle)
    }

    func testRegistersAOneKnobAmpWithCabinetWithoutProductionChanges() throws {
        let amp = AmpDefinition(id: "example", name: "Example", blocks: [
            BlockDefinition(id: "head", kind: .nam, assetPath: "head.nam"),
            BlockDefinition(id: "cabinet", kind: .cabinetIR, assetPath: "cabinet/demo.wav"),
            BlockDefinition(id: "volume", kind: .ampVolume, initialValues: [.volume: .number(5)])
        ], panel: .standard([
            AmpControlGroup(label: "Amp", controls: [AmpControl(address: volumeAddress, label: "Volume")])
        ]))
        XCTAssertEqual(try AmpCatalog(amps: [.twin, amp]).amp(id: "example")?.parameter(at: volumeAddress)?.control, .knob)
        XCTAssertEqual(try AmpCatalog.production().amps.map(\.id), [AmpDefinition.twinID, Lead5150.id, SVTClassic.id])
    }

    func testDuplicateAmpIDsAreRejected() {
        XCTAssertThrowsError(try AmpCatalog(amps: [minimalAmp(), minimalAmp()])) { error in
            XCTAssertEqual(error as? AmpCatalogError, .duplicateAmpID("test_amp"))
        }
    }

    func testNonASCIIIDIsRejected() {
        XCTAssertThrowsError(try AmpCatalog(amps: [minimalAmp(id: "tést")])) { error in
            XCTAssertEqual(error as? AmpCatalogError, .invalidAmpID("tést"))
        }
    }

    func testDuplicateBlockIDsAreRejected() {
        let duplicate = BlockDefinition(id: "volume", kind: .ampVolume, initialValues: [.volume: .number(5)])
        XCTAssertThrowsError(try AmpCatalog(amps: [minimalAmp(extraBlocks: [duplicate])])) { error in
            XCTAssertEqual(error as? AmpCatalogError, .duplicateBlockID(ampID: "test_amp", blockID: "volume"))
        }
    }

    func testControlAddressMustIdentifyAnExistingParameterOnAnExistingBlock() {
        let addresses = [
            ParameterAddress(blockID: "unknown", parameterID: .volume),
            ParameterAddress(blockID: "nam", parameterID: .volume),
            ParameterAddress(blockID: "volume", parameterID: .mix)
        ]
        for address in addresses {
            XCTAssertThrowsError(try AmpCatalog(amps: [minimalAmp(address: address)])) { error in
                XCTAssertEqual(error as? AmpCatalogError, .invalidControlAddress(ampID: "test_amp", address: address))
            }
        }
    }

    func testInvalidDefaultsAreRejected() {
        for value: ParameterValue? in [.number(-0.1), .number(10.1), .number(.nan), .toggle(true), nil] {
            let amp = minimalAmp(volume: value)
            XCTAssertThrowsError(try AmpCatalog(amps: [amp])) { error in
                XCTAssertEqual(error as? AmpCatalogError, .invalidInitialValue(ampID: "test_amp", address: volumeAddress))
            }
        }
    }

    func testRequiredAssetPathMustBeRelativeAndMatchItsBlockKind() {
        for path in ["/head.nam", "../head.nam", "models/../head.nam", "head.wav", ""] {
            XCTAssertThrowsError(try AmpCatalog(amps: [minimalAmp(modelPath: path)])) { error in
                XCTAssertEqual(error as? AmpCatalogError, .invalidAssetPath(ampID: "test_amp", blockID: "nam"))
            }
        }
    }

    func testVerifiesNAMAndOptionalCabinetFilesInsideTheAmpFolder() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let cab = BlockDefinition(id: "cab", kind: .cabinetIR, assetPath: "cabinet/ir.wav")
        let catalog = try AmpCatalog(amps: [minimalAmp(extraBlocks: [cab])])
        XCTAssertThrowsError(try catalog.validateAssets(for: "test_amp", in: root)) { error in
            XCTAssertEqual(error as? AmpCatalogError, .missingAsset(ampID: "test_amp", path: "test.nam"))
        }

        let ampDirectory = root.appendingPathComponent("test_amp", isDirectory: true)
        let cabinetDirectory = ampDirectory.appendingPathComponent("cabinet", isDirectory: true)
        try FileManager.default.createDirectory(at: cabinetDirectory, withIntermediateDirectories: true)
        try Data().write(to: ampDirectory.appendingPathComponent("test.nam"))

        XCTAssertThrowsError(try catalog.validateAssets(for: "test_amp", in: root)) { error in
            XCTAssertEqual(error as? AmpCatalogError, .missingAsset(ampID: "test_amp", path: "cabinet/ir.wav"))
        }

        try Data().write(to: cabinetDirectory.appendingPathComponent("ir.wav"))
        XCTAssertNoThrow(try catalog.validateAssets(for: "test_amp", in: root))
    }

    private func minimalAmp(
        id: String = "test_amp",
        modelPath: String = "test.nam",
        volume: ParameterValue? = .number(5),
        address: ParameterAddress? = nil,
        extraBlocks: [BlockDefinition] = []
    ) -> AmpDefinition {
        AmpDefinition(
            id: id,
            name: "Test Amp",
            blocks: [
                BlockDefinition(id: "nam", kind: .nam, assetPath: modelPath),
                BlockDefinition(id: "volume", kind: .ampVolume, initialValues: volume.map { [.volume: $0] } ?? [:])
            ] + extraBlocks,
            panel: .standard([
                AmpControlGroup(label: "Amp", controls: [
                    AmpControl(address: address ?? volumeAddress, label: "Volume")
                ])
            ])
        )
    }
}
