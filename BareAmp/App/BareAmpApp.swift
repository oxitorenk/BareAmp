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
        ScrollView {
            VStack {
                Text("BareAmp")
                    .accessibilityIdentifier("app-title")

                if let amp = rig.selectedAmp {
                    Text(amp.name)
                }

                AudioInputStatusView(rig: rig)
                    .padding()

                if !rig.hasSelectedModel {
                    Text("Twin Clean model unavailable")
                }

                if let amp = rig.selectedAmp, case let .standard(groups) = amp.panel {
                    ForEach(groups.indices, id: \.self) { index in
                        let group = groups[index]
                        GroupBox(group.label) {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96))], alignment: .leading) {
                                ForEach(group.controls, id: \.address) { control in
                                    AmpParameterControl(rig: rig, control: control)
                                }
                            }
                        }
                    }
                }
            }
            .padding()
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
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

private struct AmpParameterControl: View {
    @ObservedObject var rig: RigSession
    let control: AmpControl

    var body: some View {
        let address = control.address
        if let definition = rig.selectedAmp?.parameter(at: address),
           let value = rig.ampParameter(at: address) {
            switch (definition, value) {
            case (.toggle, let .toggle(enabled)):
                Toggle(control.label, isOn: Binding(
                    get: { enabled },
                    set: { value in
                        rig.setAmpParameter(address, to: .toggle(value))
                        rig.finishParameterEdit()
                    }
                ))
                .accessibilityIdentifier("toggle-\(address.blockID)-\(address.parameterID.rawValue)")
            case (let .number(_, range, step), let .number(number)):
                if case let .number(defaultValue)? = rig.selectedAmp?.blocks
                    .first(where: { $0.id == address.blockID })?.initialValues[address.parameterID] {
                    RotaryKnob(
                        title: control.label,
                        scale: RotaryScale(range: range, step: step, defaultValue: defaultValue),
                        value: Binding(
                            get: {
                                if case let .number(value)? = rig.ampParameter(at: address) { return value }
                                return number
                            },
                            set: { rig.setAmpParameter(address, to: .number($0)) }
                        ),
                        formatted: { definition.displayText(for: .number($0)) ?? "" },
                        finishEdit: rig.finishParameterEdit
                    )
                    .accessibilityIdentifier("knob-\(address.blockID)-\(address.parameterID.rawValue)")
                }
            default:
                EmptyView()
            }
        }
    }
}
