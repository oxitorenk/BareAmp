#if DEBUG
import Combine
import Foundation

@MainActor
enum TopStripFixture: String {
    case controls, failure, snapshot

    static var current: Self? {
        ProcessInfo.processInfo.environment["BAREAMP_TOP_STRIP_FIXTURE"].flatMap(Self.init(rawValue:))
    }

    func catalog() throws -> AmpCatalog {
        let twin = AmpDefinition.twin
        let second = AmpDefinition(id: "fixture-crunch", name: "British Crunch", blocks: twin.blocks, panel: twin.panel)
        return try AmpCatalog(amps: [twin, second])
    }

    func makeHost() -> any AudioHosting {
        FixtureAudioHost(failsSwitch: self == .failure, showsSnapshotLevels: self == .snapshot)
    }
}

@MainActor
private final class FixtureAudioHost: AudioHosting {
    @Published private var state: AudioHostState = .waitingForUSB
    private let failsSwitch: Bool
    private let showsSnapshotLevels: Bool

    var stateUpdates: AnyPublisher<AudioHostState, Never> { $state.eraseToAnyPublisher() }
    var inputLevel: Double { showsSnapshotLevels ? 0.42 : 0 }
    var outputLevel: Double { showsSnapshotLevels ? 0.42 : 0 }

    init(failsSwitch: Bool, showsSnapshotLevels: Bool) {
        self.failsSwitch = failsSwitch
        self.showsSnapshotLevels = showsSnapshotLevels
    }

    func start(configuration: RigAudioConfiguration) {
        showRoute(channel: min(max(configuration.input.channel, 1), 2))
    }

    func stop() { state = .stopped }

    func replaceAmp(with configuration: AmpAudioConfiguration) async throws {
        try await Task.sleep(for: .milliseconds(650))
        if failsSwitch { throw FixtureError.unavailable }
    }

    func selectInputChannel(_ selection: USBInputSelection) {
        showRoute(channel: selection.channel)
    }

    func apply(_ change: RigAudioChange) {}
    func recoverPermissionIfGranted() {}

    private func showRoute(channel: Int) {
        state = .active(AudioInputRoute(
            inputID: "fixture", inputName: "Fixture", inputChannels: 2, selectedChannel: channel,
            sampleRate: 48_000, bufferDuration: 128 / 48_000
        ))
    }

    private enum FixtureError: LocalizedError {
        case unavailable
        var errorDescription: String? { "Amplifier could not load." }
    }
}
#endif
