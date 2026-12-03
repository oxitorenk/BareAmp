import AVFoundation

@MainActor
struct SpringRenderNode {
    let audioUnit: AVAudioUnit
    let outputFormat: AVAudioFormat
    let mixAddress: ParameterAddress
    private let processor: BASpringAudioUnit

    init(block: BlockDefinition, sampleRate: Double) async throws {
        let unit = try await AVAudioUnit.instantiate(with: BASpringAudioUnit.registerSpring())
        guard let processor = unit.auAudioUnit as? BASpringAudioUnit,
              let stereo = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else {
            throw AudioUnitFailure(operation: "Prepare the Spring path", status: kAudioUnitErr_FormatNotSupported)
        }

        audioUnit = unit
        outputFormat = stereo
        mixAddress = ParameterAddress(blockID: block.id, parameterID: .mix)
        self.processor = processor
        if let mix = block.initialValues[.mix] { setMix(mix) }
    }

    func setMix(_ value: ParameterValue) {
        guard BlockKind.spring.parameters[.mix]?.accepts(value) == true,
              case let .number(mix) = value else { return }
        processor.mix = Float(mix / 10)
    }
}
