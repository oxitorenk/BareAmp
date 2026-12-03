import SwiftUI

struct AudioInputStatusView: View {
    @ObservedObject var rig: RigSession
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch rig.state {
            case .stopped:
                Text("USB input stopped")
            case .preparing:
                ProgressView("Preparing audio")
            case .waitingForUSB:
                Text("Waiting for USB input")
            case let .waitingForUSBOutput(inputName):
                Text("USB input: \(inputName)")
                Text("Select a USB audio output in Control Center, then retry.")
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
                    get: { route.selectedChannel },
                    set: { rig.selectInputChannel($0) }
                )) {
                    ForEach(1...route.inputChannels, id: \.self) { channel in
                        Text("Input \(channel)").tag(channel)
                    }
                }
            }

            trim("Input trim", value: rig.globals.inputGainDB, command: GlobalCommand.inputGainDB)
            trim("Output trim", value: rig.globals.outputGainDB, command: GlobalCommand.outputGainDB)

            TimelineView(.periodic(from: .now, by: 1.0 / 30)) { _ in
                VStack(alignment: .leading) {
                    ProgressView("Input level", value: rig.inputLevel)
                    ProgressView("Output level", value: rig.outputLevel)
                }
            }

            HStack {
                if rig.isListeningRequested {
                    Button("Stop input", action: rig.stopListening)
                } else {
                    Button("Start input", action: rig.resumeListening)
                }
                if rig.isListeningRequested {
                    switch rig.state {
                    case .waitingForUSB, .waitingForUSBOutput, .failed, .interrupted:
                        Button("Retry", action: rig.resumeListening)
                    default:
                        EmptyView()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func trim(_ title: String, value: Double, command: @escaping (Double) -> GlobalCommand) -> some View {
        if case let .number(_, range, step) = GlobalSettings.trim {
            HStack {
                Text(title)
                Slider(
                    value: Binding(get: { value }, set: { rig.setGlobal(command($0)) }),
                    in: range, step: step
                ) {
                    Text(title)
                } onEditingChanged: { editing in
                    if !editing { rig.finishParameterEdit() }
                }
                Text(GlobalSettings.trim.displayText(for: .number(value)) ?? "")
                    .monospacedDigit()
                    .accessibilityHidden(true)
            }
        }
    }
}
