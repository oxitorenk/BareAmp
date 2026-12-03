import Foundation

struct ParameterAddress: Hashable {
    let blockID: String
    let parameterID: ParameterID
}

enum ParameterID: String, Hashable {
    case enabled
    case drive
    case level
    case treble
    case mid
    case bass
    case mix
    case volume
}

enum ParameterValue: Equatable {
    case toggle(Bool)
    case number(Double)
}

enum ParameterDefinition: Equatable {
    enum Unit {
        case scale
        case decibels
    }

    enum Control {
        case toggle
        case knob
    }

    case toggle
    case number(unit: Unit, range: ClosedRange<Double>, step: Double)

    var control: Control {
        switch self {
        case .toggle: return .toggle
        case .number: return .knob
        }
    }

    func accepts(_ value: ParameterValue) -> Bool {
        switch (self, value) {
        case (.toggle, .toggle):
            return true
        case let (.number(_, range, _), .number(number)):
            return number.isFinite && range.contains(number)
        default:
            return false
        }
    }

    func displayText(for value: ParameterValue) -> String? {
        guard accepts(value) else { return nil }

        switch (self, value) {
        case let (.toggle, .toggle(enabled)):
            return enabled ? "On" : "Off"
        case let (.number(.scale, _, _), .number(number)):
            return String(format: "%.1f", number)
        case let (.number(.decibels, _, _), .number(number)):
            return "\(number.formatted(.number.precision(.fractionLength(0...1)))) dB"
        default:
            return nil
        }
    }
}

enum BlockKind {
    case nam
    case cabinetIR
    case ts9
    case threeBandEQ
    case spring
    case ampVolume

    var parameters: [ParameterID: ParameterDefinition] {
        let scale = Self.knobScale
        let eq = ParameterDefinition.number(unit: .decibels, range: -12...12, step: 0.5)

        switch self {
        case .nam, .cabinetIR:
            return [:]
        case .ts9:
            return [.enabled: .toggle, .drive: scale, .level: scale]
        case .threeBandEQ:
            return [.treble: eq, .mid: eq, .bass: eq]
        case .spring:
            return [.mix: scale]
        case .ampVolume:
            return [.volume: scale]
        }
    }

    private static let knobScale = ParameterDefinition.number(unit: .scale, range: 0...10, step: 0.1)

    // Volume and TS9 Level share this taper. The default scale value of 5 gives unity.
    static func levelGain(for value: Double) -> Double? {
        guard knobScale.accepts(.number(value)) else { return nil }
        if value <= 5 {
            let fraction = value / 5
            return fraction * fraction
        }
        return pow(10, 2.4 * (value - 5) / 20)
    }

    var requiredAssetExtension: String? {
        switch self {
        case .nam: return "nam"
        case .cabinetIR: return "wav"
        default: return nil
        }
    }
}

struct BlockDefinition {
    let id: String
    let kind: BlockKind
    let assetPath: String?
    let initialValues: [ParameterID: ParameterValue]

    init(
        id: String,
        kind: BlockKind,
        assetPath: String? = nil,
        initialValues: [ParameterID: ParameterValue] = [:]
    ) {
        self.id = id
        self.kind = kind
        self.assetPath = assetPath
        self.initialValues = initialValues
    }
}
