import Combine
import Foundation

@MainActor
final class RigSession: ObservableObject {
    let catalog: AmpCatalog
    @Published private var settings: RigSettings
    @Published private(set) var state: AudioHostState = .waitingForUSB
    @Published private(set) var ampSwitchError: String?

    private let host: any AudioHosting
    private let store: SettingsStore
    private var stateSubscription: AnyCancellable?
    private var selectionTask: Task<Void, Never>?
    private var selectionGeneration: UInt64 = 0
    private var didStart = false

    init(catalog: AmpCatalog, host: any AudioHosting, store: SettingsStore = SettingsStore()) {
        self.catalog = catalog
        self.host = host
        self.store = store
        settings = Self.restore(store.load(), in: catalog)

        if settings.listeningEnabled == false {
            state = .stopped
        }
        stateSubscription = host.stateUpdates.sink { [weak self] update in
            guard let self, self.didStart, self.isListeningRequested else { return }
            self.state = update
        }
    }

    var selectedAmp: AmpDefinition? {
        settings.ampID.flatMap { catalog.amp(id: $0) }
    }

    var hasSelectedModel: Bool {
        guard let amp = selectedAmp,
              let path = amp.blocks.first(where: { $0.kind == .nam })?.assetPath else { return false }
        return AmpModelResource.url(for: amp, path: path) != nil
    }

    var globals: GlobalSettings { settings.globals }
    var rememberedInput: USBInputSelection { settings.usbInput }
    var isListeningRequested: Bool { settings.listeningEnabled == true }
    var inputLevel: Double { host.inputLevel }
    var outputLevel: Double { host.outputLevel }

    func start() {
        guard !didStart else { return }
        didStart = true
        if isListeningRequested { startAudio() }
    }

    func stopListening() {
        settings.listeningEnabled = false
        state = .stopped
        host.stop()
        store.save(settings)
    }

    func resumeListening() {
        didStart = true
        settings.listeningEnabled = true
        store.save(settings)
        startAudio()
    }

    func selectAmp(_ id: String) async {
        guard let amp = catalog.amp(id: id) else { return }
        selectionGeneration &+= 1
        let generation = selectionGeneration
        selectionTask?.cancel()
        ampSwitchError = nil
        guard id != selectedAmp?.id else { return }

        let configuration = audioConfiguration(for: amp)
        let task = Task { [weak self, host] in
            do {
                try await host.replaceAmp(with: configuration)
                guard let self, !Task.isCancelled, generation == self.selectionGeneration else { return }
                self.settings.ampID = id
                self.store.save(self.settings)
            } catch is CancellationError {
                return
            } catch {
                guard let self, !Task.isCancelled, generation == self.selectionGeneration else { return }
                self.ampSwitchError = error.localizedDescription
            }
        }
        selectionTask = task
        await task.value
    }

    func selectInputChannel(_ channel: Int) {
        guard case let .active(route) = state, (1...route.inputChannels).contains(channel) else { return }
        let selection = USBInputSelection(portID: route.inputID, channel: channel)
        guard selection != settings.usbInput else { return }

        settings.usbInput = selection
        host.selectInputChannel(selection)
        store.save(settings)
    }

    func setGlobal(_ command: GlobalCommand) {
        guard settings.globals.apply(command) else { return }
        if isListeningRequested { host.apply(.global(command)) }
    }

    func ampParameter(at address: ParameterAddress) -> ParameterValue? {
        guard let id = selectedAmp?.id else { return nil }
        return settings.ampValues[id]?[address.blockID]?[address.parameterID.rawValue]
    }

    func setAmpParameter(_ address: ParameterAddress, to value: ParameterValue) {
        guard let amp = selectedAmp, amp.parameter(at: address)?.accepts(value) == true else { return }

        settings.ampValues[amp.id, default: [:]][address.blockID, default: [:]][address.parameterID.rawValue] = value
        if isListeningRequested { host.apply(.ampParameter(address, value)) }
    }

    func finishParameterEdit() {
        store.save(settings)
    }

    func appDidEnterBackground() {
        store.save(settings)
    }

    func appDidBecomeActive() {
        if isListeningRequested { host.recoverPermissionIfGranted() }
    }

    private func startAudio() {
        guard let amp = selectedAmp else {
            state = .failed("No amplifier is available.")
            return
        }

        host.start(configuration: RigAudioConfiguration(
            amp: audioConfiguration(for: amp), input: settings.usbInput, globals: settings.globals
        ))
    }

    private func audioConfiguration(for amp: AmpDefinition) -> AmpAudioConfiguration {
        var values: [ParameterAddress: ParameterValue] = [:]
        for block in amp.blocks {
            for (parameterID, fallback) in block.initialValues {
                let address = ParameterAddress(blockID: block.id, parameterID: parameterID)
                values[address] = settings.ampValues[amp.id]?[block.id]?[parameterID.rawValue] ?? fallback
            }
        }
        return AmpAudioConfiguration(definition: amp, values: values)
    }

    private static func restore(_ saved: RigSettings, in catalog: AmpCatalog) -> RigSettings {
        var restored = saved
        let lastAmp = saved.ampID.flatMap { catalog.amp(id: $0) }
        restored.ampID = lastAmp?.id ?? catalog.amps.first?.id
        restored.ampValues = [:]

        for amp in catalog.amps {
            for block in amp.blocks {
                for (id, fallback) in block.initialValues {
                    let value = saved.ampValues[amp.id]?[block.id]?[id.rawValue]
                    let valid = value.flatMap { block.kind.parameters[id]?.accepts($0) == true ? $0 : nil }
                    restored.ampValues[amp.id, default: [:]][block.id, default: [:]][id.rawValue] = valid ?? fallback
                }
            }
        }
        return restored
    }
}
