import Foundation

/// A local tool whose conversations can be listed and loaded.
public protocol SessionSource: Sendable {
    var kind: SourceKind { get }
    /// Folder the source reads from (shown in error messages and the UI).
    var rootDescription: String { get }
    /// Lightweight metadata of every conversation, most recent first.
    func listSessions() async throws -> [SessionSummary]
    /// Full content of one conversation.
    func loadTranscript(for session: SessionSummary) async throws -> Transcript
}

public enum SourceError: Error, LocalizedError {
    case notFound(path: String)
    case unsupportedSchema(detail: String)
    case readFailed(detail: String)
    case wrongLocator

    public var errorDescription: String? {
        switch self {
        case .notFound(let path):
            "找不到資料：\(path)。這個工具可能沒有安裝，或從未在這台電腦上使用過。"
        case .unsupportedSchema(let detail):
            "資料格式與目前支援的版本不同（\(detail)）。可能是該 app 更新後改了格式，為避免輸出錯誤內容，已停止讀取。"
        case .readFailed(let detail):
            "讀取失敗：\(detail)"
        case .wrongLocator:
            "內部錯誤：對話來源不符。"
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
