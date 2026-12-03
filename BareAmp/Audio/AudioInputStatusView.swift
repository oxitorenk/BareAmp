import SwiftUI

struct AudioInputStatusView: View {
    @ObservedObject var host: AudioHost
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch host.state {
            case .stopped:
                Text("USB input stopped")
            case .preparing:
                ProgressView("Preparing audio")
            case .waitingForUSB:
                Text("Waiting for USB input")
            case .permissionDenied:
                Text("Microphone access is required for USB instrument input.")
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
            case .interrupted:
                Text("Audio interrupted")
            case let .failed(message):
                Text(message)
            case let .active(route):
                Text(route.inputName)
                Text("\(route.inputChannels) inputs · \(Int(route.sampleRate)) Hz · \(Int((route.sampleRate * route.bufferDuration).rounded())) frames")
                    .font(.caption)
                Picker("USB input channel", selection: Binding(
                    get: { host.selectedChannel },
                    set: { host.selectInputChannel($0) }
                )) {
                    ForEach(1...route.inputChannels, id: \.self) { channel in
                        Text("Input \(channel)").tag(channel)
                    }
                }
                TimelineView(.periodic(from: .now, by: 1.0 / 30)) { _ in
                    ProgressView(value: host.inputLevel) {
                        Text("Input level")
                    }
                }
            }

            HStack {
                if host.isListeningRequested {
                    Button("Stop input", action: host.stop)
                } else {
                    Button("Start input", action: host.start)
                }
                if host.isListeningRequested {
                    switch host.state {
                    case .waitingForUSB, .failed:
                        Button("Retry", action: host.start)
                    default:
                        EmptyView()
                    }
                }
            }
        }
    }
}
