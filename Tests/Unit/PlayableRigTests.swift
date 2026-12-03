import AVFoundation
import XCTest
@testable import BareAmp

@MainActor
final class PlayableRigTests: XCTestCase {
    func testRoutesTheSelectedInputThroughNAMAndAddressedVolume() async throws {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(
            forResource: "test-only-linear-identity", withExtension: "nam"
        ))
        let definition = AmpDefinition(
            id: "test", name: "Test",
            blocks: [
                BlockDefinition(id: "nam", kind: .nam, assetPath: "identity.nam"),
                BlockDefinition(id: "volume", kind: .ampVolume, initialValues: [.volume: .number(5)])
            ],
            panel: .standard([])
        )
        let address = ParameterAddress(blockID: "volume", parameterID: .volume)
        let rendered = try await render(
            definition: definition, values: [address: .number(2.5)], at: 48_000, channel: 2, model: fixture
        )
        let difference = zip(rendered.left, rendered.selectedInput).map { abs($0 - $1 * 0.25) }.max()
        XCTAssertLessThan(try XCTUnwrap(difference), 0.0001)
        XCTAssertGreaterThan(rendered.left.map(abs).max() ?? 0, 0.03)
    }

    func testTwinDriveAndLevelReachTheNAMInput() async throws {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(
            forResource: "test-only-linear-identity", withExtension: "nam"
        ))
        let enabled = ParameterAddress(blockID: "ts9", parameterID: .enabled)
        let drive = ParameterAddress(blockID: "ts9", parameterID: .drive)
        let level = ParameterAddress(blockID: "ts9", parameterID: .level)
        let mix = ParameterAddress(blockID: "spring", parameterID: .mix)
        let bypass = try await render(
            definition: .twin, values: [mix: .number(0)], at: 48_000, channel: 1, model: fixture
        )
        let difference = zip(bypass.left, bypass.selectedInput).map { abs($0 - $1) }.max()
        XCTAssertLessThan(try XCTUnwrap(difference), 0.0001)

        let driven = try await render(
            definition: .twin, values: [enabled: .toggle(true), drive: .number(10), mix: .number(0)],
            at: 48_000, channel: 1, model: fixture
        )
        let pedalEffect = zip(driven.left, bypass.left).map { abs($0 - $1) }.max()
        XCTAssertGreaterThan(try XCTUnwrap(pedalEffect), 0.01)

        let muted = try await render(
            definition: .twin, values: [enabled: .toggle(true), drive: .number(10), level: .number(0), mix: .number(0)],
            at: 48_000, channel: 1, model: fixture
        )
        XCTAssertTrue(muted.left.allSatisfy { abs($0) < 0.0001 })
    }

    func testSpringTailSurvivesInputGateAndDriveBypassBeforeVolume() async throws {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(
            forResource: "test-only-linear-identity", withExtension: "nam"
        ))
        let enabled = ParameterAddress(blockID: "ts9", parameterID: .enabled)
        let mix = ParameterAddress(blockID: "spring", parameterID: .mix)
        let volume = ParameterAddress(blockID: "volume", parameterID: .volume)

        func impulse(mix wetness: Double, volume level: Double) async throws -> [Float] {
            try await render(
                definition: .twin,
                values: [enabled: .toggle(true), mix: .number(wetness), volume: .number(level)],
                at: 48_000, channel: 1, model: fixture, frames: 16_384, impulse: true
            ) { runtime, graph in
                runtime.setParameter(enabled, to: .toggle(false))
                var globals = GlobalSettings()
                globals.apply(.gate(.thresholdDB(-20)))
                graph.apply(globals)
            }.left
        }

        let wet = try await impulse(mix: 5, volume: 5)
        let quiet = try await impulse(mix: 5, volume: 2.5)
        let dry = try await impulse(mix: 0, volume: 5)
        let tail = 5_120...
        XCTAssertGreaterThan(wet[tail].map(abs).max() ?? 0, 0.001)
        XCTAssertLessThan(dry[tail].map(abs).max() ?? 1, 0.000001)
        let gainError = zip(wet[tail], quiet[tail]).map { abs($0 * 0.25 - $1) }.max()
        XCTAssertLessThan(try XCTUnwrap(gainError), 0.000001)
    }

    func testPrivateTwinChangesTheSignalAndFeedsBothOutputs() async throws {
        let twin = AmpDefinition.twin
        let model = AmpModelResource.url(for: twin, path: "twin-clean.nam")
        guard let model else { throw XCTSkip("Run with the private Debug capture to exercise Twin.") }

        // MiniFuse can negotiate 44.1 kHz. The capture itself is 48 kHz.
        let rendered = try await render(definition: twin, values: [:], at: 44_100, channel: 1, model: model)
        XCTAssertGreaterThan(rendered.left.map(abs).max() ?? 0, 0.01)
        let difference = zip(rendered.left, rendered.selectedInput).map { abs($0 - $1) }.max()
        XCTAssertGreaterThan(try XCTUnwrap(difference), 0.01)
    }

    private func render(
        definition: AmpDefinition, values: [ParameterAddress: ParameterValue],
        at rate: Double, channel: Int, model: URL,
        frames: AVAudioFrameCount = 4_096, impulse: Bool = false,
        afterFirstSlice: ((AmpRuntime, USBInputGraph) -> Void)? = nil
    ) async throws -> (left: [Float], selectedInput: [Float]) {
        let stereo = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2))
        let mono = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let runtime = try await AmpRuntime.prepare(
            definition: definition, values: values, inputFormat: mono, outputFormat: mono,
            resolveModel: { _, _ in model }
        )
        let input = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: frames))
        let source = try XCTUnwrap(input.floatChannelData)
        input.frameLength = frames
        for frame in 0..<Int(frames) {
            if impulse {
                source[0][frame] = frame == 0 ? 0.75 : 0
                source[1][frame] = 0
            } else {
                source[0][frame] = Float(0.25 * sin(2 * .pi * 220 * Double(frame) / rate))
                source[1][frame] = Float(0.2 * sin(2 * .pi * 440 * Double(frame) / rate))
            }
        }

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        try engine.enableManualRenderingMode(.offline, format: stereo, maximumFrameCount: 512)
        let graph = try await USBInputGraph(inputFormat: stereo, outputSampleRate: rate, runtime: runtime)
        graph.connect(in: engine, source: player)
        engine.prepare()
        try graph.prepare(channel: channel)
        try engine.start()
        defer { engine.stop() }

        schedule(input, on: player)
        player.play(at: AVAudioTime(sampleTime: 0, atRate: rate))
        let output = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: 512))
        var left: [Float] = []
        while left.count < frames {
            let count = min(512, frames - AVAudioFrameCount(left.count))
            guard try engine.renderOffline(count, to: output) == .success, output.frameLength == count else {
                throw AudioUnitFailure(operation: "Render the clean rig", status: -1)
            }

            let samples = try XCTUnwrap(output.floatChannelData)
            for index in 0..<Int(count) {
                XCTAssertTrue(samples[0][index].isFinite)
                XCTAssertEqual(samples[0][index], samples[1][index], accuracy: 0.0001)
                left.append(samples[0][index])
            }
            if left.count == 512 { afterFirstSlice?(runtime, graph) }
        }
        return (left, Array(UnsafeBufferPointer(start: source[channel - 1], count: Int(frames))))
    }

    private func schedule(_ buffer: AVAudioPCMBuffer, on player: AVAudioPlayerNode) {
        player.scheduleBuffer(buffer, completionHandler: nil)
    }
}
