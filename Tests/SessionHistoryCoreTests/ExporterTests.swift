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
        #expect(Exporters.suggestedFileName(for: session, format: .markdown) == "a_b_c_.md")
    }
}
