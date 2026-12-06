import SwiftUI

struct TopStrip: View {
    @ObservedObject var rig: RigSession
    let width: CGFloat
    let inputFocused: AccessibilityFocusState<Bool>.Binding
    let tunerFocused: AccessibilityFocusState<Bool>.Binding

    private var compact: Bool { width < 900 }
    private var scale: CGFloat { min(1.15, max(0.75, width / 1194)) }
    private var selectorHeight: CGFloat { max(44, 58.5 * scale) }
    var height: CGFloat { compact ? 251 : max(170, 188 * scale) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(rgb: 0x222420)
            let knobY = compact ? 188 : height * 0.6
            let ampSelectorY = compact ? 37 : height * 0.51
            let headingY = compact ? 125 : height * 0.19
            let inputX = compact ? width * 0.22 : width * 111 / 1194
            let gateX = compact ? width * 0.5 : width * 247 / 1194
            let outputX = compact ? width * 0.78 : width * 1082 / 1194

            inputMenu.position(x: inputX, y: headingY)
            GlobalKnobControl(rig: rig, kind: .input, scale: scale).position(x: inputX, y: knobY)
            heading("Gate").position(x: gateX, y: headingY).accessibilityHidden(true)
            GlobalKnobControl(rig: rig, kind: .gate, scale: scale).position(x: gateX, y: knobY)
            ampSelector.position(x: width / 2, y: ampSelectorY)
            tunerButton.position(x: compact ? width / 2 : width * 0.78, y: compact ? 91 : ampSelectorY)
            heading("Output").position(x: outputX, y: headingY).accessibilityHidden(true)
            GlobalKnobControl(rig: rig, kind: .output, scale: scale).position(x: outputX, y: knobY)

            TimelineView(.periodic(from: .now, by: 1 / 30.0)) { _ in
                ZStack {
                    meter("Input level", value: rig.inputLevel)
                        .position(x: compact ? 12 : width * 49 / 1194, y: knobY - 12 * scale)
                    meter("Output level", value: rig.outputLevel)
                        .position(x: compact ? width - 12 : width * 1145 / 1194, y: knobY - 12 * scale)
                }
            }
            .allowsHitTesting(false)
        }
        .frame(width: width, height: height)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color(rgb: 0x67685c)).frame(height: 1)
        }
        .environment(\.colorScheme, .dark)
    }

    private var tunerButton: some View {
        Button(action: rig.openTuner) {
            HStack(spacing: 6) {
                TuningFork().stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    .frame(width: 16 * scale, height: 22 * scale)
                    .accessibilityHidden(true)
                Text("Tuner").font(.system(size: 18 * scale, weight: .medium))
            }
            .foregroundStyle(Color(rgb: 0xf1efe3))
            .padding(.horizontal, 14 * scale)
            .frame(width: 128 * scale, height: selectorHeight)
            .background(Color(rgb: 0x41443a), in: RoundedRectangle(cornerRadius: 9 * scale))
            .overlay {
                RoundedRectangle(cornerRadius: 9 * scale)
                    .strokeBorder(Color(rgb: 0x626458))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!rig.canOpenTuner)
        .accessibilityIdentifier("tuner-open")
        .accessibilityFocused(tunerFocused)
    }

    @ViewBuilder
    private var inputMenu: some View {
        if case let .active(route) = rig.state {
            Menu {
                ForEach(1...route.inputChannels, id: \.self) { candidate in
                    Button {
                        rig.selectInputChannel(candidate)
                    } label: {
                        if candidate == route.selectedChannel {
                            Label("Input \(candidate)", systemImage: "checkmark")
                        } else {
                            Text("Input \(candidate)")
                        }
                    }
                }
            } label: {
                HStack(spacing: 7 * scale) {
                    heading("Input \(route.selectedChannel)")
                    chevron("down")
                }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Input \(route.selectedChannel)")
            .accessibilityIdentifier("input-menu")
            .accessibilityFocused(inputFocused)
        } else {
            heading("Input \(rig.rememberedInput.channel)")
                .accessibilityLabel("Input \(rig.rememberedInput.channel)")
                .accessibilityIdentifier("input-menu")
        }
    }

    @ViewBuilder
    private var ampSelector: some View {
        if let amp = rig.selectedAmp {
            let navigable = rig.catalog.amps.count > 1
            HStack(spacing: 10 * scale) {
                arrow("left", direction: .previous, visible: navigable)
                if navigable {
                    Menu {
                        ForEach(rig.catalog.amps, id: \.id) { option in
                            Button {
                                select(option.id)
                            } label: {
                                if option.id == amp.id { Label(option.name, systemImage: "checkmark") }
                                else { Text(option.name) }
                            }
                        }
                    } label: {
                        ampTitle(amp.name, showsChevron: true)
                    }
                    .buttonStyle(.plain)
                    .id(rig.audioBlocker != nil || rig.tunerOpen)
                    .accessibilityIdentifier("amp-menu")
                } else {
                    ampTitle(amp.name, showsChevron: false)
                        .accessibilityIdentifier("amp-title")
                }
                arrow("right", direction: .next, visible: navigable)
            }
            .overlay(alignment: .bottom) {
                if let pending = rig.pendingAmpID.flatMap({ rig.catalog.amp(id: $0) }) {
                    ProgressView()
                        .scaleEffect(0.65)
                        .offset(y: 20)
                        .accessibilityLabel("Loading \(pending.name)")
                        .accessibilityIdentifier("amp-loading")
                }
            }
        }
    }

    private func ampTitle(_ title: String, showsChevron: Bool) -> some View {
        Text(title)
            .font(.system(size: 28.5 * scale, weight: .semibold))
            .foregroundStyle(Color(rgb: 0xf1efe3))
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            .padding(.horizontal, showsChevron ? 27 * scale : 10 * scale)
            .frame(width: min(365 * scale, width * (compact ? 0.64 : 0.33)), height: selectorHeight)
            .background(Color(rgb: 0x41443d), in: RoundedRectangle(cornerRadius: 10 * scale))
            .overlay {
                RoundedRectangle(cornerRadius: 10 * scale).strokeBorder(Color(rgb: 0x777a6d))
            }
            .overlay(alignment: .trailing) {
                if showsChevron { chevron("down").padding(.trailing, 15 * scale) }
            }
    }

    @ViewBuilder
    private func arrow(_ side: String, direction: AmpCatalog.Direction, visible: Bool) -> some View {
        let size = max(44, 45 * scale)
        if visible {
            Button {
                if let id = rig.pendingAmpID ?? rig.selectedAmp?.id,
                   let next = rig.catalog.neighbor(of: id, direction: direction) {
                    select(next.id)
                }
            } label: {
                chevron(side)
                    .font(.system(size: 15 * scale, weight: .semibold))
                    .frame(width: size, height: size)
                    .background(Color(rgb: 0x3d4039), in: RoundedRectangle(cornerRadius: 9 * scale))
                    .overlay {
                        RoundedRectangle(cornerRadius: 9 * scale).strokeBorder(Color(rgb: 0x64675b))
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(side == "left" ? "Previous amplifier" : "Next amplifier")
            .accessibilityIdentifier("amp-\(side)")
        } else {
            Color.clear.frame(width: size, height: size).accessibilityHidden(true)
        }
    }

    private func select(_ id: String) {
        Task { await rig.selectAmp(id) }
    }

    private func heading(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 15 * scale, weight: .semibold))
            .tracking(2 * scale)
            .foregroundStyle(Color(rgb: 0xd8d4c0))
            .fixedSize()
    }

    private func chevron(_ side: String) -> some View {
        Image(systemName: "chevron.\(side)")
            .font(.system(size: 10 * scale, weight: .semibold))
            .foregroundStyle(Color(rgb: 0xe5e5d5))
            .accessibilityHidden(true)
    }

    private func meter(_ title: String, value: Double) -> some View {
        let size = 80 * scale
        let level = min(max(value, 0), 1)
        return ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 2 * scale).fill(Color(rgb: 0x464b40))
            RoundedRectangle(cornerRadius: 2 * scale)
                .fill(Color(rgb: 0xcbd5bc))
                .frame(height: size * level)
        }
        .frame(width: 6 * scale, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(level.formatted(.percent.precision(.fractionLength(0))))
    }
}

private struct TuningFork: Shape {
    func path(in rect: CGRect) -> Path {
        let left = rect.width * 0.17
        let right = rect.width * 0.83
        let middle = rect.midX
        let bend = rect.height * 0.44
        var path = Path()
        path.move(to: CGPoint(x: left, y: 1))
        path.addLine(to: CGPoint(x: left, y: bend))
        path.addQuadCurve(to: CGPoint(x: middle, y: rect.height * 0.63),
                          control: CGPoint(x: left, y: rect.height * 0.63))
        path.addQuadCurve(to: CGPoint(x: right, y: bend),
                          control: CGPoint(x: right, y: rect.height * 0.63))
        path.addLine(to: CGPoint(x: right, y: 1))
        path.move(to: CGPoint(x: middle, y: rect.height * 0.63))
        path.addLine(to: CGPoint(x: middle, y: rect.height - 3.5))
        path.addEllipse(in: CGRect(x: middle - 1.2, y: rect.height - 3.5, width: 2.4, height: 2.4))
        return path
    }
}
