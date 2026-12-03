import AVFoundation
import XCTest
@testable import BareAmp

@MainActor
final class NAMRenderNodeTests: XCTestCase {
    func testIdentityAtTheNativeRateAcrossShortAndIrregularSlices() async throws {
        let node = try await NAMRenderNode(modelURL: fixture())
        XCTAssertEqual(node.nativeFormat.sampleRate, 48_000)

        let rendered = try await render(node, at: 48_000)
        let difference = zip(rendered.input, rendered.output).map { abs($0 - $1) }.max()
        XCTAssertLessThanOrEqual(try XCTUnwrap(difference), 0.0001)
        XCTAssertGreaterThan(rendered.output.map(abs).max() ?? 0, 0.25)
    }

    func testConversionFrom44100HzPreservesTheTone() async throws {
        let node = try await NAMRenderNode(modelURL: fixture())
        let rendered = try await render(node, at: 44_100)

        let baseline = try await render(nil, at: 44_100)
        let window = 1_000..<5_410
        let samples = Array(rendered.output[window])
        let reference = amplitude(of: Array(baseline.output[window]), at: 440, sampleRate: 44_100)
        let converted = amplitude(of: samples, at: 440, sampleRate: 44_100)
        let incorrect = amplitude(of: samples, at: 440 * 44_100 / 48_000, sampleRate: 44_100)
        XCTAssertGreaterThan(reference, 0.2)
        XCTAssertEqual(converted, reference, accuracy: 0.01)
        XCTAssertLessThan(incorrect, reference / 8)
    }

    func testMissingAndMalformedModelsReportExplicitErrors() async throws {
        let temporaryDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporaryDirectory) }

        let path = temporaryDirectory.appendingPathComponent("test.nam")
        do {
            _ = try await NAMRenderNode(modelURL: path)
            XCTFail("Expected a missing-file error")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("missing"))
        }

        try Data("{ invalid NAM".utf8).write(to: path)
        do {
            _ = try await NAMRenderNode(modelURL: path)
            XCTFail("Expected a model-format error")
        } catch {
            XCTAssertEqual((error as NSError).domain, "org.bareamp.nam")
            XCTAssertFalse(error.localizedDescription.isEmpty)
        }
    }

    private func fixture() throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).url(forResource: "test-only-linear-identity", withExtension: "nam"))
    }

    private func render(
        _ node: NAMRenderNode?, at sampleRate: Double
    ) async throws -> (input: [Float], output: [Float]) {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1))
        let frames: AVAudioFrameCount = 6_527
        let input = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        input.frameLength = frames
        let samples = try XCTUnwrap(input.floatChannelData)[0]
        for index in 0..<Int(frames) {
            samples[index] = Float(0.4 * sin(2 * Double.pi * Double(index) * 440 / sampleRate))
        }

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
        if let node {
            let path = try await node.preparePath(inputFormat: format, outputFormat: format)
            path.attach(to: engine)
            engine.connect(player, to: path.inputNode, format: format)
            engine.connect(path.outputNode, to: engine.mainMixerNode, format: format)
        } else {
            engine.connect(player, to: engine.mainMixerNode, format: format)
        }
        engine.prepare()
        try engine.start()
        defer { engine.stop() }

        schedule(input, on: player)
        player.play(at: AVAudioTime(sampleTime: 0, atRate: sampleRate))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512))
        let sliceSizes: [AVAudioFrameCount] = [128, 257, 32, 512, 17]
        var rendered: [Float] = []
        var slice = 0
        while rendered.count < frames {
            let count = min(sliceSizes[slice % sliceSizes.count], frames - AVAudioFrameCount(rendered.count))
            guard try engine.renderOffline(count, to: buffer) == .success,
                  buffer.frameLength == count else {
                throw AudioUnitFailure(operation: "Render NAM test input", status: -1)
            }
            let pointer = try XCTUnwrap(buffer.floatChannelData)[0]
            rendered.append(contentsOf: UnsafeBufferPointer(start: pointer, count: Int(count)))
            slice += 1
        }

        XCTAssertTrue(rendered.allSatisfy(\.isFinite))
        return (Array(UnsafeBufferPointer(start: samples, count: Int(frames))), rendered)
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
