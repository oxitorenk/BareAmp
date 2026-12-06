import Combine
import Foundation

struct AudioInputRoute: Equatable {
    let inputID: String
    let inputName: String
    let inputChannels: Int
    let selectedChannel: Int
    let sampleRate: Double
    let bufferDuration: TimeInterval
}

enum AudioHostState: Equatable {
    case preparing
    case waitingForUSB
    case waitingForUSBOutput(inputName: String)
    case permissionDenied
    case interrupted
    case resumeRequired
    case active(AudioInputRoute)
    case modelUnavailable(String)
    case failed(String, retryable: Bool = false)

    var canRetry: Bool {
        switch self {
        case .resumeRequired, .failed(_, retryable: true): return true
        default: return false
        }
    }
}

struct AmpAudioConfiguration {
    let definition: AmpDefinition
    var values: [ParameterAddress: ParameterValue]
}

struct RigAudioConfiguration {
    var amp: AmpAudioConfiguration
    var input: USBInputSelection
    var globals: GlobalSettings
}

enum RigAudioChange {
    case global(GlobalCommand)
    case ampParameter(ParameterAddress, ParameterValue)
}

@MainActor
protocol AudioHosting: AnyObject {
    var stateUpdates: AnyPublisher<AudioHostState, Never> { get }
    var inputLevel: Double { get }
    var outputLevel: Double { get }

    var tunerReading: TunerReading? { get }
    func setTuner(open: Bool, muted: Bool)

    func start(configuration: RigAudioConfiguration)
    func retryAudio()
    /// Keep the previous rig until this operation succeeds. Check cancellation before committing a replacement.
    func replaceAmp(with configuration: AmpAudioConfiguration) async throws
    func selectInputChannel(_ selection: USBInputSelection)
    func apply(_ change: RigAudioChange)
    func appDidBecomeActive()
}

extension AudioHosting {
    var tunerReading: TunerReading? { nil }
    func setTuner(open: Bool, muted: Bool) {}
}
