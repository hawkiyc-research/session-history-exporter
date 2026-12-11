import Foundation
import Testing
@testable import SessionHistoryCore

@Suite struct MessageBlockGroupingTests {
    @Test func groupsIntoQuestionsAndAnswers() {
        let blocks = Fixtures.transcript.blocks
        #expect(blocks.map(\.kind) == [.question, .answer, .question, .answer])
        #expect(blocks.map(\.turn) == [1, 1, 2, 2])
        #expect(blocks[1].entries.map(\.id) == ["r1", "t1", "a1"])
        #expect(blocks.map(\.id) == [0, 1, 2, 3])
    }

    @Test func entriesBeforeFirstQuestionFormTurnZeroAnswer() {
        let entries = [
            TranscriptEntry(id: "sys", role: .system, category: .system, text: "setup"),
            TranscriptEntry(id: "u", role: .user, category: .message, text: "hi"),
        ]
        let blocks = MessageBlock.group(entries)
        #expect(blocks.map(\.kind) == [.answer, .question])
        #expect(blocks.map(\.turn) == [0, 1])
    }

    @Test func previewUsesFirstNonEmptyLineOfMessage() {
        let block = MessageBlock(id: 0, kind: .answer, turn: 1, entries: [
            TranscriptEntry(id: "t", role: .tool, category: .toolCall, title: "tool", text: "x"),
            TranscriptEntry(id: "a", role: .assistant, category: .message, text: "\n\n  Hello  \nworld"),
        ])
        #expect(block.preview == "Hello")
    }

    @Test func previewDropsMarkdownMarkers() {
        #expect(MessageBlock.stripInlineMarkdown("**可以**，用 `ls` 查") == "可以，用 ls 查")
        #expect(MessageBlock.stripInlineMarkdown("## 結論") == "結論")
        #expect(MessageBlock.stripInlineMarkdown("- 第一點") == "第一點")
        #expect(MessageBlock.stripInlineMarkdown("見 [說明](https://example.com/a)") == "見 說明")
        #expect(MessageBlock.stripInlineMarkdown("__init__.py 與 3.14 不變") == "__init__.py 與 3.14 不變")
    }
}

@Suite struct ExportDocumentTests {
    @Test func keepsOnlySelectedBlocks() {
        let document = Fixtures.document(selected: [0, 1])
        #expect(document.blocks.map(\.id) == [0, 1])
        #expect(document.selectedBlockCount == 2)
        #expect(document.totalBlockCount == 4)
    }

    @Test func dropsDisabledCategoriesRecursively() {
        let options = ExportOptions(includeReasoning: false, includeToolCalls: false, includeFileChanges: false)
        let document = Fixtures.document(options: options)
        let ids = document.blocks.flatMap { $0.entries.map(\.id) }
        #expect(ids == ["u1", "a1", "u2", "s1", "a2"])
        let subagent = document.blocks.flatMap(\.entries).first { $0.id == "s1" }
        #expect(subagent?.children.map(\.id) == ["s1-u", "s1-a"])
    }

    @Test func dropsBlocksThatBecomeEmpty() {
        let entries = [
            TranscriptEntry(id: "u", role: .user, category: .message, text: "q"),
            TranscriptEntry(id: "t", role: .tool, category: .toolCall, text: "only a tool call"),
        ]
        let transcript = Transcript(session: Fixtures.session, entries: entries)
        let document = ExportDocument(
            transcript: transcript,
            selectedBlockIDs: [0, 1],
            options: ExportOptions(includeToolCalls: false)
        )
        #expect(document.blocks.map(\.id) == [0])
    }

    @Test func truncatesOutputsButNotMessages() {
        let long = String(repeating: "x", count: 50)
        let entries = [
            TranscriptEntry(id: "u", role: .user, category: .message, text: long),
            TranscriptEntry(id: "t", role: .tool, category: .toolCall, text: long, output: long),
        ]
        let transcript = Transcript(session: Fixtures.session, entries: entries)
        let document = ExportDocument(
            transcript: transcript,
            selectedBlockIDs: [0, 1],
            options: ExportOptions(maxOutputCharacters: 10)
        )
        #expect(document.blocks[0].entries[0].text == long)
        let tool = document.blocks[1].entries[0]
        #expect(tool.output?.hasPrefix(String(repeating: "x", count: 10) + "\n…") == true)
        #expect(tool.text.contains("已截斷"))
    }

    @Test func systemOnlyBlockPreviewShowsDetail() {
        let error = TranscriptEntry(id: "e", role: .system, category: .system, title: "錯誤",
                                    text: "\nIndividual quota reached.\nmore", textStyle: .plain)
        let blocks = MessageBlock.group([error])
        #expect(blocks.first?.preview == "錯誤：Individual quota reached.")
    }

    @Test func shiftRangeSelection() {
        let entries = (0..<6).map { index in
            TranscriptEntry(id: "\(index)", role: index.isMultiple(of: 2) ? .user : .assistant, category: .message, text: "m\(index)")
        }
        let blocks = MessageBlock.group(entries)
        let ids = blocks.map(\.id)
        #expect(ids.count == 6)
        // Forward and backward ranges, select and clear.
        #expect(BlockSelection.extend([], blocks: blocks, anchor: ids[1], target: ids[3], selected: true) == Set(ids[1...3]))
        #expect(BlockSelection.extend([], blocks: blocks, anchor: ids[4], target: ids[2], selected: true) == Set(ids[2...4]))
        #expect(BlockSelection.extend(Set(ids), blocks: blocks, anchor: ids[0], target: ids[2], selected: false) == Set(ids[3...]))
        // Unknown anchor: only the clicked row.
        #expect(BlockSelection.extend([], blocks: blocks, anchor: 999, target: ids[5], selected: true) == [ids[5]])
    }
}
