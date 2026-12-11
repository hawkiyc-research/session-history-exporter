import Foundation
@testable import SessionHistoryCore

/// Small hand-made transcript used by the exporter tests.
enum Fixtures {
    static let session = SessionSummary(
        source: .codex,
        sessionID: "thread-1",
        title: "測試對話, with \"quotes\"",
        workspace: "/tmp/project",
        createdAt: Date(timeIntervalSince1970: 1_800_000_000),
        updatedAt: Date(timeIntervalSince1970: 1_800_000_600),
        locator: .codex(threadID: "thread-1")
    )

    static let entries: [TranscriptEntry] = [
        TranscriptEntry(id: "u1", role: .user, category: .message, text: "第一個問題"),
        TranscriptEntry(id: "r1", role: .assistant, category: .reasoning, text: "先想一想", textStyle: .plain),
        TranscriptEntry(
            id: "t1", role: .tool, category: .toolCall, title: "ls -la",
            text: "ls -la", textStyle: .code(language: "bash"),
            output: "total 0\nfile.txt", attributes: [EntryAttribute("結束碼", "0")]
        ),
        TranscriptEntry(id: "a1", role: .assistant, category: .message, text: "第一個回答，含 ``` 反引號"),
        TranscriptEntry(id: "u2", role: .user, category: .message, text: "第二個問題"),
        TranscriptEntry(
            id: "f1", role: .tool, category: .fileChange, title: "main.swift",
            text: "-old\n+new", textStyle: .code(language: "diff")
        ),
        TranscriptEntry(
            id: "s1", role: .assistant, category: .subagent, title: "Reviewer",
            text: "Review the change",
            children: [
                TranscriptEntry(id: "s1-u", role: .user, category: .message, text: "子代理任務"),
                TranscriptEntry(id: "s1-r", role: .assistant, category: .reasoning, text: "子代理推理", textStyle: .plain),
                TranscriptEntry(id: "s1-a", role: .assistant, category: .message, text: "子代理回答"),
            ]
        ),
        TranscriptEntry(id: "a2", role: .assistant, category: .message, text: "第二個回答"),
    ]

    static var transcript: Transcript { Transcript(session: session, entries: entries) }

    static func document(
        options: ExportOptions = ExportOptions(),
        selected: Set<Int>? = nil
    ) -> ExportDocument {
        let transcript = transcript
        return ExportDocument(
            transcript: transcript,
            selectedBlockIDs: selected ?? Set(transcript.blocks.map(\.id)),
            options: options,
            exportedAt: Date(timeIntervalSince1970: 1_800_001_000)
        )
    }

    static func string(_ data: Data) -> String {
        String(decoding: data, as: UTF8.self)
    }
}
