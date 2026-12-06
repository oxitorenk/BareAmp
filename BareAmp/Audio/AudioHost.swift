import AudioKit
import AVFoundation
import Combine
import UIKit

@MainActor
final class AudioHost: AudioHosting {
    @Published private var state: AudioHostState = .waitingForUSB
    private var configuration: RigAudioConfiguration?

    var stateUpdates: AnyPublisher<AudioHostState, Never> {
        $state.eraseToAnyPublisher()
    }

    private let audioKit = AudioEngine()
    private let session = AVAudioSession.sharedInstance()
    private var engine: AVAudioEngine { audioKit.avEngine }
    private let graphs = RigGraphCoordinator<USBInputGraph>()
    private var liveContext: USBContext?
    private var tunerOpen = false
    private var tunerMuted = false
    private var routeTask: Task<Void, Never>?
    private var lastObservation: RouteObservation?
    private var permissionRequested = false
    private var sessionActive = false
    private var inputDiscovery = USBInputDiscovery()
    private var interruption: AudioInterruption = .clear
    private var observers: [NSObjectProtocol] = []

    private struct RouteObservation: Equatable {
        let route: USBAudioRoute
        let availableUSB: [String]
        let permission: USBRecordPermission
        let categoryConfigured: Bool
        let sampleRate: Double
        let bufferDuration: TimeInterval
        let inputChannels: Int
        let outputChannels: Int
        let inputFormat: AVAudioFormat?
        let outputFormat: AVAudioFormat?
    }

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
            case .newDeviceAvailable, .oldDeviceUnavailable, .routeConfigurationChange,
                 .noSuitableRouteForCategory, .override, .categoryChange, .wakeFromSleep:
                Task { @MainActor in self?.refreshRoute() }
            default:
                break
            }
        })
        observers.append(notifications.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine, queue: nil
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshRoute() }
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

    var tunerReading: TunerReading? {
        guard tunerOpen, engine.isRunning, case .active = state else { return nil }
        return graphs.current?.tunerReading
    }

    func setTuner(open: Bool, muted: Bool) {
        tunerOpen = open
        tunerMuted = open && muted
        if case .active = state, liveContext != nil {
            graphs.current?.setTuner(open: open, muted: tunerMuted)
        }
    }

    private func meterLevel(_ decibels: Float?) -> Double {
        guard engine.isRunning, case .active = state, let decibels else { return 0 }
        return Double(min(max(decibels, -60), 0) + 60) / 60
    }

    func start(configuration: RigAudioConfiguration) {
        guard self.configuration == nil else { return }
        self.configuration = configuration
        refreshRoute()
    }

    func retryAudio() {
        guard configuration != nil, state.canRetry, interruption != .inProgress else { return }
        interruption.retryAfterInterruption()
        inputDiscovery = USBInputDiscovery()
        refreshRoute(force: true)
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
        if liveContext == nil {
            refreshRoute(force: true)
        }
    }

    func selectInputChannel(_ selection: USBInputSelection) {
        guard configuration?.input != selection else { return }
        configuration?.input = selection

        // A live matrix update would briefly mix the two inputs.
        refreshRoute(force: true)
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

    func appDidBecomeActive() {
        refreshRoute()
    }

    private var permission: USBRecordPermission {
        switch AVAudioApplication.shared.recordPermission {
        case .undetermined: return .undetermined
        case .granted: return .granted
        default: return .denied
        }
    }

    private var availableUSB: [AVAudioSessionPortDescription] {
        session.availableInputs?.filter { $0.portType == .usbAudio } ?? []
    }

    private func preferredUSB(for selection: USBInputSelection) -> AVAudioSessionPortDescription? {
        let available = availableUSB
        let current = session.currentRoute.inputs
        return available.first { $0.uid == selection.portID }
            ?? (current.count == 1 ? current.first { $0.portType == .usbAudio } : nil)
            ?? available.first
    }

    private var currentRoute: USBAudioRoute {
        let route = session.currentRoute
        let port = { (port: AVAudioSessionPortDescription) in
            USBAudioRoute.Port(id: port.uid, isUSB: port.portType == .usbAudio)
        }
        return USBAudioRoute(inputs: route.inputs.map(port), outputs: route.outputs.map(port))
    }

    private var categoryConfigured: Bool {
        session.category == .playAndRecord && session.mode == .measurement && session.categoryOptions == [.mixWithOthers]
    }

    private var observation: RouteObservation {
        let route = currentRoute
        let permission = permission
        let readFormats = sessionActive && permission == .granted && route.inputID != nil && route.outputID != nil
        return RouteObservation(
            route: route, availableUSB: availableUSB.map(\.uid).sorted(),
            permission: permission, categoryConfigured: categoryConfigured,
            sampleRate: session.sampleRate.isFinite ? session.sampleRate : 0,
            bufferDuration: session.ioBufferDuration, inputChannels: session.inputNumberOfChannels,
            outputChannels: session.outputNumberOfChannels,
            inputFormat: readFormats ? engine.inputNode.outputFormat(forBus: 0) : nil,
            outputFormat: readFormats ? engine.outputNode.outputFormat(forBus: 0) : nil
        )
    }

    private func refreshRoute(force: Bool = false) {
        guard let configuration, interruption.allowsActivation else { return }
        let observed = observation
        if !force {
            if let context = liveContext {
                let preferred = configuration.input.portID.flatMap { id in
                    observed.availableUSB.first { $0 == id }
                }
                if observed.categoryConfigured, engine.isRunning, matches(context),
                   preferred == nil || preferred == context.route.inputID {
                    lastObservation = observed
                    return
                }
            } else if observed == lastObservation {
                let canAskOnForeground = observed.permission == .undetermined && !permissionRequested
                    && UIApplication.shared.applicationState == .active
                    && (!observed.availableUSB.isEmpty || observed.route.inputID != nil)
                guard canAskOnForeground else { return }
            }
        }

        lastObservation = observed
        routeTask?.cancel()
        removeGraph()
        routeTask = Task { [weak self] in
            await self?.prepareRoute()
        }
    }

    private func prepareRoute() async {
        guard !Task.isCancelled, let configuration else { return }
        var preparingObservation: RouteObservation?
        do {
            if !categoryConfigured {
                try session.setCategory(.playAndRecord, mode: .measurement, options: [.mixWithOthers])
            }

            var hasUSBInput = preferredUSB(for: configuration.input) != nil
            // A cold session can see the interface's output before exposing its input.
            // Activate for discovery only; permission and route checks still gate the graph.
            if inputDiscovery.shouldActivate(currentRoute, hasUSBInput: hasUSBInput, sessionActive: sessionActive) {
                try activateSessionIfNeeded()
                hasUSBInput = preferredUSB(for: configuration.input) != nil
            }

            let permissionAction = permission.action(
                hasUSB: hasUSBInput,
                foreground: UIApplication.shared.applicationState == .active, requested: permissionRequested
            )
            switch permissionAction {
            case .waitForUSB:
                settle(.waitingForUSB, releasingSession: true)
                return
            case .waitForPermission:
                settle(.preparing, releasingSession: true)
                return
            case .requestPermission:
                permissionRequested = true
                settle(.preparing, releasingSession: true)
                // The system prompt outlives individual route changes. Recheck the current
                // route when it finishes instead of resuming this preparation.
                Task { [weak self] in
                    _ = await AVAudioApplication.requestRecordPermission()
                    self?.refreshRoute(force: true)
                }
                return
            case .showSettings:
                settle(.permissionDenied, releasingSession: true)
                return
            case .checkRoute:
                break
            }
            try activateSessionIfNeeded()

            // Activation can change the ports, including while unplugging a device.
            guard let usb = preferredUSB(for: configuration.input) else {
                settle(.waitingForUSB, releasingSession: true)
                return
            }

            if currentRoute.inputID != usb.uid {
                try session.setPreferredInput(usb)
            }
            let selectedRoute = currentRoute
            guard selectedRoute.inputID == usb.uid else {
                settle(.waitingForUSB)
                return
            }
            guard let output = selectedRoute.outputID else {
                settle(.waitingForUSBOutput(inputName: usb.portName))
                return
            }

            let inputFormat = engine.inputNode.outputFormat(forBus: 0)
            let outputFormat = engine.outputNode.outputFormat(forBus: 0)
            guard selectedRoute.permitsGraph(
                input: usb.uid, inputChannels: Int(inputFormat.channelCount),
                outputChannels: Int(outputFormat.channelCount), inputRate: inputFormat.sampleRate,
                outputRate: outputFormat.sampleRate, sessionRate: session.sampleRate
            ) else {
                settle(.waitingForUSB)
                return
            }

            // Some interfaces expose loopback channels after their two instrument inputs.
            let instrumentChannels = min(2, Int(inputFormat.channelCount))
            let route = AudioInputRoute(
                inputID: usb.uid, inputName: usb.portName, inputChannels: instrumentChannels,
                selectedChannel: configuration.input.channel(on: usb.uid, instrumentChannels: instrumentChannels),
                sampleRate: session.sampleRate, bufferDuration: session.ioBufferDuration
            )
            let context = USBContext(
                route: route, outputID: output, inputFormat: inputFormat, outputFormat: outputFormat
            )
            state = .preparing
            preparingObservation = observation
            lastObservation = preparingObservation
            try await replaceGraph(for: configuration.amp, in: context)
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            if let preparingObservation, observation != preparingObservation {
                refreshRoute()
            } else {
                fail(error)
            }
        }
    }

    private func settle(_ next: AudioHostState, releasingSession: Bool = false) {
        if releasingSession { deactivateSession() }
        lastObservation = observation
        state = next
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
            guard configuration != nil, interruption.allowsActivation, matches(context) else {
                throw RouteChangedWhilePreparing()
            }

            if let latest = configuration?.amp, latest.definition.id == amp.definition.id {
                candidate.runtime?.apply(latest.values)
            }
            try install(candidate, replacing: previous, in: context)
            liveContext = context
            inputDiscovery = USBInputDiscovery()
            state = .active(context.route)
        }
    }

    private func install(_ candidate: USBInputGraph, replacing previous: USBInputGraph?, in context: USBContext) throws {
        engine.stop()
        previous?.setTuner(open: false, muted: false)
        previous?.disconnect(from: engine)
        do {
            try run(candidate, in: context)
        } catch {
            engine.stop()
            candidate.setTuner(open: false, muted: false)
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
        graph.setTuner(open: tunerOpen, muted: tunerMuted)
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

    private func matches(_ context: USBContext) -> Bool {
        let route = currentRoute
        return categoryConfigured && permission == .granted
            && route.inputID == context.route.inputID && route.outputID == context.outputID
            && session.sampleRate == context.route.sampleRate
            && session.ioBufferDuration == context.route.bufferDuration
            && engine.inputNode.outputFormat(forBus: 0) == context.inputFormat
            && engine.outputNode.outputFormat(forBus: 0) == context.outputFormat
    }

    private func handleInterruption(_ type: AVAudioSession.InterruptionType, options: AVAudioSession.InterruptionOptions) {
        guard configuration != nil else { return }
        switch type {
        case .began:
            interruption.began()
            routeTask?.cancel()
            removeGraph()
            sessionActive = false
            state = .interrupted
        case .ended:
            guard interruption == .inProgress else { return }
            interruption.ended(shouldResume: options.contains(.shouldResume))
            if interruption.allowsActivation {
                refreshRoute(force: true)
            } else {
                state = .resumeRequired
            }
        @unknown default:
            break
        }
    }

    private func fail(_ error: Error) {
        removeGraph()
        if let reason = error as? AmpRuntimeError {
            switch reason {
            case .missingTwinModel, .missingModel:
                settle(.modelUnavailable(error.localizedDescription), releasingSession: true)
            default:
                settle(.failed(error.localizedDescription), releasingSession: true)
            }
        } else {
            settle(.failed(error.localizedDescription, retryable: true), releasingSession: true)
        }
    }

    private func removeGraph() {
        engine.stop()
        graphs.disconnect {
            $0.setTuner(open: false, muted: false)
            $0.disconnect(from: engine)
        }
        liveContext = nil
    }

    private func activateSessionIfNeeded() throws {
        guard !sessionActive else { return }
        try? session.setPreferredSampleRate(48_000)
        try? session.setPreferredIOBufferDuration(128.0 / 48_000)
        try session.setActive(true)
        sessionActive = true
    }

    private func deactivateSession() {
        if sessionActive {
            try? session.setActive(false, options: [.notifyOthersOnDeactivation])
            sessionActive = false
        }
    }
}
