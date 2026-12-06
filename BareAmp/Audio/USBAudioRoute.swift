struct USBAudioRoute: Equatable {
    struct Port: Equatable {
        let id: String
        let isUSB: Bool
    }

    let inputs: [Port]
    let outputs: [Port]

    var inputID: String? {
        guard inputs.count == 1, inputs[0].isUSB else { return nil }
        return inputs[0].id
    }

    var outputID: String? {
        guard outputs.allSatisfy(\.isUSB) else { return nil }
        return outputs.first?.id
    }

    func permitsGraph(
        input: String, inputChannels: Int, outputChannels: Int,
        inputRate: Double, outputRate: Double, sessionRate: Double
    ) -> Bool {
        inputID == input && outputID != nil && inputChannels > 0 && outputChannels >= 2
            && [inputRate, outputRate, sessionRate].allSatisfy { $0.isFinite && $0 > 0 }
    }
}

struct USBInputDiscovery {
    private var probedOutputID: String?

    mutating func shouldActivate(_ route: USBAudioRoute, hasUSBInput: Bool, sessionActive: Bool) -> Bool {
        let outputID = route.outputID
        if hasUSBInput || outputID != probedOutputID { probedOutputID = nil }
        guard !hasUSBInput, !sessionActive, let outputID, probedOutputID == nil else { return false }
        probedOutputID = outputID
        return true
    }
}

enum USBRecordPermission: Equatable {
    case undetermined, denied, granted

    enum Action: Equatable {
        case waitForUSB, waitForPermission, requestPermission, showSettings, checkRoute
    }

    func action(hasUSB: Bool, foreground: Bool, requested: Bool) -> Action {
        guard hasUSB else { return .waitForUSB }
        switch self {
        case .undetermined: return foreground && !requested ? .requestPermission : .waitForPermission
        case .denied: return .showSettings
        case .granted: return .checkRoute
        }
    }
}
