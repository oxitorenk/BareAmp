import AudioToolbox
import AVFoundation

struct AudioUnitFailure: LocalizedError {
    let operation: String
    let status: OSStatus

    var errorDescription: String? { "\(operation) failed (\(status))." }
}

@MainActor
final class USBInputGraph {
    private let selector: AVAudioUnit
    private let stereoOutput: AVAudioUnit
    private let channels: Int
    private let muted: Bool

    init(
        engine: AVAudioEngine,
        source: AVAudioNode,
        inputFormat: AVAudioFormat,
        muted: Bool = true
    ) async throws {
        channels = Int(inputFormat.channelCount)
        self.muted = muted
        guard channels > 0,
              let mono = AVAudioFormat(standardFormatWithSampleRate: inputFormat.sampleRate, channels: 1),
              let stereo = AVAudioFormat(standardFormatWithSampleRate: inputFormat.sampleRate, channels: 2) else {
            throw AudioUnitFailure(operation: "Prepare input format", status: kAudioUnitErr_FormatNotSupported)
        }

        selector = try await Self.makeMatrixMixer()
        stereoOutput = try await Self.makeMatrixMixer()
        try Task.checkCancellation()

        engine.attach(selector)
        engine.attach(stereoOutput)
        engine.connect(source, to: selector, format: inputFormat)
        engine.connect(selector, to: stereoOutput, format: mono)
        engine.connect(stereoOutput, to: engine.mainMixerNode, format: stereo)
    }

    private func select(channel: Int) throws {
        guard (1...channels).contains(channel) else {
            throw AudioUnitFailure(operation: "Select USB input", status: kAudioUnitErr_InvalidElement)
        }

        // Each row is [crosspoint to mono, input gain]. The final row holds output and master gain.
        var levels = [Float](repeating: 1, count: (channels + 1) * 2)
        for index in 0..<channels {
            levels[index * 2] = index + 1 == channel ? 1 : 0
        }
        try Self.setLevels(levels, on: selector)
    }

    func prepare(channel: Int) throws {
        // The live graph stays silent until a processing stage replaces the dry connection.
        let gain: Float = muted ? 0 : 1
        try Self.setLevels([gain, gain, 1, 1, 1, 1], on: stereoOutput)
        try select(channel: channel)

        var enabled: UInt32 = 1
        let status = AudioUnitSetProperty(
            selector.audioUnit, kAudioUnitProperty_MeteringMode, kAudioUnitScope_Output, 0,
            &enabled, UInt32(MemoryLayout<UInt32>.size)
        )
        try Self.check(status, operation: "Enable USB input meter")
    }

    var peakDecibels: Float {
        var decibels: Float = -80
        let status = AudioUnitGetParameter(
            selector.audioUnit, kMatrixMixerParam_PostPeakHoldLevel, kAudioUnitScope_Output, 0, &decibels
        )
        return status == noErr && decibels.isFinite ? max(decibels, -80) : -80
    }

    func disconnect(from engine: AVAudioEngine) {
        engine.detach(stereoOutput)
        engine.detach(selector)
    }

    private static func makeMatrixMixer() async throws -> AVAudioUnit {
        let description = AudioComponentDescription(
            componentType: kAudioUnitType_Mixer,
            componentSubType: kAudioUnitSubType_MatrixMixer,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        let mixer = try await AVAudioUnit.instantiate(with: description)
        for scope in [kAudioUnitScope_Input, kAudioUnitScope_Output] {
            var buses: UInt32 = 1
            let status = AudioUnitSetProperty(
                mixer.audioUnit, kAudioUnitProperty_ElementCount, scope, 0,
                &buses, UInt32(MemoryLayout<UInt32>.size)
            )
            try check(status, operation: "Configure USB routing bus")
        }
        return mixer
    }

    private static func setLevels(_ levels: [Float], on mixer: AVAudioUnit) throws {
        let status = levels.withUnsafeBytes { levels in
            AudioUnitSetProperty(
                mixer.audioUnit, kAudioUnitProperty_MatrixLevels, kAudioUnitScope_Global, 0,
                levels.baseAddress, UInt32(levels.count)
            )
        }
        try check(status, operation: "Set channel routing")
    }

    private static func check(_ status: OSStatus, operation: String) throws {
        guard status == noErr else { throw AudioUnitFailure(operation: operation, status: status) }
    }
}
