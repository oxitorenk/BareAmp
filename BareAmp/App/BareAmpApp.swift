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
                ZStack {
                    Color(rgb: 0x23251f).ignoresSafeArea()
                    AudioInputStatusView(blocker: .catalog(error.localizedDescription))
                }
                .preferredColorScheme(.dark)
                .statusBarHidden()
            }
        }
    }
}

private struct RigRootView: View {
    @StateObject private var rig: RigSession
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AccessibilityFocusState(for: .voiceOver) private var inputFocused: Bool
    @AccessibilityFocusState(for: .voiceOver) private var tunerFocused: Bool
    @State private var hadBlocker = false
    @State private var hadTuner = false

    private var locksRig: Bool { rig.audioBlocker != nil || rig.tunerOpen }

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
        ZStack {
            rigView
                .blur(radius: locksRig && !reduceTransparency ? 8 : 0)
                .disabled(locksRig)
                .allowsHitTesting(!locksRig)
                .accessibilityHidden(locksRig)

            if locksRig {
                Color.black.opacity(reduceTransparency ? 1 : 0.45)
                    .ignoresSafeArea()
                    .onTapGesture {}
                    .accessibilityHidden(true)
            }
            if let blocker = rig.audioBlocker {
                AudioInputStatusView(
                    blocker: blocker,
                    alternatives: availableAlternatives,
                    pendingAmpID: rig.pendingAmpID,
                    switchError: rig.ampSwitchError,
                    retry: rig.retryAudio,
                    selectAmp: { id in Task { await rig.selectAmp(id, fromBlocker: true) } }
                )
            } else if rig.tunerOpen {
                TunerPanel(rig: rig)
            }
        }
        .task(id: rig.tunerOpen) {
            if rig.tunerOpen {
                hadTuner = true
                tunerFocused = false
            } else if hadTuner {
                hadTuner = false
                await Task.yield()
                if !Task.isCancelled, rig.audioBlocker == nil { tunerFocused = true }
            }
        }
        .task(id: rig.audioBlocker != nil) {
            if rig.audioBlocker != nil {
                hadBlocker = true
                inputFocused = false
            } else if hadBlocker {
                await Task.yield()
                guard !Task.isCancelled else { return }
                inputFocused = true
                hadBlocker = false
            }
        }
        #if DEBUG
        .overlay(alignment: .topTrailing) {
            if TopStripFixture.current == .tuner {
                VStack(spacing: 0) {
                    tunerFixtureButton("Next test route", id: "fixture-next-route", event: TopStripFixture.routeEvent)
                    tunerFixtureButton("Next test reading", id: "fixture-next-reading", event: TopStripFixture.tunerEvent)
                }
                .padding(8)
            } else if TopStripFixture.current?.allowsRouteEvents == true {
                Button("Next test route") {
                    NotificationCenter.default.post(name: TopStripFixture.routeEvent, object: nil)
                }
                .accessibilityIdentifier("fixture-next-route")
                .padding(8)
            }
        }
        #endif
        .background(Color(rgb: 0x23251f).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .task {
            #if DEBUG
            if TopStripFixture.current == .snapshot {
                rig.setAmpParameter(ParameterAddress(blockID: "ts9", parameterID: .enabled), to: .toggle(true))
                rig.setAmpParameter(ParameterAddress(blockID: "spring", parameterID: .mix), to: .number(2))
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

    #if DEBUG
    private func tunerFixtureButton(_ label: String, id: String, event: Notification.Name) -> some View {
        Button {
            NotificationCenter.default.post(name: event, object: nil)
        } label: {
            Color.clear
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
    #endif

    private var availableAlternatives: [AmpDefinition] {
        rig.catalog.amps.filter { amp in
            guard amp.id != rig.selectedAmp?.id,
                  let model = amp.blocks.first(where: { $0.kind == .nam })?.assetPath else { return false }
            #if DEBUG
            if TopStripFixture.current == .missingModel { return true }
            #endif
            return AmpModelResource.url(for: amp, path: model) != nil
        }
    }

    private var rigView: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let top = TopStrip(rig: rig, width: width, inputFocused: $inputFocused, tunerFocused: $tunerFocused)
            let scale = width / 1194
            let framed = rig.selectedAmp?.id == AmpDefinition.twinID
            let fillsCabinet = rig.selectedAmp?.fillsCabinet == true
            let grille = fillsCabinet ? 0 : 137 * scale
            let footer = max(16, 49 * scale - geometry.safeAreaInsets.bottom)
            let face = max(300, geometry.size.height - top.height - grille - footer)
            ScrollView {
                VStack(spacing: 0) {
                    top
                    VStack(spacing: 0) {
                        TwinFaceplate(rig: rig, width: width, height: face, inset: framed ? 40 * scale : 0)
                            .overlay(alignment: .topLeading) {
                                if case .active = rig.state, let error = rig.ampSwitchError {
                                    Text(error)
                                        .font(.callout)
                                        .padding(10)
                                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                                        .padding(.horizontal, 20)
                                        .padding(.top, 10)
                                        .accessibilityIdentifier("amp-switch-error")
                                }
                            }
                        if !fillsCabinet {
                            SilverGrille(scale: max(0.55, scale))
                                .frame(height: grille + (framed ? 40 * scale : 0))
                        }
                    }
                    .overlay {
                        if framed { CabinetFrame(seam: face - 40 * scale, scale: scale) }
                    }
                    Color(rgb: 0x23251f).frame(height: footer)
                }
                .frame(minHeight: geometry.size.height, alignment: .top)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        }
    }

}
