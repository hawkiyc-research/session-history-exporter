import Foundation

/// Plain-text output. Sub-agent conversations are indented by four spaces per level.
public struct TextExporter: DocumentExporter {
    public init() {}

    private static let heavyRule = String(repeating: "=", count: 60)
    private static let lightRule = String(repeating: "-", count: 60)

    public func export(_ document: ExportDocument) throws -> Data {
        var out = "對話紀錄：\(document.session.title)\n"
        for (key, value) in ExportLabels.metadataRows(document) {
            out += "\(key)：\(value)\n"
        }
        out += "\(Self.heavyRule)\n\n"

        for block in document.blocks {
            var heading = "[\(ExportLabels.blockHeading(block))]"
            if let timestamp = block.timestamp {
                heading += " \(ExportDateFormat.display(timestamp))"
            }
            out += "\(heading)\n\(Self.lightRule)\n"
            for entry in block.entries {
                render(entry, depth: 0, into: &out)
            }
            out += "\n"
        }
        return Data(ExportText.replacingControlCharacters(out).utf8)
    }

    private func render(_ entry: TranscriptEntry, depth: Int, into out: inout String) {
        let indent = String(repeating: " ", count: depth * 4)
        func write(_ text: String) {
            for line in text.trimmingCharacters(in: .newlines).components(separatedBy: "\n") {
                out += line.isEmpty ? "\n" : "\(indent)\(line)\n"
            }
        }

        if entry.category == .message && depth == 0 {
            write(entry.text)
            if let output = entry.output, !output.isEmpty {
                write("（輸出）")
                write(output)
            }
            out += "\n"
            return
        }

        write("【\(ExportLabels.entryHeading(entry))】")
        if !entry.attributes.isEmpty {
            write(entry.attributes.map { "\($0.key)：\($0.value)" }.joined(separator: "，"))
        }
        if !entry.text.isEmpty {
            write(entry.text)
        }
        if let output = entry.output, !output.isEmpty {
            write("（輸出）")
            write(output)
        }
        out += "\n"
        for child in entry.children {
            render(child, depth: depth + 1, into: &out)
        }
        if entry.category == .subagent {
            write("【子代理結束：\(entry.title ?? "")】")
            out += "\n"
        }
    }
}
