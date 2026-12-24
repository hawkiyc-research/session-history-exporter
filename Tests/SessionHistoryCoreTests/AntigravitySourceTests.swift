import Foundation
import Testing
@testable import SessionHistoryCore

/// Builds a miniature ~/.gemini/antigravity folder: the summaries database and one database
/// per conversation, with steps encoded like Antigravity 2.39 stores them.
final class AntigravityFixture {
    let root: URL

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    init() throws {
        root = try TestDirectory.make(prefix: "antigravity-fixture")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("conversations"), withIntermediateDirectories: true)

        let summaries = try SQLiteDatabase(path: root.appendingPathComponent("conversation_summaries.db").path, readOnly: false, create: true)
        try summaries.execute("""
            CREATE TABLE conversation_summaries (conversation_id text, title text, preview text, step_count integer,
              last_modified_time datetime, workspace_uris text, parent_conversation_id text, agent_name text)
            """)
        let rows: [[SQLiteValue]] = [
            [.text("main"), .text("主對話"), .text(""), .integer(9), .text("2026-11-26 08:09:58.050806+00:00"),
             .text(#"["file:///tmp/my%20proj"]"#), .text(""), .text("")],
            [.text("untitled"), .text(""), .text(""), .integer(1), .text("2026-11-01 01:00:00+00:00"),
             .text(""), .text(""), .text("")],
            [.text("linked"), .text(""), .text(""), .integer(2), .text("2026-11-26 08:01:00+00:00"),
             .text(""), .text("main"), .text("research")],
            [.text("orphan"), .text(""), .text(""), .integer(1), .text("2026-11-26 08:00:30+00:00"),
             .text(""), .text("main"), .text("research")],
            // Listed in the summaries but its content file is gone: not shown.
            [.text("deleted"), .text("已刪除"), .text(""), .integer(1), .text("2026-11-26 08:00:00+00:00"),
             .text(""), .text(""), .text("")],
        ]
        for row in rows {
            try summaries.execute("INSERT INTO conversation_summaries VALUES (?,?,?,?,?,?,?,?)", row)
        }

        let base: UInt64 = 1_800_000_000
        try conversation("main", steps: [
            Self.step(0, 14, time: base) { $0.message(19) { $0.string(2, "請檢查 a.py") } },
            Self.step(1, 15, time: base + 1) {
                $0.message(20) {
                    $0.string(3, "先讀檔案")
                    $0.string(1, "我來看看。")
                    $0.message(7) { $0.string(1, "c1"); $0.string(2, "run_command"); $0.string(3, #"{"CommandLine":"ls","Cwd":"/tmp","toolSummary":"列出檔案"}"#) }
                    $0.message(7) { $0.string(1, "c2"); $0.string(2, "replace_file_content"); $0.string(3, #"{"TargetFile":"/tmp/a.py","TargetContent":"x","ReplacementContent":"y"}"#) }
                    $0.message(7) { $0.string(1, "c3"); $0.string(2, "invoke_subagent"); $0.string(3, #"{"Subagents":[{"Prompt":"檢查測試"}],"toolSummary":"啟動研究"}"#) }
                }
            },
            Self.toolResult(2, call: "c1", name: "run_command", output: "a.py\n", time: base + 2),
            Self.toolResult(3, call: "c2", name: "replace_file_content",
                            output: "The following changes were made.\n[diff_block_start]\n@@ -1 +1 @@\n-x\n+y\n[diff_block_end]\nnote", time: base + 3),
            Self.toolResult(4, call: "c3", name: "invoke_subagent",
                            output: #"Created the following subagents: { "conversationId": "linked" }"#, time: base + 4),
            Self.toolResult(5, call: "c4", name: "view_file", output: "", time: base + 5, status: 7,
                            arguments: #"{"AbsolutePath":"/tmp/b.py"}"#),
            Self.step(6, 17, time: base + 6) { $0.message(24) { $0.message(3) { $0.string(1, "Individual quota reached.") } } },
            Self.step(7, 23, time: base + 7) { $0.message(30) { $0.string(5, "<summary>摘要</summary>") } },
            Self.step(8, 999, time: base + 8) { $0.string(1, "future step") },
        ])
        try conversation("linked", steps: [
            Self.step(0, 101, time: base + 4) {
                $0.message(114) {
                    $0.message(2) { $0.string(1, "Message from Parent Agent") }
                    $0.message(4) { $0.string(3, "main"); $0.string(4, "檢查測試") }
                }
            },
            Self.step(1, 15, time: base + 5) { $0.message(20) { $0.string(1, "測試都通過") } },
        ])
        // Started before the user's question: placed first.
        try conversation("orphan", steps: [
            Self.step(0, 15, time: base - 100) { $0.message(20) { $0.string(1, "較早的子代理") } },
        ])
        try conversation("untitled", steps: [
            Self.step(0, 14, time: base - 1000) { $0.message(19) { $0.string(2, "\n第一個問題\n第二行") } },
        ])
    }

    var source: AntigravitySource {
        AntigravitySource(roots: [root, root.appendingPathComponent("missing")], parallelism: ParallelismConfig(workerCount: 4))
    }

    private func conversation(_ id: String, steps: [(Int, Int, Int, Data)]) throws {
        let db = try SQLiteDatabase(path: root.appendingPathComponent("conversations/\(id).db").path, readOnly: false, create: true)
        try db.execute("CREATE TABLE steps (idx integer, step_type integer, status integer, step_payload blob, step_format integer)")
        for (index, type, status, payload) in steps {
            try db.execute("INSERT INTO steps VALUES (?,?,?,?,0)",
                           [.integer(Int64(index)), .integer(Int64(type)), .integer(Int64(status)), .blob(payload)])
        }
    }

    static func step(_ index: Int, _ type: Int, time: UInt64, status: Int = 3,
                     _ body: (inout ProtoWriter) -> Void) -> (Int, Int, Int, Data) {
        var writer = ProtoWriter()
        writer.varint(1, UInt64(type))
        writer.varint(4, UInt64(status))
        writer.message(5) { $0.message(1) { $0.varint(1, time); $0.varint(2, 500_000_000) } }
        body(&writer)
        return (index, type, status, writer.data)
    }

    static func toolResult(_ index: Int, call: String, name: String, output: String, time: UInt64,
                           status: Int = 3, arguments: String = "{}") -> (Int, Int, Int, Data) {
        var writer = ProtoWriter()
        writer.varint(1, 132)
        writer.varint(4, UInt64(status))
        writer.message(5) {
            $0.message(1) { $0.varint(1, time) }
            $0.message(4) { $0.string(1, call); $0.string(2, name); $0.string(3, arguments) }
        }
        writer.message(140) { $0.message(2) { $0.string(1, output) } }
        return (index, 132, status, writer.data)
    }
}

@Suite struct AntigravitySourceTests {
    @Test func rollbackKeepsTheNewVersionOfACheckedStepAndDropsLaterSteps() throws {
        let log = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: log) }
        func parse(_ lines: [String]) throws -> [MessageBlock] {
            try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: log)
            let parsed = try AntigravityTranscriptLog.parse(log.path, conversationID: "fixture", parentID: nil)
            return MessageBlock.group(parsed.entries)
        }
        let lines = [
            #"{"step_index":0,"type":"USER_INPUT","content":"question"}"#,
            #"{"step_index":1,"type":"PLANNER_RESPONSE","thinking":"before","content":"old answer"}"#,
            #"{"step_index":2,"type":"USER_INPUT","content":"removed question"}"#,
            #"{"step_index":3,"type":"PLANNER_RESPONSE","content":"removed answer"}"#,
        ]
        let old = try parse(lines)
        let fresh = try parse(lines + [#"{"step_index":1,"type":"PLANNER_RESPONSE","content":"new answer"}"#])
        #expect(old.count == 4 && fresh.count == 2)
        let checks = BlockSelection.carryOver([1, 3], from: old, to: fresh)
        #expect(checks == [1])
        #expect(fresh.filter { checks.contains($0.id) }.flatMap(\.entries).map(\.text) == ["new answer"])
    }

    /// Folders without a summaries database, with conversations in the old `.pb` format.
    @Test func readsTheTextLogOfOldConversations() async throws {
        let root = try TestDirectory.make(prefix: "antigravity-old").appendingPathComponent("antigravity-ide")
        defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
        let logs = root.appendingPathComponent("brain/logged/.system_generated/logs")
        for folder in [logs, root.appendingPathComponent("conversations")] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        for name in ["logged.pb", "unreadable.pb"] {
            try Data([1, 2, 3]).write(to: root.appendingPathComponent("conversations/\(name)"))
        }
        let lines = [
            #"{"step_index":0,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-03-01T08:00:00Z","content":"<USER_REQUEST>\n舊版問題\n</USER_REQUEST>\n<ADDITIONAL_METADATA>\ntime\n</ADDITIONAL_METADATA>"}"#,
            #"{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-03-01T08:00:01Z","thinking":"想一下","content":"看檔案","tool_calls":[{"name":"run_command","args":{"CommandLine":"ls"}},{"name":"view_file","args":{"AbsolutePath":"/tmp/a"}}]}"#,
            #"{"step_index":2,"source":"MODEL","type":"GENERIC","status":"DONE","created_at":"2026-03-01T08:00:02Z","content":"a.py"}"#,
            #"{"step_index":3,"source":"MODEL","type":"GENERIC","status":"ERROR","created_at":"2026-03-01T08:00:03Z","content":"","error":"no such file"}"#,
            #"{"step_index":4,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-03-01T08:00:04Z","content":"被倒回的問題"}"#,
            #"{"step_index":5,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-03-01T08:00:05Z","content":"被倒回的回答"}"#,
            #"{"step_index":4,"source":"SYSTEM","type":"CHECKPOINT","status":"DONE","created_at":"2026-03-01T08:00:06Z","content":"摘要"}"#,
        ]
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: logs.appendingPathComponent("transcript.jsonl"))

        let source = AntigravitySource(roots: [root], parallelism: ParallelismConfig(workerCount: 2))
        let sessions = try await source.listSessions()
        #expect(sessions.count == 2)
        let logged = try #require(sessions.first { $0.sessionID == "logged" })
        #expect(logged.title == "舊版問題")
        #expect(logged.lastMessageAt == TextHelpers.parseISODate("2026-03-01T08:00:01Z"))
        #expect(logged.detail == "Antigravity IDE · 舊格式")

        let entries = try await source.loadTranscript(for: logged).entries
        #expect(entries.map(\.category) == [.message, .reasoning, .message, .toolCall, .toolCall, .system])
        #expect(entries[0].text == "舊版問題")
        #expect(entries[3].text == "ls" && entries[3].output == "a.py")
        #expect(entries[4].output == "no such file")
        #expect(Set(entries.map(\.id)).count == entries.count)

        let unreadable = try #require(sessions.first { $0.sessionID == "unreadable" })
        let empty = try await source.loadTranscript(for: unreadable)
        #expect(empty.entries.isEmpty)
        #expect(empty.warnings.contains { $0.contains(".pb") })
    }

    @Test func protobufRoundTrip() throws {
        var writer = ProtoWriter()
        writer.varint(1, 300)
        writer.message(5) { $0.message(1) { $0.varint(1, 1_800_000_000) } }
        writer.string(19, "中文")
        let message = try #require(ProtoMessage(writer.data))
        #expect(message.int(1) == 300)
        #expect(message.int(at: [5, 1, 1]) == 1_800_000_000)
        #expect(message.string(19) == "中文")
        #expect(ProtoMessage(Data([0x0A, 0x05, 0x01])) == nil) // length runs past the end
    }

    @Test func listsTopLevelConversations() async throws {
        let fixture = try AntigravityFixture()
        let sessions = try await fixture.source.listSessions()
        #expect(sessions.map(\.sessionID) == ["main", "untitled"])

        let main = sessions[0]
        #expect(main.title == "主對話")
        #expect(main.workspace == "/tmp/my proj")
        #expect(main.detail == "Antigravity · 子代理 2 個")
        #expect(main.createdAt == Date(timeIntervalSince1970: 1_800_000_000.5))
        #expect(main.updatedAt.map { Int($0.timeIntervalSince1970) } == 1_795_680_598)
        #expect(main.listDate == Date(timeIntervalSince1970: 1_800_000_001.5))
        #expect(sessions[1].lastMessageAt == Date(timeIntervalSince1970: 1_799_999_000.5))

        #expect(sessions[1].title == "第一個問題")
    }

    @Test func loadsStepsToolsAndSubagents() async throws {
        let fixture = try AntigravityFixture()
        let source = fixture.source
        let main = try #require(try await source.listSessions().first)
        let transcript = try await source.loadTranscript(for: main)
        let entries = transcript.entries

        #expect(entries.map(\.category) == [.subagent, .message, .reasoning, .message, .toolCall, .fileChange,
                                            .subagent, .toolCall, .system, .system])
        let orphan = entries[0]
        #expect(orphan.title == "子代理（research）" && orphan.children.map(\.text) == ["較早的子代理"])

        #expect(entries[1].isUserMessage && entries[1].text == "請檢查 a.py")
        #expect(entries[2].text == "先讀檔案")
        #expect(entries[3].text == "我來看看。")
        #expect(entries[4].title == "執行指令" && entries[4].text == "ls" && entries[4].output == "a.py\n")
        #expect(entries[4].attributes.contains(EntryAttribute("說明", "列出檔案")))
        #expect(entries[5].text == "@@ -1 +1 @@\n-x\n+y" && entries[5].output == nil)

        let agent = entries[6]
        // The task shows once: in the sub-agent's own conversation.
        #expect(agent.title == "啟動研究" && agent.text.isEmpty)
        #expect(agent.children.map(\.text) == ["檢查測試", "測試都通過"])
        #expect(agent.children[0].isUserMessage)

        #expect(entries[7].title == "讀取檔案" && entries[7].attributes.contains(EntryAttribute("狀態", "錯誤")))
        #expect(entries[8].title == "錯誤" && entries[8].text == "Individual quota reached.")
        #expect(entries[9].title == "對話壓縮摘要")

        #expect(transcript.warnings.contains { $0.contains("類型 999") })
        #expect(transcript.warnings.contains { $0.contains("有 1 個子代理找不到啟動它的步驟") })
    }

    @Test func parsesGoTimestamps() throws {
        let parsed = try #require(AntigravitySource.parseTime("2026-11-26 08:09:58.050806+00:00"))
        #expect(abs(parsed.timeIntervalSince1970 - 1_795_680_598.050) < 0.001)
        #expect(AntigravitySource.parseTime("0001-01-01 00:00:00+00:00") == nil)
    }

    @Test func missingDataIsReported() async throws {
        let root = try TestDirectory.make(prefix: "antigravity-empty")
        defer { try? FileManager.default.removeItem(at: root) }
        await #expect(throws: SourceError.self) { try await AntigravitySource(roots: [root]).listSessions() }
    }
}
