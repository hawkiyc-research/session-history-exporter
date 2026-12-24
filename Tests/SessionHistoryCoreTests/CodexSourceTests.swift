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
        #expect(sessions[0].lastMessageAt == Date(milliseconds: 1_800_000_000_006))
        #expect(sessions[1].lastMessageAt == nil && sessions[1].listDate == sessions[1].updatedAt)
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

/// A thread whose user went back to an earlier message (two histories), and a thread forked from it.
final class CodexRewindFixture {
    static let thread = "019e0000-0000-7000-8000-000000000001"
    static let rewound = "019e0000-0000-7000-8000-000000000002"
    static let fork = "019e0000-0000-7000-8000-000000000003"
    let root: URL

    deinit { try? FileManager.default.removeItem(at: root) }

    init() throws {
        root = try TestDirectory.make(prefix: "codex-rewind")
        let day = root.appendingPathComponent("sessions/2026/12/01", isDirectory: true)
        try FileManager.default.createDirectory(at: day, withIntermediateDirectories: true)
        // Codex may have compressed a file since it stored the path; only the names matter.
        let names = ["rollout-2026-12-01T10-00-00-\(Self.thread).jsonl.zst",
                     "rollout-2026-12-01T11-00-00-\(Self.thread)_\(Self.rewound).jsonl",
                     "rollout-2026-12-01T12-00-00-\(Self.fork).jsonl"]
        for name in names { try Data().write(to: day.appendingPathComponent(name)) }

        let state = try SQLiteDatabase(path: root.appendingPathComponent("state_5.sqlite").path, readOnly: false, create: true)
        try state.execute("""
            CREATE TABLE threads (id TEXT PRIMARY KEY, rollout_path TEXT, title TEXT, cwd TEXT, created_at INTEGER,
                updated_at INTEGER, archived INTEGER, source TEXT)
            """)
        for (id, file, updated) in [(Self.thread, names[1], Int64(200)), (Self.fork, names[2], 100)] {
            try state.execute("INSERT INTO threads VALUES (?,?,?,?,?,?,?,?)", [
                .text(id), .text(day.appendingPathComponent(file).path), .text("prompt"), .text("/tmp"),
                .integer(1_800_000_000), .integer(1_800_000_000 + updated), .integer(0), .text("vscode")])
        }
        try Data("""
            {"id":"\(Self.thread)","thread_name":"舊名稱","updated_at":"2026-12-01T10:00:00Z"}
            {"id":"\(Self.thread)","thread_name":"新名稱","updated_at":"2026-12-01T11:00:00Z"}

            """.utf8).write(to: root.appendingPathComponent("session_index.jsonl"))

        let history = try SQLiteDatabase(path: root.appendingPathComponent("thread_history_1.sqlite").path, readOnly: false, create: true)
        try history.execute("""
            CREATE TABLE thread_items (thread_id TEXT, turn_id TEXT, item_id TEXT, rollout_ordinal INTEGER,
                created_at_ms INTEGER, item_json TEXT, item_type TEXT)
            """)
        try history.execute("""
            CREATE TABLE thread_turns (thread_id TEXT, turn_id TEXT, rollout_ordinal INTEGER, rollout_end_ordinal INTEGER)
            """)
        // The user went back to before turn b, which starts at 40; the new history starts at 42.
        let turns: [(String, String, Int64, Int64?)] = [
            (Self.thread, "a", 5, 39), (Self.thread, "b", 40, 60),
            (Self.rewound, "c", 42, nil), (Self.fork, "d", 70, 80),
        ]
        for (thread, turn, start, end) in turns {
            try history.execute("INSERT INTO thread_turns VALUES (?,?,?,NULLIF(?,0))",
                                [.text(thread), .text(turn), .integer(start), .integer(end ?? 0)])
        }
        let items: [(String, String, String, Int64, String, String)] = [
            (Self.thread, "a", "item-1", 8, "userMessage", "first question"),
            (Self.thread, "a", "item-2", 30, "agentMessage", "first answer"),
            (Self.thread, "b", "item-3", 41, "userMessage", "abandoned question"),
            (Self.thread, "b", "item-4", 55, "agentMessage", "abandoned answer"),
            (Self.rewound, "c", "item-1", 45, "userMessage", "new question"),
            (Self.rewound, "c", "item-2", 50, "agentMessage", "new answer"),
            (Self.fork, "d", "item-1", 75, "userMessage", "question after the fork"),
        ]
        for (thread, turn, id, ordinal, type, text) in items {
            let json = type == "userMessage" ? #"{"content":[{"type":"text","text":"\#(text)"}]}"# : #"{"text":"\#(text)"}"#
            try history.execute("INSERT INTO thread_items VALUES (?,?,?,?,?,?,?)", [
                .text(thread), .text(turn), .text(id), .integer(ordinal), .integer(1_800_000_000_000 + ordinal), .text(json), .text(type)])
        }
    }

