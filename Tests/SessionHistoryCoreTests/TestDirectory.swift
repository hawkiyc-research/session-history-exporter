import Foundation

/// Creates unique scratch folders for fixtures. Uses `$TMPDIR` when set, like the app does.
enum TestDirectory {
    static func make(prefix: String) throws -> URL {
        let base: URL
        if let tmp = ProcessInfo.processInfo.environment["TMPDIR"], !tmp.isEmpty {
            base = URL(fileURLWithPath: tmp, isDirectory: true)
        } else {
            base = FileManager.default.temporaryDirectory
        }
        let url = base.appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
