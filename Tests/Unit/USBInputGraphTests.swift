import AudioToolbox
import AVFoundation
import XCTest
@testable import BareAmp

@MainActor
final class USBInputGraphTests: XCTestCase {
    func testIndependentInputChannelsReachBothOutputsAt44100Hz() async throws {
        try await checkChannel(1, sampleRate: 44_100, expectedFrequency: 440, otherFrequency: 880)
        try await checkChannel(2, sampleRate: 44_100, expectedFrequency: 880, otherFrequency: 440)
    }

    func testSelectedInputMeterMovesWhileOutputIsSilent() async throws {
        let rendered = try await render(channel: 1, sampleRate: 48_000, muted: true)

        for channel in [rendered.left, rendered.right] {
            XCTAssertTrue(channel.allSatisfy { $0 == 0 })
        }
        XCTAssertGreaterThan(rendered.peakDecibels, -24)
    }

    func testGlobalTrimsRampAndMeterIndependently() async throws {
        let rate = 48_000.0
        let frames: AVAudioFrameCount = 480
        let mono = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let stereo = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2))
        let input = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: frames * 10))
        input.frameLength = input.frameCapacity
        try XCTUnwrap(input.floatChannelData)[0].update(repeating: 0.25, count: Int(input.frameLength))

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        try engine.enableManualRenderingMode(.offline, format: stereo, maximumFrameCount: frames)
        let graph = try await USBInputGraph(inputFormat: mono, outputSampleRate: rate, allowDryOutput: true)
        defer { engine.stop() }
        graph.connect(in: engine, source: player)
        engine.prepare()
        try graph.prepare(channel: 1)
        try engine.start()
        schedule(input, on: player)
        player.play(at: AVAudioTime(sampleTime: 0, atRate: rate))

        let output = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: frames))
        func render() throws -> [Float] {
            XCTAssertEqual(try engine.renderOffline(frames, to: output), .success)
            let channels = try XCTUnwrap(output.floatChannelData)
            return Array(UnsafeBufferPointer(start: channels[0], count: Int(output.frameLength)))
        }

        let unity = try render()
        XCTAssertEqual(try XCTUnwrap(unity.last), 0.25, accuracy: 0.0001)
        XCTAssertEqual(graph.inputPeakDecibels, graph.outputPeakDecibels, accuracy: 0.01)

        var globals = GlobalSettings()
        globals.apply(.inputGainDB(6))
        graph.apply(globals)
        let boost = try render()
        XCTAssertEqual(try XCTUnwrap(boost.first), 0.25, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(boost.last), 0.25 * pow(10, 6.0 / 20), accuracy: 0.0001)
        for (previous, current) in zip(boost, boost.dropFirst()) {
            XCTAssertGreaterThanOrEqual(current, previous)
            XCTAssertLessThan(current - previous, 0.001)
        }

        globals.apply(.outputGainDB(-6))
        graph.apply(globals)
        let cut = try render()
        XCTAssertEqual(try XCTUnwrap(cut.first), try XCTUnwrap(boost.last), accuracy: 0.002)
        XCTAssertEqual(try XCTUnwrap(cut.last), 0.25, accuracy: 0.0001)
        for _ in 0..<7 { _ = try render() }
        XCTAssertEqual(graph.inputPeakDecibels - graph.outputPeakDecibels, 6, accuracy: 0.01)

        for _ in 0..<60 { _ = try render() }
        XCTAssertEqual(graph.inputPeakDecibels, -60, accuracy: 0.01)
        XCTAssertEqual(graph.outputPeakDecibels, -60, accuracy: 0.01)
    }

    func testStereoMeterUsesTheLouderAbsoluteChannel() async throws {
        let rate = 48_000.0
        let frames: AVAudioFrameCount = 480
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2))
        let input = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        input.frameLength = frames
        let samples = try XCTUnwrap(input.floatChannelData)
        samples[0].update(repeating: 0.125, count: Int(frames))
        samples[1].update(repeating: -0.5, count: Int(frames))

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let trim = try await AVAudioUnit.instantiate(with: BAGainAudioUnit.registerGain())
        let gain = try XCTUnwrap(trim.auAudioUnit as? BAGainAudioUnit)
        engine.attach(player)
        engine.attach(trim)
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: frames)
        engine.connect(player, to: trim, format: format)
        engine.connect(trim, to: engine.mainMixerNode, format: format)
        defer { engine.stop() }
        try engine.start()
        schedule(input, on: player)
        player.play(at: AVAudioTime(sampleTime: 0, atRate: rate))

        let output = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        XCTAssertEqual(try engine.renderOffline(frames, to: output), .success)
        let channels = try XCTUnwrap(output.floatChannelData)
        XCTAssertEqual(channels[0][0], 0.125, accuracy: 0.0001)
        XCTAssertEqual(channels[1][0], -0.5, accuracy: 0.0001)
        XCTAssertEqual(gain.peakDecibels, -6.0206, accuracy: 0.01)
    }

    func testGateBypassAndThresholdLeaveTheInputMeterBeforeTheGate() async throws {
        let rate = 48_000.0
        let frames: AVAudioFrameCount = 480
        let mono = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let stereo = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2))
        let input = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: frames))
        input.frameLength = frames
        let samples = try XCTUnwrap(input.floatChannelData)[0]
        for index in 0..<Int(frames) {
            samples[index] = 0.002 * Float(sin(2 * .pi * 1_000 * Double(index) / rate))
        }

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        try engine.enableManualRenderingMode(.offline, format: stereo, maximumFrameCount: frames)
        let graph = try await USBInputGraph(inputFormat: mono, outputSampleRate: rate, allowDryOutput: true)
        defer { engine.stop() }
        graph.connect(in: engine, source: player)
        engine.prepare()
        try graph.prepare(channel: 1)
        try engine.start()
        player.scheduleBuffer(input, at: nil, options: .loops, completionHandler: nil)
        player.play(at: AVAudioTime(sampleTime: 0, atRate: rate))

        let output = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: frames))
        func render() throws -> [Float] {
            XCTAssertEqual(try engine.renderOffline(frames, to: output), .success)
            let channels = try XCTUnwrap(output.floatChannelData)
            return Array(UnsafeBufferPointer(start: channels[0], count: Int(output.frameLength)))
        }
        let bypass = try render()
        XCTAssertEqual(bypass, Array(UnsafeBufferPointer(start: samples, count: Int(frames))))
        let inputPeak = graph.inputPeakDecibels

        var globals = GlobalSettings()
        globals.apply(.gate(.thresholdDB(-80)))
        graph.apply(globals)
        _ = try render()
        let quietThreshold = try render()
        XCTAssertEqual(quietThreshold.map(abs).max() ?? 0, 0.002, accuracy: 0.00001)

        // Both changes can arrive between callbacks. The next slice still starts from closed.
        globals.apply(.gate(.off))
        graph.apply(globals)
        globals.apply(.gate(.thresholdDB(-80)))
        graph.apply(globals)
        let restarted = try render()
        XCTAssertLessThan(abs(restarted[2]), abs(bypass[2]) * 0.5)

        globals.apply(.gate(.thresholdDB(-20)))
        graph.apply(globals)
        for _ in 0..<30 { _ = try render() }
        let highThreshold = try render()
        XCTAssertLessThan(highThreshold.map(abs).max() ?? 1, 0.00001)
        XCTAssertEqual(graph.inputPeakDecibels, inputPeak, accuracy: 0.01)
        XCTAssertEqual(graph.outputPeakDecibels, -60, accuracy: 0.01)

        globals.apply(.gate(.off))
        graph.apply(globals)
        let bypassAgain = try render()
        XCTAssertEqual(bypassAgain, bypass)

        globals.apply(.gate(.thresholdDB(-80)))
        graph.apply(globals)
        let reenabled = try render()
        XCTAssertLessThan(abs(reenabled[2]), abs(bypass[2]) * 0.5)
    }

    func testClosingTheInputGatePreservesADownstreamEffectTail() async throws {
        let rate = 48_000.0
        let frames: AVAudioFrameCount = 480
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let input = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        input.frameLength = frames
        let samples = try XCTUnwrap(input.floatChannelData)[0]
        samples.update(repeating: 0, count: Int(frames))
        samples[0] = 0.5

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let trim = try await AVAudioUnit.instantiate(with: BAGainAudioUnit.registerGain())
        let gate = try XCTUnwrap(trim.auAudioUnit as? BAGainAudioUnit)
        let delay = AVAudioUnitDelay()
        delay.delayTime = 0.1
        delay.feedback = 50
        delay.wetDryMix = 100
        for node in [player, trim, delay] as [AVAudioNode] { engine.attach(node) }
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: frames)
        engine.connect(player, to: trim, format: format)
        engine.connect(trim, to: delay, format: format)
        engine.connect(delay, to: engine.mainMixerNode, format: format)
        defer { engine.stop() }
        try engine.start()
        schedule(input, on: player)
        player.play(at: AVAudioTime(sampleTime: 0, atRate: rate))

        let output = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        XCTAssertEqual(try engine.renderOffline(frames, to: output), .success)
        gate.setGateEnabled(true, thresholdDB: -20)

        var tail: Float = 0
        for _ in 0..<50 {
            XCTAssertEqual(try engine.renderOffline(frames, to: output), .success)
            let samples = try XCTUnwrap(output.floatChannelData)[0]
            let slice = UnsafeBufferPointer(start: samples, count: Int(output.frameLength))
            tail = max(tail, slice.map(abs).max() ?? 0)
        }
        XCTAssertGreaterThan(tail, 0.01)
        XCTAssertEqual(gate.peakDecibels, -60, accuracy: 0.01)
    }

    func testTunerReadsOnlySelectedInputAheadOfGateAndMuteSilencesStereoTail() async throws {
        let rate = 48_000.0
        let frames: AVAudioFrameCount = 480
        let stereo = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2))
        let mono = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let model = try XCTUnwrap(Bundle(for: Self.self).url(
            forResource: "test-only-linear-identity", withExtension: "nam"
        ))
        let input = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: 72_000))
        input.frameLength = input.frameCapacity
        let channels = try XCTUnwrap(input.floatChannelData)
        for index in 0..<Int(input.frameLength) {
            let time = Double(index) / rate
            channels[0][index] = 0.20 * Float(sin(2 * .pi * 82.406889 * time))
            channels[1][index] = time < 0.58 ? 0.035 * Float(sin(2 * .pi * 110 * time)) : 0
        }

        let amp = AmpDefinition.twin
        let values: [ParameterAddress: ParameterValue] = [
            .init(blockID: "ts9", parameterID: .enabled): .toggle(true),
            .init(blockID: "spring", parameterID: .mix): .number(6),
        ]
        let runtime = try await AmpRuntime.prepare(
            definition: amp, values: values, inputFormat: mono, outputFormat: mono,
            resolveModel: { _, _ in model }
        )
        let graph = try await USBInputGraph(inputFormat: stereo, outputSampleRate: rate, runtime: runtime)
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        try engine.enableManualRenderingMode(.offline, format: stereo, maximumFrameCount: frames)
        graph.connect(in: engine, source: player)
        engine.prepare()
        try graph.prepare(channel: 2)
        try engine.start()
        defer {
            graph.setTuner(open: false, muted: false)
            engine.stop()
        }
        schedule(input, on: player)
        player.play(at: AVAudioTime(sampleTime: 0, atRate: rate))
        let output = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: frames))
        func peaks() throws -> [Float] {
            XCTAssertEqual(try engine.renderOffline(frames, to: output), .success)
            let samples = try XCTUnwrap(output.floatChannelData)
            return (0..<2).map { channel in
                UnsafeBufferPointer(start: samples[channel], count: Int(output.frameLength)).map(abs).max() ?? 0
            }
        }

        graph.setTuner(open: true, muted: false)
        var audible: Float = 0
        for _ in 0..<27 {
            audible = max(audible, try peaks().max() ?? 0)
            try await Task.sleep(for: .milliseconds(8))
        }
        XCTAssertGreaterThan(audible, 0.0001)
        XCTAssertEqual(graph.tunerReading?.midi, 45)

        var globals = GlobalSettings()
        globals.apply(.gate(.thresholdDB(-20)))
        graph.apply(globals)
        graph.setTuner(open: true, muted: true)
        _ = try peaks()
        for _ in 0..<18 {
            XCTAssertEqual(try peaks(), [0, 0])
            try await Task.sleep(for: .milliseconds(8))
        }
        XCTAssertEqual(graph.tunerReading?.midi, 45)

        globals.apply(.gate(.off))
        graph.apply(globals)
        graph.setTuner(open: false, muted: false)
        XCTAssertNil(graph.tunerReading)
        var restored: Float = 0
        for _ in 0..<12 { restored = max(restored, try peaks().max() ?? 0) }
        XCTAssertGreaterThan(restored, 0.0001)

        try graph.prepare(channel: 1)
        graph.setTuner(open: true, muted: false)
        for _ in 0..<27 {
            _ = try peaks()
            try await Task.sleep(for: .milliseconds(8))
        }
        XCTAssertEqual(graph.tunerReading?.midi, 40)

        graph.setTuner(open: false, muted: false)
        try graph.prepare(channel: 2)
        graph.setTuner(open: true, muted: false)
        for _ in 0..<32 {
            _ = try peaks()
            try await Task.sleep(for: .milliseconds(8))
        }
        XCTAssertNil(graph.tunerReading)
    }

    private func checkChannel(
        _ channel: Int,
        sampleRate: Double,
        expectedFrequency: Double,
        otherFrequency: Double
    ) async throws {
        let rendered = try await render(channel: channel, sampleRate: sampleRate, muted: false)
        let expected = amplitude(of: rendered.left, at: expectedFrequency, sampleRate: sampleRate)
        let leakage = amplitude(of: rendered.left, at: otherFrequency, sampleRate: sampleRate)

        XCTAssertGreaterThan(expected, 0.1)
        XCTAssertLessThan(leakage, 0.0001)
        XCTAssertEqual(rendered.left.count, rendered.right.count)
        XCTAssertLessThan(
            zip(rendered.left, rendered.right).map { abs($0 - $1) }.max() ?? 1,
            0.0001
        )
    }

    private func render(
        channel: Int,
        sampleRate: Double,
        muted: Bool
    ) async throws -> (left: [Float], right: [Float], peakDecibels: Float) {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2))
        let frames = AVAudioFrameCount(sampleRate / 10)
        let input = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        input.frameLength = frames
        let channels = try XCTUnwrap(input.floatChannelData)
        for index in 0..<Int(frames) {
            let time = Double(index) / sampleRate
            channels[0][index] = Float(0.4 * sin(2 * .pi * 440 * time))
            channels[1][index] = Float(0.4 * sin(2 * .pi * 880 * time))
        }

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
        let graph = try await USBInputGraph(
            inputFormat: format, outputSampleRate: sampleRate, allowDryOutput: !muted
        )
        defer { engine.stop() }

        graph.connect(in: engine, source: player)
        engine.prepare()
        try graph.prepare(channel: channel)
        try engine.start()
        schedule(input, on: player)
        player.play(at: AVAudioTime(sampleTime: 0, atRate: sampleRate))

        let output = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512))
        var left: [Float] = []
        var right: [Float] = []
        while left.count < frames {
            let sliceFrames = min(output.frameCapacity, frames - AVAudioFrameCount(left.count))
            let status = try engine.renderOffline(sliceFrames, to: output)
            guard status == .success, output.frameLength == sliceFrames else {
                throw AudioUnitFailure(operation: "Render test input", status: OSStatus(status.rawValue))
            }

            let samples = try XCTUnwrap(output.floatChannelData)
            left.append(contentsOf: UnsafeBufferPointer(start: samples[0], count: Int(sliceFrames)))
            right.append(contentsOf: UnsafeBufferPointer(start: samples[1], count: Int(sliceFrames)))
        }
        return (left, right, graph.inputPeakDecibels)
    }

    private func schedule(_ buffer: AVAudioPCMBuffer, on player: AVAudioPlayerNode) {
        player.scheduleBuffer(buffer, completionHandler: nil)
    }

    private func amplitude(of samples: [Float], at frequency: Double, sampleRate: Double) -> Double {
        let phase = 2 * Double.pi * frequency / sampleRate
        let projection = samples.enumerated().reduce(into: (real: 0.0, imaginary: 0.0)) { sum, sample in
            let angle = phase * Double(sample.offset)
            sum.real += cos(angle) * Double(sample.element)
            sum.imaginary += sin(angle) * Double(sample.element)
        }
        return 2 * hypot(projection.real, projection.imaginary) / Double(samples.count)
    }
}
