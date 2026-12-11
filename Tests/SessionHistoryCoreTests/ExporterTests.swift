import Foundation
import Testing
@testable import SessionHistoryCore

@Suite struct MarkdownExporterTests {
    @Test func rendersHeadingsAndSections() throws {
        let text = Fixtures.string(try MarkdownExporter().export(Fixtures.document()))
        #expect(text.hasPrefix("# 測試對話"))
        #expect(text.contains("## 問題 1"))
        #expect(text.contains("## 回答 2"))
        #expect(text.contains("**工具呼叫：ls -la**"))
        #expect(text.contains("```diff\n-old\n+new\n```"))
        #expect(text.contains("### 子代理：Reviewer"))
        #expect(text.contains("<summary>輸出</summary>"))
    }

    @Test func fenceIsLongerThanBackticksInside() {
        let fenced = MarkdownExporter.fenced("a ``` b", language: "text")
        #expect(fenced.hasPrefix("````text\n"))
        #expect(fenced.hasSuffix("````\n"))
    }

    @Test func tableCellEscapesPipesAndNewlines() {
        #expect(MarkdownExporter.tableCell("a|b\nc") == "a\\|b<br>c")
    }
}

@Suite struct CSVExporterTests {
    @Test func startsWithBOMAndHeader() throws {
        let data = try CSVExporter().export(Fixtures.document())
        #expect(Array(data.prefix(3)) == [0xEF, 0xBB, 0xBF])
        let text = Fixtures.string(data.dropFirst(3))
        #expect(text.hasPrefix(CSVExporter.header.joined(separator: ",") + "\r\n"))
    }

    @Test func escapesSpecialCharacters() {
        #expect(CSVExporter.escape("plain") == "plain")
        #expect(CSVExporter.escape("a,b") == "\"a,b\"")
        #expect(CSVExporter.escape("say \"hi\"") == "\"say \"\"hi\"\"\"")
        #expect(CSVExporter.escape("line1\r\nline2") == "\"line1\r\nline2\"")
    }

    @Test func flattensSubagentChildrenWithDepth() throws {
        let text = Fixtures.string(try CSVExporter().export(Fixtures.document()))
        #expect(text.contains(",1,Reviewer,"))
    }
}

@Suite struct JSONExporterTests {
    @Test func producesParsableJSONWithAllBlocks() throws {
        let data = try JSONExporter().export(Fixtures.document())
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["source"] as? String == "codex")
        #expect(object["format_version"] as? Int == 1)
        let blocks = try #require(object["blocks"] as? [[String: Any]])
        #expect(blocks.count == 4)
        let answer = try #require(blocks[3]["entries"] as? [[String: Any]])
        let subagent = try #require(answer.first { $0["category"] as? String == "subagent" })
        #expect((subagent["children"] as? [Any])?.count == 3)
    }
}

@Suite struct TextExporterTests {
    @Test func rendersPlainSections() throws {
        let text = Fixtures.string(try TextExporter().export(Fixtures.document()))
        #expect(text.hasPrefix("對話紀錄：測試對話"))
        #expect(text.contains("[問題 1]"))
        #expect(text.contains("【工具呼叫：ls -la】"))
        #expect(text.contains("    子代理回答"))
    }
}

@Suite struct FileNameTests {
    @Test func replacesUnsafeCharacters() {
        var session = Fixtures.session
        session.title = "a/b:c?"
        let name = Exporters.suggestedFileName(for: session, format: .markdown, exportedAt: Self.date)
        #expect(name == "a_b_c__\(Self.stamp).md")
    }

    @Test func appendsLocalExportTime() {
        let name = Exporters.suggestedFileName(for: Fixtures.session, format: .csv, exportedAt: Self.date)
        #expect(name == "測試對話, with _quotes__\(Self.stamp).csv")
        #expect(Self.stamp.count == 14 && Self.stamp.allSatisfy(\.isNumber))
    }

    @Test func fallsBackToSessionIDWithoutTitle() {
        var session = Fixtures.session
        session.title = "  "
        let name = Exporters.suggestedFileName(for: session, format: .json, exportedAt: Self.date)
        #expect(name == "thread-1_\(Self.stamp).json")
    }

    static let date = Date(timeIntervalSince1970: 1_800_000_000)

    /// The expected stamp computed independently with DateFormatter in the local time zone.
    static var stamp: String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyyMMddHHmmss"
        return formatter.string(from: date)
    }
}

/// Tool output can contain raw binary (for example a fetched PDF): quotes or backticks
/// followed by combining marks, NUL and other control characters.
@Suite struct ExportRobustnessTests {
    static func document(output: String) -> ExportDocument {
        let transcript = Transcript(session: Fixtures.session, entries: [
            TranscriptEntry(id: "u", role: .user, category: .message, text: "問題"),
            TranscriptEntry(id: "t", role: .tool, category: .toolCall, title: "讀取網頁", text: "https://example.com/a.pdf",
                            textStyle: .plain, output: output),
        ])
        return ExportDocument(transcript: transcript, selectedBlockIDs: Set(transcript.blocks.map(\.id)),
                              options: ExportOptions(), exportedAt: Date(timeIntervalSince1970: 1_800_001_000))
    }

    /// `"` + U+0301 is a single Character in Swift; the quote must still be doubled.
    @Test func csvEscapesQuotesInsideGraphemeClusters() {
        #expect(CSVExporter.escape("a\"\u{0301}b") == "\"a\"\"\u{0301}b\"")
        #expect(CSVExporter.escape("x,\u{0301}y") == "\"x,\u{0301}y\"")
    }

    @Test func csvRowsStayAlignedWithBinaryOutput() throws {
        let data = try CSVExporter().export(Self.document(output: "%PDF\u{0}\"\u{0301}, \"x\"\r\n\u{1}end"))
        let text = Fixtures.string(data.dropFirst(3))
        #expect(!text.unicodeScalars.contains { $0.value < 0x20 && !"\t\n\r".unicodeScalars.contains($0) })
        // Header plus two entries, each row ends with CRLF outside quotes.
        #expect(Self.csvRecordCount(text) == 3)
    }

    @Test func fenceCountsBackticksInsideGraphemeClusters() {
        #expect(MarkdownExporter.fenced("```\u{0301}", language: "").hasPrefix("````\n"))
    }

    @Test func readableFormatsReplaceControlCharactersButJSONKeepsThem() throws {
        let document = Self.document(output: "a\u{0}b\u{7}c\u{7F}d\te")
        for exporter in [MarkdownExporter() as any DocumentExporter, TextExporter(), CSVExporter()] {
            let text = Fixtures.string(try exporter.export(document))
            #expect(text.contains("a\u{FFFD}b\u{FFFD}c\u{FFFD}d\te"))
        }
        let json = Fixtures.string(try JSONExporter().export(document))
        #expect(json.contains("a\\u0000b\\u0007c\u{7F}d\\te"))
    }

    /// Counts CSV records the way a spreadsheet does: CRLF ends a record only outside quotes.
    static func csvRecordCount(_ text: String) -> Int {
        var records = 0
        var inQuotes = false
        var previous: Unicode.Scalar?
        for scalar in text.unicodeScalars {
            if scalar == "\"" { inQuotes.toggle() }
            if scalar == "\n", previous == "\r", !inQuotes { records += 1 }
            previous = scalar
        }
        return records
    }
}
