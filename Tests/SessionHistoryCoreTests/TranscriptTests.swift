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

    @Test func messageTimeFollowsTheFinalReplyWithoutChangingPreviewOrExport() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let entries = [
            TranscriptEntry(id: "q", timestamp: start, role: .user, category: .message, text: "question"),
            TranscriptEntry(id: "r", timestamp: start + 1, role: .assistant, category: .reasoning, text: "reasoning"),
            TranscriptEntry(id: "p", timestamp: start + 5, role: .assistant, category: .message, text: "progress"),
            TranscriptEntry(id: "a", timestamp: start + 4, role: .assistant, category: .message, text: "final"),
            TranscriptEntry(id: "t", timestamp: start + 6, role: .tool, category: .toolCall, text: "output"),
            TranscriptEntry(id: "s", timestamp: start + 7, role: .assistant, category: .subagent, text: "child"),
            TranscriptEntry(id: "e", timestamp: start + 8, role: .system, category: .system, text: "notice"),
        ]
        let blocks = MessageBlock.group(entries)
        #expect(blocks.map(\.messageTimestamp) == [start, start + 4])
        #expect(blocks[1].preview == "progress")
        #expect(blocks[1].timestamp == start + 1)
    }

    @Test func undatedMessagesAndBlocksWithoutRepliesHaveNoMessageTime() {
        let entries = [
            TranscriptEntry(id: "sys", timestamp: .now, role: .system, category: .system, text: "setup"),
            TranscriptEntry(id: "q", role: .user, category: .message, text: "question"),
            TranscriptEntry(id: "p", timestamp: .now, role: .assistant, category: .message, text: "progress"),
            TranscriptEntry(id: "a", role: .assistant, category: .message, text: "final"),
            TranscriptEntry(id: "t", timestamp: .now, role: .tool, category: .fileChange, text: "diff"),
        ]
        #expect(MessageBlock.group(entries).map(\.messageTimestamp) == [nil, nil, nil])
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

    @Test func previewSkipsWhitespaceAndKeepsFullOutputForExport() {
        let output = "  \r\n\t\n  **First**  \r\n" + String(repeating: "more output\n", count: 10_000)
        let entry = TranscriptEntry(id: "tool", role: .tool, category: .toolCall, text: output)
        let block = MessageBlock(id: 0, kind: .answer, turn: 1, entries: [entry])
        #expect(block.preview == "First")
        #expect(block.entries.first?.text == output)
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

    /// Blocks of alternating questions and answers with the given entry ids.
    private func conversation(_ ids: [String]) -> [MessageBlock] {
        MessageBlock.group(ids.map { id in
            TranscriptEntry(id: id, role: id.hasPrefix("q") ? .user : .assistant, category: .message, text: id)
        })
    }

    @Test func onlyExplicitPresetsFollowAppendedRows() {
        let old = conversation(["q1", "a1", "q2", "a2"])
        let new = conversation(["q1", "a1", "q2", "a2", "q3", "a3"])
        func refreshed(_ selected: Set<Int>, following: Set<MessageBlock.Kind>) -> Set<Int> {
            BlockSelection.refreshedSelection(selected, from: old, to: new, following: following).selected
        }
        #expect(refreshed([0, 1, 2, 3], following: [.question, .answer]) == [0, 1, 2, 3, 4, 5])
        #expect(refreshed([0, 2], following: [.question]) == [0, 2, 4])
        #expect(refreshed([1, 3], following: [.answer]) == [1, 3, 5])
        for checks: Set<Int> in [[], [0, 3], [1, 3], [0, 1, 2, 3]] {
            #expect(BlockSelection.carryOver(checks, from: old, to: new) == checks)
        }
        #expect(BlockSelection.carryOver([-1, 0, 5], from: old, to: new) == [0])
    }

    @Test func largeRefreshFollowsTheSameSelectionForAllNewRows() {
        let ids = (0..<1_000).flatMap { ["q\($0)", "a\($0)"] }
        let updated = conversation(ids)
        let previous = Array(updated.prefix(1_000))
        let answers = Set(previous.indices.filter { !$0.isMultiple(of: 2) })
        let result = BlockSelection.refreshedSelection(answers, from: previous, to: updated, following: [.answer])
        #expect(result.following == [.answer])
        #expect(result.selected == Set(updated.indices.filter { !$0.isMultiple(of: 2) }))
    }

    @Test func refreshHandlesFirstAnswerGrowingAnswerAndRewind() {
        // The first answer arrives: there is no earlier answer row to follow.
        let question = conversation(["q1"])
        let answered = conversation(["q1", "a1"])
        #expect(BlockSelection.carryOver([0], from: question, to: answered) == [0])
        let all = BlockSelection.refreshedSelection([0], from: question, to: answered, following: [.question, .answer])
        #expect(all.selected == [0, 1])
        #expect(BlockSelection.carryOver([], from: question, to: answered) == [])
        // An answer that got more entries is still the same row.
        let grown = conversation(["q1", "a1", "a1b"])
        #expect(BlockSelection.unchangedPrefix(of: answered, in: grown) == 2)
        #expect(BlockSelection.carryOver([0], from: answered, to: grown) == [0])
        // After a rewind the replaced rows are new rows.
        let rewound = conversation(["q1", "a1", "q9", "a9"])
        let before = conversation(["q1", "a1", "q2", "a2"])
        #expect(BlockSelection.unchangedPrefix(of: before, in: rewound) == 2)
        let result = BlockSelection.refreshedSelection([0, 2], from: before, to: rewound, following: [.question])
        #expect(result.selected == [0])
        #expect(result.following.isEmpty)
        // A shorter conversation never keeps rows that no longer exist.
        #expect(BlockSelection.carryOver([0, 1, 2, 3], from: before, to: answered) == [0, 1])
    }

    @Test func movedRowsKeepChecksAndMissingIDsAreForgotten() {
        let old = conversation(["q1", "a1", "q2", "a2", "q3", "a3"])
        let fresh = conversation(["q3", "a3", "q9", "a9", "q1", "a1"])
        let result = BlockSelection.refreshedSelection([0, 3, 5], from: old, to: fresh, expanded: [3, 5], anchor: 3)
        #expect(result.selected == [1, 4])
        #expect(result.expanded == [1])
        #expect(result.anchor == nil)
        #expect(BlockSelection.carryOver(result.selected, from: fresh, to: old) == [0, 5])
    }

    @Test func answerIdentityUsesItsMessageAndDistinguishesQuestions() {
        let tool = TranscriptEntry(id: "tool", role: .tool, category: .toolCall, text: "run")
        let old = MessageBlock.group([tool, TranscriptEntry(id: "a", role: .assistant, category: .message, text: "same")])
        let replaced = MessageBlock.group([tool, TranscriptEntry(id: "b", role: .assistant, category: .message, text: "same")])
        let question = MessageBlock.group([TranscriptEntry(id: "a", role: .user, category: .message, text: "same")])
        #expect(BlockSelection.carryOver([0], from: old, to: replaced).isEmpty)
        #expect(BlockSelection.carryOver([0], from: old, to: question).isEmpty)
        let toolOnly = MessageBlock.group([tool])
        #expect(BlockSelection.carryOver([0], from: toolOnly, to: toolOnly) == [0])
    }
}
