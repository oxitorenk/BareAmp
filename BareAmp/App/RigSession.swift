import Combine
import Foundation

@MainActor
final class RigSession: ObservableObject {
    let catalog: AmpCatalog
    @Published private var settings: RigSettings
    @Published private(set) var state: AudioHostState = .waitingForUSB
    @Published private(set) var audioBlocker: AudioBlocker?
    @Published private(set) var tunerOpen = false
    @Published private(set) var tunerMuted = false
    @Published private(set) var tunerReading: TunerReading?
    @Published private(set) var ampSwitchError: String?
    @Published private(set) var pendingAmpID: String?

    private let host: any AudioHosting
    private let store: SettingsStore
    private var stateSubscription: AnyCancellable?
    private var tunerDisplayTask: Task<Void, Never>?
    private var selectionTask: Task<Void, Never>?
    private var selectionGeneration: UInt64 = 0
    private var didStart = false

    init(catalog: AmpCatalog, host: any AudioHosting, store: SettingsStore = SettingsStore()) {
        self.catalog = catalog
        self.host = host
        self.store = store
        settings = Self.restore(store.load(), in: catalog)

        stateSubscription = host.stateUpdates.sink { [weak self] update in
            guard let self, self.didStart else { return }
            let next = AudioBlocker.next(for: update, previous: self.audioBlocker)
            if self.audioBlocker != next {
                self.ampSwitchError = nil
                self.audioBlocker = next
            }
            self.state = update
            if next != nil { self.closeTuner() }
            else if case .preparing = update { self.tunerReading = nil }
        }
    }

    var selectedAmp: AmpDefinition? {
        settings.ampID.flatMap { catalog.amp(id: $0) }
    }

    var globals: GlobalSettings { settings.globals }
    var rememberedInput: USBInputSelection { settings.usbInput }
    var inputLevel: Double { host.inputLevel }
    var outputLevel: Double { host.outputLevel }

    func start() {
        guard !didStart else { return }
        didStart = true
        startAudio()
    }

    var canOpenTuner: Bool {
        if case .active = state { return audioBlocker == nil }
        return false
    }

    func openTuner() {
        guard canOpenTuner, !tunerOpen else { return }
        tunerReading = nil
        tunerMuted = false
        tunerOpen = true
        host.setTuner(open: true, muted: false)
        tunerDisplayTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(34))
                guard !Task.isCancelled, let self, self.tunerOpen else { return }
                let reading = self.host.tunerReading
                if reading != self.tunerReading { self.tunerReading = reading }
            }
        }
    }

    func toggleTunerMute() {
        guard tunerOpen, canOpenTuner else { return }
        tunerMuted.toggle()
        host.setTuner(open: true, muted: tunerMuted)
    }

    func closeTuner() {
        guard tunerOpen else { return }
        tunerDisplayTask?.cancel()
        tunerDisplayTask = nil
        host.setTuner(open: false, muted: false)
        tunerReading = nil
        tunerMuted = false
        tunerOpen = false
    }

    func retryAudio() {
        guard state.canRetry, audioBlocker?.action(hasAlternative: false) == .retry else { return }
        audioBlocker = .preparing
        host.retryAudio()
    }

    func selectAmp(_ id: String, fromBlocker: Bool = false) async {
        let originatingBlocker = audioBlocker
        if fromBlocker {
            guard case .model? = originatingBlocker, pendingAmpID == nil else { return }
        } else if originatingBlocker != nil || tunerOpen {
            return
        }
        guard let amp = catalog.amp(id: id) else { return }
        selectionGeneration &+= 1
        let generation = selectionGeneration
        selectionTask?.cancel()
        ampSwitchError = nil
        pendingAmpID = nil
        guard id != selectedAmp?.id else { return }
        pendingAmpID = id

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
                guard self.audioBlocker == originatingBlocker else { return }
                self.ampSwitchError = error.localizedDescription
            }
        }
        selectionTask = task
        await task.value
        if generation == selectionGeneration { pendingAmpID = nil }
    }

    func selectInputChannel(_ channel: Int) {
        guard !tunerOpen, case let .active(route) = state, channel > 0,
              channel <= route.inputChannels, channel != route.selectedChannel else { return }
        let selection = USBInputSelection(portID: route.inputID, channel: channel)
        guard selection != settings.usbInput else { return }

        settings.usbInput = selection
        host.selectInputChannel(selection)
        store.save(settings)
    }

    func setGlobal(_ command: GlobalCommand) {
        guard settings.globals.apply(command) else { return }
        if didStart { host.apply(.global(command)) }
    }

    func ampParameter(at address: ParameterAddress) -> ParameterValue? {
        guard let id = selectedAmp?.id else { return nil }
        return settings.ampValues[id]?[address.blockID]?[address.parameterID.rawValue]
    }

    func setAmpParameter(_ address: ParameterAddress, to value: ParameterValue) {
        guard let amp = selectedAmp, amp.parameter(at: address)?.accepts(value) == true else { return }

        settings.ampValues[amp.id, default: [:]][address.blockID, default: [:]][address.parameterID.rawValue] = value
        if didStart { host.apply(.ampParameter(address, value)) }
    }

    func finishParameterEdit() {
        store.save(settings)
    }

    func appDidEnterBackground() {
        closeTuner()
        store.save(settings)
    }

    func appDidBecomeActive() {
        if didStart { host.appDidBecomeActive() }
    }

    private func startAudio() {
        guard let amp = selectedAmp else {
            audioBlocker = .catalog("There are no amplifiers in the catalog.")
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
