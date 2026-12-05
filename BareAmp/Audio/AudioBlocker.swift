enum AudioBlocker: Equatable {
    case connection, output, permission, interrupted, paused, preparing
    case failure(String, retryable: Bool)
    case model(String)
    case catalog(String)

    enum Action: Equatable {
        case openSettings, retry, chooseAmplifier
    }

    static func next(for state: AudioHostState, previous: Self?) -> Self? {
        switch state {
        case .active: return nil
        case .preparing: return previous == nil ? nil : .preparing
        case .waitingForUSB: return .connection
        case .waitingForUSBOutput: return .output
        case .permissionDenied: return .permission
        case .interrupted: return .interrupted
        case .resumeRequired: return .paused
        case let .failed(message, retryable): return .failure(message, retryable: retryable)
        case let .modelUnavailable(message): return .model(message)
        }
    }

    var title: String {
        switch self {
        case .connection: return "Connect an audio interface"
        case .output: return "Select your audio output"
        case .permission: return "Microphone access is off"
        case .interrupted: return "Audio interrupted"
        case .paused: return "Audio paused"
        case .preparing: return "Preparing audio"
        case .failure, .model: return "Audio unavailable"
        case .catalog: return "No amplifier available"
        }
    }

    var message: String? {
        switch self {
        case .connection: return "Connect a USB audio interface to your iPad to play."
        case .output: return "Open Control Center and select your USB audio interface as the output."
        case .permission: return "Allow microphone access in Settings so BareAmp can receive your instrument signal."
        case .interrupted: return "Waiting for the system interruption to end."
        case .paused: return "Retry audio to reconnect your instrument."
        case .preparing: return nil
        case let .failure(message, _), let .model(message), let .catalog(message): return message
        }
    }

    func action(hasAlternative: Bool) -> Action? {
        switch self {
        case .permission: return .openSettings
        case .paused, .failure(_, retryable: true): return .retry
        case .model where hasAlternative: return .chooseAmplifier
        default: return nil
        }
    }
}
