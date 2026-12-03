import AVFoundation

@MainActor
struct NAMRenderNode {
    let audioUnit: AVAudioUnit
    let nativeFormat: AVAudioFormat

    init(modelURL: URL, quality: BANAMQuality = .full) async throws {
        let unit = try await AVAudioUnit.instantiate(with: BANAMAudioUnit.registerNAM(), options: [])
        guard let nam = unit.auAudioUnit as? BANAMAudioUnit else {
            throw AudioUnitFailure(operation: "Load the in-process NAM unit", status: kAudioUnitErr_FailedInitialization)
        }
        try nam.loadModel(at: modelURL, quality: quality)

        audioUnit = unit
        nativeFormat = unit.outputFormat(forBus: 0)
    }

    /// Attach this stage between the selected mono source and the next graph node.
    /// AVAudioMixerNode converts the host input rate to the model's declared rate.
    func connectInput(from source: AVAudioNode, format: AVAudioFormat, in engine: AVAudioEngine) throws {
        guard format.channelCount == 1 else {
            throw AudioUnitFailure(operation: "Connect a mono input to NAM", status: kAudioUnitErr_FormatNotSupported)
        }
        engine.attach(audioUnit)
        if format == nativeFormat {
            engine.connect(source, to: audioUnit, format: nativeFormat)
        } else {
            let converter = AVAudioMixerNode()
            engine.attach(converter)
            engine.connect(source, to: converter, format: format)
            engine.connect(converter, to: audioUnit, format: nativeFormat)
        }
    }
}
