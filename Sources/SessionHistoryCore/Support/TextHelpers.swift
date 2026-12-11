import Foundation

/// Small text utilities shared by the sources.
enum TextHelpers {
    /// A minimal diff: removed lines with "-", added lines with "+".
    static func simpleDiff(old: String, new: String) -> String {
        func prefixed(_ text: String, _ mark: String) -> [String] {
            text.isEmpty ? [] : text.components(separatedBy: "\n").map { mark + $0 }
        }
        return (prefixed(old, "-") + prefixed(new, "+")).joined(separator: "\n")
    }

    /// Code block language for a file path, from its extension ("" when unknown).
    static func language(forPath path: String) -> String {
        let ext = (path as NSString).pathExtension.lowercased()
        let map = ["py": "python", "swift": "swift", "js": "javascript", "ts": "typescript", "tsx": "tsx",
                   "sh": "bash", "md": "markdown", "json": "json", "yml": "yaml", "yaml": "yaml",
                   "toml": "toml", "html": "html", "css": "css", "sql": "sql", "rs": "rust", "go": "go"]
        return map[ext] ?? ""
    }

    /// ISO 8601 date with or without fractional seconds.
    static func parseISODate(_ text: String) -> Date? {
        if let date = try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) {
            return date
        }
        return try? Date(text, strategy: Date.ISO8601FormatStyle())
    }

    /// First non-empty line, trimmed, shortened to `limit` characters.
    static func firstLine(_ text: String, limit: Int = 80) -> String? {
        guard let line = text.split(whereSeparator: \.isNewline)
            .map({ $0.trimmingCharacters(in: .whitespaces) })
            .first(where: { !$0.isEmpty }) else { return nil }
        return line.count > limit ? String(line.prefix(limit)) + "…" : line
    }
}
