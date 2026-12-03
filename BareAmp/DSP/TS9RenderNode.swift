import AVFoundation

@MainActor
struct TS9RenderNode {
    let audioUnit: AVAudioUnit
    private let processor: BATS9AudioUnit
    private let block: BlockDefinition

    init(block: BlockDefinition) async throws {
        let unit = try await AVAudioUnit.instantiate(with: BATS9AudioUnit.registerTS9())
        guard let processor = unit.auAudioUnit as? BATS9AudioUnit else {
            throw AudioUnitFailure(operation: "Load the TS-9 unit", status: kAudioUnitErr_FailedInitialization)
        }

        self.audioUnit = unit
        self.processor = processor
        self.block = block
    }

    func setParameter(_ address: ParameterAddress, to value: ParameterValue) {
        guard address.blockID == block.id,
              block.kind.parameters[address.parameterID]?.accepts(value) == true else { return }

        switch (address.parameterID, value) {
        case let (.enabled, .toggle(enabled)):
            processor.pedalEnabled = enabled
        case let (.drive, .number(drive)):
            processor.drive = Float(drive / 10)
        case let (.level, .number(level)):
            if let gain = BlockKind.levelGain(for: level) {
                processor.levelGain = Float(gain)
            }
        default:
            break
        }
    }

    func apply(_ values: [ParameterAddress: ParameterValue]) {
        for (id, fallback) in block.initialValues {
            let address = ParameterAddress(blockID: block.id, parameterID: id)
            setParameter(address, to: values[address] ?? fallback)
        }
    }
}
