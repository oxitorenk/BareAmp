import SwiftUI

@main
@MainActor
struct BareAmpApp: App {
    private let catalog = Result {
        #if DEBUG
        if let fixture = TopStripFixture.current { return try fixture.catalog() }
        #endif
        return try AmpCatalog.production()
    }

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
        let fixture = TopStripFixture.current
        let suite = ProcessInfo.processInfo.environment["BAREAMP_UI_TEST_SETTINGS_SUITE"]
            ?? fixture.map { "BareAmp.Fixture.\($0.rawValue)" }
        let defaults = suite.flatMap { UserDefaults(suiteName: $0) } ?? .standard
        #else
        let defaults = UserDefaults.standard
        #endif
        let host: any AudioHosting
        #if DEBUG
        if let fixture { host = fixture.makeHost() }
        else { host = AudioHost() }
        #else
        host = AudioHost()
        #endif
        _rig = StateObject(wrappedValue: RigSession(
            catalog: catalog, host: host, store: SettingsStore(defaults: defaults)
        ))
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let portrait = width < geometry.size.height || width < 700
            let top = TopStrip(rig: rig, width: width, stacked: portrait)
            let scale = width / 1194
            let grille = portrait ? max(64, 100 * scale) : 137 * scale
            let footer = max(16, 49 * scale - geometry.safeAreaInsets.bottom)
            let face = max(300, geometry.size.height - top.height - grille - footer)
            ScrollView {
                VStack(spacing: 0) {
                    top
                    TwinFaceplate(rig: rig, width: width, height: face, stacked: portrait)
                    SilverGrille(scale: max(0.55, scale))
                        .frame(height: grille)
                    Color(rgb: 0x23251f).frame(height: footer)
                }
                .frame(minHeight: geometry.size.height, alignment: .top)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color(rgb: 0x23251f).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .task {
            #if DEBUG
            if TopStripFixture.current == .snapshot {
                rig.setAmpParameter(ParameterAddress(blockID: "ts9", parameterID: .enabled), to: .toggle(true))
                rig.setAmpParameter(ParameterAddress(blockID: "spring", parameterID: .mix), to: .number(2))
                rig.resumeListening()
            }
            #endif
            rig.start()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: rig.appDidBecomeActive()
            case .background: rig.appDidEnterBackground()
            default: break
            }
        }
    }
}
