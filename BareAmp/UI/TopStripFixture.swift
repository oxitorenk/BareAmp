#if DEBUG
import Combine
import Foundation

@MainActor
enum TopStripFixture: String {
    case controls, failure, snapshot, oneInput, denied, interrupted, paused, missingModel
    case tuner, lead, svt
    case activeSingle, waiting, transitions, retryFailure, missingSingle, failedCatalog, emptyCatalog

    static var current: Self? {
        ProcessInfo.processInfo.environment["BAREAMP_TOP_STRIP_FIXTURE"].flatMap(Self.init(rawValue:))
    }

    func catalog() throws -> AmpCatalog {
        switch self {
        case .svt: return try AmpCatalog.production()
        case .lead: return try AmpCatalog.production()
        case .activeSingle, .waiting, .missingSingle: return try AmpCatalog(amps: [.twin])
        case .failedCatalog: throw AmpCatalogError.duplicateAmpID(AmpDefinition.twinID)
        case .emptyCatalog: return try AmpCatalog(amps: [])
        default: return try AmpCatalog(amps: [.twin, BritishCrunch.definition])
        }
    }

    static let tunerEvent = Notification.Name("BareAmp.FixtureTunerEvent")
    static let routeEvent = Notification.Name("BareAmp.FixtureRouteEvent")

    var allowsRouteEvents: Bool { self == .transitions || self == .failure || self == .tuner }

    func makeHost() -> any AudioHosting {
        FixtureAudioHost(fixture: self)
    }
}

@MainActor
private final class FixtureAudioHost: AudioHosting {
    @Published private var state: AudioHostState = .waitingForUSB
    private let fixture: TopStripFixture
    private var routeEvent: AnyCancellable?
    private var channel = 1
    private var tunerEvent: AnyCancellable?
    private(set) var tunerReading: TunerReading?
    private var tunerOpen = false
    private var readingIndex = 0

    var stateUpdates: AnyPublisher<AudioHostState, Never> { $state.eraseToAnyPublisher() }
    var inputLevel: Double { fixture == .snapshot ? 0.42 : 0 }
    var outputLevel: Double { fixture == .snapshot ? 0.42 : 0 }

    init(fixture: TopStripFixture) {
        self.fixture = fixture
        if fixture.allowsRouteEvents {
            routeEvent = NotificationCenter.default.publisher(for: TopStripFixture.routeEvent)
                .sink { [weak self] _ in self?.advanceRoute() }
        }
        if fixture == .tuner {
            tunerEvent = NotificationCenter.default.publisher(for: TopStripFixture.tunerEvent)
                .sink { [weak self] _ in self?.advanceTunerReading() }
        }
    }

    func setTuner(open: Bool, muted: Bool) {
        if open != tunerOpen {
            tunerReading = nil
            readingIndex = 0
        }
        tunerOpen = open
    }

    func start(configuration: RigAudioConfiguration) {
        switch fixture {
        case .denied: state = .permissionDenied
        case .interrupted: state = .interrupted
        case .paused: state = .resumeRequired
        case .missingModel, .missingSingle:
            state = .modelUnavailable("This build needs the model for ’65 Twin Reverb.")
        case .waiting: state = .waitingForUSB
        case .retryFailure: state = .failed("The audio session is busy.", retryable: true)
        default: showRoute(channel: configuration.input.channel(on: "fixture", instrumentChannels: channelCount))
        }
    }

    func retryAudio() {
        if state == .resumeRequired { state = .waitingForUSB }
        if fixture == .retryFailure {
            state = .preparing
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                state = .failed("The audio session is still busy.", retryable: true)
            }
        }
    }

    private var channelCount: Int { fixture == .oneInput ? 1 : 2 }

    func replaceAmp(with configuration: AmpAudioConfiguration) async throws {
        try await Task.sleep(for: .milliseconds(650))
        if fixture == .failure { throw FixtureError.unavailable }
        if fixture == .missingModel { showRoute(channel: channel) }
    }

    func selectInputChannel(_ selection: USBInputSelection) {
        showRoute(channel: selection.channel)
    }

    func apply(_ change: RigAudioChange) {}
    func appDidBecomeActive() {}

    private func advanceTunerReading() {
        guard tunerOpen else { return }
        let readings: [Double?] = [-25, 0, 25, nil]
        tunerReading = readings[readingIndex].map { TunerReading(midi: 40, cents: $0) }
        readingIndex = (readingIndex + 1) % readings.count
    }

    private func advanceRoute() {
        switch state {
        case .active: state = .waitingForUSB
        case .waitingForUSB: state = .preparing
        case .preparing:
            if nextIsOutputBlocker {
                nextIsOutputBlocker = false
                state = .waitingForUSBOutput(inputName: "Fixture")
            } else {
                nextIsOutputBlocker = true
                showRoute(channel: channel)
            }
        case .waitingForUSBOutput: state = .preparing
        default: break
        }
    }

    private var nextIsOutputBlocker = true

    private func showRoute(channel: Int) {
        self.channel = channel
        state = .active(AudioInputRoute(
            inputID: "fixture", inputName: "Fixture", inputChannels: channelCount, selectedChannel: channel,
            sampleRate: 48_000, bufferDuration: 128 / 48_000
        ))
    }

    private enum FixtureError: LocalizedError {
        case unavailable
        var errorDescription: String? { "Amplifier could not load." }
    }
}
#endif
