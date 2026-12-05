import SwiftUI

struct AudioInputStatusView: View {
    let blocker: AudioBlocker
    var alternatives: [AmpDefinition] = []
    var pendingAmpID: String?
    var switchError: String?
    var retry: () -> Void = {}
    var selectAmp: (String) -> Void = { _ in }
    @Environment(\.openURL) private var openURL
    @AccessibilityFocusState(for: .voiceOver) private var headingFocused: Bool

    var body: some View {
        GeometryReader { geometry in
            panelWithTestGeometry(geometry.frame(in: .global))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task(id: blocker) {
            headingFocused = false
            await Task.yield()
            if !Task.isCancelled { headingFocused = true }
        }
    }

    @ViewBuilder
    private func panelWithTestGeometry(_ frame: CGRect) -> some View {
        #if DEBUG
        if ProcessInfo.processInfo.environment["BAREAMP_TEST_MODAL_GEOMETRY"] == "1" {
            panel.accessibilityValue("\(frame.midX),\(frame.midY)")
        } else {
            panel
        }
        #else
        panel
        #endif
    }

    private var panel: some View {
        ViewThatFits(in: .vertical) {
            content.fixedSize(horizontal: false, vertical: true)
            ScrollView { content }
        }
        .padding(24)
        .frame(maxWidth: 440)
        .background(Color(rgb: 0x222420), in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(Color.white.opacity(0.22))
                .allowsHitTesting(false)
        }
        .padding(16)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("audio-status-panel")
    }

    private var content: some View {
        VStack(spacing: 14) {
            Text(blocker.title)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("audio-status-heading")
                .accessibilityFocused($headingFocused)

            if let message = blocker.message {
                Text(message)
                    .foregroundStyle(Color(white: 0.89))
                    .accessibilityIdentifier("audio-status-message")
            }

            if blocker == .preparing || pendingAmpID != nil {
                ProgressView()
                    .accessibilityLabel("Preparing audio")
                    .accessibilityIdentifier("audio-status-progress")
            } else {
                action
            }

            if case .model = blocker, let switchError {
                Text(switchError).accessibilityIdentifier("audio-status-switch-error")
            }
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(Color.white)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var action: some View {
        switch blocker.action(hasAlternative: !alternatives.isEmpty) {
        case .openSettings:
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: {
                actionLabel("Open Settings")
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("audio-status-settings")
        case .retry:
            Button(action: retry) { actionLabel("Retry audio") }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("audio-status-retry")
        case .chooseAmplifier:
            Menu {
                ForEach(alternatives, id: \.id) { amp in
                    Button(amp.name) { selectAmp(amp.id) }
                }
            } label: {
                actionLabel("Choose amplifier")
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("audio-status-choose-amp")
        case nil:
            EmptyView()
        }
    }

    private func actionLabel(_ label: String) -> some View {
        Text(label).frame(minWidth: 44, minHeight: 44)
    }
}
