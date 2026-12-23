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
        var data = Self.headerData(Self.header)
        try appendEntries(document, prefix: "", to: &data)
        return data
    }

    static var batchHeader: Data {
        headerData(["source", "project", "session_id", "session_title", "workspace", "warnings"] + header)
    }

    private static func headerData(_ fields: [String]) -> Data {
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(contentsOf: (fields.joined(separator: ",") + "\r\n").utf8)
        return data
    }

    /// Batch files have just one header and keep the conversation identity on
    /// every row, including all nested sub-agent entries.
    func batchRows(_ document: ExportDocument) throws -> Data {
        let session = document.session
        let metadata = [session.source.rawValue, session.project.name, session.sessionID,
                        session.title, session.workspace ?? "", document.warnings.joined(separator: "\n")]
        let prefix = metadata.map(Self.escape).joined(separator: ",") + ","
        var data = Data()
        try appendEntries(document, prefix: prefix, to: &data)
        if data.isEmpty {
            let row = prefix + String(repeating: ",", count: Self.header.count - 1) + "\r\n"
            data.append(contentsOf: ExportText.replacingControlCharacters(row).utf8)
        }
        return data
    }

    private func appendEntries(_ document: ExportDocument, prefix: String, to data: inout Data) throws {
        for block in document.blocks {
            try Task.checkCancellation()
            for entry in block.entries {
                appendRows(for: entry, block: block, depth: 0, parent: "", prefix: prefix, into: &data)
            }
        }
    }

    private func appendRows(
        for entry: TranscriptEntry,
        block: MessageBlock,
        depth: Int,
        parent: String,
        prefix: String,
        into data: inout Data
    ) {
        let fields = [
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
        ]
        let line = prefix + fields.map(Self.escape).joined(separator: ",") + "\r\n"
        data.append(contentsOf: ExportText.replacingControlCharacters(line).utf8)
        for child in entry.children {
            appendRows(for: child, block: block, depth: depth + 1, parent: entry.title ?? entry.id,
                       prefix: prefix, into: &data)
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
