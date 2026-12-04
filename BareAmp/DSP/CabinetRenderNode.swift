import AVFoundation

@MainActor
struct CabinetRenderNode {
    let audioUnit: AVAudioUnit

    init(url: URL, sampleRate: Double) async throws {
        let impulse = try await Task.detached(priority: .userInitiated) {
            try Self.readImpulse(url, renderRate: sampleRate)
        }.value
        try Task.checkCancellation()

        let unit = try await AVAudioUnit.instantiate(with: BACabinetAudioUnit.registerCabinet())
        guard let cabinet = unit.auAudioUnit as? BACabinetAudioUnit else {
            throw AudioUnitFailure(operation: "Load the cabinet unit", status: kAudioUnitErr_FailedInitialization)
        }
        cabinet.setImpulseData(impulse.samples, sampleRate: impulse.rate)
        audioUnit = unit
    }

    nonisolated private static func readImpulse(_ url: URL, renderRate: Double) throws -> (samples: Data, rate: Double) {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        let format = file.processingFormat
        let rate = format.sampleRate
        guard format.channelCount == 1, rate.isFinite, rate > 0, renderRate.isFinite, renderRate > 0 else {
            throw AudioUnitFailure(operation: "Read mono cabinet impulse", status: kAudioUnitErr_FormatNotSupported)
        }
        // Retain the source frames needed by the 8,192-tap window plus cubic lookahead.
        let available = min(Double(file.length), ceil(8192 * rate / renderRate) + 2)
        guard available > 0, available <= Double(UInt32.max),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(available)) else {
            throw AudioUnitFailure(operation: "Read cabinet impulse", status: kAudioUnitErr_InvalidFile)
        }
        try file.read(into: buffer)
        guard buffer.frameLength > 0, let samples = buffer.floatChannelData?[0],
              UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)).allSatisfy(\.isFinite) else {
            throw AudioUnitFailure(operation: "Read cabinet impulse", status: kAudioUnitErr_InvalidFile)
        }
        return (Data(bytes: samples, count: Int(buffer.frameLength) * MemoryLayout<Float>.stride), rate)
    }
}
