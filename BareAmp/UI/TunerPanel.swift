import SwiftUI

struct TunerPanel: View {
    @ObservedObject var rig: RigSession
    @AccessibilityFocusState(for: .voiceOver) private var headingFocused: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var noteSize = 64.0

    var body: some View {
        ViewThatFits(in: .vertical) {
            panel.fixedSize(horizontal: false, vertical: true)
            ScrollView { panel }
        }
        .frame(maxWidth: 760)
        .background(Color(rgb: 0x272923), in: RoundedRectangle(cornerRadius: 20))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20).strokeBorder(Color.white.opacity(0.22))
                .allowsHitTesting(false)
        }
        .padding(16)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tuner-panel")
        .accessibilityAction(.escape, rig.closeTuner)
        .task {
            await Task.yield()
            if !Task.isCancelled { headingFocused = true }
        }
    }

    private var panel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Tuner")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($headingFocused)
                Spacer()
                iconButton(rig.tunerMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                           label: rig.tunerMuted ? "Unmute guitar" : "Mute guitar",
                           id: "tuner-mute", action: rig.toggleTunerMute)
                iconButton("xmark", label: "Close tuner", id: "tuner-close", action: rig.closeTuner)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 10)
            .background(Color(rgb: 0x20221e))

            VStack(spacing: 16) {
                scale
                rail
                notes
            }
            .padding(24)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(rig.tunerReading.map { "\($0.note), octave \($0.octave)" } ?? "Play a string")
            .accessibilityValue(readingDescription)
            .accessibilityIdentifier("tuner-reading")
        }
        .foregroundStyle(Color.white)
    }

    private var readingDescription: String {
        guard let reading = rig.tunerReading else { return "" }
        return "\(reading.direction), \(abs(reading.cents).formatted(.number.precision(.fractionLength(0)))) cents"
    }

    private var scale: some View {
        HStack {
            Text("−50")
            Spacer()
            correctionArrow("chevron.right", corrected: (rig.tunerReading?.cents ?? 0) < 0)
            Text("0").frame(minWidth: 30)
            correctionArrow("chevron.left", corrected: (rig.tunerReading?.cents ?? 0) > 0)
            Spacer()
            Text("+50")
        }
        .font(.callout.monospacedDigit())
    }

    private func correctionArrow(_ symbol: String, corrected: Bool) -> some View {
        let inTune = rig.tunerReading?.inTune == true
        return Image(systemName: symbol)
            .fontWeight(.semibold)
            .opacity(rig.tunerReading == nil ? 0 : 1)
            .foregroundStyle(inTune ? Color.green : corrected ? Color.white : Color.white.opacity(0.28))
    }

    private var rail: some View {
        GeometryReader { geometry in
            let marker: CGFloat = 32
            let travel = max(0, geometry.size.width - marker)
            let position = rig.tunerReading?.position ?? 0.5
            Capsule().fill(Color.white.opacity(0.35))
                .frame(width: travel, height: 2)
                .position(x: geometry.size.width / 2, y: marker / 2)
            Circle().fill(rig.tunerReading?.inTune == true ? Color.green.opacity(0.25) : Color(rgb: 0x30342b))
                .overlay { Circle().strokeBorder(rig.tunerReading?.inTune == true ? Color.green : Color.white, lineWidth: 2) }
                .frame(width: marker, height: marker)
                .opacity(rig.tunerReading == nil ? 0.42 : 1)
                .position(x: marker / 2 + travel * position, y: marker / 2)
        }
        .frame(height: 32)
    }

    @ViewBuilder
    private var notes: some View {
        if let reading = rig.tunerReading {
            HStack(spacing: 12) {
                neighbor(TunerReading.name(for: reading.midi - 1))
                Text(reading.note)
                    .font(.system(size: noteSize, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.35)
                    .layoutPriority(1)
                neighbor(TunerReading.name(for: reading.midi + 1))
            }
            .frame(maxWidth: .infinity, minHeight: noteSize * 1.2)
            .accessibilityIdentifier("tuner-note-row")
        } else {
            Text("Play a string")
                .font(.title3)
                .frame(maxWidth: .infinity, minHeight: noteSize * 1.2)
        }
    }

    private func neighbor(_ note: String) -> some View {
        Text(note)
            .font(.title3.weight(.medium))
            .foregroundStyle(Color.white.opacity(0.52))
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
    }

    private func iconButton(_ symbol: String, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}
