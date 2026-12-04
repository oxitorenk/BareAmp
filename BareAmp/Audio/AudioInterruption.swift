enum AudioInterruption {
    case clear
    case inProgress
    case awaitingUser

    var allowsActivation: Bool { self == .clear }

    mutating func began() {
        self = .inProgress
    }

    mutating func ended(shouldResume: Bool) {
        guard self == .inProgress else { return }
        self = shouldResume ? .clear : .awaitingUser
    }

    mutating func userRequestedListening() {
        if self == .awaitingUser { self = .clear }
    }
}
