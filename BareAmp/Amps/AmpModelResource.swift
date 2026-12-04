import Foundation

enum AmpModelResource {
    static func url(for amp: AmpDefinition, path: String, in bundle: Bundle = .main) -> URL? {
        guard let root = bundle.resourceURL else { return nil }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\\") && !$0.contains("\0") }),
              !amp.id.isEmpty, amp.id != ".", amp.id != "..", !amp.id.contains("/") else { return nil }

        #if DEBUG
        let folders = ["PrivateAssets", "PreviewAmpAssets", "AmpAssets", "Assets"]
        #else
        let folders = ["AmpAssets", "Assets"]
        #endif
        for folder in folders {
            let ampFolder = root.appendingPathComponent(folder, isDirectory: true)
                .appendingPathComponent(amp.id, isDirectory: true)
            let candidate = ampFolder.appendingPathComponent(path)
            let base = ampFolder.resolvingSymlinksInPath().standardizedFileURL.path
            let resolved = candidate.resolvingSymlinksInPath().standardizedFileURL
            if resolved.path.hasPrefix(base + "/"),
               (try? resolved.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                return resolved
            }
        }
        return nil
    }
}
