import Foundation
import Testing
@testable import SessionHistoryCore

/// Builds a miniature ~/.codex folder with the two databases the source reads.
/// The folder is removed when the fixture is released.
final class CodexFixture {
    let root: URL

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    init() throws {
        root = try TestDirectory.make(prefix: "codex-fixture")

        let state = try SQLiteDatabase(path: root.appendingPathComponent("state_5.sqlite").path, readOnly: false, create: true)
        try state.execute("""
            CREATE TABLE threads (
                id TEXT PRIMARY KEY, title TEXT, cwd TEXT, created_at INTEGER, updated_at INTEGER,
                archived INTEGER, source TEXT, name TEXT, preview TEXT, model TEXT,
                agent_nickname TEXT, agent_role TEXT, agent_path TEXT)
            """)
        let rows: [[SQLiteValue]] = [
            [.text("main"), .text("first prompt"), .text("/tmp/proj"), .integer(1_800_000_000), .integer(1_800_000_100),
             .integer(0), .text("vscode"), .text("主對話名稱"), .text("first prompt"), .text("gpt-test"),
             .text(""), .text(""), .text("")],
            [.text("old"), .text("archived prompt"), .text("/tmp/old"), .integer(1_700_000_000), .integer(1_700_000_100),
             .integer(1), .text("vscode"), .text(""), .text("archived prompt"), .text(""),
             .text(""), .text(""), .text("")],
            [.text("hidden"), .text("no preview"), .text("/tmp"), .integer(1_800_000_000), .integer(1_800_000_200),
             .integer(0), .text("vscode"), .text("隱藏"), .text(""), .text(""),
             .text(""), .text(""), .text("")],
            [.text("child"), .text("sub task"), .text("/tmp/proj"), .integer(1_800_000_010), .integer(1_800_000_050),
             .integer(0), .text(#"{"subagent":{"thread_spawn":{"parent_thread_id":"main","depth":1}}}"#),
             .text(""), .text("sub task"), .text(""), .text("Harvey"), .text(""), .text("/root/review")],
        ]
        for row in rows {
            try state.execute("INSERT INTO threads VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)", row)
        }

        let history = try SQLiteDatabase(path: root.appendingPathComponent("thread_history_1.sqlite").path, readOnly: false, create: true)
        try history.execute("""
            CREATE TABLE thread_items (
                thread_id TEXT, turn_id TEXT, item_id TEXT, rollout_ordinal INTEGER,
                created_at_ms INTEGER, item_json TEXT, item_type TEXT)
            """)
        let items: [(String, Int64, String, String)] = [
            // ##"…"## because the JSON itself contains the sequence "# (which would end a #"…"# string).
            ("main", 1, "userMessage", ##"{"content":[{"type":"text","text":"# Context from my IDE setup:\n## Active file: a.py\n## My request for Codex:\n請修正錯誤"}]}"##),
            ("main", 2, "reasoning", #"{"summary":["**Plan** look at a.py"],"content":[]}"#),
            ("main", 3, "commandExecution", #"{"command":"ls","cwd":"/tmp/proj","status":"completed","exitCode":0,"durationMs":1500,"aggregatedOutput":"a.py\n"}"#),
            ("main", 4, "fileChange", #"{"changes":[{"path":"a.py","kind":{"type":"update"},"diff":"-x\n+y"}],"status":"completed"}"#),
            ("main", 5, "subAgentActivity", #"{"kind":"started","agentThreadId":"child","agentPath":"/root/review"}"#),
            ("main", 6, "agentMessage", #"{"text":"已修正","phase":"final_answer"}"#),
            ("main", 7, "subAgentActivity", #"{"kind":"completed","agentThreadId":"child","agentPath":"/root/review"}"#),
            ("main", 8, "brandNewType", #"{"foo":1}"#),
            // A sub-agent whose thread has no stored items (common in real data).
            ("main", 9, "subAgentActivity", #"{"kind":"started","agentThreadId":"ghost","agentPath":"/root/ghost"}"#),
            ("child", 1, "userMessage", #"{"content":[{"type":"text","text":"review a.py"}]}"#),
            ("child", 2, "agentMessage", #"{"text":"looks good","phase":"final_answer"}"#),
        ]
        for (thread, ordinal, type, json) in items {
            try history.execute(
                "INSERT INTO thread_items VALUES (?,?,?,?,?,?,?)",
                [.text(thread), .text("t"), .text("\(thread)-\(ordinal)"), .integer(ordinal),
                 .integer(1_800_000_000_000 + ordinal), .text(json), .text(type)]
            )
        }
    }

    var source: CodexSource { CodexSource(root: root, parallelism: ParallelismConfig(workerCount: 2)) }
}

@Suite struct CodexSourceTests {
    @Test func listsVisibleMainThreadsWithSidebarNames() async throws {
        let fixture = try CodexFixture()
        let sessions = try await fixture.source.listSessions()
        #expect(sessions.map(\.sessionID) == ["main", "old"])
        #expect(sessions[0].title == "主對話名稱")
        #expect(sessions[0].detail == "gpt-test · 子代理 1 個")
        #expect(sessions[1].title == "archived prompt")
        #expect(sessions[1].isArchived)
    }

    @Test func loadsEntriesSubagentsAndUnknownTypes() async throws {
        let fixture = try CodexFixture()
        let source = fixture.source
        let session = try #require(try await source.listSessions().first)
        let transcript = try await source.loadTranscript(for: session)

        #expect(transcript.entries.map(\.category) == [
            .message, .reasoning, .toolCall, .fileChange, .subagent, .message, .system, .system, .subagent,
        ])
        let ghost = transcript.entries[8]
        #expect(ghost.title == "ghost")
        #expect(ghost.children.isEmpty)
        #expect(ghost.text == CodexSource.missingSubagentNote)
        #expect(transcript.warnings.contains { $0.contains("有 1 個子代理") })
        #expect(transcript.blocks.first?.preview == "請修正錯誤")
        let command = transcript.entries[2]
        #expect(command.output == "a.py\n")
        #expect(command.attributes.contains(EntryAttribute("耗時", "1.5 秒")))
        let subagent = transcript.entries[4]
        #expect(subagent.title == "Harvey")
        #expect(subagent.children.map(\.text) == ["review a.py", "looks good"])
        #expect(transcript.warnings.contains { $0.contains("brandNewType") })
    }

    @Test func missingFolderGivesReadableError() async {
        let source = CodexSource(root: URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)"))
        await #expect(throws: SourceError.self) {
            _ = try await source.listSessions()
        }
    }

    @Test func requestPreviewExtractsTypedRequest() {
        #expect(CodexItemParser.requestPreview("ctx\n## My request for Codex:\n  做這個 ") == "做這個")
        #expect(CodexItemParser.requestPreview("# Context\n## Open tabs:\n- a\n## My request:\n第二種標記") == "第二種標記")
        let reply = #"<send_user_message_question_reply>[{"answer":"好"}]</send_user_message_question_reply>"#
        #expect(CodexItemParser.requestPreview(reply) == "（回覆提問）好")
        #expect(CodexItemParser.requestPreview("plain") == nil)
    }
}

@Suite struct ParallelismTests {
    @Test func defaultReservesSixCores() {
        #expect(ParallelismConfig.current(environment: [:], activeCores: 18).workerCount == 12)
        #expect(ParallelismConfig.current(environment: [:], activeCores: 4).workerCount == 1)
    }

    @Test func environmentOverrides() {
        #expect(ParallelismConfig.current(environment: ["SESSION_EXPORTER_WORKERS": "3"], activeCores: 18).workerCount == 3)
        #expect(ParallelismConfig.current(environment: ["SESSION_EXPORTER_RESERVED_CORES": "2"], activeCores: 18).workerCount == 16)
    }

    @Test func concurrentMapKeepsOrder() async throws {
        let result = try await concurrentMap(Array(0..<50), limit: 4) { value in
            try await Task.sleep(nanoseconds: UInt64((50 - value) * 100_000))
            return value * 2
        }
        #expect(result == (0..<50).map { $0 * 2 })
    }
}
