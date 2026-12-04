import Foundation

struct USBInputSelection: Equatable, Codable {
    let portID: String?
    let channel: Int

    static let firstAvailable = USBInputSelection(portID: nil, channel: 1)

    init(portID: String?, channel: Int) {
        self.portID = portID
        self.channel = channel
    }

    func channel(on port: String, instrumentChannels: Int) -> Int {
        guard portID == nil || portID == port, channel > 0, channel <= instrumentChannels else { return 1 }
        return channel
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let id = try? values.decode(String.self, forKey: .portID)
        portID = id.flatMap { $0.isEmpty ? nil : $0 }
        channel = max(1, (try? values.decode(Int.self, forKey: .channel)) ?? 1)
    }
}

enum GateSetting: Equatable, Codable {
    case off
    case thresholdDB(Double)

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if (try? value.decode(String.self)) == "off" {
            self = .off
        } else {
            self = .thresholdDB(try value.decode(Double.self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .off: try value.encode("off")
        case let .thresholdDB(threshold): try value.encode(threshold)
        }
    }
}

enum GlobalCommand: Equatable {
    case inputGainDB(Double)
    case gate(GateSetting)
    case outputGainDB(Double)
}

struct GlobalSettings: Equatable, Codable {
    static let trim = ParameterDefinition.number(unit: .decibels, range: -24...24, step: 1)
    static let activeGate = ParameterDefinition.number(unit: .decibels, range: -80 ... -20, step: 1)

    private(set) var inputGainDB: Double = 0
    private(set) var gate: GateSetting = .off
    private(set) var outputGainDB: Double = 0

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let input = try? values.decode(Double.self, forKey: .inputGainDB) {
            apply(.inputGainDB(input))
        }
        if let gate = try? values.decode(GateSetting.self, forKey: .gate) {
            apply(.gate(gate))
        }
        if let output = try? values.decode(Double.self, forKey: .outputGainDB) {
            apply(.outputGainDB(output))
        }
    }

    @discardableResult
    mutating func apply(_ command: GlobalCommand) -> Bool {
        switch command {
        case let .inputGainDB(value):
            guard Self.trim.accepts(.number(value)) else { return false }
            inputGainDB = value
        case let .outputGainDB(value):
            guard Self.trim.accepts(.number(value)) else { return false }
            outputGainDB = value
        case let .gate(value):
            if case let .thresholdDB(threshold) = value,
               !Self.activeGate.accepts(.number(threshold)) { return false }
            gate = value
        }
        return true
    }
}

extension ParameterValue: Codable {
    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let enabled = try? value.decode(Bool.self) {
            self = .toggle(enabled)
        } else {
            self = .number(try value.decode(Double.self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case let .toggle(enabled): try value.encode(enabled)
        case let .number(number): try value.encode(number)
        }
    }
}

struct RigSettings: Codable {
    typealias AmpValues = [String: [String: [String: ParameterValue]]]

    private static let currentVersion = 1
    private(set) var version = currentVersion
    var ampID: String?
    var usbInput: USBInputSelection = .firstAvailable
    var globals = GlobalSettings()
    var ampValues: AmpValues = [:]
    // A fresh install waits for a deliberate first start before requesting microphone access.
    var listeningEnabled: Bool?

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let savedVersion = try values.decodeIfPresent(Int.self, forKey: .version) ?? 0
        guard (0...Self.currentVersion).contains(savedVersion) else {
            throw DecodingError.dataCorruptedError(
                forKey: .version, in: values, debugDescription: "Unsupported settings version"
            )
        }

        ampID = try? values.decode(String.self, forKey: .ampID)
        if let input = try? values.decode(USBInputSelection.self, forKey: .usbInput) {
            usbInput = input
        }
        if let savedGlobals = try? values.decode(GlobalSettings.self, forKey: .globals) {
            globals = savedGlobals
        }
        if let savedAmps = try? values.decode(
            PartialMap<PartialMap<PartialMap<ParameterValue>>>.self, forKey: .ampValues
        ) {
            ampValues = savedAmps.values.mapValues { $0.values.mapValues(\.values) }
        }
        if ampID == "twin" { ampID = AmpDefinition.twinID }
        if let legacyTwin = ampValues.removeValue(forKey: "twin"), ampValues[AmpDefinition.twinID] == nil {
            ampValues[AmpDefinition.twinID] = legacyTwin
        }
        listeningEnabled = try? values.decode(Bool.self, forKey: .listeningEnabled)
    }
}

private struct PartialMap<Value: Decodable>: Decodable {
    private struct Key: CodingKey {
        let stringValue: String
        let intValue: Int? = nil

        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    let values: [String: Value]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        var decoded: [String: Value] = [:]
        for key in container.allKeys {
            if let value = try? container.decode(Value.self, forKey: key) {
                decoded[key.stringValue] = value
            }
        }
        values = decoded
    }
}
