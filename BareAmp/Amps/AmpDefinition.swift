import SwiftUI

struct AmpDefinition {
    let id: String
    let name: String
    let blocks: [BlockDefinition]
    let panel: AmpPanel
    var fillsCabinet = false
    var localModelPath: String? = nil

    func parameter(at address: ParameterAddress) -> ParameterDefinition? {
        blocks.first { $0.id == address.blockID }?.kind.parameters[address.parameterID]
    }
}

enum AmpPanel {
    case standard([AmpControlGroup])
    case custom(@MainActor (AmpPanelBindings) -> AnyView)
}

struct AmpControlGroup {
    let label: String
    let controls: [AmpControl]
}

struct AmpControl {
    let address: ParameterAddress
    let label: String
}

struct AmpPanelBindings {
    let parameter: @MainActor (ParameterAddress) -> Binding<ParameterValue>?
    let finishEdit: @MainActor () -> Void
}
