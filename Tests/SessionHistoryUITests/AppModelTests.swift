import Foundation
import Testing
import SessionHistoryCore
@testable import SessionHistoryUI

private actor TestSource: SessionSource {
    let kind: SourceKind
    let rootDescription = "fixture"
    private var sessions: [SessionSummary]
    private var addedReply = false

    init(kind: SourceKind = .codex) {
        self.kind = kind
        sessions = ["/one/Shared", "/two/Shared", "/one/Shared", nil].enumerated().map { i, folder in
            SessionSummary(source: kind, sessionID: "\(i)", title: "Title \(i)", workspace: folder,
                           isArchived: i == 2, locator: .codex(threadID: "\(i)"))
        }
    }

    func listSessions() async throws -> [SessionSummary] { sessions }
    func addReply() { addedReply = true }
    func removeFirst() { sessions.removeFirst() }

    func loadTranscript(for session: SessionSummary) async throws -> Transcript {
        var entries = [
            TranscriptEntry(id: "q1", role: .user, category: .message, text: "prompt"),
            TranscriptEntry(id: "tool", role: .tool, category: .toolCall, text: "command", output: "uncut output"),
            TranscriptEntry(id: "reason", role: .assistant, category: .reasoning, text: "reasoning"),
            TranscriptEntry(id: "answer", role: .assistant, category: .message, text: "response"),
        ]
        if addedReply {
            entries.append(TranscriptEntry(id: "q2", role: .user, category: .message, text: "new question"))
            entries.append(TranscriptEntry(id: "a2", role: .assistant, category: .message, text: "new answer"))
        }
        return Transcript(session: session, entries: entries)
    }
}

@MainActor
@Suite struct AppModelTests {
    private func withModel(_ test: @MainActor (AppModel, TestSource, UserDefaults) async throws -> Void) async throws {
        let name = "SessionHistoryTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let source = TestSource()
        let model = AppModel(sources: [source, TestSource(kind: .claudeCode)], defaults: defaults)
        await model.loadSessionsForSelectedSource()
        try await test(model, source, defaults)
    }

    @Test func remembersOnlyExplicitDisclosureAndScopesItByApp() async throws {
        try await withModel { model, source, defaults in
            let groups = model.visibleGroups
            #expect(groups.map(\.project.name) == ["Shared", "Shared", "headless"])
            #expect(groups.map(\.sessions.count) == [2, 1, 1])
            #expect(groups.allSatisfy { !model.isExpanded($0.project) })
            model.toggleProject(groups[0].project)
            model.toggleProject(groups[1].project)
            model.toggleProject(groups[1].project)
            model.toggleProject(groups[2].project)
            model.setApp(.codex, checked: true)
            model.searchText = "Title 1"
            #expect(model.visibleGroups.count == 1 && model.isExpanded(groups[1].project))
            model.toggleProject(groups[1].project)
            #expect(!model.isExpanded(groups[1].project))
            model.searchText = ""
            #expect(model.isExpanded(groups[0].project))
            #expect(model.isExpanded(groups[2].project))
            let relaunched = AppModel(sources: [source, TestSource(kind: .claudeCode)], defaults: defaults)
            await relaunched.loadSessionsForSelectedSource()
            #expect(relaunched.visibleGroups.map { relaunched.isExpanded($0.project) } == [true, false, true])
            #expect(relaunched.selectedSessions.isEmpty)
            relaunched.selectedSource = .claudeCode
            await relaunched.loadSessionsForSelectedSource()
            #expect(relaunched.visibleGroups.allSatisfy { !relaunched.isExpanded($0.project) })
        }
    }

