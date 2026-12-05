#if DEBUG
import Combine
import Foundation

@MainActor
enum TopStripFixture: String {
    case controls, failure, snapshot, oneInput, denied, interrupted, paused, missingModel

    static var current: Self? {
        ProcessInfo.processInfo.environment["BAREAMP_TOP_STRIP_FIXTURE"].flatMap(Self.init(rawValue:))
    }

    func catalog() throws -> AmpCatalog {
        try AmpCatalog(amps: [.twin, BritishCrunch.definition])
    }

    func makeHost() -> any AudioHosting {
        FixtureAudioHost(fixture: self)
    }
}

@MainActor
private final class FixtureAudioHost: AudioHosting {
    @Published private var state: AudioHostState = .waitingForUSB
    private let fixture: TopStripFixture

    var stateUpdates: AnyPublisher<AudioHostState, Never> { $state.eraseToAnyPublisher() }
    var inputLevel: Double { fixture == .snapshot ? 0.42 : 0 }
    var outputLevel: Double { fixture == .snapshot ? 0.42 : 0 }

    init(fixture: TopStripFixture) {
        self.fixture = fixture
    }

    func start(configuration: RigAudioConfiguration) {
        switch fixture {
        case .denied: state = .permissionDenied
        case .interrupted: state = .interrupted
        case .paused: state = .resumeRequired
        case .missingModel: state = .failed("Twin model unavailable.")
        default: showRoute(channel: configuration.input.channel(on: "fixture", instrumentChannels: channelCount))
        }
    }

    func retryAudio() {
        if state == .resumeRequired { state = .waitingForUSB }
    }

    private var channelCount: Int { fixture == .oneInput ? 1 : 2 }

    func replaceAmp(with configuration: AmpAudioConfiguration) async throws {
        try await Task.sleep(for: .milliseconds(650))
        if fixture == .failure { throw FixtureError.unavailable }
    }

    func selectInputChannel(_ selection: USBInputSelection) {
        showRoute(channel: selection.channel)
    }

    func apply(_ change: RigAudioChange) {}
    func appDidBecomeActive() {}

    private func showRoute(channel: Int) {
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
