import AVFoundation

@MainActor
struct NAMRenderNode {
    let audioUnit: AVAudioUnit
    let nativeFormat: AVAudioFormat
    private let processor: BANAMAudioUnit

    init(modelURL: URL, quality: BANAMQuality = .full) async throws {
        let unit = try await AVAudioUnit.instantiate(with: BANAMAudioUnit.registerNAM(), options: [])
        guard let nam = unit.auAudioUnit as? BANAMAudioUnit else {
            throw AudioUnitFailure(operation: "Load the in-process NAM unit", status: kAudioUnitErr_FailedInitialization)
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try nam.loadModel(at: modelURL, quality: quality) })
            }
        }
        try Task.checkCancellation()

        audioUnit = unit
        nativeFormat = unit.outputFormat(forBus: 0)
        processor = nam
    }

    func setOutputGain(_ gain: Float) {
        processor.outputGain = gain
    }

    func preparePath(inputFormat: AVAudioFormat, outputFormat: AVAudioFormat) async throws -> NAMRenderPath {
        guard inputFormat.channelCount == 1, outputFormat.channelCount == 1 else {
            throw AudioUnitFailure(operation: "Connect mono NAM input and output", status: kAudioUnitErr_FormatNotSupported)
        }

        let inputConverter = try await Self.makeConverter(from: inputFormat, to: nativeFormat)
        let outputConverter = try await Self.makeConverter(from: nativeFormat, to: outputFormat)
        try Task.checkCancellation()
        return NAMRenderPath(
            unit: audioUnit, nativeFormat: nativeFormat,
            input: inputConverter, inputFormat: inputFormat,
            output: outputConverter, outputFormat: outputFormat
        )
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
}

@MainActor
struct NAMRenderPath {
    let unit: AVAudioUnit
    let nativeFormat: AVAudioFormat
    let input: AVAudioUnit?
    let inputFormat: AVAudioFormat
    let output: AVAudioUnit?
    let outputFormat: AVAudioFormat

    var inputNode: AVAudioUnit { input ?? unit }
    var outputNode: AVAudioUnit { output ?? unit }

    func attach(to engine: AVAudioEngine) {
        engine.attach(unit)
        if let input {
            engine.attach(input)
            engine.connect(input, to: unit, format: nativeFormat)
        }
        if let output {
            engine.attach(output)
            engine.connect(unit, to: output, format: nativeFormat)
        }
    }

    func detach(from engine: AVAudioEngine) {
        if let output { engine.detach(output) }
        if let input { engine.detach(input) }
        engine.detach(unit)
    }
}
