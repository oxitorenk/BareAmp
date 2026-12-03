import SwiftUI

@main
@MainActor
struct BareAmpApp: App {
    private let catalog = Result { try AmpCatalog.production() }

    var body: some Scene {
        WindowGroup {
            switch catalog {
            case let .success(catalog):
                RigRootView(catalog: catalog)
            case let .failure(error):
                Text(error.localizedDescription)
            }
        }
    }
}

private struct RigRootView: View {
    @StateObject private var rig: RigSession
    @Environment(\.scenePhase) private var scenePhase

    @MainActor
    init(catalog: AmpCatalog) {
        #if DEBUG
        let defaults = ProcessInfo.processInfo.environment["BAREAMP_UI_TEST_SETTINGS_SUITE"]
            .flatMap { UserDefaults(suiteName: $0) } ?? .standard
        #else
        let defaults = UserDefaults.standard
        #endif
        _rig = StateObject(wrappedValue: RigSession(
            catalog: catalog, host: AudioHost(), store: SettingsStore(defaults: defaults)
        ))
    }

    var body: some View {
        VStack {
            Text("BareAmp")
                .accessibilityIdentifier("app-title")

            if let amp = rig.selectedAmp {
                Text(amp.name)
            }

            AudioInputStatusView(rig: rig)
                .padding()

            if TwinModel.url() == nil {
                Text("Twin Clean model unavailable")
            }
        }
        .task { rig.start() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: rig.appDidBecomeActive()
            case .background: rig.appDidEnterBackground()
            default: break
            }
        }
    }
}
