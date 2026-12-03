import Foundation

struct SettingsStore {
    static let payloadKey = "BareAmp.rigSettings"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> RigSettings {
        guard let data = defaults.data(forKey: Self.payloadKey),
              let settings = try? JSONDecoder().decode(RigSettings.self, from: data) else {
            return RigSettings()
        }
        return settings
    }

    func save(_ settings: RigSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: Self.payloadKey)
    }
}
