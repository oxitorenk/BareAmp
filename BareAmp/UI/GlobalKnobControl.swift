import SwiftUI

enum GlobalKnobKind { case input, gate, output }

struct GlobalKnobControl: View {
    @ObservedObject var rig: RigSession
    let kind: GlobalKnobKind
    let scale: CGFloat

    var body: some View {
        let defaults = GlobalSettings()
        switch kind {
        case .input:
            trim("Input trim", id: "input", keyPath: \.inputGainDB,
                 defaultValue: defaults.inputGainDB, command: GlobalCommand.inputGainDB)
        case .gate:
            gate
        case .output:
            trim("Output trim", id: "output", keyPath: \.outputGainDB,
                 defaultValue: defaults.outputGainDB, command: GlobalCommand.outputGainDB)
        }
    }

    @ViewBuilder
    private var gate: some View {
        let spec = GlobalSettings.activeGate
        if case let .number(_, range, step) = spec {
            let off = range.lowerBound - step
            RotaryKnob(
                title: "Gate",
                scale: RotaryScale(
                    range: off...range.upperBound, step: step,
                    defaultValue: gatePosition(GlobalSettings().gate, off: off)
                ),
                value: Binding(
                    get: { gatePosition(rig.globals.gate, off: off) },
                    set: { rig.setGlobal(.gate($0 == off ? .off : .thresholdDB($0))) }
                ),
                formatted: { $0 == off ? "Off" : spec.displayText(for: .number($0)) ?? "" },
                finishEdit: rig.finishParameterEdit, stripScale: scale
            )
            .accessibilityIdentifier("knob-gate")
        }
    }

    private func gatePosition(_ setting: GateSetting, off: Double) -> Double {
        if case let .thresholdDB(threshold) = setting { return threshold }
        return off
    }

    @ViewBuilder
    private func trim(
        _ title: String, id: String, keyPath: KeyPath<GlobalSettings, Double>,
        defaultValue: Double, command: @escaping (Double) -> GlobalCommand
    ) -> some View {
        let spec = GlobalSettings.trim
        if case let .number(_, range, step) = spec {
            RotaryKnob(
                title: title,
                scale: RotaryScale(range: range, step: step, defaultValue: defaultValue),
                value: Binding(get: { rig.globals[keyPath: keyPath] }, set: { rig.setGlobal(command($0)) }),
                formatted: { spec.displayText(for: .number($0)) ?? "" },
                finishEdit: rig.finishParameterEdit, stripScale: scale
            )
            .accessibilityIdentifier("knob-\(id)")
        }
    }
}
