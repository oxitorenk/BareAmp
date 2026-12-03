import SwiftUI

struct AudioInputStatusView: View {
    @ObservedObject var rig: RigSession
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let error = rig.ampSwitchError {
                Text(error).accessibilityIdentifier("amp-switch-error")
            }
            switch rig.state {
            case .stopped:
                Text("Listening stopped.")
            case .preparing:
                ProgressView("Preparing audio")
            case .waitingForUSB:
                Text("Connect a USB audio interface.")
                if rig.isListeningRequested { retry }
            case .waitingForUSBOutput:
                Text("Select USB audio output in Control Center.")
                if rig.isListeningRequested { retry }
            case .permissionDenied:
                Text("Allow microphone access for instrument input.")
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            case .interrupted:
                Text("Audio interrupted.")
                if rig.isListeningRequested { retry }
            case let .failed(message):
                Text(message)
                if rig.isListeningRequested { retry }
            case .active:
                EmptyView()
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var retry: some View {
        Button("Retry audio", action: rig.resumeListening)
    }
}
