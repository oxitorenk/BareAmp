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

            if let drive = rig.selectedAmp?.blocks.first(where: { $0.kind == .ts9 }) {
                TS9ControlsView(rig: rig, block: drive)
                    .padding(.horizontal)
            }

            if let spring = rig.selectedAmp?.blocks.first(where: { $0.kind == .spring }) {
                GroupBox("Spring") {
                    AmpParameterSlider(rig: rig, block: spring, id: .mix, title: "Mix")
                }
                .padding(.horizontal)
            }

            if !rig.hasSelectedModel {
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

private struct TS9ControlsView: View {
    @ObservedObject var rig: RigSession
    let block: BlockDefinition

    var body: some View {
        GroupBox("TS-9") {
            let enabled = ParameterAddress(blockID: block.id, parameterID: .enabled)
            Toggle("Overdrive", isOn: Binding(
                get: { rig.ampParameter(at: enabled) == .toggle(true) },
                set: { value in
                    rig.setAmpParameter(enabled, to: .toggle(value))
                    rig.finishParameterEdit()
                }
            ))
            AmpParameterSlider(rig: rig, block: block, id: .drive, title: "Drive")
            AmpParameterSlider(rig: rig, block: block, id: .level, title: "Level")
        }
    }
}

private struct AmpParameterSlider: View {
    @ObservedObject var rig: RigSession
    let block: BlockDefinition
    let id: ParameterID
    let title: String

    var body: some View {
        let address = ParameterAddress(blockID: block.id, parameterID: id)
        if let definition = block.kind.parameters[id],
           case let .number(_, range, step) = definition,
           case let .number(value)? = rig.ampParameter(at: address) {
            HStack {
                Text(title)
                Slider(
                    value: Binding(get: { value }, set: { rig.setAmpParameter(address, to: .number($0)) }),
                    in: range, step: step
                ) {
                    Text(title)
                } onEditingChanged: { editing in
                    if !editing { rig.finishParameterEdit() }
                }
                Text(definition.displayText(for: .number(value)) ?? "")
                    .monospacedDigit()
                    .accessibilityHidden(true)
            }
        }
    }
}
