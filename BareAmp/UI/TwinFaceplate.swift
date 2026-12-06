import SwiftUI

struct TwinFaceplate: View {
    @ObservedObject var rig: RigSession
    let width: CGFloat
    let height: CGFloat
    let inset: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            if let amp = rig.selectedAmp {
                switch amp.panel {
                case let .standard(groups):
                    if let layout = landscapeLayout(for: groups) {
                        landscape(groups, slots: layout)
                    } else {
                        standardGrid(groups).frame(minHeight: height)
                    }
                case let .custom(makePanel):
                    VStack {
                        makePanel(AmpPanelBindings(
                            parameter: { address in
                                guard let value = rig.ampParameter(at: address) else { return nil }
                                return Binding(
                                    get: { rig.ampParameter(at: address) ?? value },
                                    set: {
                                        if rig.audioBlocker == nil && !rig.tunerOpen, rig.selectedAmp?.id == amp.id {
                                            rig.setAmpParameter(address, to: $0)
                                        }
                                    }
                                )
                            },
                            finishEdit: rig.finishParameterEdit
                        ))
                    }
                    .frame(height: amp.fillsCabinet ? height : nil)
                    .frame(minHeight: height)

                }
            }
        }
        .frame(maxWidth: .infinity)
        .background {
            LinearGradient(stops: [
                .init(color: Color(rgb: 0x353731), location: 0),
                .init(color: Color(rgb: 0x2a2b27), location: 0.56),
                .init(color: Color(rgb: 0x232521), location: 1)
            ], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private func landscapeLayout(for groups: [AmpControlGroup]) -> [[CGFloat]]? {
        guard groups.count == 3, groups.map({ $0.controls.count }) == [3, 4, 1] else { return nil }
        // The first Drive control is the integrated switch, above Drive and Level.
        return [[276, 120, 262], [444, 591, 738, 885], [1070]]
    }

    private func landscape(_ groups: [AmpControlGroup], slots: [[CGFloat]]) -> some View {
        let scale = min(width / 1194, height / 460)
        let headingY = height * 110 / 460 - inset / 2
        let knobY = height * 231 / 460 - inset / 2
        let headingX: [CGFloat] = [63, 390]
        return ZStack(alignment: .topLeading) {
            ForEach(groups.indices, id: \.self) { index in
                let group = groups[index]
                if index == 2, let mix = slots[index].first {
                    heading(group.label, scale: scale)
                        .fixedSize()
                        .position(x: mix * width / 1194, y: headingY)
                } else {
                    let leading = headingX[index] * width / 1194
                    heading(group.label, scale: scale)
                        .fixedSize()
                        .frame(width: width - leading, alignment: .leading)
                        .position(x: (width + leading) / 2, y: headingY)
                }
                ForEach(group.controls.indices, id: \.self) { controlIndex in
                    let control = group.controls[controlIndex]
                    let isSwitch = rig.selectedAmp?.parameter(at: control.address)?.control == .toggle
                    FaceplateControl(rig: rig, control: control, scale: scale)
                        .position(
                            x: slots[index][controlIndex] * width / 1194,
                            y: isSwitch ? headingY : knobY + 30 * scale
                        )
                }
            }
            ForEach([351.0, 975.0], id: \.self) { x in
                Rectangle().fill(Color(rgb: 0x616257))
                    .frame(width: 1, height: height * 264 / 460)
                    .position(x: x * width / 1194, y: height * 233 / 460 - inset / 2)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: width, height: height - inset)
    }

    private func standardGrid(_ groups: [AmpControlGroup]) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(groups.indices, id: \.self) { index in
                let group = groups[index]
                let switches = group.controls.filter { rig.selectedAmp?.parameter(at: $0.address)?.control == .toggle }
                let knobs = group.controls.filter { rig.selectedAmp?.parameter(at: $0.address)?.control == .knob }
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        heading(group.label, scale: 1)
                        Spacer()
                        ForEach(switches, id: \.address) { control in
                            FaceplateControl(rig: rig, control: control, scale: 0.85)
                        }
                    }
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ForEach(knobs, id: \.address) { control in
                            FaceplateControl(rig: rig, control: control, scale: 0.77)
                        }
                    }
                }
                if index < groups.count - 1 {
                    Rectangle().fill(Color(rgb: 0x616257)).frame(height: 1)
                }
            }
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 12)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
    }

    private func heading(_ title: String, scale: CGFloat) -> some View {
        Text(title.uppercased())
            .font(.system(size: 15 * scale, weight: .semibold))
            .tracking(2 * scale)
            .foregroundStyle(Color(rgb: 0xd8d4c0))
            .accessibilityAddTraits(.isHeader)
    }
}

private struct FaceplateControl: View {
    @ObservedObject var rig: RigSession
    let control: AmpControl
    let scale: CGFloat

    var body: some View {
        let address = control.address
        if let definition = rig.selectedAmp?.parameter(at: address),
           let value = rig.ampParameter(at: address) {
            switch (definition, value) {
            case (.toggle, let .toggle(enabled)):
                let binding = Binding(
                    get: { enabled },
                    set: { value in
                        guard rig.audioBlocker == nil && !rig.tunerOpen else { return }
                        rig.setAmpParameter(address, to: .toggle(value))
                        rig.finishParameterEdit()
                    }
                )
                Button {
                    binding.wrappedValue.toggle()
                } label: {
                    HStack(spacing: 8 * scale) {
                        Circle().fill(Color(rgb: enabled ? 0xbad3a0 : 0x89877b))
                            .frame(width: 8 * scale, height: 8 * scale)
                        Text(enabled ? "On" : "Off")
                            .font(.system(size: 17 * scale))
                            .foregroundStyle(Color(rgb: 0xeef1df))
                    }
                    .frame(width: 74 * scale, height: 40 * scale)
                    .background(Color(rgb: enabled ? 0x3d4b3d : 0x363832), in: Capsule())
                    .overlay { Capsule().strokeBorder(Color(rgb: enabled ? 0x737f6d : 0x64675b)) }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityRepresentation { Toggle(control.label, isOn: binding) }
                .accessibilityIdentifier("toggle-\(address.blockID)-\(address.parameterID.rawValue)")
            case (let .number(_, range, step), let .number(number)):
                if case let .number(defaultValue)? = rig.selectedAmp?.blocks
                    .first(where: { $0.id == address.blockID })?.initialValues[address.parameterID] {
                    RotaryKnob(
                        title: control.label,
                        scale: RotaryScale(range: range, step: step, defaultValue: defaultValue),
                        value: Binding(
                            get: {
                                if case let .number(value)? = rig.ampParameter(at: address) { return value }
                                return number
                            },
                            set: { value in
                                if rig.audioBlocker == nil && !rig.tunerOpen { rig.setAmpParameter(address, to: .number(value)) }
                            }
                        ),
                        formatted: { definition.displayText(for: .number($0)) ?? "" },
                        finishEdit: rig.finishParameterEdit,
                        faceplateScale: scale
                    )
                    .accessibilityIdentifier("knob-\(address.blockID)-\(address.parameterID.rawValue)")
                }
            default:
                EmptyView()
            }
        }
    }
}
