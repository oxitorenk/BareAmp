import SwiftUI

enum Lead5150 {
    static let id = "5150-lead"
    private static let blocks: [BlockDefinition] = [
        .init(id: "nam", kind: .nam, assetPath: "5150-mxr-mesa-sm58.nam"),
        .init(id: "eq", kind: .threeBandEQ, initialValues: [.bass: .number(0), .mid: .number(0), .treble: .number(0)]),
        .init(id: "spring", kind: .spring, initialValues: [.mix: .number(0)]),
        .init(id: "volume", kind: .ampVolume, initialValues: [.volume: .number(5)])
    ]
    private static let controls: [AmpControl] = [
        .init(address: .init(blockID: "volume", parameterID: .volume), label: "Volume"),
        .init(address: .init(blockID: "eq", parameterID: .bass), label: "Low"),
        .init(address: .init(blockID: "eq", parameterID: .mid), label: "Mid"),
        .init(address: .init(blockID: "eq", parameterID: .treble), label: "High"),
        .init(address: .init(blockID: "spring", parameterID: .mix), label: "Mix")
    ]

    static let definition = AmpDefinition(
        id: id, name: "5150 Lead", blocks: blocks,
        panel: .custom { AnyView(Panel(bindings: $0)) },
        fillsCabinet: true, localModelPath: "LocalAssets/5150/5150-mxr-mesa-sm58.nam"
    )

    private struct Panel: View {
        let bindings: AmpPanelBindings

        var body: some View {
            GeometryReader { geometry in
                let width = geometry.size.width
                let height = geometry.size.height
                let scale = width / 1194
                let inset = 25 * min(1.15, scale)
                let meshBottom = height * 251 / 597
                let plateTop = height * 263 / 597
                let plateHeight = height - plateTop - 21 * min(1.15, scale)
                let knobScale = min(scale, plateHeight / 285)
                let centerY = plateTop + plateHeight * 0.53
                let headingY = plateTop + plateHeight * 0.12
                let centers: [CGFloat] = [165, 378, 591, 804, 1044]

                ZStack(alignment: .topLeading) {
                    grille
                        .frame(width: width, height: meshBottom)
                    plate
                        .frame(width: width - 2 * inset, height: plateHeight)
                        .position(x: width / 2, y: plateTop + plateHeight / 2)
                    Rectangle().fill(.white.opacity(0.42))
                        .frame(width: max(1, scale), height: plateHeight * 0.8)
                        .position(x: width * 929 / 1194, y: plateTop + plateHeight / 2)
                        .accessibilityHidden(true)
                    heading("AMP", scale: knobScale)
                        .position(x: width * 118 / 1194, y: headingY)
                    heading("REVERB", scale: knobScale)
                        .position(x: width * centers[4] / 1194, y: headingY)
                    ForEach(controls.indices, id: \.self) { index in
                        knob(controls[index], ratio: knobScale)
                            .position(x: width * centers[index] / 1194, y: centerY)
                    }
                    CabinetFrame(seam: meshBottom, scale: scale)
                }
                .background(Color(rgb: 0x191a1a))
            }
        }

        private var grille: some View {
            Canvas { context, size in
                let bounds = CGRect(origin: .zero, size: size)
                context.fill(Path(bounds), with: .color(Color(rgb: 0x101112)))
                for fraction in [0.16, 0.25, 0.75, 0.84] {
                    let x = size.width * fraction
                    let rect = CGRect(x: x - size.width * 0.028, y: size.height * 0.27,
                                      width: size.width * 0.056, height: size.height * 0.65)
                    let tube = Path(roundedRect: rect, cornerRadius: rect.width / 2)
                    context.fill(tube, with: .radialGradient(
                        Gradient(colors: [Color(rgb: 0xab5c30).opacity(0.74), Color(rgb: 0x32241d).opacity(0.25), .clear]),
                        center: CGPoint(x: x, y: rect.midY + rect.height * 0.2), startRadius: 0,
                        endRadius: max(1, rect.height * 0.48)
                    ))
                    context.stroke(tube, with: .color(Color(rgb: 0x55514c).opacity(0.28)), lineWidth: 1)
                }
                let cell = max(5, size.width / 106)
                var grid = Path()
                for x in stride(from: CGFloat.zero, to: size.width, by: cell) {
                    grid.move(to: CGPoint(x: x, y: 0))
                    grid.addLine(to: CGPoint(x: x, y: size.height))
                }
                for y in stride(from: CGFloat.zero, to: size.height, by: cell) {
                    grid.move(to: CGPoint(x: 0, y: y))
                    grid.addLine(to: CGPoint(x: size.width, y: y))
                }
                context.stroke(grid, with: .color(.black.opacity(0.8)), lineWidth: 2.8)
                context.stroke(grid, with: .color(Color(rgb: 0x38393a).opacity(0.8)), lineWidth: 1.1)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }

        private var plate: some View {
            Canvas { context, size in
                let bounds = CGRect(origin: .zero, size: size)
                context.fill(Path(bounds), with: .linearGradient(
                    Gradient(colors: [Color(rgb: 0x212223), Color(rgb: 0x303133), Color(rgb: 0x1d1e1f)]),
                    startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)
                ))
                var texture = Path()
                for y in stride(from: CGFloat.zero, to: size.height, by: 3) {
                    texture.move(to: CGPoint(x: 0, y: y))
                    texture.addLine(to: CGPoint(x: size.width, y: y))
                }
                context.stroke(texture, with: .color(.white.opacity(0.025)), lineWidth: 1)
                for y in [CGFloat(0), size.height - 2] {
                    context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 2)),
                                 with: .color(Color(rgb: 0xb9b9ad)))
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }

        private func heading(_ label: String, scale: CGFloat) -> some View {
            Text(label)
                .font(.system(size: max(9, 17 * scale), weight: .semibold))
                .tracking(2 * scale)
                .foregroundStyle(Color(rgb: 0xdad9d1))
                .accessibilityAddTraits(.isHeader)
        }

        @ViewBuilder
        private func knob(_ control: AmpControl, ratio: CGFloat) -> some View {
            let address = control.address
            if let block = blocks.first(where: { $0.id == address.blockID }),
               let spec = block.kind.parameters[address.parameterID],
               case let .number(_, range, step) = spec,
               case let .number(initial)? = block.initialValues[address.parameterID],
               let parameter = bindings.parameter(address) {
                RotaryKnob(
                    title: control.label,
                    scale: RotaryScale(range: range, step: step, defaultValue: initial),
                    value: Binding(
                        get: { if case let .number(value) = parameter.wrappedValue { return value }; return initial },
                        set: { parameter.wrappedValue = .number($0) }
                    ),
                    formatted: { spec.displayText(for: .number($0)) ?? "" },
                    finishEdit: bindings.finishEdit,
                    faceplateScale: ratio, fluted: true
                )
                .frame(minWidth: min(76, 145 * ratio), minHeight: min(76, 145 * ratio))
                .accessibilityIdentifier("lead-\(control.label.lowercased())")
            }
        }
    }
}
