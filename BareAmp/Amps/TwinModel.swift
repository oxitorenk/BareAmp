import Foundation

enum TwinModel {
    static func url(in bundle: Bundle = .main) -> URL? {
        #if DEBUG
        if let candidate = bundle.resourceURL?
            .appendingPathComponent("PrivateAssets/twin/twin-clean.nam"),
           (try? candidate.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
            return candidate
        }
        #endif
        return nil
    }
}
