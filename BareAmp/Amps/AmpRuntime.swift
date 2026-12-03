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

    var inputNode: AVAudioNode { path.inputNode }
    var outputNode: AVAudioNode { path.outputNode }

    static func prepare(
        definition: AmpDefinition,
        values: [ParameterAddress: ParameterValue],
        inputFormat: AVAudioFormat,
        outputFormat: AVAudioFormat,
        quality: BANAMQuality = .full,
        resolveModel: (AmpDefinition, String) -> URL? = { AmpModelResource.url(for: $0, path: $1) }
    ) async throws -> AmpRuntime {
        let models = definition.blocks.filter { $0.kind == .nam }
        guard models.count == 1, let file = models[0].assetPath,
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
        let runtime = AmpRuntime(ampID: definition.id, nam: nam, path: path, volumeAddress: address)
        if let address, let value = values[address] ?? volume?.initialValues[.volume] {
            runtime.setParameter(address, to: value)
        }
        return runtime
    }

    func attach(to engine: AVAudioEngine) { path.attach(to: engine) }
    func detach(from engine: AVAudioEngine) { path.detach(from: engine) }

    func setParameter(_ address: ParameterAddress, to value: ParameterValue) {
        guard address == volumeAddress, case let .number(level) = value,
              let gain = BlockKind.levelGain(for: level) else { return }

        nam.setOutputGain(Float(gain))
    }

    func apply(_ values: [ParameterAddress: ParameterValue]) {
        if let address = volumeAddress, let value = values[address] {
            setParameter(address, to: value)
        }
    }
}
