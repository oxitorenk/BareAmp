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
    private var graph: USBInputGraph?
    private var routeTask: Task<Void, Never>?
    private var sessionActive = false
    private var interrupted = false
    private var observers: [NSObjectProtocol] = []

    init() {
        let notifications = NotificationCenter.default
        observers.append(notifications.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: session, queue: nil
        ) { [weak self] notification in
            guard let value = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: value) else { return }
            switch reason {
            case .newDeviceAvailable, .oldDeviceUnavailable, .routeConfigurationChange, .noSuitableRouteForCategory:
                Task { @MainActor in self?.routeChanged(reason) }
            default:
                break
            }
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

    var inputLevel: Double {
        guard let graph else { return 0 }
        return Double(min(max(graph.peakDecibels + 80, 0), 80)) / 80
    }

    func start(configuration: RigAudioConfiguration) {
        self.configuration = configuration
        isListeningRequested = true
        refreshRoute()
    }

    func stop() {
        isListeningRequested = false
        routeTask?.cancel()
        removeGraph()
        deactivateSession()
        state = .stopped
    }

    func replaceAmp(with configuration: AmpAudioConfiguration) async throws {
        try Task.checkCancellation()
        self.configuration?.amp = configuration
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
            configuration?.globals.apply(command)
        case let .ampParameter(address, value):
            configuration?.amp.values[address] = value
        }
    }

    func recoverPermissionIfGranted() {
        if case .permissionDenied = state, AVAudioApplication.shared.recordPermission == .granted {
            refreshRoute()
        }
    }

    private func routeChanged(_ reason: AVAudioSession.RouteChangeReason) {
        guard isListeningRequested, !interrupted else { return }
        switch state {
        case .preparing, .permissionDenied:
            return
        case .waitingForUSB:
            if reason == .noSuitableRouteForCategory { return }
            if reason == .routeConfigurationChange,
               session.currentRoute.inputs.allSatisfy({ $0.portType != .usbAudio }) {
                return
            }
        case let .active(route):
            if reason == .routeConfigurationChange,
               session.currentRoute.inputs.first?.uid == route.inputID,
               session.sampleRate == route.sampleRate,
               session.ioBufferDuration == route.bufferDuration,
               engine.isRunning {
                return
            }
        default:
            break
        }
        refreshRoute()
    }

    private func refreshRoute() {
        guard !interrupted else { return }
        routeTask?.cancel()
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

            removeGraph()
            if !sessionActive {
                try session.setCategory(.playAndRecord, mode: .measurement, options: [.mixWithOthers])
                try? session.setPreferredSampleRate(48_000)
                try? session.setPreferredIOBufferDuration(128.0 / 48_000)
                try session.setActive(true)
                sessionActive = true
            }

            let availableUSB = session.availableInputs?.filter { $0.portType == .usbAudio } ?? []
            let currentUSB = session.currentRoute.inputs.first { $0.portType == .usbAudio }
            let inputChoice = configuration?.input ?? .firstAvailable
            let preferredUSB = availableUSB.first { $0.uid == inputChoice.portID }
            guard let usb = preferredUSB ?? currentUSB ?? availableUSB.first else {
                deactivateSession()
                state = .waitingForUSB
                return
            }

            if session.currentRoute.inputs.first?.uid != usb.uid {
                try session.setPreferredInput(usb)
            }
            guard session.currentRoute.inputs.first?.uid == usb.uid else {
                state = .waitingForUSB
                return
            }

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.channelCount > 0, format.sampleRate > 0 else {
                state = .waitingForUSB
                return
            }

            let candidate = try await USBInputGraph(engine: engine, source: input, inputFormat: format)
            graph = candidate
            let currentFormat = input.outputFormat(forBus: 0)
            guard session.currentRoute.inputs.first?.uid == usb.uid,
                  currentFormat.channelCount == format.channelCount,
                  currentFormat.sampleRate == format.sampleRate else {
                removeGraph()
                state = .waitingForUSB
                refreshRoute()
                return
            }

            let selectedChannel = (inputChoice.portID == nil || inputChoice.portID == usb.uid)
                && (1...Int(format.channelCount)).contains(inputChoice.channel) ? inputChoice.channel : 1
            let route = AudioInputRoute(
                inputID: usb.uid,
                inputName: usb.portName,
                inputChannels: Int(format.channelCount),
                selectedChannel: selectedChannel,
                sampleRate: session.sampleRate,
                bufferDuration: session.ioBufferDuration
            )
            engine.prepare()
            try candidate.prepare(channel: selectedChannel)
            try engine.start()
            state = .active(route)
        } catch is CancellationError {
            return
        } catch {
            fail(error)
        }
    }

    private func handleInterruption(_ type: AVAudioSession.InterruptionType, options: AVAudioSession.InterruptionOptions) {
        switch type {
        case .began:
            interrupted = true
            routeTask?.cancel()
            removeGraph()
            sessionActive = false
            if isListeningRequested { state = .interrupted }
        case .ended:
            interrupted = false
            if isListeningRequested, options.contains(.shouldResume) {
                refreshRoute()
            } else if isListeningRequested {
                stop()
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
        graph?.disconnect(from: engine)
        graph = nil
    }

    private func deactivateSession() {
        if sessionActive {
            try? session.setActive(false, options: [.notifyOthersOnDeactivation])
            sessionActive = false
        }
    }
}