    var source: CodexSource { CodexSource(root: root, parallelism: ParallelismConfig(workerCount: 2)) }
}

@Suite struct CodexHistoryTests {
    @Test func checksDoNotFollowItemNumbersIntoADifferentRollout() async throws {
        let fixture = try CodexRewindFixture()
        let source = fixture.source
        let session = try #require(try await source.listSessions().first)
        let state = try SQLiteDatabase(path: fixture.root.appendingPathComponent("state_5.sqlite").path, readOnly: false)
        let thread = CodexRewindFixture.thread
        func useRollout(_ suffix: String) throws {
            try state.execute("UPDATE threads SET rollout_path = ? WHERE id = ?",
                              [.text("rollout-2026-12-01T10-00-00-\(thread)\(suffix).jsonl"), .text(thread)])
        }
        try useRollout("")
        let old = try await source.loadTranscript(for: session)
        try useRollout("_" + CodexRewindFixture.rewound)
        let fresh = try await source.loadTranscript(for: session)
        #expect(old.blocks.map(\.preview) == ["first question", "first answer", "abandoned question", "abandoned answer"])
        #expect(fresh.blocks.map(\.preview) == ["first question", "first answer", "new question", "new answer"])
        #expect(BlockSelection.carryOver([1, 2, 3], from: old.blocks, to: fresh.blocks) == [1])
    }

    @Test func joinsTheHistoriesOfARewoundThread() async throws {
        let fixture = try CodexRewindFixture()
        let session = try #require(try await fixture.source.listSessions().first)
        #expect(session.lastMessageAt == Date(milliseconds: 1_800_000_000_050))
        let transcript = try await fixture.source.loadTranscript(for: session)
        #expect(transcript.entries.map(\.text) == ["first question", "first answer", "new question", "new answer"])
        #expect(Set(transcript.entries.map(\.id)).count == 4)
        #expect(transcript.warnings.isEmpty)
    }

    @Test func saysWhenAThreadWasForked() async throws {
        let fixture = try CodexRewindFixture()
        let session = try #require(try await fixture.source.listSessions().last)
        let transcript = try await fixture.source.loadTranscript(for: session)
        #expect(transcript.entries.map(\.text) == ["question after the fork"])
        #expect(transcript.warnings.count == 1)
        #expect(transcript.warnings[0].contains("分支"))
    }

    @Test func usesTheIndexFileWhenTheDatabaseHasNoNames() async throws {
        let fixture = try CodexRewindFixture()
        #expect(try await fixture.source.listSessions().map(\.title) == ["新名稱", "prompt"])
    }

    @Test func asksForAnUpdateWhenOnlyTheOldFilesExist() async throws {
        let root = try TestDirectory.make(prefix: "codex-old")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("sessions"), withIntermediateDirectories: true)
        do {
            _ = try await CodexSource(root: root).listSessions()
            Issue.record("expected an error")
        } catch SourceError.needsAppUpdate {}
    }

    @Test func parsesRolloutFileNames() {
        let thread = CodexRewindFixture.thread, rollout = CodexRewindFixture.rewound
        #expect(CodexRolloutNames.parse("rollout-2026-12-01T10-00-00-\(thread).jsonl.zst")! == (thread, thread))
        #expect(CodexRolloutNames.parse("rollout-2026-12-01T10-00-00-\(thread)_\(rollout).jsonl")! == (thread, rollout))
        #expect(CodexRolloutNames.parse("notes.jsonl") == nil)
        #expect(CodexRolloutNames.parse("rollout-short.jsonl") == nil)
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
