import AudioKit
import AVFoundation
import Combine

@MainActor
final class AudioHost: AudioHosting {
    @Published private var state: AudioHostState = .waitingForUSB
    private var isListeningRequested = false
    private var configuration: RigAudioConfiguration?

    var stateUpdates: AnyPublisher<AudioHostState, Never> {
        $state.eraseToAnyPublisher()
    }

    private let audioKit = AudioEngine()
    private let session = AVAudioSession.sharedInstance()
    private var engine: AVAudioEngine { audioKit.avEngine }
    private let graphs = RigGraphCoordinator<USBInputGraph>()
    private var liveContext: USBContext?
    private var routeTask: Task<Void, Never>?
    private var sessionActive = false
    private var interruption: AudioInterruption = .clear
    private var observers: [NSObjectProtocol] = []

    private struct USBContext {
        let route: AudioInputRoute
        let outputID: String
        let inputFormat: AVAudioFormat
        let outputFormat: AVAudioFormat
    }

    private struct RouteChangedWhilePreparing: LocalizedError {
        var errorDescription: String? { "USB audio changed. Choose the amplifier again." }
    }

    init() {
        let notifications = NotificationCenter.default
        observers.append(notifications.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: session, queue: nil
        ) { [weak self] notification in
            guard let value = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: value) else { return }
            switch reason {
            case .newDeviceAvailable, .oldDeviceUnavailable, .routeConfigurationChange, .noSuitableRouteForCategory, .override:
                Task { @MainActor in self?.routeChanged(reason) }
            default:
                break
            }
        })
        observers.append(notifications.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine, queue: nil
        ) { [weak self] _ in
            Task { @MainActor in self?.routeChanged(.routeConfigurationChange) }
        })
        observers.append(notifications.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: session, queue: nil
        ) { [weak self] notification in
            guard let value = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: value) else { return }
            let options = AVAudioSession.InterruptionOptions(
                rawValue: notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            )
            Task { @MainActor in self?.handleInterruption(type, options: options) }
        })
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    var inputLevel: Double { meterLevel(graphs.current?.inputPeakDecibels) }
    var outputLevel: Double { meterLevel(graphs.current?.outputPeakDecibels) }

    private func meterLevel(_ decibels: Float?) -> Double {
        guard engine.isRunning, case .active = state, let decibels else { return 0 }
        return Double(min(max(decibels, -60), 0) + 60) / 60
    }

    func start(configuration: RigAudioConfiguration) {
        self.configuration = configuration
        isListeningRequested = true
        interruption.userRequestedListening()
        if interruption.allowsActivation {
            refreshRoute()
        } else {
            state = .interrupted
        }
    }

    func stop() {
        isListeningRequested = false
        routeTask?.cancel()
        removeGraph()
        deactivateSession()
        state = .stopped
    }

    func replaceAmp(with configuration: AmpAudioConfiguration) async throws {
        if liveContext == nil,
           let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1) {
            _ = try await AmpRuntime.prepare(
                definition: configuration.definition, values: configuration.values,
                inputFormat: format, outputFormat: format
            )
        }

        try Task.checkCancellation()
        if let context = liveContext {
            try await replaceGraph(for: configuration, in: context)
        }
        self.configuration?.amp = configuration
        if liveContext == nil, isListeningRequested, interruption.allowsActivation {
            refreshRoute()
        }
    }

    func selectInputChannel(_ selection: USBInputSelection) {
        configuration?.input = selection
        guard case let .active(route) = state,
              route.selectedChannel != selection.channel || route.inputID != selection.portID else { return }

        // A live matrix update interpolates between crosspoints and briefly mixes both inputs.
        refreshRoute()
    }

    func apply(_ change: RigAudioChange) {
        switch change {
        case let .global(command):
            guard configuration?.globals.apply(command) == true,
                  let globals = configuration?.globals else { return }
            graphs.current?.apply(globals)
        case let .ampParameter(address, value):
            configuration?.amp.values[address] = value
            graphs.current?.runtime?.setParameter(address, to: value)
        }
    }

    func recoverPermissionIfGranted() {
        if case .permissionDenied = state, AVAudioApplication.shared.recordPermission == .granted {
            refreshRoute()
        }
    }

    private func routeChanged(_ reason: AVAudioSession.RouteChangeReason) {
        guard isListeningRequested, interruption.allowsActivation else { return }
        switch state {
        case .preparing, .permissionDenied:
            return
        case .waitingForUSB:
            if reason == .noSuitableRouteForCategory { return }
            if reason == .routeConfigurationChange,
               session.currentRoute.inputs.allSatisfy({ $0.portType != .usbAudio }) {
                return
            }
        case .waitingForUSBOutput:
            if session.currentRoute.inputs.contains(where: { $0.portType == .usbAudio }), usbOutput == nil {
                return
            }
        case .active:
            if reason == .routeConfigurationChange,
               let context = liveContext, matches(context), engine.isRunning {
                return
            }
        default:
            break
        }
        refreshRoute()
    }

    private func refreshRoute() {
        guard isListeningRequested, interruption.allowsActivation else { return }
        routeTask?.cancel()
        removeGraph()
        routeTask = Task { [weak self] in
            await self?.prepareRoute()
        }
    }

    private func prepareRoute() async {
        guard !Task.isCancelled else { return }
        state = .preparing
        do {
            let allowed = await AVAudioApplication.requestRecordPermission()
            try Task.checkCancellation()
            guard allowed else {
                state = .permissionDenied
                return
            }

            if !sessionActive {
                try session.setCategory(.playAndRecord, mode: .measurement, options: [.mixWithOthers])
                try? session.setPreferredSampleRate(48_000)
                try? session.setPreferredIOBufferDuration(128.0 / 48_000)
                try session.setActive(true)
                sessionActive = true
            }

            let availableUSB = session.availableInputs?.filter { $0.portType == .usbAudio } ?? []
            let currentUSB = usbInput
            let inputChoice = configuration?.input ?? .firstAvailable
            let preferredUSB = availableUSB.first { $0.uid == inputChoice.portID }
            guard let usb = preferredUSB ?? currentUSB ?? availableUSB.first else {
                deactivateSession()
                state = .waitingForUSB
                return
            }

            if usbInput?.uid != usb.uid {
                try session.setPreferredInput(usb)
            }
            guard usbInput?.uid == usb.uid else {
                state = .waitingForUSB
                return
            }
            guard let output = usbOutput else {
                state = .waitingForUSBOutput(inputName: usb.portName)
                return
            }

            let inputFormat = engine.inputNode.outputFormat(forBus: 0)
            let outputFormat = engine.outputNode.outputFormat(forBus: 0)
            guard inputFormat.channelCount > 0, inputFormat.sampleRate > 0,
                  outputFormat.channelCount >= 2, outputFormat.sampleRate > 0,
                  let amp = configuration?.amp else {
                state = .waitingForUSB
                return
            }

            // BareAmp v1 uses the first two instrument inputs. Some interfaces expose loopback after them.
            let instrumentChannels = min(2, Int(inputFormat.channelCount))
            let selectedChannel = inputChoice.channel(on: usb.uid, instrumentChannels: instrumentChannels)
            let route = AudioInputRoute(
                inputID: usb.uid,
                inputName: usb.portName,
                inputChannels: instrumentChannels,
                selectedChannel: selectedChannel,
                sampleRate: session.sampleRate,
                bufferDuration: session.ioBufferDuration
            )
            let context = USBContext(
                route: route, outputID: output.uid, inputFormat: inputFormat, outputFormat: outputFormat
            )
            try await replaceGraph(for: amp, in: context)
        } catch is RouteChangedWhilePreparing {
            state = .waitingForUSB
            refreshRoute()
        } catch is CancellationError {
            return
        } catch {
            fail(error)
        }
    }

    private func replaceGraph(for amp: AmpAudioConfiguration, in context: USBContext) async throws {
        try await graphs.replace {
            guard let input = AVAudioFormat(standardFormatWithSampleRate: context.inputFormat.sampleRate, channels: 1),
                  let output = AVAudioFormat(standardFormatWithSampleRate: context.outputFormat.sampleRate, channels: 1) else {
                throw AudioUnitFailure(operation: "Prepare mono rig formats", status: kAudioUnitErr_FormatNotSupported)
            }

            let runtime = try await AmpRuntime.prepare(
                definition: amp.definition, values: amp.values, inputFormat: input, outputFormat: output
            )
            return try await USBInputGraph(
                inputFormat: context.inputFormat, outputSampleRate: output.sampleRate, runtime: runtime
            )
        } install: { candidate, previous in
            guard isListeningRequested, interruption.allowsActivation, matches(context) else {
                throw RouteChangedWhilePreparing()
            }

            if let latest = configuration?.amp, latest.definition.id == amp.definition.id {
                candidate.runtime?.apply(latest.values)
            }
            try install(candidate, replacing: previous, in: context)
            liveContext = context
            state = .active(context.route)
        }
    }

    private func install(_ candidate: USBInputGraph, replacing previous: USBInputGraph?, in context: USBContext) throws {
        engine.stop()
        previous?.disconnect(from: engine)
        do {
            try run(candidate, in: context)
        } catch {
            engine.stop()
            candidate.disconnect(from: engine)
            if let previous, matches(context) {
                do {
                    try run(previous, in: context)
                } catch {
                    fail(error)
                }
            } else {
                removeGraph()
            }
            throw error
        }
    }

    private func run(_ graph: USBInputGraph, in context: USBContext) throws {
        guard matches(context) else { throw RouteChangedWhilePreparing() }
        if let globals = configuration?.globals { graph.apply(globals) }
        graph.connect(in: engine, source: engine.inputNode)
        engine.prepare()
        try graph.prepare(channel: context.route.selectedChannel)
        guard matches(context) else { throw RouteChangedWhilePreparing() }
        try engine.start()
        guard matches(context) else {
            engine.stop()
            throw RouteChangedWhilePreparing()
        }
    }

    private var usbInput: AVAudioSessionPortDescription? {
        let inputs = session.currentRoute.inputs
        guard inputs.count == 1, inputs[0].portType == .usbAudio else { return nil }
        return inputs[0]
    }

    private var usbOutput: AVAudioSessionPortDescription? {
        let outputs = session.currentRoute.outputs
        guard outputs.allSatisfy({ $0.portType == .usbAudio }) else { return nil }
        return outputs.first
    }

    private func matches(_ context: USBContext) -> Bool {
        usbInput?.uid == context.route.inputID
            && usbOutput?.uid == context.outputID
            && session.sampleRate == context.route.sampleRate
            && session.ioBufferDuration == context.route.bufferDuration
            && engine.inputNode.outputFormat(forBus: 0) == context.inputFormat
            && engine.outputNode.outputFormat(forBus: 0) == context.outputFormat
    }

    private func handleInterruption(_ type: AVAudioSession.InterruptionType, options: AVAudioSession.InterruptionOptions) {
        switch type {
        case .began:
            interruption.began()
            routeTask?.cancel()
            removeGraph()
            sessionActive = false
            if isListeningRequested { state = .interrupted }
        case .ended:
            guard interruption == .inProgress else { return }
            interruption.ended(shouldResume: options.contains(.shouldResume))
            guard isListeningRequested else { return }
            if interruption.allowsActivation {
                refreshRoute()
            } else {
                state = .resumeRequired
            }
        @unknown default:
            break
        }
    }

    private func fail(_ error: Error) {
        removeGraph()
        deactivateSession()
        state = .failed(error.localizedDescription)
    }

    private func removeGraph() {
        engine.stop()
        graphs.disconnect { $0.disconnect(from: engine) }
        liveContext = nil
    }

    private func deactivateSession() {
        if sessionActive {
            try? session.setActive(false, options: [.notifyOthersOnDeactivation])
            sessionActive = false
        }
    }
}
