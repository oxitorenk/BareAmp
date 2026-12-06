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
    private let monoToStereo: AVAudioUnit?
    private let inputTrim: AVAudioUnit
    private let outputTrim: AVAudioUnit
    private let inputGain: BAGainAudioUnit
    private let outputGain: BAGainAudioUnit
    private let tuner: TunerMonitor
    private let inputFormat: AVAudioFormat
    private let inputMono: AVAudioFormat
    private let outputMono: AVAudioFormat
    private let outputStereo: AVAudioFormat
    private let allowDryOutput: Bool
    let runtime: AmpRuntime?

    init(
        inputFormat: AVAudioFormat,
        outputSampleRate: Double,
        runtime: AmpRuntime? = nil,
        allowDryOutput: Bool = false
    ) async throws {
        self.inputFormat = inputFormat
        self.runtime = runtime
        self.allowDryOutput = allowDryOutput
        guard inputFormat.channelCount > 0,
              let inputMono = AVAudioFormat(standardFormatWithSampleRate: inputFormat.sampleRate, channels: 1),
              let outputMono = AVAudioFormat(standardFormatWithSampleRate: outputSampleRate, channels: 1),
              let outputStereo = AVAudioFormat(standardFormatWithSampleRate: outputSampleRate, channels: 2),
              runtime != nil || inputMono == outputMono else {
            throw AudioUnitFailure(operation: "Prepare USB graph format", status: kAudioUnitErr_FormatNotSupported)
        }

        self.inputMono = inputMono
        self.outputMono = outputMono
        self.outputStereo = outputStereo
        selector = try await Self.makeMatrixMixer()
        if runtime?.outputFormat.channelCount == 2 {
            monoToStereo = nil
        } else {
            monoToStereo = try await Self.makeMatrixMixer()
        }
        inputTrim = try await AVAudioUnit.instantiate(with: BAGainAudioUnit.registerGain())
        outputTrim = try await AVAudioUnit.instantiate(with: BAGainAudioUnit.registerGain())
        guard let inputGain = inputTrim.auAudioUnit as? BAGainAudioUnit,
              let outputGain = outputTrim.auAudioUnit as? BAGainAudioUnit else {
            throw AudioUnitFailure(operation: "Load gain units", status: kAudioUnitErr_FailedInitialization)
        }
        self.inputGain = inputGain
        self.outputGain = outputGain
        tuner = TunerMonitor(input: inputGain, rate: inputFormat.sampleRate)
        try Task.checkCancellation()
    }

    func connect(in engine: AVAudioEngine, source: AVAudioNode) {
        engine.attach(selector)
        engine.attach(inputTrim)
        engine.attach(outputTrim)
        engine.connect(source, to: selector, format: inputFormat)
        engine.connect(selector, to: inputTrim, format: inputMono)
        if let runtime {
            runtime.attach(to: engine)
            engine.connect(inputTrim, to: runtime.inputNode, format: inputMono)
        }

        let rigOutput = runtime?.outputNode ?? inputTrim
        if let monoToStereo {
            engine.attach(monoToStereo)
            engine.connect(rigOutput, to: monoToStereo, format: outputMono)
            engine.connect(monoToStereo, to: outputTrim, format: outputStereo)
        } else {
            engine.connect(rigOutput, to: outputTrim, format: outputStereo)
        }
        engine.connect(outputTrim, to: engine.mainMixerNode, format: outputStereo)
    }

    private func select(channel: Int) throws {
        let channels = Int(inputFormat.channelCount)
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
        if let monoToStereo {
            let gain: Float = runtime != nil || allowDryOutput ? 1 : 0
            try Self.setLevels([gain, gain, 1, 1, 1, 1], on: monoToStereo)
        }
        try select(channel: channel)
    }

    func apply(_ settings: GlobalSettings) {
        inputGain.targetGain = Float(pow(10, settings.inputGainDB / 20))
        outputGain.targetGain = Float(pow(10, settings.outputGainDB / 20))
        switch settings.gate {
        case .off:
            inputGain.setGateEnabled(false, thresholdDB: 0)
        case let .thresholdDB(value):
            inputGain.setGateEnabled(true, thresholdDB: Float(value))
        }
    }

    var tunerReading: TunerReading? { tuner.reading }

    func setTuner(open: Bool, muted: Bool) {
        tuner.setOpen(open)
        outputGain.isMuted = open && muted
    }

    var inputPeakDecibels: Float { inputGain.peakDecibels }
    var outputPeakDecibels: Float { outputGain.peakDecibels }

    func disconnect(from engine: AVAudioEngine) {
        guard selector.engine === engine else { return }
        engine.detach(outputTrim)
        if let monoToStereo { engine.detach(monoToStereo) }
        runtime?.detach(from: engine)
        engine.detach(inputTrim)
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
