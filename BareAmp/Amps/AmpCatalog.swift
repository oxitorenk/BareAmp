import Foundation

enum AmpCatalogError: LocalizedError, Equatable {
    case invalidAmpID(String)
    case duplicateAmpID(String)
    case invalidBlockID(ampID: String, blockID: String)
    case duplicateBlockID(ampID: String, blockID: String)
    case invalidAssetPath(ampID: String, blockID: String)
    case missingAsset(ampID: String, path: String)
    case invalidInitialValue(ampID: String, address: ParameterAddress)
    case invalidControlAddress(ampID: String, address: ParameterAddress)

    var errorDescription: String? {
        switch self {
        case let .invalidAmpID(id): return "Amplifier identifier “\(id)” is invalid."
        case let .duplicateAmpID(id): return "Amplifier “\(id)” is listed twice."
        case let .invalidBlockID(ampID, blockID): return "Amplifier “\(ampID)” has an invalid block identifier “\(blockID)”."
        case let .duplicateBlockID(ampID, blockID): return "Amplifier “\(ampID)” lists block “\(blockID)” twice."
        case let .invalidAssetPath(ampID, path): return "Amplifier “\(ampID)” has an invalid asset path: \(path)."
        case let .missingAsset(ampID, path): return "Amplifier “\(ampID)” is missing \(path)."
        case let .invalidInitialValue(ampID, address): return "Amplifier “\(ampID)” has an invalid default for \(address.parameterID.rawValue)."
        case let .invalidControlAddress(ampID, address): return "Amplifier “\(ampID)” has an invalid control for \(address.parameterID.rawValue)."
        }
    }

}

struct AmpCatalog {
    enum Direction {
        case previous
        case next
    }

    let amps: [AmpDefinition]

    init(amps: [AmpDefinition]) throws {
        var ampIDs: Set<String> = []
        for amp in amps {
            guard Self.isStableID(amp.id) else { throw AmpCatalogError.invalidAmpID(amp.id) }
            guard ampIDs.insert(amp.id).inserted else { throw AmpCatalogError.duplicateAmpID(amp.id) }
            try Self.validate(amp)
        }
        self.amps = amps
    }

    static func production() throws -> AmpCatalog {
        try AmpCatalog(amps: [
            .twin, Lead5150.definition, SVTClassic.definition
        ])
    }

    func amp(id: String) -> AmpDefinition? {
        amps.first { $0.id == id }
    }

    func neighbor(of id: String, direction: Direction) -> AmpDefinition? {
        guard let index = amps.firstIndex(where: { $0.id == id }) else { return nil }
        switch direction {
        case .previous:
            return amps[index == amps.startIndex ? amps.count - 1 : index - 1]
        case .next:
            return amps[index + 1 == amps.endIndex ? amps.startIndex : index + 1]
        }
    }

    private static func validate(_ amp: AmpDefinition) throws {
        var blockIDs: Set<String> = []
        for block in amp.blocks {
            guard isStableID(block.id) else {
                throw AmpCatalogError.invalidBlockID(ampID: amp.id, blockID: block.id)
            }
            guard blockIDs.insert(block.id).inserted else {
                throw AmpCatalogError.duplicateBlockID(ampID: amp.id, blockID: block.id)
            }
            guard hasValidAssetPath(block) else {
                throw AmpCatalogError.invalidAssetPath(ampID: amp.id, blockID: block.id)
            }

            let parameters = block.kind.parameters
            for id in Set(parameters.keys).union(block.initialValues.keys) {
                guard let definition = parameters[id],
                      let value = block.initialValues[id],
                      definition.accepts(value) else {
                    let address = ParameterAddress(blockID: block.id, parameterID: id)
                    throw AmpCatalogError.invalidInitialValue(ampID: amp.id, address: address)
                }
            }
        }

        if case let .standard(groups) = amp.panel {
            for control in groups.flatMap(\.controls) where amp.parameter(at: control.address) == nil {
                throw AmpCatalogError.invalidControlAddress(ampID: amp.id, address: control.address)
            }
        }
    }

    private static func isStableID(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.allSatisfy { byte in
            (97...122).contains(byte) || (48...57).contains(byte) || byte == 45 || byte == 95
        }
    }

    private static func hasValidAssetPath(_ block: BlockDefinition) -> Bool {
        guard let requiredExtension = block.kind.requiredAssetExtension else {
            return block.assetPath == nil
        }
        guard let path = block.assetPath, (path as NSString).pathExtension == requiredExtension else {
            return false
        }
        return path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { part in
            !part.isEmpty && part != "." && part != ".." && !part.contains("\\") && !part.contains("\0")
        }
    }

    /// Validate resources at selection time. The catalog can describe a rig before its private assets are installed.
    func validateAssets(for ampID: String, in assetsDirectory: URL) throws {
        guard let amp = amp(id: ampID) else { throw AmpCatalogError.invalidAmpID(ampID) }

        let ampDirectory = assetsDirectory.appendingPathComponent(amp.id, isDirectory: true)
        for path in amp.blocks.compactMap(\.assetPath) {
            let file = ampDirectory.appendingPathComponent(path)
            guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
                throw AmpCatalogError.missingAsset(ampID: amp.id, path: path)
            }
        }
    }
}
