import Foundation

/// Turns an `ExportDocument` into file bytes.
public protocol DocumentExporter: Sendable {
    func export(_ document: ExportDocument) throws -> Data
}

public enum Exporters {
    public static func exporter(for format: ExportFormat) -> any DocumentExporter {
        switch format {
        case .markdown: MarkdownExporter()
        case .json: JSONExporter()
        case .csv: CSVExporter()
        case .text: TextExporter()
        }
    }

    /// Suggested file name: "<title>_<YYYYMMDDHHMMSS>.<ext>", using the export time in the
    /// local time zone, with characters that are unsafe in file names replaced.
    public static func suggestedFileName(
        for session: SessionSummary,
        format: ExportFormat,
        exportedAt: Date = Date()
    ) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:?%*|\"<>\n\r\t")
        let cleaned = session.title
            .components(separatedBy: forbidden)
            .joined(separator: "_")
            .trimmingCharacters(in: .whitespaces)
        let base = cleaned.isEmpty ? session.sessionID : String(cleaned.prefix(80))
        return "\(base)_\(ExportDateFormat.fileStamp(exportedAt)).\(format.fileExtension)"
    }
}

/// Labels shared by the human-readable exporters.
enum ExportLabels {
    static func blockHeading(_ block: MessageBlock) -> String {
        block.turn > 0 ? "\(block.kind.displayName) \(block.turn)" : block.kind.displayName
    }

    static func entryHeading(_ entry: TranscriptEntry) -> String {
        entry.headingLabel
    }

    static func metadataRows(_ document: ExportDocument) -> [(String, String)] {
        let session = document.session
        var rows: [(String, String)] = [
            (tr("來源", "Source"), session.source.displayName),
            (tr("對話 ID", "Conversation ID"), session.sessionID),
        ]
        if let workspace = session.workspace, !workspace.isEmpty {
            rows.append((tr("工作目錄", "Working directory"), workspace))
        }
        if session.createdAt != nil { rows.append((tr("建立時間", "Created"), ExportDateFormat.display(session.createdAt))) }
        if session.updatedAt != nil { rows.append((tr("最後活動", "Last activity"), ExportDateFormat.display(session.updatedAt))) }
        rows.append((tr("匯出時間", "Exported"), ExportDateFormat.display(document.exportedAt)))
        rows.append((tr("匯出範圍", "Range"), tr("已選 \(document.selectedBlockCount) / \(document.totalBlockCount) 則", "\(document.selectedBlockCount) of \(document.totalBlockCount) selected")))
        rows.append((tr("包含內容", "Included content"), document.options.includedCategoryNames.joined(separator: tr("、", ", "))))
        return rows
    }
}

/// Text clean-up for the human-readable formats (Markdown, Text, CSV).
enum ExportText {
    /// Replaces control characters other than tab, line feed and carriage return with
    /// U+FFFD. Tool output can hold raw binary (a fetched PDF, say); NUL and similar bytes
    /// make editors treat the file as binary and some spreadsheet apps cut fields short.
    /// JSON keeps the original text because its encoder escapes these characters.
    static func replacingControlCharacters(_ text: String) -> String {
        func isControl(_ scalar: Unicode.Scalar) -> Bool {
            (scalar.value < 0x20 && scalar != "\t" && scalar != "\n" && scalar != "\r") || scalar.value == 0x7F
        }
        guard text.unicodeScalars.contains(where: isControl) else { return text }
        var scalars = String.UnicodeScalarView()
        scalars.reserveCapacity(text.unicodeScalars.count)
        for scalar in text.unicodeScalars {
            scalars.append(isControl(scalar) ? "\u{FFFD}" : scalar)
        }
        return String(scalars)
    }
}
