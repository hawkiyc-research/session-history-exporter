import Foundation

/// Markdown output: metadata table, one "## 問題 n / ## 回答 n" section per row,
/// tool inputs / diffs in fenced code blocks and tool outputs in collapsible <details>.
public struct MarkdownExporter: DocumentExporter {
    public init() {}

    public func export(_ document: ExportDocument) throws -> Data {
        var out = ""
        out += "# \(Self.singleLine(document.session.title))\n\n"
        out += tr("| 項目 | 內容 |\n|---|---|\n", "| Field | Value |\n|---|---|\n")
        for (key, value) in ExportLabels.metadataRows(document) {
            out += "| \(key) | \(Self.tableCell(value)) |\n"
        }
        out += "\n---\n\n"

        for block in document.blocks {
            try Task.checkCancellation()
            out += "## \(ExportLabels.blockHeading(block))\n\n"
            if let timestamp = block.timestamp {
                out += "*\(ExportDateFormat.display(timestamp))*\n\n"
            }
            for entry in block.entries {
                render(entry, depth: 0, into: &out)
            }
        }
        return Data(ExportText.replacingControlCharacters(out).utf8)
    }

    private func render(_ entry: TranscriptEntry, depth: Int, into out: inout String) {
        switch entry.category {
        case .message:
            if depth > 0 {
                out += tr("**\(entry.role.displayName)：**\n\n", "**\(entry.role.displayName):**\n\n")
            }
            out += Self.body(entry.text, style: entry.textStyle)
            if let output = entry.output, !output.isEmpty {
                out += Self.outputDetails(output)
            }
        case .reasoning:
            out += "**\(ExportLabels.entryHeading(entry))**\n\n"
            out += Self.attributesLine(entry.attributes)
            if !entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                out += Self.blockquote(entry.text)
            }
        case .toolCall, .fileChange:
            out += "**\(ExportLabels.entryHeading(entry))**\n\n"
            out += Self.attributesLine(entry.attributes)
            if !entry.text.isEmpty {
                out += Self.body(entry.text, style: entry.textStyle)
            }
            if let output = entry.output, !output.isEmpty {
                out += Self.outputDetails(output)
            }
        case .subagent:
            let heading = String(repeating: "#", count: min(3 + depth, 6))
            out += "\(heading) \(Self.singleLine(ExportLabels.entryHeading(entry)))\n\n"
            out += Self.attributesLine(entry.attributes)
            if !entry.text.isEmpty {
                out += Self.blockquote(entry.text)
            }
            for child in entry.children {
                render(child, depth: depth + 1, into: &out)
            }
            out += tr("*（子代理結束：\(Self.singleLine(entry.title ?? ""))）*\n\n", "*(End of sub-agent: \(Self.singleLine(entry.title ?? "")))*\n\n")
        case .system:
            out += "**\(ExportLabels.entryHeading(entry))**\n\n"
            out += Self.attributesLine(entry.attributes)
            if !entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                out += Self.blockquote(entry.text)
            }
        }
    }

    // MARK: - Formatting helpers

    static func body(_ text: String, style: TextStyle) -> String {
        switch style {
        case .markdown, .plain:
            return text.trimmingCharacters(in: .newlines) + "\n\n"
        case .code(let language):
            return fenced(text, language: language) + "\n"
        }
    }

    /// Wraps content in a code fence that is longer than any backtick run inside it.
    static func fenced(_ content: String, language: String) -> String {
        var longest = 0
        var current = 0
        // Scalars, not Characters: a backtick followed by a combining mark still counts.
        for scalar in content.unicodeScalars {
            if scalar == "`" {
                current += 1
                longest = max(longest, current)
            } else {
                current = 0
            }
        }
        let fence = String(repeating: "`", count: max(3, longest + 1))
        let trailingNewline = content.hasSuffix("\n") ? "" : "\n"
        return "\(fence)\(language)\n\(content)\(trailingNewline)\(fence)\n"
    }

    /// Tool or command output, collapsed by default when the Markdown is rendered.
    static func outputDetails(_ output: String) -> String {
        tr("<details>\n<summary>輸出</summary>\n\n", "<details>\n<summary>Output</summary>\n\n") + fenced(output, language: "text") + "\n</details>\n\n"
    }

    static func blockquote(_ text: String) -> String {
        let lines = text.trimmingCharacters(in: .newlines).components(separatedBy: "\n")
        return lines.map { $0.isEmpty ? ">" : "> \($0)" }.joined(separator: "\n") + "\n\n"
    }

    static func attributesLine(_ attributes: [EntryAttribute]) -> String {
        guard !attributes.isEmpty else { return "" }
        let parts = attributes.map { tr("\($0.key)：`\($0.value.replacingOccurrences(of: "`", with: "'", options: .literal))`", "\($0.key): `\($0.value.replacingOccurrences(of: "`", with: "'", options: .literal))`") }
        return parts.joined(separator: " · ") + "\n\n"
    }

    static func tableCell(_ value: String) -> String {
        value
            .replacingOccurrences(of: "|", with: "\\|", options: .literal)
            .replacingOccurrences(of: "\r\n", with: "<br>")
            .replacingOccurrences(of: "\n", with: "<br>")
    }

    static func singleLine(_ value: String) -> String {
        value.components(separatedBy: .newlines).joined(separator: " ")
    }
}
