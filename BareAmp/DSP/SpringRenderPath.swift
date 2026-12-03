import AVFoundation

@MainActor
struct SpringRenderPath {
    let inputNode: AVAudioUnit
    let outputNode: AVAudioUnit
    let outputFormat: AVAudioFormat
    let mixAddress: ParameterAddress
    private let processor: BASpringAudioUnit
    private let volume: BAGainAudioUnit

    init(block: BlockDefinition, sampleRate: Double) async throws {
        let springUnit = try await AVAudioUnit.instantiate(with: BASpringAudioUnit.registerSpring())
        let volumeUnit = try await AVAudioUnit.instantiate(with: BAGainAudioUnit.registerGain())
        guard let processor = springUnit.auAudioUnit as? BASpringAudioUnit,
              let volume = volumeUnit.auAudioUnit as? BAGainAudioUnit,
              let stereo = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else {
            throw AudioUnitFailure(operation: "Prepare the Spring path", status: kAudioUnitErr_FormatNotSupported)
        }

        inputNode = springUnit
        outputNode = volumeUnit
        outputFormat = stereo
        mixAddress = ParameterAddress(blockID: block.id, parameterID: .mix)
        self.processor = processor
        self.volume = volume
    }

    func attach(to engine: AVAudioEngine, source: AVAudioNode, format: AVAudioFormat) {
        engine.attach(inputNode)
        engine.attach(outputNode)
        engine.connect(source, to: inputNode, format: format)
        engine.connect(inputNode, to: outputNode, format: outputFormat)
    }

    func detach(from engine: AVAudioEngine) {
        engine.detach(outputNode)
        engine.detach(inputNode)
    }

    func setMix(_ value: ParameterValue) {
        guard BlockKind.spring.parameters[.mix]?.accepts(value) == true,
              case let .number(mix) = value else { return }
        processor.mix = Float(mix / 10)
    }

    func setVolume(_ gain: Float) {
        volume.targetGain = gain
    }
}
