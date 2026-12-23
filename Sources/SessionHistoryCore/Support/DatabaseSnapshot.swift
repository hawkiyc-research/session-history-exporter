import Darwin
import Foundation

/// A private copy of a SQLite database (plus its -wal file) in a temporary
/// directory. The source app may be writing to the original at the same time, so we
/// never open the original: we clone it (instant and space-free on APFS) and read the
/// clone. The temporary directory is removed when the snapshot is deallocated.
final class DatabaseSnapshot: Sendable {
    let directory: URL
    /// Path of the copied main database file.
    let path: String

    init(of source: URL) throws {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: source.path) else {
            throw SourceError.notFound(path: source.path)
        }
        directory = Self.temporaryRoot()
            .appendingPathComponent("SessionHistoryExporter", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        let target = directory.appendingPathComponent(source.lastPathComponent)
        path = target.path
        do {
            // Copy the WAL first, then the main file. The -shm index is deliberately not
            // copied: SQLite rebuilds it from the WAL on first open, which avoids trusting
            // a shared-memory index captured mid-write. WAL frames that do not match the
            // main file are ignored by SQLite.
            let wal = source.path + "-wal"
            if fileManager.fileExists(atPath: wal) {
                try Self.clone(from: wal, to: target.path + "-wal")
            }
            try Self.clone(from: source.path, to: target.path)
        } catch {
            try? fileManager.removeItem(at: directory)
            throw error
        }
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Opens a connection to the snapshot. Read-write so SQLite can use the copied WAL;
    /// only the private copy is ever touched. The connection keeps the snapshot alive.
    func open() throws -> SQLiteDatabase {
        try SQLiteDatabase(path: path, readOnly: false, keepAlive: self)
    }

    /// `$TMPDIR` when set (launchd sets it for GUI apps too), else the system temporary directory.
    private static func temporaryRoot() -> URL {
        if let tmp = ProcessInfo.processInfo.environment["TMPDIR"], !tmp.isEmpty {
            return URL(fileURLWithPath: tmp, isDirectory: true)
        }
        return FileManager.default.temporaryDirectory
    }

    private static func clone(from source: String, to destination: String) throws {
        // COPYFILE_CLONE makes an APFS clone and silently falls back to a normal copy.
        let flags = copyfile_flags_t(COPYFILE_CLONE)
        guard copyfile(source, destination, nil, flags) == 0 else {
            throw SourceError.readFailed(detail: tr("無法複製 \(source)：\(String(cString: strerror(errno)))", "Could not copy \(source): \(String(cString: strerror(errno)))"))
        }
    }
}
