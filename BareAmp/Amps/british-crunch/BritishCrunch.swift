#if DEBUG
import SwiftUI

enum BritishCrunch {
    private static let blocks: [BlockDefinition] = [
        BlockDefinition(id: "drive", kind: .ts9, initialValues: [
            .enabled: .toggle(true), .drive: .number(4), .level: .number(5)
        ]),
        BlockDefinition(id: "head", kind: .nam, assetPath: "synthetic-head.nam"),
        BlockDefinition(id: "cabinet", kind: .cabinetIR, assetPath: "cabinet/synthetic.wav"),
        BlockDefinition(id: "eq", kind: .threeBandEQ, initialValues: [
            .bass: .number(0), .mid: .number(0), .treble: .number(0)
        ]),
        BlockDefinition(id: "volume", kind: .ampVolume, initialValues: [.volume: .number(5)])
    ]

    private static let controls: [AmpControl] = [
        AmpControl(address: ParameterAddress(blockID: "drive", parameterID: .drive), label: "Gain"),
        AmpControl(address: ParameterAddress(blockID: "eq", parameterID: .mid), label: "Tone"),
        AmpControl(address: ParameterAddress(blockID: "eq", parameterID: .treble), label: "Presence"),
        AmpControl(address: ParameterAddress(blockID: "volume", parameterID: .volume), label: "Volume")
    ]

    static let definition = AmpDefinition(
        id: "british-crunch", name: "British Crunch", blocks: blocks,
        panel: .custom { AnyView(Panel(bindings: $0)) }
    )

    private struct Panel: View {
        let bindings: AmpPanelBindings

        var body: some View {
            VStack(spacing: 18) {
                Text("BRITISH CRUNCH")
                    .font(.system(.headline, design: .serif, weight: .semibold))
                    .tracking(3)
                    .accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 18) {
                    ForEach(controls, id: \.address) { control in
                        knob(control)
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: 640)
            .foregroundStyle(Color(rgb: 0xf4dfaa))
            .background(Color(rgb: 0x393026), in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color(rgb: 0x9f8052)) }
            .padding(24)
        }

        @ViewBuilder
        private func knob(_ control: AmpControl) -> some View {
            let address = control.address
            if let block = blocks.first(where: { $0.id == address.blockID }),
               let spec = block.kind.parameters[address.parameterID],
               case let .number(_, range, step) = spec,
               case let .number(defaultValue)? = block.initialValues[address.parameterID],
               let parameter = bindings.parameter(address) {
                RotaryKnob(
                    title: control.label,
                    scale: RotaryScale(range: range, step: step, defaultValue: defaultValue),
                    value: Binding(
                        get: {
                            if case let .number(value) = parameter.wrappedValue { return value }
                            return defaultValue
                        },
                        set: { parameter.wrappedValue = .number($0) }
                    ),
                    formatted: { spec.displayText(for: .number($0)) ?? "" },
                    finishEdit: bindings.finishEdit
                )
                .accessibilityIdentifier("crunch-\(control.label.lowercased())")
            }
        }
    }
}
#endif
