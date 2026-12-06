import SwiftUI

struct RotaryKnob: View {
    let title: String
    let scale: RotaryScale
    @Binding var value: Double
    let formatted: (Double) -> String
    let finishEdit: () -> Void
    var stripScale: CGFloat? = nil
    var faceplateScale: CGFloat? = nil
    var fluted = false
    var silverRim = false

    @Environment(\.isEnabled) private var isEnabled
    @GestureState private var dragging = false
    @State private var dragStart: Double?

    var body: some View {
        let ratio = stripScale ?? faceplateScale ?? 1
        let diameter = (faceplateScale != nil ? 136 : stripScale == nil ? 76 : 80) * ratio
        VStack(spacing: stripScale != nil || faceplateScale != nil ? 8 * ratio : 3) {
            dial.frame(width: diameter, height: diameter)
            if let faceplateScale {
                VStack(spacing: 0) {
                    Text(title)
                        .font(.system(size: 23 * faceplateScale, weight: .semibold))
                        .foregroundStyle(Color(rgb: 0xf3eedb))
                    faceplateValue(scale: faceplateScale)
                }
                .frame(height: 52 * faceplateScale)
            } else {
                if stripScale == nil {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .textCase(.uppercase)
                }
                Text(formatted(value))
                    .font(stripScale == nil ? .caption.monospacedDigit() : .system(size: 16 * ratio).monospacedDigit())
                    .foregroundStyle(stripScale == nil ? Color.primary : Color(rgb: 0xc4c2af))
            }
        }
        .frame(minWidth: max(44, diameter), minHeight: 44)
        .opacity(isEnabled ? 1 : 0.5)
        .contentShape(Rectangle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 4)
                .updating($dragging) { _, active, _ in active = true }
                .onChanged { drag in
                    guard isEnabled else { return }
                    if dragStart == nil { dragStart = value }
                    guard let dragStart else { return }
                    value = scale.dragged(from: dragStart, verticalPoints: drag.translation.height)
                }
                .onEnded { _ in finishDrag() }
        )
        .onChange(of: dragging) { _, active in
            if !active { finishDrag() }
        }
        .onTapGesture(count: 2, perform: reset)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(formatted(value))
        .accessibilityAdjustableAction { direction in
            if isEnabled { adjust(direction) }
        }
        .accessibilityAction(named: Text("Reset to default"), reset)
    }

    private func faceplateValue(scale: CGFloat) -> some View {
        Text(formatted(value))
            .font(.system(size: 16 * scale).monospacedDigit())
            .foregroundStyle(Color(rgb: 0xc4c2af))
    }

    func adjust(_ direction: AccessibilityAdjustmentDirection) {
        switch direction {
        case .increment: value = scale.adjusted(from: value, steps: 1)
        case .decrement: value = scale.adjusted(from: value, steps: -1)
        @unknown default: return
        }
        finishEdit()
    }

    private func finishDrag() {
        guard dragStart != nil else { return }
        dragStart = nil
        finishEdit()
    }

    private func reset() {
        guard isEnabled else { return }
        value = scale.defaultValue
        finishEdit()
    }

    private var dial: some View {
        Canvas { context, size in
            var graphics = context
            graphics.translateBy(x: size.width / 2, y: size.height / 2)
            let ratio = size.width / 136
            graphics.scaleBy(x: ratio, y: ratio)

            // Canonical knobFace geometry from Design/BareAmp-iPad.svg.
            var arc = Path()
            arc.addArc(center: .zero, radius: 54, startAngle: .degrees(135), endAngle: .degrees(405), clockwise: false)
            graphics.stroke(arc, with: .color(Color(rgb: 0x4c4c44)), lineWidth: 2)
            for tick in 0...20 {
                let major = tick.isMultiple(of: 5)
                let angle = -135 + 270 * Double(tick) / 20
                let mark = line(angle: angle, from: 59, to: major ? 66 : 62)
                graphics.stroke(mark, with: .color(Color(rgb: major ? 0xf2ecdb : 0x89877b)),
                                lineWidth: major ? 2 : 1.2)
            }

            if fluted {
                graphics.fill(circle(54, y: 3), with: .color(.black))
                graphics.fill(circle(53), with: .linearGradient(
                    Gradient(colors: [Color(rgb: 0x535456), Color(rgb: 0x111214)]),
                    startPoint: CGPoint(x: 0, y: -53), endPoint: CGPoint(x: 0, y: 53)
                ))
                for groove in 0..<56 {
                    graphics.stroke(line(angle: Double(groove) * 360 / 56, from: 39, to: 52),
                                    with: .color(.black.opacity(0.65)), lineWidth: 2.2)
                }
                graphics.fill(circle(40), with: .linearGradient(
                    Gradient(colors: [Color(rgb: 0x38393c), Color(rgb: 0x101113)]),
                    startPoint: CGPoint(x: -20, y: -40), endPoint: CGPoint(x: 20, y: 40)
                ))
                if silverRim { graphics.stroke(circle(53), with: .color(Color(rgb: 0x92918a)), lineWidth: 1.4) }
                graphics.stroke(circle(40), with: .color(.white.opacity(0.14)), lineWidth: 1)
            } else {
                graphics.fill(circle(49, y: 3), with: .color(Color(rgb: 0x10110f)))
                graphics.fill(circle(49), with: .linearGradient(
                    Gradient(stops: [.init(color: Color(rgb: 0x939385), location: 0),
                                     .init(color: Color(rgb: 0x515348), location: 0.46),
                                     .init(color: Color(rgb: 0x252720), location: 1)]),
                    startPoint: CGPoint(x: -49, y: -49), endPoint: CGPoint(x: 10, y: 49)
                ))
                graphics.fill(circle(46.6), with: .linearGradient(
                    Gradient(stops: [.init(color: Color(rgb: 0x56574e), location: 0),
                                     .init(color: Color(rgb: 0x343630), location: 0.47),
                                     .init(color: Color(rgb: 0x22241f), location: 1)]),
                    startPoint: CGPoint(x: -33, y: -47), endPoint: CGPoint(x: 28, y: 47)
                ))
                graphics.stroke(circle(43), with: .color(Color(rgb: 0x818072).opacity(0.26)), lineWidth: 1)
            }
            let pointer = line(angle: -135 + 270 * scale.fraction(at: value), from: 24.5, to: 45)
            graphics.stroke(pointer, with: .color(Color(rgb: 0xf4efda)),
                            style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
        }
    }

    private func circle(_ radius: CGFloat, y: CGFloat = 0) -> Path {
        Path(ellipseIn: CGRect(x: -radius, y: y - radius, width: radius * 2, height: radius * 2))
    }

    private func line(angle: Double, from inner: Double, to outer: Double) -> Path {
        let rotation = angle * .pi / 180
        let x = sin(rotation)
        let y = -cos(rotation)
        var path = Path()
        path.move(to: CGPoint(x: x * inner, y: y * inner))
        path.addLine(to: CGPoint(x: x * outer, y: y * outer))
        return path
    }
}

extension Color {
    init(rgb: UInt32) {
        self.init(red: Double(rgb >> 16) / 255,
                  green: Double((rgb >> 8) & 0xff) / 255,
                  blue: Double(rgb & 0xff) / 255)
    }
}
