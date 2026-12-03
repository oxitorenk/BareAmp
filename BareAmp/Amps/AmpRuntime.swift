import AVFoundation

enum AmpRuntimeError: LocalizedError {
    case missingModel(String)
    case unsupportedRig

    var errorDescription: String? {
        switch self {
        case let .missingModel(name): return "\(name) model unavailable."
        case .unsupportedRig: return "The clean rig requires one NAM model with its cabinet included."
        }
    }
}

@MainActor
struct AmpRuntime {
    let ampID: String
    private let nam: NAMRenderNode
    private let path: NAMRenderPath
    private let volumeAddress: ParameterAddress?
    private let drive: TS9RenderNode?
    private let spring: SpringRenderPath?

    var inputNode: AVAudioNode { drive?.audioUnit ?? path.inputNode }
    var outputNode: AVAudioNode { spring?.outputNode ?? path.outputNode }
    var outputFormat: AVAudioFormat { spring?.outputFormat ?? path.outputFormat }

    static func prepare(
        definition: AmpDefinition,
        values: [ParameterAddress: ParameterValue],
        inputFormat: AVAudioFormat,
        outputFormat: AVAudioFormat,
        quality: BANAMQuality = .full,
        resolveModel: (AmpDefinition, String) -> URL? = { AmpModelResource.url(for: $0, path: $1) }
    ) async throws -> AmpRuntime {
        let models = definition.blocks.filter { $0.kind == .nam }
        let drives = definition.blocks.filter { $0.kind == .ts9 }
        let springs = definition.blocks.filter { $0.kind == .spring }
        guard models.count == 1, let file = models[0].assetPath, drives.count <= 1,
              definition.blocks.drop(while: { $0.kind != .nam }).allSatisfy({ $0.kind != .ts9 }),
              springs.count <= 1,
              definition.blocks.prefix(while: { $0.kind != .nam }).allSatisfy({ $0.kind != .spring }),
              definition.blocks.drop(while: { $0.kind != .ampVolume }).allSatisfy({ $0.kind != .spring }),
              !definition.blocks.contains(where: { $0.kind == .cabinetIR }) else {
            throw AmpRuntimeError.unsupportedRig
        }
        guard let model = resolveModel(definition, file) else {
            throw AmpRuntimeError.missingModel(definition.name)
        }

        let nam = try await NAMRenderNode(modelURL: model, quality: quality)
        let path = try await nam.preparePath(inputFormat: inputFormat, outputFormat: outputFormat)
        let volume = definition.blocks.first { $0.kind == .ampVolume }
        let address = volume.map { ParameterAddress(blockID: $0.id, parameterID: .volume) }
        let drive: TS9RenderNode?
        if let block = drives.first {
            drive = try await TS9RenderNode(block: block)
        } else {
            drive = nil
        }
        let spring: SpringRenderPath?
        if let block = springs.first {
            let springPath = try await SpringRenderPath(block: block, sampleRate: outputFormat.sampleRate)
            if let mix = block.initialValues[.mix] { springPath.setMix(mix) }
            spring = springPath
        } else {
            spring = nil
        }
        try Task.checkCancellation()
        let runtime = AmpRuntime(
            ampID: definition.id, nam: nam, path: path, volumeAddress: address, drive: drive, spring: spring
        )
        runtime.apply(values)
        if let address, values[address] == nil, let fallback = volume?.initialValues[.volume] {
            runtime.setParameter(address, to: fallback)
        }
        return runtime
    }

    func attach(to engine: AVAudioEngine) {
        path.attach(to: engine)
        if let drive {
            engine.attach(drive.audioUnit)
            engine.connect(drive.audioUnit, to: path.inputNode, format: path.inputFormat)
        }
        spring?.attach(to: engine, source: path.outputNode, format: path.outputFormat)
    }

    func detach(from engine: AVAudioEngine) {
        spring?.detach(from: engine)
        if let drive { engine.detach(drive.audioUnit) }
        path.detach(from: engine)
    }

    func setParameter(_ address: ParameterAddress, to value: ParameterValue) {
        drive?.setParameter(address, to: value)
        if let spring, address == spring.mixAddress {
            spring.setMix(value)
            return
        }
        guard address == volumeAddress, case let .number(level) = value,
              let gain = BlockKind.levelGain(for: level) else { return }

        if let spring {
            spring.setVolume(Float(gain))
        } else {
            nam.setOutputGain(Float(gain))
        }
    }

    func apply(_ values: [ParameterAddress: ParameterValue]) {
        drive?.apply(values)
        if let spring, let mix = values[spring.mixAddress] {
            spring.setMix(mix)
        }
        if let address = volumeAddress, let value = values[address] {
            setParameter(address, to: value)
        }
    }
}
