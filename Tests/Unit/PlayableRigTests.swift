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

    func testProductionEQChangesEachBandIndependently() async throws {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(
            forResource: "test-only-linear-identity", withExtension: "nam"
        ))
        let twin = try XCTUnwrap(AmpCatalog.production().amp(id: AmpDefinition.twinID))
        let mix = ParameterAddress(blockID: "spring", parameterID: .mix)
        let tones: [(ParameterID, Double)] = [(.bass, 60), (.mid, 800), (.treble, 7_000)]
        let rate = 48_000.0
        let dryInput = (0..<9_600).map { frame in
            Float(tones.reduce(0.0) { sum, tone in
                sum + 0.035 * sin(2 * .pi * tone.1 * Double(frame) / rate)
            })
        }
        let neutral = try await render(
            definition: twin, values: [mix: .number(0)], at: rate, channel: 1, model: fixture,
            frames: 9_600, instrument: dryInput
        ).left
        let baseline = tones.map { magnitude(neutral.suffix(4_800), frequency: $0.1, rate: rate) }

        for (bandIndex, tone) in tones.enumerated() {
            let address = ParameterAddress(blockID: "eq", parameterID: tone.0)
            for gain in [-6.0, 6.0] {
                let result = try await render(
                    definition: twin, values: [mix: .number(0)], at: rate, channel: 1, model: fixture,
                    frames: 9_600, instrument: dryInput
                ) { runtime, _ in
                    runtime.setParameter(address, to: .number(gain))
                }.left
                let gains = tones.enumerated().map { index, frequency in
                    20 * log10(magnitude(result.suffix(4_800), frequency: frequency.1, rate: rate) / baseline[index])
                }
                XCTAssertEqual(gains[bandIndex], gain, accuracy: 1.1, "\(tone.0)")
                for index in gains.indices where index != bandIndex {
                    XCTAssertLessThan(abs(gains[index]), 1, "\(tone.0) at \(tones[index].1) Hz")
                }
            }
        }
    }

    func testPrivateNeutralTwinMatchesNAMAndOutputIsIndependentOfDistortion() async throws {
        let twin = try XCTUnwrap(AmpCatalog.production().amp(id: AmpDefinition.twinID))
        guard let model = AmpModelResource.url(for: twin, path: "twin-clean.nam") else {
            throw XCTSkip("Run with the private Debug capture to exercise Twin.")
        }
        let namBlock = try XCTUnwrap(twin.blocks.first { $0.kind == .nam })
        let namOnly = AmpDefinition(id: "nam-reference", name: "NAM reference", blocks: [namBlock], panel: .standard([]))
        let mix = ParameterAddress(blockID: "spring", parameterID: .mix)
        let enabled = ParameterAddress(blockID: "ts9", parameterID: .enabled)
        let drive = ParameterAddress(blockID: "ts9", parameterID: .drive)
        let level = ParameterAddress(blockID: "ts9", parameterID: .level)
        let rate = 48_000.0
        let direct = try await render(definition: namOnly, values: [:], at: rate, channel: 1, model: model).left
        let neutral = try await render(
            definition: twin, values: [mix: .number(0)], at: rate, channel: 1, model: model
        ).left
        let neutralError = try XCTUnwrap(zip(direct, neutral).map { abs($0 - $1) }.max())
        XCTAssertLessThan(neutralError, 1e-6)

        func driven(level value: Double, globals: GlobalSettings = GlobalSettings()) async throws -> [Float] {
            try await render(
                definition: twin, values: [mix: .number(0), enabled: .toggle(true), drive: .number(10), level: .number(value)],
                at: rate, channel: 1, model: model, globals: globals
            ).left
        }

        var outputCut = GlobalSettings()
        outputCut.apply(.outputGainDB(-6))
        let loudPedal = try await driven(level: 8)
        let quietOutput = try await driven(level: 8, globals: outputCut)
        let outputGain = Float(pow(10, -6.0 / 20))
        let outputError = try XCTUnwrap(zip(loudPedal, quietOutput).map { abs($0 * outputGain - $1) }.max())
        XCTAssertLessThan(outputError, 1e-6)

        let quietPedal = try await driven(level: 2.5)
        let loudRMS = rms(loudPedal)
        let quietRMS = rms(quietPedal)
        XCTAssertGreaterThan(loudRMS, 0.001)
        XCTAssertGreaterThan(quietRMS, 0.001)
        let shapeError = zip(loudPedal, quietPedal).map { $0 / loudRMS - $1 / quietRMS }
        let rmsShapeDifference = rms(shapeError)
        XCTAssertGreaterThan(rmsShapeDifference, 0.01)
        print("Twin neutral max error: \(neutralError), Output scaling max error: \(outputError), Level RMS-matched difference: \(rmsShapeDifference)")
    }

    func testPrivateSVTNeutralMatchesNAMAndControlsProcessItsStereoOutput() async throws {
        let svt = SVTClassic.definition
        guard let model = AmpModelResource.url(for: svt, path: "svt-sm75.nam") else {
            throw XCTSkip("Run with the private Debug capture to exercise SVT.")
        }
        let nam = try XCTUnwrap(svt.blocks.first)
        let direct = AmpDefinition(id: "nam-reference", name: "NAM reference", blocks: [nam], panel: .standard([]))
        let rate = 48_000.0
        let reference = try await render(definition: direct, values: [:], at: rate, channel: 1, model: model).left
        let neutral = try await render(definition: svt, values: [:], at: rate, channel: 1, model: model)
        XCTAssertGreaterThan(reference.map(abs).max() ?? 0, 0.001)
        for samples in [neutral.left, neutral.right] {
            XCTAssertEqual(samples.count, reference.count)
            XCTAssertLessThanOrEqual(zip(samples, reference).map { abs($0 - $1) }.max() ?? 1, 1e-6)
        }

        let volume = ParameterAddress(blockID: "volume", parameterID: .volume)
        let muted = try await render(definition: svt, values: [volume: .number(0)], at: rate, channel: 1, model: model)
        XCTAssertTrue(muted.left.allSatisfy { $0 == 0 })
        XCTAssertTrue(muted.right.allSatisfy { $0 == 0 })

        for (band, frequency) in [(ParameterID.bass, 60.0), (.mid, 800), (.treble, 7000)] {
            let address = ParameterAddress(blockID: "eq", parameterID: band)
            let input = (0..<8192).map { Float(0.3 * sin(2 * .pi * frequency * Double($0) / rate)) }
            var levels: [Double] = []
            for gain: Double in [-6, 0, 6] {
                let rendered = try await render(definition: svt, values: [address: .number(gain)], at: rate,
                                                channel: 1, model: model, frames: 8192, instrument: input)
                levels.append(magnitude(rendered.left.suffix(4096), frequency: frequency, rate: rate))
            }
            XCTAssertGreaterThan(levels[1], 0.000_01, "\(band)")
            XCTAssertLessThan(levels[0], levels[1] * 0.8, "\(band)")
            XCTAssertGreaterThan(levels[2], levels[1] * 1.25, "\(band)")
        }
    }

    func testPrivate5150NeutralMatchesDirectNAMInBothChannels() async throws {
        let lead = Lead5150.definition
        guard let model = AmpModelResource.url(for: lead, path: "5150-mxr-mesa-sm58.nam") else {
            throw XCTSkip("Run with the private Debug capture to exercise 5150 Lead.")
        }
        let nam = try XCTUnwrap(lead.blocks.first)
        let direct = AmpDefinition(id: "nam-reference", name: "NAM reference", blocks: [nam], panel: .standard([]))
        let reference = try await render(definition: direct, values: [:], at: 48_000, channel: 1, model: model).left
        let actual = try await render(definition: lead, values: [:], at: 48_000, channel: 1, model: model)
        XCTAssertGreaterThan(reference.map(abs).max() ?? 0, 0.01)
        for channel in [actual.left, actual.right] {
            XCTAssertEqual(channel.count, reference.count)
            XCTAssertLessThanOrEqual(zip(channel, reference).map { abs($0 - $1) }.max() ?? 1, 1e-6)
        }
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

    func testCabinetUnitImpulsePreservesNAMAndResampledTailCrossesTheSlice() async throws {
        let bundle = Bundle(for: Self.self)
        let model = try XCTUnwrap(bundle.url(forResource: "test-only-linear-identity", withExtension: "nam"))
        let unit = try await render(
            definition: cabinetAmp("ir/unit.wav"), values: [:], at: 48_000, channel: 1, model: model
        )
        let unitError = try XCTUnwrap(zip(unit.left, unit.selectedInput).map { abs($0 - $1) }.max())
        XCTAssertLessThan(unitError, 1e-6)

        let delayed = try await render(
            definition: cabinetAmp("ir/two-tap.wav"), values: [:], at: 48_000, channel: 1,
            model: model, frames: 1_536, impulse: true
        ).left
        XCTAssertEqual(delayed[0], 0.75, accuracy: 1e-6)
        XCTAssertEqual(delayed[700], 0.375, accuracy: 1e-6)
        XCTAssertTrue(delayed[8..<690].allSatisfy { abs($0) < 1e-6 })
    }

    func testMissingTwinModelExplainsLocalSetupAndRejectsRuntimePreparation() async throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        do {
            _ = try await AmpRuntime.prepare(
                definition: .twin, values: [:], inputFormat: format, outputFormat: format,
                resolveModel: { _, _ in nil }
            )
            XCTFail("Preparing Twin without its capture should fail")
        } catch AmpRuntimeError.missingTwinModel {
            let message = AmpRuntimeError.missingTwinModel.localizedDescription
            XCTAssertTrue(message.contains("LocalAssets/Twin/twin-clean.nam"))
            XCTAssertTrue(message.contains("rebuild"))
        }
    }

    func testMissingCabinetFailsRuntimePreparation() async throws {
        let model = try XCTUnwrap(Bundle(for: Self.self).url(
            forResource: "test-only-linear-identity", withExtension: "nam"
        ))
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        do {
            _ = try await AmpRuntime.prepare(
                definition: cabinetAmp("ir/missing.wav"), values: [:], inputFormat: format,
                outputFormat: format, resolveModel: { _, _ in model },
                resolveCabinet: { AmpModelResource.url(for: $0, path: $1, in: Bundle(for: Self.self)) }
            )
            XCTFail("Missing cabinet should fail while preparing the rig")
        } catch AmpRuntimeError.invalidCabinet(let path) {
            XCTAssertEqual(path, "ir/missing.wav")
        }
    }

    private func cabinetAmp(_ path: String) -> AmpDefinition {
        AmpDefinition(id: "cabinet-test", name: "Head-only fixture", blocks: [
            BlockDefinition(id: "nam", kind: .nam, assetPath: "test.nam"),
            BlockDefinition(id: "cabinet", kind: .cabinetIR, assetPath: path)
        ], panel: .standard([]))
    }

    #if DEBUG
    func testBritishCrunchPackagedAssetsAndAudibleControls() async throws {
        let amp = BritishCrunch.definition
        let model = try XCTUnwrap(AmpModelResource.url(for: amp, path: "synthetic-head.nam"))
        let cabinet = try XCTUnwrap(AmpModelResource.url(for: amp, path: "cabinet/synthetic.wav"))
        XCTAssertTrue(cabinet.path.contains("/PreviewAmpAssets/british-crunch/"))
        let rate = 48_000.0
        let input = (0..<4_096).map { frame in
            let time = Double(frame) / rate
            return Float(0.07 * sin(2 * .pi * 220 * time)
                         + 0.03 * sin(2 * .pi * 800 * time)
                         + 0.025 * sin(2 * .pi * 6_000 * time))
        }
        func output(_ values: [ParameterAddress: ParameterValue]) async throws -> [Float] {
            try await render(
                definition: amp, values: values, at: rate, channel: 1, model: model,
                instrument: input, cabinetBundle: .main
            ).left
        }
        let reference = try await output([:])
        let changes: [(ParameterAddress, Double)] = [
            (ParameterAddress(blockID: "drive", parameterID: .drive), 9),
            (ParameterAddress(blockID: "eq", parameterID: .mid), 6),
            (ParameterAddress(blockID: "eq", parameterID: .treble), 6),
            (ParameterAddress(blockID: "volume", parameterID: .volume), 2.5)
        ]
        for (address, value) in changes {
            XCTAssertEqual(amp.parameter(at: address)?.control, .knob)
            let changed = try await output([address: .number(value)])
            let difference = try XCTUnwrap(zip(changed, reference).map { abs($0 - $1) }.max())
            XCTAssertGreaterThan(difference, 0.001, "\(address)")
        }
    }
    #endif

    private func render(
        definition: AmpDefinition, values: [ParameterAddress: ParameterValue],
        at rate: Double, channel: Int, model: URL,
        frames: AVAudioFrameCount = 4_096, impulse: Bool = false, instrument: [Float]? = nil,
        globals: GlobalSettings = GlobalSettings(), cabinetBundle: Bundle? = nil,
        afterFirstSlice: ((AmpRuntime, USBInputGraph) -> Void)? = nil
    ) async throws -> (left: [Float], right: [Float], selectedInput: [Float]) {
        let stereo = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2))
        let mono = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let runtime = try await AmpRuntime.prepare(
            definition: definition, values: values, inputFormat: mono, outputFormat: mono,
            resolveModel: { _, _ in model },
            resolveCabinet: { AmpModelResource.url(for: $0, path: $1, in: cabinetBundle ?? Bundle(for: Self.self)) }
        )
        let input = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: frames))
        let source = try XCTUnwrap(input.floatChannelData)
        input.frameLength = frames
        for frame in 0..<Int(frames) {
            if let instrument {
                source[0][frame] = instrument[frame]
                source[1][frame] = 0
            } else if impulse {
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
        graph.apply(globals)
        graph.connect(in: engine, source: player)
        engine.prepare()
        try graph.prepare(channel: channel)
        try engine.start()
        defer { engine.stop() }

        schedule(input, on: player)
        player.play(at: AVAudioTime(sampleTime: 0, atRate: rate))
        let output = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: 512))
        var left: [Float] = []
        var right: [Float] = []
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
                right.append(samples[1][index])
            }
            if left.count == 512 { afterFirstSlice?(runtime, graph) }
        }
        return (left, right, Array(UnsafeBufferPointer(start: source[channel - 1], count: Int(frames))))
    }

    private func magnitude(_ signal: ArraySlice<Float>, frequency: Double, rate: Double) -> Double {
        var real = 0.0
        var imaginary = 0.0
        for (index, sample) in signal.enumerated() {
            let phase = 2 * Double.pi * frequency * Double(index) / rate
            real += Double(sample) * cos(phase)
            imaginary += Double(sample) * sin(phase)
        }
        return 2 * hypot(real, imaginary) / Double(signal.count)
    }

    private func rms(_ signal: [Float]) -> Float {
        sqrt(signal.reduce(Float.zero) { $0 + $1 * $1 } / Float(signal.count))
    }

    private func schedule(_ buffer: AVAudioPCMBuffer, on player: AVAudioPlayerNode) {
        player.scheduleBuffer(buffer, completionHandler: nil)
    }
}
