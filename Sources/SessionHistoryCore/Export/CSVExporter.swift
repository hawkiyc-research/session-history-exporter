import Foundation

/// CSV output (RFC 4180): one row per entry, sub-agent entries flattened with a depth column.
/// Written as UTF-8 with a byte order mark so Excel detects the encoding and shows CJK text correctly.
public struct CSVExporter: DocumentExporter {
    public init() {}

    static let header = [
        "block_index", "block_kind", "turn", "depth", "parent",
        "timestamp", "role", "category", "title", "text", "output", "attributes",
    ]

    public func export(_ document: ExportDocument) throws -> Data {
        var rows: [[String]] = [Self.header]
        for block in document.blocks {
            for entry in block.entries {
                appendRows(for: entry, block: block, depth: 0, parent: "", into: &rows)
            }
        }
        let body = rows.map { $0.map(Self.escape).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
        let cleaned = ExportText.replacingControlCharacters(body)
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(Data(cleaned.utf8))
        return data
    }

    private func appendRows(
        for entry: TranscriptEntry,
        block: MessageBlock,
        depth: Int,
        parent: String,
        into rows: inout [[String]]
    ) {
        rows.append([
            String(block.id),
            block.kind.rawValue,
            String(block.turn),
            String(depth),
            parent,
            ExportDateFormat.iso8601(entry.timestamp) ?? "",
            entry.role.rawValue,
            entry.category.rawValue,
            entry.title ?? "",
            entry.text,
            entry.output ?? "",
            entry.attributes.map { "\($0.key)=\($0.value)" }.joined(separator: "; "),
        ])
        for child in entry.children {
            appendRows(for: child, block: block, depth: depth + 1, parent: entry.title ?? entry.id, into: &rows)
        }
    }

    /// Quotes a field when it contains a delimiter, quote or line break; doubles embedded quotes.
    ///
    /// Works on Unicode scalars: in Swift a quote followed by a combining mark (common in
    /// binary data shown as text) is one Character that is not equal to `"`, and a
    /// non-literal search treats it as one unit too, so such quotes would be missed.
    static func escape(_ field: String) -> String {
        let needsQuoting = field.unicodeScalars.contains { "\",\r\n".unicodeScalars.contains($0) }
        guard needsQuoting else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"", options: .literal) + "\""
    }
}
