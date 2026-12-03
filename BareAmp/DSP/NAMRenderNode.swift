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

    /// Put rate conversion at the graph boundary. A mixer can apply a pan-law gain during conversion.
    func connect(
        source: AVAudioNode,
        inputFormat: AVAudioFormat,
        destination: AVAudioNode,
        outputFormat: AVAudioFormat,
        in engine: AVAudioEngine
    ) async throws {
        guard inputFormat.channelCount == 1, outputFormat.channelCount == 1 else {
            throw AudioUnitFailure(operation: "Connect mono NAM input and output", status: kAudioUnitErr_FormatNotSupported)
        }

        let inputConverter = try await Self.makeConverter(from: inputFormat, to: nativeFormat)
        let outputConverter = try await Self.makeConverter(from: nativeFormat, to: outputFormat)
        try Task.checkCancellation()

        engine.attach(audioUnit)
        Self.connect(source, to: audioUnit, from: inputFormat, as: nativeFormat, using: inputConverter, in: engine)
        Self.connect(audioUnit, to: destination, from: nativeFormat, as: outputFormat, using: outputConverter, in: engine)
    }

    private static func makeConverter(from input: AVAudioFormat, to output: AVAudioFormat) async throws -> AVAudioUnit? {
        guard input != output else { return nil }
        let description = AudioComponentDescription(
            componentType: kAudioUnitType_FormatConverter,
            componentSubType: kAudioUnitSubType_AUConverter,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        return try await AVAudioUnit.instantiate(with: description, options: [])
    }

    private static func connect(
        _ source: AVAudioNode,
        to destination: AVAudioNode,
        from input: AVAudioFormat,
        as output: AVAudioFormat,
        using converter: AVAudioUnit?,
        in engine: AVAudioEngine
    ) {
        if let converter {
            engine.attach(converter)
            engine.connect(source, to: converter, format: input)
            engine.connect(converter, to: destination, format: output)
        } else {
            engine.connect(source, to: destination, format: output)
        }
    }
}
