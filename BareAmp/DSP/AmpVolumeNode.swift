import AVFoundation

@MainActor
struct AmpVolumeNode {
    let audioUnit: AVAudioUnit
    let address: ParameterAddress
    private let processor: BAGainAudioUnit

    init(block: BlockDefinition) async throws {
        let unit = try await AVAudioUnit.instantiate(with: BAGainAudioUnit.registerGain())
        guard let processor = unit.auAudioUnit as? BAGainAudioUnit else {
            throw AudioUnitFailure(operation: "Load the amp volume unit", status: kAudioUnitErr_FailedInitialization)
        }

        audioUnit = unit
        address = ParameterAddress(blockID: block.id, parameterID: .volume)
        self.processor = processor
        if let value = block.initialValues[.volume] { setVolume(value) }
    }

    func setVolume(_ value: ParameterValue) {
        guard case let .number(level) = value, let gain = BlockKind.levelGain(for: level) else { return }
        processor.targetGain = Float(gain)
    }
}
