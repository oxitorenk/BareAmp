import SwiftUI

@main
@MainActor
struct BareAmpApp: App {
    @StateObject private var audioHost = AudioHost()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            VStack {
                Text("BareAmp")
                    .accessibilityIdentifier("app-title")

                AudioInputStatusView(host: audioHost)
                    .padding()

                if TwinModel.url() == nil {
                    Text("Twin Clean model unavailable")
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { audioHost.recoverPermissionIfGranted() }
            }
        }
    }
}
