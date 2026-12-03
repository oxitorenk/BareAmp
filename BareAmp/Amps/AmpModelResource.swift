import Foundation

enum AmpModelResource {
    static func url(for amp: AmpDefinition, path: String, in bundle: Bundle = .main) -> URL? {
        #if DEBUG
        if let candidate = bundle.resourceURL?
            .appendingPathComponent("PrivateAssets", isDirectory: true)
            .appendingPathComponent(amp.id, isDirectory: true)
            .appendingPathComponent(path),
           (try? candidate.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
            return candidate
        }
        #endif
        return nil
    }
}
