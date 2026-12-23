import Foundation
import Testing
@testable import SessionHistoryCore

@Suite struct SessionProjectTests {
    @Test func foldersAndScratchSpaces() {
        for source in SourceKind.allCases {
            for value in [nil, "", " \n", "/"] as [String?] {
                #expect(SessionProject.fromWorkspace(value, source: source) == .headless(source))
            }
            let first = SessionProject.fromWorkspace("/a/repo/", source: source)
            #expect(first.name == "repo")
            #expect(first == .fromWorkspace("/a/repo", source: source))
            #expect(first != .fromWorkspace("/b/repo", source: source))
            #expect(SessionProject.fromWorkspace("/a/headless", source: source) != .headless(source))
        }
        #expect(SessionProject.headless(.codex).id != SessionProject.headless(.claudeCode).id)
        let scratch = "/home/Library/Application Support/Claude/scratch-workspaces/a/b/scratch-2026-12-12-123456"
        #expect(SessionProject.fromWorkspace(scratch, source: .claudeCode).name == "headless")
        #expect(SessionProject.fromWorkspace("/a/scratch-123", source: .claudeCode).name == "scratch-123")
        #expect(SessionProject.fromWorkspace("/a/repo/.claude/worktrees/temp", source: .claudeCode).name == "repo")
        #expect(SessionProject.fromWorkspace("/home/Documents/Codex/2026-12-12/chat", source: .codex).name == "headless")
    }

    @Test func codexPrefersAssignmentsOverCwdAndUnifiesLegacyIDs() async throws {
        let fixture = try CodexFixture()
        let state = try SQLiteDatabase(path: fixture.root.appendingPathComponent("state_5.sqlite").path, readOnly: false)
        try state.execute("CREATE TABLE projects(id TEXT, name TEXT)")
        try state.execute("CREATE TABLE project_roots(project_id TEXT, path TEXT, position INTEGER)")
        try state.execute("INSERT INTO projects VALUES('p', 'Display name'), ('q', 'Parent')")
        try state.execute("INSERT INTO project_roots VALUES('p', '/tmp/proj', 0), ('p', '/extra', 1), ('q', '/tmp', 0)")
        try state.execute("ALTER TABLE threads ADD COLUMN project_id TEXT")
        let desktop = try SQLiteDatabase(path: fixture.root.appendingPathComponent(".codex-global-state.sqlite").path,
                                         readOnly: false, create: true)
        try desktop.execute("CREATE TABLE settings(scope TEXT, key TEXT, value TEXT)")
        try desktop.execute(#"INSERT INTO settings VALUES('global','local-projects','{"legacy":{"name":"Old","rootPaths":["/tmp/proj"]}}')"#)
        try desktop.execute(#"INSERT INTO settings VALUES('global','thread-project-assignments','{"old":{"projectId":"legacy"}}')"#)
        let sessions = try await fixture.source.listSessions()
        #expect(sessions.map(\.project.name) == ["Display name", "Display name"])
        #expect(sessions.first?.project.id == sessions.last?.project.id)
        #expect(sessions.last?.workspace == "/tmp/old")

        try desktop.execute(#"INSERT INTO settings VALUES('global','projectless-thread-ids','["main"]')"#)
        try state.execute("UPDATE threads SET project_id='q' WHERE id='old'")
        let fresh = try await fixture.source.listSessions()
        #expect(fresh.map(\.project.name) == ["headless", "Parent"])
        let projects = try CodexProjects(state: state, root: fixture.root)
        #expect(projects.project(thread: "x", id: nil, workspace: "/extra/sub")?.name == "Display name")
        #expect(projects.project(thread: "y", id: nil, workspace: "/tmp/project")?.name == "Parent")
    }

    @Test func defaultNamesReflectRealSelectionAndKeepTheTime() {
        func session(_ source: SourceKind, _ path: String?) -> SessionSummary {
            SessionSummary(source: source, sessionID: UUID().uuidString, title: "話題", workspace: path,
                           locator: .codex(threadID: "id"))
        }
        func name(_ sessions: [SessionSummary]) -> String? {
            Exporters.suggestedFileName(for: sessions, format: .markdown, exportedAt: FileNameTests.date)
        }
        let suffix = "_\(FileNameTests.stamp).md"
        let a = session(.claudeCode, "/one/First:Name")
        #expect(name([]) == nil)
        #expect(name([a]) == "話題" + suffix)
        #expect(name([a, session(.claudeCode, a.workspace)]) == "Claude_First_Name" + suffix)
        #expect(name([a, session(.claudeCode, "/two/First:Name")]) == "Claude" + suffix)
        #expect(name([session(.codex, nil), session(.codex, "")]) == "ChatGPT_headless" + suffix)
        #expect(name([session(.antigravity, "/one"), session(.antigravity, nil)]) == "Antigravity" + suffix)
        #expect(name([a, session(.codex, a.workspace)]) == nil)
        let path = "/" + String(repeating: "🪁", count: 90)
        let long = name([session(.codex, path), session(.codex, path)])
        #expect(long?.hasSuffix(suffix) == true)
        #expect((long?.utf8.count ?? 999) <= 255)
    }
}
