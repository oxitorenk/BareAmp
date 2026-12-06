import AVFoundation

enum AmpRuntimeError: LocalizedError {
    case missingTwinModel
    case missingModel(String, localPath: String? = nil)
    case invalidCabinet(String)
    case unsupportedRig

    var errorDescription: String? {
        switch self {
        case .missingTwinModel:
            return "’65 Twin Reverb model unavailable. Add LocalAssets/Twin/twin-clean.nam on your Mac and rebuild the app."
        case let .missingModel(name, localPath):
            if let localPath { return "\(name) model unavailable. Add \(localPath) on your Mac and rebuild the app." }
            return "\(name) model unavailable."
        case let .invalidCabinet(path): return "Cabinet impulse unavailable: \(path)."
        case .unsupportedRig: return "The rig needs one NAM block and an ordered set of effects."
        }
    }
}

@MainActor
struct AmpRuntime {
    let ampID: String
    private let path: NAMRenderPath
    private let drive: TS9RenderNode?
    private let cabinet: CabinetRenderNode?
    private let eq: ThreeBandEQ?
    private let spring: SpringRenderNode?
    private let volume: AmpVolumeNode?

    var inputNode: AVAudioNode { drive?.audioUnit ?? path.inputNode }
    var outputNode: AVAudioNode { volume?.audioUnit ?? postSpringNode }
    private var postSpringNode: AVAudioNode { spring?.audioUnit ?? postEQNode }
    private var postEQNode: AVAudioNode { eq?.audioUnit ?? postCabinetNode }
    private var postCabinetNode: AVAudioNode { cabinet?.audioUnit ?? path.outputNode }
    var outputFormat: AVAudioFormat { spring?.outputFormat ?? path.outputFormat }

    static func prepare(
        definition: AmpDefinition,
        values: [ParameterAddress: ParameterValue],
        inputFormat: AVAudioFormat,
        outputFormat: AVAudioFormat,
        quality: BANAMQuality = .full,
        resolveModel: (AmpDefinition, String) -> URL? = { AmpModelResource.url(for: $0, path: $1) },
        resolveCabinet: (AmpDefinition, String) -> URL? = { AmpModelResource.url(for: $0, path: $1) }
    ) async throws -> AmpRuntime {
        let blocks = definition.blocks
        let kinds = blocks.map(\.kind)
        let supportedOrder: [BlockKind] = [.ts9, .nam, .cabinetIR, .threeBandEQ, .spring, .ampVolume]
        guard kinds == supportedOrder.filter(kinds.contains),
              let file = blocks.first(where: { $0.kind == .nam })?.assetPath else {
            throw AmpRuntimeError.unsupportedRig
        }
        guard let model = resolveModel(definition, file) else {
            if definition.id == AmpDefinition.twinID {
                throw AmpRuntimeError.missingTwinModel
            }
            throw AmpRuntimeError.missingModel(definition.name, localPath: definition.localModelPath)
        }

        let cabinet: CabinetRenderNode?
        if let block = blocks.first(where: { $0.kind == .cabinetIR }) {
            guard let path = block.assetPath, let url = resolveCabinet(definition, path) else {
                throw AmpRuntimeError.invalidCabinet(block.assetPath ?? block.id)
            }
            do {
                cabinet = try await CabinetRenderNode(url: url, sampleRate: outputFormat.sampleRate)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw AmpRuntimeError.invalidCabinet(path)
            }
        } else {
            cabinet = nil
        }

        let nam = try await NAMRenderNode(modelURL: model, quality: quality)
        let path = try await nam.preparePath(inputFormat: inputFormat, outputFormat: outputFormat)
        let drive: TS9RenderNode?
        if let block = blocks.first(where: { $0.kind == .ts9 }) {
            drive = try await TS9RenderNode(block: block)
        } else {
            drive = nil
        }
        let eq = blocks.first(where: { $0.kind == .threeBandEQ }).map(ThreeBandEQ.init)
        let spring: SpringRenderNode?
        if let block = blocks.first(where: { $0.kind == .spring }) {
            spring = try await SpringRenderNode(block: block, sampleRate: outputFormat.sampleRate)
        } else {
            spring = nil
        }
        let volume: AmpVolumeNode?
        if let block = blocks.first(where: { $0.kind == .ampVolume }) {
            volume = try await AmpVolumeNode(block: block)
        } else {
            volume = nil
        }
        try Task.checkCancellation()
        let runtime = AmpRuntime(ampID: definition.id, path: path, drive: drive, cabinet: cabinet, eq: eq, spring: spring, volume: volume)
        runtime.apply(values)
        return runtime
    }

    func attach(to engine: AVAudioEngine) {
        path.attach(to: engine)
        if let drive {
            engine.attach(drive.audioUnit)
            engine.connect(drive.audioUnit, to: path.inputNode, format: path.inputFormat)
        }
        if let cabinet {
            engine.attach(cabinet.audioUnit)
            engine.connect(path.outputNode, to: cabinet.audioUnit, format: path.outputFormat)
        }
        if let eq {
            engine.attach(eq.audioUnit)
            engine.connect(postCabinetNode, to: eq.audioUnit, format: path.outputFormat)
        }
        if let spring {
            engine.attach(spring.audioUnit)
            engine.connect(postEQNode, to: spring.audioUnit, format: path.outputFormat)
        }
        if let volume {
            engine.attach(volume.audioUnit)
            engine.connect(postSpringNode, to: volume.audioUnit, format: outputFormat)
        }
    }

    func detach(from engine: AVAudioEngine) {
        if let volume { engine.detach(volume.audioUnit) }
        if let spring { engine.detach(spring.audioUnit) }
        if let eq { engine.detach(eq.audioUnit) }
        if let cabinet { engine.detach(cabinet.audioUnit) }
        if let drive { engine.detach(drive.audioUnit) }
        path.detach(from: engine)
    }

    func setParameter(_ address: ParameterAddress, to value: ParameterValue) {
        drive?.setParameter(address, to: value)
        eq?.setParameter(address, to: value)
        if let spring, address == spring.mixAddress {
            spring.setMix(value)
            return
        }
        if let volume, address == volume.address {
            volume.setVolume(value)
        }
    }

    func apply(_ values: [ParameterAddress: ParameterValue]) {
        drive?.apply(values)
        eq?.apply(values)
        if let spring, let mix = values[spring.mixAddress] {
            spring.setMix(mix)
        }
        if let volume, let value = values[volume.address] {
            volume.setVolume(value)
        }
    }
}
