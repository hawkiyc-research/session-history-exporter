import Foundation

public typealias TranscriptReader = @Sendable (SessionSummary) async throws -> Transcript

/// A local tool whose conversations can be listed and loaded.
public protocol SessionSource: Sendable {
    var kind: SourceKind { get }
    /// Folder the source reads from (shown in error messages and the UI).
    var rootDescription: String { get }
    /// Lightweight metadata of every conversation, most recent first.
    func listSessions() async throws -> [SessionSummary]
    /// Full content of one conversation.
    func loadTranscript(for session: SessionSummary) async throws -> Transcript
    /// Share immutable metadata or a snapshot across all readers of one export.
    func makeBatchReader() throws -> TranscriptReader
}

public extension SessionSource {
    func makeBatchReader() throws -> TranscriptReader {
        { session in try await loadTranscript(for: session) }
    }
}

public enum SourceError: Error, LocalizedError {
    case notFound(path: String)
    /// The app was used here, but its version does not write the files this tool reads.
    case needsAppUpdate(app: String, path: String)
    case unsupportedSchema(detail: String)
    case readFailed(detail: String)
    case wrongLocator

    public var errorDescription: String? {
        switch self {
        case .notFound(let path):
            tr("找不到資料：\(path)。這個工具可能沒有安裝，或從未在這台電腦上使用過。", "No data found at \(path). The tool may not be installed, or has never been used on this Mac.")
        case .needsAppUpdate(let app, let path):
            tr("找不到 \(path)。這台電腦上的 \(app) 可能是還沒有使用這種資料庫的舊版本；請更新並開啟一次，再按重新整理。", "\(path) was not found. The \(app) version on this Mac may be too old to use this database; update and open it once, then refresh.")
        case .unsupportedSchema(let detail):
            tr("資料格式與目前支援的版本不同（\(detail)）。可能是該 app 更新後改了格式，為避免輸出錯誤內容，已停止讀取。", "The data format differs from the supported version (\(detail)). The app may have changed its format in an update; reading stopped to avoid exporting wrong content.")
        case .readFailed(let detail):
            tr("讀取失敗：\(detail)", "Read failed: \(detail)")
        case .wrongLocator:
            tr("內部錯誤：對話來源不符。", "Internal error: the conversation belongs to another source.")
        }
    }
}

/// Small helpers for reading loosely typed JSON produced by `JSONSerialization`.
enum JSONValue {
    static func object(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func object(_ text: String) -> [String: Any]? {
        object(Data(text.utf8))
    }

    /// Pretty-printed JSON for tool arguments; falls back to `String(describing:)`.
    static func pretty(_ value: Any?) -> String {
        guard let value, !(value is NSNull) else { return "" }
        if let string = value as? String { return string }
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(
                withJSONObject: value,
                options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
              )
        else { return String(describing: value) }
        return String(decoding: data, as: UTF8.self)
    }

    /// Re-indents a JSON string; returns the input unchanged if it is not JSON.
    static func prettyString(_ text: String) -> String {
        guard let data = text.data(using: .utf8),
              let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              JSONSerialization.isValidJSONObject(value)
        else { return text }
        return pretty(value)
    }
}

extension Date {
    init(milliseconds: Int64) {
        self.init(timeIntervalSince1970: TimeInterval(milliseconds) / 1000)
    }
}
