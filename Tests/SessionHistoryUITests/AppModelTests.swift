import Foundation
import SwiftUI
import Testing
import SessionHistoryCore
@testable import SessionHistoryUI

private actor TestSource: SessionSource {
    enum Read: Equatable {
        case list
        case transcript(String)
    }

    let kind: SourceKind
    let rootDescription = "fixture"
    private var sessions: [SessionSummary]
    private var addedReply = false
    private var replacement: [TranscriptEntry]?
    private var reads: [Read] = []
    private var interceptor: (@MainActor @Sendable () async throws -> Void)?

    init(kind: SourceKind = .codex) {
        self.kind = kind
        sessions = ["/one/Shared", "/two/Shared", "/one/Shared", nil].enumerated().map { i, folder in
            SessionSummary(source: kind, sessionID: "\(i)", title: "Title \(i)", workspace: folder,
                           isArchived: i == 2, locator: .codex(threadID: "\(i)"))
        }
    }

    func takeReads() -> [Read] {
        defer { reads = [] }
        return reads
    }

    /// Simulate a user action or a read failure without timing-dependent sleeps.
    func onNextRead(_ action: @escaping @MainActor @Sendable () async throws -> Void) {
        interceptor = action
    }

    private func record(_ read: Read) async throws {
        reads.append(read)
        let action = interceptor
        interceptor = nil
        try await action?()
    }

    func listSessions() async throws -> [SessionSummary] {
        let snapshot = sessions
        try await record(.list)
        return snapshot
    }

    func addProject() {
        sessions.append(SessionSummary(source: kind, sessionID: "new", title: "New session", workspace: "/work/New",
                                       lastMessageAt: Date(timeIntervalSince1970: 100),
                                       locator: .codex(threadID: "new")))
    }

    func addReply() { addedReply = true }
    func replaceEntries(_ entries: [TranscriptEntry]) { replacement = entries }
    func changeLocator(at index: Int) { sessions[index].locator = .codex(threadID: "resumed") }
    func removeFirst() { sessions.removeFirst() }
    func archiveFirst() { sessions[0].isArchived = true }
    func setMessageTime(_ seconds: TimeInterval, at index: Int) {
        sessions[index].lastMessageAt = Date(timeIntervalSince1970: seconds)
        sessions[index].updatedAt = Date(timeIntervalSince1970: 1000 - seconds)
    }

    func loadTranscript(for session: SessionSummary) async throws -> Transcript {
        try await record(.transcript(session.sessionID))
        if let replacement { return Transcript(session: session, entries: replacement) }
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

    @Test func collapsingOneMessagePreservesOtherDisclosuresAndTheShiftAnchorWithoutReadingAgain() async throws {
        try await withModel { model, source, _ in
            await source.addReply()
            model.openSession(model.visibleGroups[0].sessions[0])
            await model.loadSelectedTranscript()
            #expect(await source.takeReads() == [.list, .transcript("0")])

            model.toggleExpanded(1)
            model.toggleExpanded(2)
            model.apply(.none)
            model.setSelected(1, true)
            model.toggleExpanded(1)
            #expect(model.expandedBlockIDs == [2])
            #expect(model.selectedBlockIDs == [1])
            model.setSelected(3, true, extendingRange: true)
            #expect(model.selectedBlockIDs == [1, 2, 3])
            #expect(model.expandedBlockIDs == [2])
            #expect(await source.takeReads().isEmpty)
        }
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

    @Test(arguments: AppLanguage.allCases)
    func batchDetailsFitTheMinimumWindowHeight(_ language: AppLanguage) async throws {
        try await withModel { model, _, _ in
            model.setApp(.codex, checked: true)
            AppLanguage.$override.withValue(language) {
                let host = NSHostingController(rootView: MessageSelectionView().environment(model))
                // The split view probes the minimum size before it assigns the detail column its width.
                let contentHeight: CGFloat = 600 - 52 // Minimum window height less the toolbar.
                let minimum = host.sizeThatFits(in: .zero)
                let compact = host.sizeThatFits(in: CGSize(width: 520, height: contentHeight))
                #expect(minimum.height <= contentHeight)
                #expect(compact.height <= contentHeight)
            }
        }
    }

    @Test func parentCheckboxesIncludeSearchMatchesAndOtherEligibleChildren() async throws {
        try await withModel { model, _, _ in
            #expect(model.showArchived)
            model.searchText = "Title 0"
            let group = try #require(model.visibleGroups.first)
            #expect(group.visible.count == 1)
            model.setSessions(group.visible, checked: true)
            #expect(CheckState(group.sessions, checked: model.checkedSessionIDs) == .mixed)
            #expect(model.appCheckState(.codex) == .mixed)
            model.setProject(group, checked: true)
            #expect(CheckState(group.sessions, checked: model.checkedSessionIDs) == .on)
            #expect(model.isBatch && model.canExport && model.selectedSession == nil)
            #expect(model.selectedSessions.map(\.sessionID) == ["0", "2"])
            model.searchText = "headless"
            let other = try #require(model.visibleGroups.first)
            model.setProject(other, checked: true)
            #expect(model.selectedSessions.map(\.sessionID) == ["0", "2", "3"])
            model.setProject(group, checked: false)
            #expect(model.selectedSession?.sessionID == "3")
            model.setApp(.codex, checked: true)
            #expect(model.selectedSessions.count == 4 && model.appCheckState(.codex) == .on)
            model.setApp(.codex, checked: false)
            #expect(model.selectedSessions.isEmpty && !model.canExport)
        }
    }

    @Test(arguments: SourceKind.allCases)
    func headlessStaysLastAndKeepsNewestFirst(_ kind: SourceKind) {
        // The second row belongs to a real project that happens to be named "headless".
        let sessions = [nil, "/work/headless", "/work/Other", nil].enumerated().map { i, folder in
            SessionSummary(source: kind, sessionID: "\(i)", title: "Title \(i)", workspace: folder,
                           lastMessageAt: Date(timeIntervalSince1970: 40 - Double(i)),
                           locator: .codex(threadID: "\(i)"))
        }
        func visible(_ query: String) -> [[String]] {
            SessionGroup.groups(in: sessions, query: query).map { $0.visible.map(\.sessionID) }
        }
        #expect(visible("") == [["1"], ["2"], ["0", "3"]])
        #expect(visible("headless") == [["1"], ["0", "3"]])
        #expect(visible("Title 3") == [["3"]])
        #expect(visible("Other") == [["2"]])
    }

    @Test func lastMessageOrdersProjectsAndSessionsAfterRefreshAndArchiveChanges() async throws {
        try await withModel { model, source, _ in
            // Project 0 has the oldest message and the newest (archived) one.
            await source.setMessageTime(10, at: 0)
            await source.setMessageTime(30, at: 1)
            await source.setMessageTime(40, at: 2)
            await source.setMessageTime(20, at: 3)
            await model.refresh()
            func order(_ groups: [SessionGroup]) -> [[String]] {
                groups.map { $0.sessions.map(\.sessionID) }
            }
            #expect(order(model.visibleGroups) == [["2", "0"], ["1"], ["3"]])
            model.setApp(.codex, checked: true)
            #expect(model.selectedSessions.map(\.sessionID) == ["2", "1", "3", "0"])
            model.showArchived = false
            #expect(order(model.visibleGroups) == [["1"], ["0"], ["3"]])
            await source.setMessageTime(50, at: 0)
            await model.refresh(automatic: true)
            #expect(order(model.visibleGroups) == [["0"], ["1"], ["3"]])
            model.showArchived = true
            #expect(order(model.visibleGroups) == [["0", "2"], ["1"], ["3"]])
            #expect(model.selectedSessions.map(\.sessionID) == ["0", "2", "1", "3"])
        }
    }

    @Test func archivePreferenceControlsAppAndProjectFiles() async throws {
        try await withModel { model, _, _ in
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: file) }
            model.options.format = .json
            @MainActor func exportedIDs() async throws -> [String] {
                if !model.isBatch { await model.loadSelectedTranscript() }
                await model.export(to: file)
                #expect(model.exportResult == .success(file, warnings: 0))
                let json = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
                if let group = json as? [[String: Any]] { return group.compactMap { $0["session_id"] as? String } }
                return [try #require((json as? [String: Any])?["session_id"] as? String)]
            }
            model.searchText = "Title 0"
            model.showArchived = false
            let group = try #require(model.visibleGroups.first)
            #expect(group.sessions.map(\.sessionID) == ["0"])
            #expect(model.sessionCount(for: .codex) == 3)
            model.setProject(group, checked: true)
            #expect(try await exportedIDs() == ["0"])
            model.showArchived = true
            #expect(try await exportedIDs() == ["0", "2"])
            model.showArchived = false
            #expect(model.transcript == nil && model.selectedSession?.sessionID == "0")
            #expect(try await exportedIDs() == ["0"])
            model.setApp(.codex, checked: true)
            #expect(model.appCheckState(.codex) == .on)
            #expect(try await exportedIDs() == ["0", "1", "3"])
            model.showArchived = true
            #expect(model.appCheckState(.codex) == .on)
            #expect(try await exportedIDs() == ["0", "1", "2", "3"])
            model.showArchived = false
            #expect(try await exportedIDs() == ["0", "1", "3"])
        }
    }

    @Test func hiddenArchivesCannotRemainSelectedOrReturnAfterAnIndividualCheck() async throws {
        try await withModel { model, source, _ in
            let group = model.visibleGroups[0]
            let archived = group.sessions[1]
            model.openSession(archived)
            await model.loadSelectedTranscript()
            #expect(model.canExport)
            model.showArchived = false
            model.openSession(archived)
            model.setSessions([archived], checked: true)
            #expect(model.checkedSessionIDs.isEmpty && !model.canExport && model.transcript == nil)
            model.openSession(group.sessions[0])
            await model.loadSelectedTranscript()
            model.apply(.questions)
            model.showArchived = true
            #expect(model.selectedSession?.sessionID == "0" && model.selectedBlockIDs == [0])
            #expect(CheckState(group.sessions, checked: model.checkedSessionIDs) == .mixed)

            model.showArchived = false
            await source.archiveFirst()
            await model.refresh()
            #expect(model.checkedSessionIDs.isEmpty && !model.canExport)
            #expect(!model.visibleGroups.contains { $0.id == group.id })
            model.setApp(.claudeCode, checked: true)
            await model.loadSessionsForSelectedSource()
            #expect(model.selectedSessions.map(\.sessionID) == ["0", "1", "3"])
            #expect(model.sessionCount(for: .codex) == 2)
            #expect(model.sessionCount(for: .claudeCode) == 3)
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

    @Test(arguments: [false, true])
    func refreshReadsTheListAndOnlyTheFocusedTranscript(automatic: Bool) async throws {
        try await withModel { model, source, _ in
            #expect(await source.takeReads() == [.list])
            await model.refresh(automatic: automatic)
            #expect(await source.takeReads() == [.list])

            let group = model.visibleGroups[0]
            model.openSession(group.sessions[0])
            await model.loadSelectedTranscript()
            #expect(await source.takeReads() == [.transcript("0")])
            model.toggleExpanded(1)
            model.setSelected(0, false)
            await source.addReply() // Title and timestamps have not changed.
            await model.refresh(automatic: automatic)
            #expect(await source.takeReads() == [.list, .transcript("0")])
            #expect(model.transcript?.blocks.count == 4)
            #expect(model.selectedBlockIDs == [1])
            #expect(model.expandedBlockIDs == [1])
            model.setSelected(3, false, extendingRange: true)
            #expect(model.selectedBlockIDs.isEmpty)
            model.apply(.all)

            await source.addProject()
            await model.refresh(automatic: automatic)
            #expect(await source.takeReads() == [.list, .transcript("0")])
            #expect(model.visibleGroups.first?.project.name == "New")
            #expect(model.transcript?.session.sessionID == "0")
            #expect(model.canExport)

            model.setProject(group, checked: true)
            await model.refresh(automatic: automatic)
            #expect(await source.takeReads() == [.list])
            #expect(model.focusedSessionID == nil && model.transcript == nil)
            #expect(model.selectedSessions.map(\.sessionID) == ["0", "2"])
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: url) }
            await model.export(to: url)
            #expect(model.exportResult == .success(url, warnings: 0))
            let reads = await source.takeReads()
            #expect(reads.count == 2 && reads.contains(.transcript("0")) && reads.contains(.transcript("2")))
        }
    }

    @Test(arguments: ExportFormat.allCases, [false, true])
    func rollbackExportsOnlySurvivingIDsWithFreshContent(format: ExportFormat, automatic: Bool) async throws {
        try await withModel { model, source, _ in
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: file) }
            model.options.format = format
            await source.addReply()
            model.openSession(model.visibleGroups[0].sessions[0])
            await model.loadSelectedTranscript()
            model.apply(.none)
            model.setSelected(3, true) // a2 disappears.
            model.setSelected(0, true)
            model.setSelected(1, true) // The answer and the range anchor move together.
            model.toggleExpanded(1)
            await source.replaceEntries([
                TranscriptEntry(id: "qx", role: .user, category: .message, text: "UNSELECTEDQ"),
                TranscriptEntry(id: "ax", role: .assistant, category: .message, text: "UNSELECTEDA"),
                TranscriptEntry(id: "q1", role: .user, category: .message, text: "FRESHQUESTION"),
                TranscriptEntry(id: "other", role: .tool, category: .toolCall, text: "run", output: "FRESHOUTPUT"),
                TranscriptEntry(id: "answer", timestamp: Date(), role: .assistant, category: .message, text: "FRESHANSWER"),
            ])
            await model.refresh(automatic: automatic)
            #expect(model.selectedBlockIDs == [2, 3])
            #expect(model.expandedBlockIDs == [3])
            #expect(model.canExport)
            await model.export(to: file)
            #expect(model.exportResult == .success(file, warnings: 0))
            let contents = try String(contentsOf: file, encoding: .utf8)
            for expected in ["FRESHQUESTION", "FRESHANSWER", "FRESHOUTPUT"] {
                #expect(contents.contains(expected))
            }
            for excluded in ["UNSELECTED", "uncut output", "new answer", "new question"] {
                #expect(!contents.contains(excluded))
            }
            #expect(await source.takeReads() == [.list, .transcript("0"), .list, .transcript("0")])
            model.setSelected(2, false, extendingRange: true)
            #expect(model.selectedBlockIDs.isEmpty && !model.canExport)
        }
    }

    @Test func refreshUsesLatestChecksAndNeverRevivesRemovedIDs() async throws {
        try await withModel { model, source, _ in
            let sessions = model.visibleGroups[0].sessions
            model.openSession(sessions[0])
            await model.loadSelectedTranscript()
            let entries = try #require(model.transcript?.entries)
            await source.replaceEntries([entries[0]])
            await source.onNextRead {
                await source.onNextRead {
                    // Only the removed answer is checked when the read finishes.
                    model.setSelected(0, false)
                    #expect(!model.canExport)
                }
            }
            await model.refresh(automatic: true)
            #expect(model.selectedBlockIDs.isEmpty && !model.canExport)
            await source.replaceEntries(entries)
            await model.refresh()
            #expect(model.selectedBlockIDs.isEmpty && !model.canExport)
            model.openSession(sessions[1])
            await model.loadSelectedTranscript()
            #expect(model.selectedBlockIDs == [0, 1] && model.canExport)
        }
    }

    @Test func invertingAPresetDoesNotSelectNewReplies() async throws {
        try await withModel { model, source, _ in
            model.openSession(model.visibleGroups[0].sessions[0])
            await model.loadSelectedTranscript()
            model.apply(.questions)
            model.apply(.invert)
            await source.addReply()
            await model.refresh()
            #expect(model.selectedBlockIDs == [1])
        }
    }

    @Test func cachedSourcesRefreshOnlyOnTheirOwnVisit() async throws {
        try await withModel { _, codex, defaults in
            let claude = TestSource(kind: .claudeCode)
            let model = AppModel(sources: [codex, claude], defaults: defaults)
            #expect(await codex.takeReads() == [.list])
            await model.loadSessionsForSelectedSource()
            #expect(await claude.takeReads().isEmpty)
            model.selectedSource = .claudeCode
            await model.loadSessionsForSelectedSource()
            await codex.addProject()
            await model.refresh()
            #expect(await claude.takeReads() == [.list, .list])
            #expect(await codex.takeReads() == [.list])

            model.setApp(.codex, checked: true)
            await model.loadSessionsForSelectedSource()
            #expect(await codex.takeReads() == [.list])
            #expect(model.selectedSessions.count == 5)
            #expect(model.selectedSessions.first?.sessionID == "new")
            await model.reloadAfterLanguageChange()
            #expect(await claude.takeReads().isEmpty)
            #expect(await codex.takeReads() == [.list])
        }
    }

    @Test func sameConversationCanBeExportedAgainWithNewReplies() async throws {
        try await withModel { model, source, _ in
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: file) }
            model.options.format = .json
            model.openSession(model.visibleGroups[0].sessions[0])
            await model.loadSelectedTranscript()
            model.apply(.answers)
            await model.export(to: file)
            #expect(model.exportResult == .success(file, warnings: 0))
            let before = try String(contentsOf: file, encoding: .utf8)
            #expect(!before.contains("new answer"))

            await source.addReply()
            await model.refresh(automatic: true)
            await model.export(to: file)
            #expect(model.exportResult == .success(file, warnings: 0))
            let after = try String(contentsOf: file, encoding: .utf8)
            #expect(after.contains("new answer") && !after.contains("new question"))
            #expect(await source.takeReads() == [.list, .transcript("0"), .list, .transcript("0")])
        }
    }

    @Test func foregroundRefreshWaitsForBatchExportAndDoesNotGrowTheSelection() async throws {
        try await withModel { model, source, _ in
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: file) }
            model.setApp(.codex, checked: true)
            await source.onNextRead {
                #expect(model.isExporting)
                await source.addProject()
                await model.refresh(automatic: true)
                #expect(model.sessionCount(for: .codex) == 4)
            }
            await model.export(to: file)
            #expect(model.exportResult == .success(file, warnings: 0))
            #expect(model.exportedCount == 4 && model.selectedSessions.count == 4)
            #expect(model.sessionCount(for: .codex) == 5 && model.appCheckState(.codex) == .mixed)
            let reads = await source.takeReads()
            #expect(reads.count == 6 && reads.first == .list && reads.last == .list)
        }
    }

    @Test func changedFocusDuringListReadDoesNotTriggerAnotherFullRead() async throws {
        try await withModel { model, source, _ in
            let group = model.visibleGroups[0]
            model.openSession(group.sessions[0])
            await model.loadSelectedTranscript()
            await source.changeLocator(at: 2)
            var click: Task<Void, Never>?
            await source.onNextRead {
                #expect(model.isRefreshing && !model.canExport && model.transcript != nil)
                model.openSession(group.sessions[1])
                click = Task { await model.loadSelectedTranscript() }
                await Task.yield()
            }
            await model.refresh()
            await click?.value
            #expect(await source.takeReads() == [.list, .transcript("0"), .list, .transcript("2")])
            #expect(model.transcript?.session.sessionID == "2")
            #expect(model.transcript?.session.locator == .codex(threadID: "resumed"))
            #expect(model.canExport && !model.isRefreshing)
        }
    }

    @Test func staleLoadsCannotReplaceANewerVisitOrSelection() async throws {
        try await withModel { model, source, _ in
            await source.onNextRead {
                model.selectedSource = .claudeCode
                await source.addProject()
                model.selectedSource = .codex
                await Task { await model.loadSessionsForSelectedSource() }.value
            }
            await model.refresh()
            #expect(model.visibleGroups.first?.project.name == "New")
            #expect(!model.isRefreshing)

            let group = model.visibleGroups[1]
            model.openSession(group.sessions[0])
            await source.onNextRead {
                model.openSession(group.sessions[1])
                await Task { await model.loadSelectedTranscript() }.value
            }
            await model.loadSelectedTranscript()
            #expect(model.transcript?.session.sessionID == "2")
            #expect(model.canExport)
        }
    }

    @Test(arguments: [false, true])
    func failedRefreshKeepsThePreviewButBlocksStaleExport(failList: Bool) async throws {
        try await withModel { model, source, _ in
            model.openSession(model.visibleGroups[0].sessions[0])
            await model.loadSelectedTranscript()
            model.apply(.answers)
            await source.addReply()
            await source.onNextRead {
                if failList { throw SourceError.wrongLocator }
                await source.onNextRead {
                    #expect(!model.canExport && model.transcript?.blocks.count == 2)
                    throw SourceError.wrongLocator
                }
            }
            await model.refresh(automatic: true)
            #expect(model.refreshError != nil && !model.canExport)
            #expect(model.transcript?.blocks.count == 2 && model.selectedBlockIDs == [1])
            #expect(model.visibleGroups.count == 3)
            await model.refresh()
            #expect(model.canExport && model.refreshError == nil)
            #expect(model.transcript?.blocks.count == 4 && model.selectedBlockIDs == [1, 3])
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
            _ = await source.takeReads()
            await model.refresh()
            #expect(model.selectedSession?.sessionID == "2")
            #expect(!model.canExport && !model.isBatch && model.focusedSessionID == nil)
            await model.loadSelectedTranscript()
            #expect(await source.takeReads() == [.list])
            model.openSession(group.sessions[1])
            await model.loadSelectedTranscript()
            #expect(await source.takeReads() == [.transcript("2")])
            #expect(model.canExport)
        }
    }
}