    @Test func parentCheckboxesIncludeHiddenChildrenAndReflectPartialSelection() async throws {
        try await withModel { model, _, _ in
            model.showArchived = false
            model.searchText = "Title 0"
            let group = try #require(model.visibleGroups.first)
            #expect(group.visible.count == 1)
            model.setSessions(group.visible, checked: true)
            #expect(CheckState(group.sessions, checked: model.checkedSessionIDs) == .mixed)
            #expect(model.appCheckState(.codex) == .mixed)
            model.setSessions(group.sessions, checked: true)
            #expect(CheckState(group.sessions, checked: model.checkedSessionIDs) == .on)
            #expect(model.isBatch && model.canExport && model.selectedSession == nil)
            #expect(model.selectedSessions.map(\.sessionID) == ["0", "2"])
            model.searchText = "headless"
            let other = try #require(model.visibleGroups.first)
            model.setSessions(other.sessions, checked: true)
            #expect(model.selectedSessions.map(\.sessionID) == ["0", "2", "3"])
            model.setSessions(group.sessions, checked: false)
            #expect(model.selectedSession?.sessionID == "3")
            model.setApp(.codex, checked: true)
            #expect(model.selectedSessions.count == 4 && model.appCheckState(.codex) == .on)
            model.setApp(.codex, checked: false)
            #expect(model.selectedSessions.isEmpty && !model.canExport)
        }
    }

    @Test func appSwitchClearsChecksAndAnUnloadedAppCanBeCheckedDirectly() async throws {
        try await withModel { model, _, _ in
            model.setApp(.codex, checked: true)
            let previous = model.selectedSessions
            model.setApp(.claudeCode, checked: true)
            #expect(model.selectedSource == .claudeCode && model.appCheckState(.codex) == .off)
            #expect(!model.canExport)
            await model.loadSessionsForSelectedSource()
            model.setSessions(previous, checked: true)
            #expect(model.selectedSessions.count == 4)
            #expect(model.selectedSessions.allSatisfy { $0.source == .claudeCode })
            #expect(model.checkedSessionIDs.isDisjoint(with: previous.map(\.id)))
            model.selectedSource = .codex
            #expect(model.checkedSessionIDs.isEmpty && !model.canExport)
        }
    }

    @Test func batchIgnoresSingleMessageAndCategoryFiltersWithoutOverwritingThem() async throws {
        try await withModel { model, _, _ in
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: file) }
            let sessions = model.visibleGroups[0].sessions
            let options = ExportOptions(format: .json, includeReasoning: false, includeToolCalls: false, maxOutputCharacters: 2)
            model.options = options
            model.openSession(sessions[0])
            await model.loadSelectedTranscript()
            model.apply(.questions)
            await model.export(to: file)
            let single = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
            #expect(single["selected_block_count"] as? Int == 1)
            #expect(single["project"] == nil)
            let singleText = try String(contentsOf: file, encoding: .utf8)
            #expect(!singleText.contains("response") && !singleText.contains("uncut output"))

            model.setSessions(sessions, checked: true)
            #expect(model.transcript == nil && model.selectedBlockIDs.isEmpty && model.canExport)
            await model.export(to: file)
            #expect(model.exportResult == .success(file, warnings: 0))
            let batch = try String(contentsOf: file, encoding: .utf8)
            for content in ["prompt", "response", "uncut output"] {
                #expect(batch.components(separatedBy: content).count == 3)
            }
            #expect(batch.contains("reasoning"))
            #expect(model.exportedCount == 2)
            model.setSessions([sessions[0]], checked: false)
            #expect(!model.isBatch && !model.canExport)
            await model.loadSelectedTranscript()
            #expect(model.options == options)
            #expect(model.selectedSession?.id == sessions[1].id)
            model.apply(.answers)
            #expect(model.selectedBlockIDs == [1])
            await model.export(to: file)
            let answer = try String(contentsOf: file, encoding: .utf8)
            #expect(answer.contains("response") && !answer.contains("prompt") && !answer.contains("uncut output"))
        }
    }

    @Test func refreshCarriesMessageChecksAndPrunesRemovedSessions() async throws {
        try await withModel { model, source, _ in
            let group = model.visibleGroups[0]
            model.openSession(group.sessions[0])
            await model.loadSelectedTranscript()
            model.apply(.answers)
            await source.addReply()
            await model.refresh(automatic: true)
            #expect(model.selectedBlockIDs == [1, 3])
            model.setSessions(group.sessions, checked: true)
            await source.removeFirst()
            await model.refresh()
            #expect(model.selectedSession?.sessionID == "2")
            #expect(!model.canExport && !model.isBatch)
        }
    }
}
