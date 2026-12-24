import Foundation
import Testing
@testable import SessionHistoryCore

/// Builds a miniature ~/.claude folder plus desktop session records.
/// The folder is removed when the fixture is released.
final class ClaudeFixture {
    let root: URL
    var configRoot: URL { root.appendingPathComponent("config") }
    var desktopRoot: URL { root.appendingPathComponent("desktop") }
    var project: URL { configRoot.appendingPathComponent("projects/-tmp-proj") }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    init() throws {
        root = try TestDirectory.make(prefix: "claude-fixture")
        let fm = FileManager.default
        try fm.createDirectory(at: project.appendingPathComponent("s2/subagents"), withIntermediateDirectories: true)
        try fm.createDirectory(at: desktopRoot.appendingPathComponent("acct/org"), withIntermediateDirectories: true)

        // Shared beginning of the desktop conversation (both files contain it).
        let start = [
            #"{"type":"user","uuid":"u1","parentUuid":null,"timestamp":"2026-12-01T10:00:00.000Z","cwd":"/tmp/proj","origin":{"kind":"human"},"message":{"role":"user","content":"第一個問題"}}"#,
            #"{"type":"assistant","uuid":"a1","parentUuid":"u1","timestamp":"2026-12-01T10:00:01.000Z","message":{"content":[{"type":"thinking","thinking":"想一下"}]}}"#,
            #"{"type":"assistant","uuid":"a1b","parentUuid":"a1","message":{"content":[{"type":"tool_use","id":"t1","name":"Bash","input":{"command":"ls","description":"列出檔案"}}]}}"#,
            #"{"type":"user","uuid":"r1","parentUuid":"a1b","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":"a.txt"}]},"toolUseResult":{"stdout":"a.txt","stderr":""}}"#,
            #"{"type":"assistant","uuid":"a2","parentUuid":"r1","message":{"content":[{"type":"text","text":"完成"}]}}"#,
        ]
        // The user rewound to "a2" and continued in a new CLI session: these two lines are abandoned.
        let abandoned = [
            #"{"type":"user","uuid":"u2","parentUuid":"a2","origin":{"kind":"human"},"message":{"content":"被倒回的問題"}}"#,
            #"{"type":"assistant","uuid":"a3","parentUuid":"u2","message":{"content":[{"type":"text","text":"被倒回的回答"}]}}"#,
        ]
        let continued = [
            #"{"type":"mode","mode":"default"}"#,
            #"{"type":"user","uuid":"u3","parentUuid":"a2","origin":{"kind":"human"},"message":{"content":[{"type":"text","text":"<system-reminder>context</system-reminder>第二個問題"},{"type":"image","source":{}}]}}"#,
            #"{"type":"assistant","uuid":"a4","parentUuid":"u3","message":{"content":[{"type":"tool_use","id":"t2","name":"Edit","input":{"file_path":"/tmp/proj/a.py","old_string":"x","new_string":"y"}}]}}"#,
            #"{"type":"user","uuid":"r2","parentUuid":"a4","message":{"content":[{"type":"tool_result","tool_use_id":"t2","content":"ok"}]},"toolUseResult":{"type":"update","structuredPatch":[{"oldStart":1,"oldLines":1,"newStart":1,"newLines":1,"lines":["-x","+y"]}]}}"#,
            #"{"type":"assistant","uuid":"a5","parentUuid":"r2","message":{"content":[{"type":"tool_use","id":"t3","name":"Agent","input":{"description":"檢查程式","prompt":"請檢查 a.py","subagent_type":"Explore"}}]}}"#,
            #"{"type":"user","uuid":"side","parentUuid":"a5","isSidechain":true,"message":{"content":"sidechain"}}"#,
            #"{"type":"user","uuid":"r3","parentUuid":"a5","message":{"content":[{"type":"tool_result","tool_use_id":"t3","content":"子代理結果"}]}}"#,
            #"{"type":"attachment","uuid":"q1","parentUuid":"r3","attachment":{"type":"queued_command","prompt":"插隊的訊息","commandMode":"prompt","origin":{"kind":"human"}}}"#,
            #"{"type":"system","subtype":"compact_boundary","uuid":"c1","parentUuid":null,"logicalParentUuid":"q1","compactMetadata":{"trigger":"auto","preTokens":1000}}"#,
            #"{"type":"user","uuid":"cs","parentUuid":"c1","isCompactSummary":true,"message":{"content":"摘要內容<system-reminder>x</system-reminder>"}}"#,
            #"{"type":"user","uuid":"b1","parentUuid":"cs","message":{"content":"<bash-input>pwd</bash-input><bash-stdout>/tmp/proj</bash-stdout><bash-stderr></bash-stderr>"}}"#,
            #"{"type":"user","uuid":"n1","parentUuid":"b1","origin":{"kind":"task-notification"},"message":{"content":"<task-notification>done</task-notification>"}}"#,
            #"{"type":"user","uuid":"m1","parentUuid":"n1","message":{"content":"<system-reminder>背景工作完成</system-reminder>"}}"#,
            #"{"type":"custom-title","customTitle":"不採用的標題"}"#,
        ]
        try write(start + abandoned, to: project.appendingPathComponent("s1.jsonl"))
        try write(start + continued, to: project.appendingPathComponent("s2.jsonl"))

        try write([
            #"{"type":"user","uuid":"su1","isSidechain":true,"message":{"content":"請檢查 a.py"}}"#,
            #"{"type":"assistant","uuid":"sa1","isSidechain":true,"message":{"content":[{"type":"text","text":"a.py 沒問題"}]}}"#,
        ], to: project.appendingPathComponent("s2/subagents/agent-x.jsonl"))
        try write([#"{"agentType":"Explore","description":"檢查程式","toolUseId":"t3"}"#],
                  to: project.appendingPathComponent("s2/subagents/agent-x.meta.json"))

        // CLI-only sessions: one renamed with /rename, one titled by its first prompt.
        try write([
            #"{"type":"user","uuid":"c-u1","timestamp":"2026-11-01T08:00:00Z","cwd":"/tmp/cli","origin":{"kind":"human"},"message":{"content":"原本的問題"}}"#,
            #"{"type":"assistant","uuid":"c-a1","parentUuid":"c-u1","message":{"content":[{"type":"text","text":"好"}]}}"#,
            #"{"type":"custom-title","customTitle":"自訂標題"}"#,
        ], to: project.appendingPathComponent("cli.jsonl"))
        try write([
            #"{"type":"user","uuid":"d-u0","timestamp":"2026-11-02T08:00:00Z","cwd":"/tmp/cli","isMeta":true,"message":{"content":"caveat"}}"#,
            #"{"type":"user","uuid":"d-u1","timestamp":"2026-11-02T08:00:01Z","cwd":"/tmp/cli","origin":{"kind":"human"},"message":{"content":"<system-reminder>r</system-reminder>幫我寫測試\n第二行"}}"#,
        ], to: project.appendingPathComponent("cli2.jsonl"))
        // Bookkeeping only: not a conversation.
        try write([#"{"type":"mode","mode":"default"}"#], to: project.appendingPathComponent("empty.jsonl"))

        let record = #"""
        {"sessionId":"local_desk","title":"桌面標題","cliSessionId":"s2","priorCliSessionIds":["s1"],
         "cwd":"/tmp/proj","createdAt":1900000000000,"lastActivityAt":1900000100000,"isArchived":false,
         "model":"claude-test","rewindEdges":[{"parent":"s1","child":"s2","forkPoint":"a2"}]}
        """#
        try write([record], to: desktopRoot.appendingPathComponent("acct/org/local_desk.json"))
    }

    var source: ClaudeCodeSource {
        // A tiny batch size makes loading cross several batches and file boundaries.
        ClaudeCodeSource(configRoots: [configRoot, root.appendingPathComponent("second-config")], desktopSessionsRoot: desktopRoot,
                         parallelism: ParallelismConfig(workerCount: 4), decodeBatchSize: 3)
    }

    private func write(_ lines: [String], to url: URL) throws {
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: url)
    }
}

@Suite struct ClaudeCodeSourceTests {
    @Test func listsDesktopAndCLISessions() async throws {
        let fixture = try ClaudeFixture()
        let sessions = try await fixture.source.listSessions()
        #expect(sessions.count == 3)

        let desktop = try #require(sessions.first)
        #expect(desktop.title == "桌面標題")
        #expect(desktop.lastMessageAt == TextHelpers.parseISODate("2026-12-01T10:00:00Z"))
        #expect(desktop.workspace == "/tmp/proj")
        #expect(desktop.detail == "Claude 桌面版 · claude-test · 子代理 1 個")
        if case .claudeCode(let paths, let forkPoints) = desktop.locator {
            #expect(paths.map { ($0 as NSString).lastPathComponent } == ["s1.jsonl", "s2.jsonl"])
            #expect(forkPoints == ["s1": "a2"])
        } else {
            Issue.record("wrong locator")
        }

        let renamed = try #require(sessions.first { $0.sessionID == "cli" })
        #expect(renamed.title == "自訂標題")
        #expect(renamed.listDate == TextHelpers.parseISODate("2026-11-01T08:00:00Z"))
        #expect(renamed.detail == "Claude Code CLI")
        #expect(renamed.workspace == "/tmp/cli")

        let untitled = try #require(sessions.first { $0.sessionID == "cli2" })
        #expect(untitled.title == "幫我寫測試")
        #expect(!sessions.contains { $0.sessionID == "empty" })
    }

    @Test func lastMessageSkipsBookkeepingSubagentsAndRewoundAnswers() async throws {
        let fixture = try ClaudeFixture()
        let file = fixture.project.appendingPathComponent("s2.jsonl")
        let earlier = fixture.project.appendingPathComponent("s1.jsonl")
        let reply = #"{"type":"assistant","uuid":"a2","timestamp":"2026-12-01T10:01:00Z","message":{"content":[{"type":"text","text":"ok"}]}}"#
        let other = #"{"type":"user","uuid":"later","timestamp":"2026-12-02T10:00:00Z","message":{"content":"ignored"}}"#
        try Data((reply + "\n" + other).utf8).write(to: earlier)
        let lines = [
            #"{"type":"user","uuid":"child","isSidechain":true,"timestamp":"2026-12-03T10:00:00Z","message":{"content":"side"}}"#,
            #"{"type":"user","uuid":"tool","timestamp":"2026-12-04T10:00:00Z","message":{"content":[{"type":"tool_result","content":"ok"}]}}"#,
            #"{"type":"custom-title","customTitle":"\#(String(repeating: "t", count: 600_000))"}"#,
        ]
        try Data(lines.joined(separator: "\n").utf8).write(to: file)
        let sessions = try await fixture.source.listSessions()
        let desktop = try #require(sessions.first { $0.sessionID == "local_desk" })
        #expect(desktop.lastMessageAt == TextHelpers.parseISODate("2026-12-01T10:01:00Z"))
        let latest = #"{"type":"assistant","timestamp":"2026-12-05T10:00:00Z","message":{"content":[{"type":"text","text":"\#(String(repeating: "x", count: 131_072))"}]}}"#
        try Data(([other, latest] + lines).joined(separator: "\n").utf8).write(to: file)
        #expect(try ClaudeCodeSource.lastMessageDate(for: desktop) == TextHelpers.parseISODate("2026-12-05T10:00:00Z"))
    }

    @Test func rebuildsConversationAcrossFiles() async throws {
        let fixture = try ClaudeFixture()
        let source = fixture.source
        let session = try #require(try await source.listSessions().first)
        let transcript = try await source.loadTranscript(for: session)
        let entries = transcript.entries

        #expect(entries.map(\.id) == ["u1", "a1", "a1b", "a2", "u3", "a4", "a5", "q1", "c1", "cs", "b1", "n1", "m1"])
        #expect(!entries.contains { $0.text.contains("被倒回") })
        #expect(transcript.warnings.contains { $0.contains("已略過 2 則") })

        #expect(entries[1].category == .reasoning)
        #expect(entries[2].category == .toolCall && entries[2].output == "a.txt")
        #expect(entries[2].attributes.contains(EntryAttribute("說明", "列出檔案")))
        #expect(entries[4].text == "第二個問題\n\n[圖片：內嵌圖片，未匯出]")
        #expect(entries[5].category == .fileChange)
        #expect(entries[5].text == "@@ -1,1 +1,1 @@\n-x\n+y")

        let agent = entries[6]
        #expect(agent.category == .subagent && agent.title == "檢查程式")
        #expect(agent.output == nil && agent.text.isEmpty)
        #expect(agent.children.map(\.text) == ["請檢查 a.py", "a.py 沒問題"])

        #expect(entries[7].isUserMessage && entries[7].text == "插隊的訊息")
        #expect(entries[8].title == "對話已壓縮")
        #expect(entries[9].title == "對話壓縮摘要" && entries[9].text == "摘要內容")
        #expect(entries[10].isUserMessage && entries[10].text == "pwd" && entries[10].output == "/tmp/proj")
        #expect(entries[11].title == "背景工作通知")
        #expect(entries[12].title == "系統提醒" && entries[12].text == "背景工作完成")
    }

    @Test func checksFollowTheSurvivingMessagesAcrossAClaudeRewind() async throws {
        let fixture = try ClaudeFixture()
        let source = fixture.source
        let session = try #require(try await source.listSessions().first)
        var before = session
        before.locator = .claudeCode(transcriptPaths: [fixture.project.appendingPathComponent("s1.jsonl").path])
        let original = try await source.loadTranscript(for: before)
        let fresh = try await source.loadTranscript(for: session)
        #expect(original.blocks.map(\.preview) == ["第一個問題", "完成", "被倒回的問題", "被倒回的回答"])
        #expect(BlockSelection.carryOver([0, 1, 3], from: original.blocks, to: fresh.blocks) == [0, 1])
    }

    @Test func claudeMessageKeepsItsCheckWhenContentOffsetsChange() {
        func response(_ uuid: String, thinking: Bool) -> [MessageBlock] {
            var parser = ClaudeCodeLineParser()
            var content = [["type": "text", "text": "reply"]]
            if thinking { content.insert(["type": "thinking", "thinking": "before"], at: 0) }
            parser.consume(["type": "assistant", "uuid": uuid, "message": ["content": content]])
            return MessageBlock.group(parser.result.entries)
        }
        let old = response("a", thinking: true)
        let fresh = response("a", thinking: false)
        let replacement = response("b", thinking: false)
        #expect(old.first?.entries.map(\.id) == ["a#0", "a#1"])
        #expect(fresh.first?.entries.map(\.id) == ["a"])
        #expect(BlockSelection.carryOver([0], from: old, to: fresh) == [0])
        #expect(BlockSelection.carryOver([0], from: fresh, to: replacement).isEmpty)
    }

    @Test func keepsWholeEarlierFileWithoutForkPoint() async throws {
        let fixture = try ClaudeFixture()
        let paths = [fixture.project.appendingPathComponent("s1.jsonl").path,
                     fixture.project.appendingPathComponent("s2.jsonl").path]
        let session = SessionSummary(source: .claudeCode, sessionID: "plain", title: "t",
                                     locator: .claudeCode(transcriptPaths: paths))
        let transcript = try await fixture.source.loadTranscript(for: session)
        // Without a recorded rewind both branches stay, each line once.
        #expect(transcript.entries.filter { $0.text == "第一個問題" }.count == 1)
        #expect(transcript.entries.contains { $0.text == "被倒回的問題" })
    }

    @Test func assemblerCutsAtForkPointAndDeduplicates() {
        func record(_ uuid: String, _ offset: UInt64) -> ClaudeLineIndex.Record {
            .init(uuid: uuid, isMessage: true, range: LineRange(offset: offset, length: 1))
        }
        let first = ClaudeLineIndex(path: "/x/a.jsonl", records: [record("1", 0), record("2", 2), record("3", 4)])
        let second = ClaudeLineIndex(path: "/x/b.jsonl", records: [record("1", 0), record("2", 2), record("4", 4)])
        let assembly = ClaudeConversationAssembler.assemble([first, second], forkPoints: ["a": "2"])
        #expect(assembly.order == [
            .init(file: 0, range: LineRange(offset: 0, length: 1)),
            .init(file: 0, range: LineRange(offset: 2, length: 1)),
            .init(file: 1, range: LineRange(offset: 4, length: 1)),
        ])
        #expect(assembly.droppedAfterForkPoints == 1)
    }

    @Test func pastedContentPreview() {
        // Real data repeats the id on the closing tag.
        let onlyPasted = "<pasted_content id=\"1\">\n\n第一行\n第二行\n</pasted_content id=\"1\">"
        #expect(ClaudeCodeLineParser.pastedPreview(onlyPasted) == "［貼上］第一行")
        let typed = "請看這段\n<pasted_content id=\"2\">log</pasted_content>"
        #expect(ClaudeCodeLineParser.pastedPreview(typed) == "請看這段")
        #expect(ClaudeCodeLineParser.pastedPreview("沒有貼上") == nil)

        var parser = ClaudeCodeLineParser()
        parser.consume(["type": "user", "uuid": "p", "origin": ["kind": "human"], "message": ["content": onlyPasted]])
        let entry = parser.result.entries[0]
        #expect(entry.preview == "［貼上］第一行")
        #expect(entry.text.hasPrefix("［貼上的內容］"))
        #expect(entry.text.hasSuffix("［貼上的內容結束］"))

        parser.consume(["type": "user", "uuid": "e", "message": ["content": "<side-sessions-event>done</side-sessions-event>"]])
        #expect(parser.result.entries[1].title == "其他對話的狀態通知")
        #expect(!entry.text.contains("pasted_content"))
    }

    /// Sub-agents as older Claude Code versions stored them, in the second config folder.
    @Test func readsOlderSubagentLayouts() async throws {
        let root = try TestDirectory.make(prefix: "claude-old")
        defer { try? FileManager.default.removeItem(at: root) }
        let project = root.appendingPathComponent("config2/projects/-tmp-old")
        try FileManager.default.createDirectory(at: project.appendingPathComponent("old/subagents"), withIntermediateDirectories: true)
        func write(_ lines: [String], _ name: String) throws {
            try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: project.appendingPathComponent(name))
        }
        func call(_ id: String, _ prompt: String) -> String {
            #"{"type":"assistant","uuid":"call-\#(id)","message":{"content":[{"type":"tool_use","id":"\#(id)","name":"Task","input":{"description":"\#(id)","prompt":"\#(prompt)"}}]}}"#
        }
        func result(_ id: String, agentID: String? = nil) -> String {
            let extra = agentID.map { #","toolUseResult":{"agentId":"\#($0)"}"# } ?? ""
            return #"{"type":"user","uuid":"result-\#(id)","message":{"content":[{"type":"tool_result","tool_use_id":"\#(id)","content":"result \#(id)"}]}\#(extra)}"#
        }
        try write([
            #"{"type":"user","uuid":"u","timestamp":"2025-07-01T08:00:00Z","cwd":"/tmp/old","message":{"content":"舊版問題"}}"#,
            call("inline1", "task one"), call("inline2", "task two"),
            // Two sub-agents running at the same time, written into the main transcript.
            #"{"type":"user","uuid":"s1","parentUuid":null,"isSidechain":true,"message":{"content":"task one"}}"#,
            #"{"type":"user","uuid":"s2","parentUuid":null,"isSidechain":true,"message":{"content":"task two"}}"#,
            #"{"type":"assistant","uuid":"s1b","parentUuid":"s1","isSidechain":true,"message":{"content":[{"type":"text","text":"answer one"}]}}"#,
            #"{"type":"assistant","uuid":"s2b","parentUuid":"s2","isSidechain":true,"message":{"content":[{"type":"text","text":"answer two"}]}}"#,
            #"{"type":"user","uuid":"s3","parentUuid":null,"isSidechain":true,"message":{"content":"unknown task"}}"#,
            result("inline1"), result("inline2"),
            call("nometa", "task three"), result("nometa", agentID: "aaa"),
            call("beside", "task four"), result("beside", agentID: "bbb"),
            call("gone", "task five"), result("gone", agentID: "ccc"),
        ], "old.jsonl")
        try write([#"{"type":"assistant","uuid":"m1","isSidechain":true,"message":{"content":[{"type":"text","text":"answer three"}]}}"#], "old/subagents/agent-aaa.jsonl")
        try write([#"{"type":"assistant","uuid":"m2","isSidechain":true,"timestamp":"2025-07-01T08:00:00Z","message":{"content":[{"type":"text","text":"answer four"}]}}"#], "agent-bbb.jsonl")

        let source = ClaudeCodeSource(configRoots: [root.appendingPathComponent("missing"), root.appendingPathComponent("config2")],
                                      desktopSessionsRoot: nil, parallelism: ParallelismConfig(workerCount: 2))
        let sessions = try await source.listSessions()
        #expect(sessions.map(\.title) == ["舊版問題"])
        let transcript = try await source.loadTranscript(for: sessions[0])
        #expect(transcript.entries.dropFirst().map { $0.children.map(\.text) } == [
            ["task one", "answer one"], ["task two", "answer two"], ["answer three"], ["answer four"], [],
        ])
        // Only the result is left of a sub-agent whose file is gone.
        #expect(transcript.entries.last?.output == "result gone")
        #expect(transcript.entries[1].output == nil)
        #expect(transcript.warnings.count == 1 && transcript.warnings[0].contains("1 段子代理對話"))
    }

    @Test func missingProjectsFolderIsReported() async throws {
        let root = try TestDirectory.make(prefix: "claude-empty")
        defer { try? FileManager.default.removeItem(at: root) }
        let source = ClaudeCodeSource(configRoots: [root], desktopSessionsRoot: nil)
        await #expect(throws: SourceError.self) { try await source.listSessions() }
    }
}
