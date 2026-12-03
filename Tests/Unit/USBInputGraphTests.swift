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
