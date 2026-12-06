import SwiftUI

enum SVTClassic {
    static let id = "svt-classic"

    private static let blocks: [BlockDefinition] = [
        .init(id: "nam", kind: .nam, assetPath: "svt-sm75.nam"),
        .init(id: "eq", kind: .threeBandEQ, initialValues: [.bass: .number(0), .mid: .number(0), .treble: .number(0)]),
        .init(id: "volume", kind: .ampVolume, initialValues: [.volume: .number(5)])
    ]

    private static let controls: [AmpControl] = [
        .init(address: .init(blockID: "volume", parameterID: .volume), label: "Volume"),
        .init(address: .init(blockID: "eq", parameterID: .bass), label: "Bass"),
        .init(address: .init(blockID: "eq", parameterID: .mid), label: "Mid"),
        .init(address: .init(blockID: "eq", parameterID: .treble), label: "Treble")
    ]

    static let definition = AmpDefinition(
        id: id, name: "SVT Classic", blocks: blocks,
        panel: .custom { AnyView(Panel(bindings: $0)) },
        fillsCabinet: true, localModelPath: "LocalAssets/SVT/svt-sm75.nam"
    )

    private struct Panel: View {
        let bindings: AmpPanelBindings

        var body: some View {
            GeometryReader { geometry in
                let width = geometry.size.width
                let height = geometry.size.height
                let scale = width / 1194
                let frameScale = min(1.15, scale)
                let inset = 25 * frameScale
                let top = 21 * frameScale
                let seam = height * 358 / 597
                let plateHeight = seam - top
                let grilleTop = height * 376 / 597
                let grilleHeight = height - top - grilleTop
                let controlScale = min(scale, plateHeight / 310)
                let groupWidth = width * 0.84
                let centers: [CGFloat] = [239, 478, 716, 955]

                ZStack(alignment: .topLeading) {
                    surface(woven: false, scale: frameScale)
                        .frame(width: width - 2 * inset, height: plateHeight)
                        .position(x: width / 2, y: top + plateHeight / 2)
                    surface(woven: true, scale: frameScale)
                        .frame(width: width - 2 * inset, height: grilleHeight)
                        .position(x: width / 2, y: grilleTop + grilleHeight / 2)

                    RoundedRectangle(cornerRadius: 11 * frameScale)
                        .strokeBorder(Color(rgb: 0xcecbbb), lineWidth: max(1, 1.4 * frameScale))
                        .frame(width: groupWidth, height: plateHeight * 0.76)
                        .position(x: width / 2, y: top + plateHeight / 2)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    Text("AMP")
                        .font(.system(size: max(9, 18 * controlScale), weight: .semibold))
                        .tracking(2 * controlScale)
                        .foregroundStyle(Color(rgb: 0xf1efdf))
                        .padding(.horizontal, 10 * frameScale)
                        .background(Color(rgb: 0x28292a))
                        .position(x: width * 0.135, y: top + plateHeight * 0.12)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(controls.indices, id: \.self) { index in
                        knob(controls[index], ratio: controlScale)
                            .position(x: centers[index] * width / 1194, y: top + plateHeight * 0.51)
                    }

                    CabinetFrame(seam: seam, scale: scale)
                    if width >= 700 {
                        protectors(width: width, height: height, scale: frameScale)
                    }
                }
                .background(Color(rgb: 0x191a1a))
            }
        }

        private func surface(woven: Bool, scale: CGFloat) -> some View {
            Canvas { context, size in
                let bounds = CGRect(origin: .zero, size: size)
                context.fill(Path(bounds), with: .linearGradient(
                    Gradient(colors: woven
                        ? [Color(rgb: 0x17191a), Color(rgb: 0x0c0d0e)]
                        : [Color(rgb: 0x303132), Color(rgb: 0x1c1d1e)]),
                    startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)
                ))
                var weave = Path()
                let step = max(2, (woven ? 3 : 4) * scale)
                for y in stride(from: CGFloat.zero, to: size.height, by: step) {
                    weave.move(to: CGPoint(x: 0, y: y))
                    weave.addLine(to: CGPoint(x: size.width, y: y))
                }
                if woven {
                    for x in stride(from: CGFloat.zero, to: size.width, by: step * 1.35) {
                        weave.move(to: CGPoint(x: x, y: 0))
                        weave.addLine(to: CGPoint(x: x, y: size.height))
                    }
                }
                context.stroke(weave, with: .color(.white.opacity(woven ? 0.085 : 0.13)), lineWidth: 0.7)
                let trim = Color(rgb: 0xb5b4a8)
                if woven {
                    context.stroke(Path(bounds.insetBy(dx: 1, dy: 1)), with: .color(trim), lineWidth: 2 * scale)
                } else {
                    for y in [CGFloat.zero, size.height - 2 * scale] {
                        context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 2 * scale)), with: .color(trim))
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }

        private func protectors(width: CGFloat, height: CGFloat, scale: CGFloat) -> some View {
            let size = 26 * scale
            return ZStack {
                ForEach([size / 2, width - size / 2], id: \.self) { x in
                    RoundedRectangle(cornerRadius: 4 * scale)
                        .fill(LinearGradient(colors: [Color(rgb: 0x424446), Color(rgb: 0xcacac5), Color(rgb: 0x67686a)],
                                             startPoint: .topTrailing, endPoint: .bottomLeading))
                        .frame(width: size, height: size)
                        .position(x: x, y: height - size / 2)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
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
                    title: control.label, scale: RotaryScale(range: range, step: step, defaultValue: initial),
                    value: Binding(
                        get: {
                            if case let .number(value) = parameter.wrappedValue { return value }
                            return initial
                        },
                        set: { parameter.wrappedValue = .number($0) }
                    ),
                    formatted: { spec.displayText(for: .number($0)) ?? "" },
                    finishEdit: bindings.finishEdit, faceplateScale: ratio, fluted: true, silverRim: true
                )
                .accessibilityIdentifier("svt-\(control.label.lowercased())")
            }
        }
    }
}
