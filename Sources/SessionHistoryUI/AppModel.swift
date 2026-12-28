import Foundation
import Observation
import SessionHistoryCore

/// Loading status of something fetched asynchronously.
enum LoadState<Value> {
    case idle
    case loading
    case loaded(Value)
    case failed(String)

    var value: Value? {
        if case .loaded(let value) = self { value } else { nil }
    }
}

/// Retain metadata only. Both lists share their strings and locators.
private struct SessionList {
    let all: [SessionSummary]
    let unarchived: [SessionSummary]

    init(_ ordered: [SessionSummary]) {
        all = ordered
        unarchived = ordered.filter { !$0.isArchived }
    }
}

/// Result of the last export, shown in the footer.
enum ExportResult: Equatable {
    case success(URL, warnings: Int)
    case failure(String)
}

/// Quick selection buttons of the message panel.
enum QuickSelection: CaseIterable {
    case all, questions, answers, none, invert

    var title: String {
        switch self {
        case .all: tr("全部", "All")
        case .questions: tr("只選問題", "Questions Only")
        case .answers: tr("只選回答", "Answers Only")
        case .none: tr("全不選", "None")
        case .invert: tr("反選", "Invert")
        }
    }
}

/// App-wide state. `@Observable` makes SwiftUI views re-render when a property they
/// read changes; `@MainActor` keeps all mutations on the UI thread.
@MainActor
@Observable
final class AppModel {
    private let sources: [SourceKind: any SessionSource]
    @ObservationIgnored private let defaults: UserDefaults
    private static let optionsKey = "exportOptions"
    private static let sourceKey = "selectedSource"
    private static let expansionKey = "expandedSessionProjects"
    static let showArchivedKey = "showArchived"
    static let showTimestampsKey = "showMessageTimestamps"

    var selectedSource: SourceKind? {
        didSet {
            guard selectedSource != oldValue else { return }
            refreshTask?.cancel()
            refreshTask = nil
            if let oldValue, case .loading = sessionStates[oldValue] { sessionStates[oldValue] = nil }
            listRefreshError = nil
            clearSessionSelection()
            if searchText.isEmpty { rebuildGroups() }
            else { searchText = "" }
            defaults.set(selectedSource?.rawValue, forKey: Self.sourceKey)
        }
    }
    private var sessionStates: [SourceKind: LoadState<SessionList>] = [:]
    private(set) var visibleGroups: [SessionGroup] = []
    private(set) var checkedSessionIDs: Set<SessionSummary.ID> = []
    private(set) var focusedSessionID: SessionSummary.ID?
    private var checkAllWhenLoaded = false
    // Only explicit parent checks should grow when archives become visible.
    // Opening the only visible conversation in a project is still a single selection.
    private var wholeProjects: Set<SessionProject.ID> = []
    private var expandedProjects: Set<SessionProject.ID>
    private var collapsedSearchResults: Set<SessionProject.ID> = []
    var searchText = "" {
        didSet {
            guard searchText != oldValue else { return }
            collapsedSearchResults = []
            rebuildGroups()
        }
    }
    var showArchived = true {
        didSet {
            guard showArchived != oldValue, let sessions = sessionState.value else { return }
            rebuildGroups()
            if showArchived {
                let restored = sessions.filter { $0.isArchived && wholeProjects.contains($0.project.id) }
                setChecked(checkedSessionIDs.union(restored.map(\.id)))
            } else {
                setChecked(checkedSessionIDs.intersection(sessions.map(\.id)))
            }
        }
    }
    private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var transcriptTask: Task<Void, Never>?
    @ObservationIgnored private var refreshAfterExport = false
    private var listRefreshError: String?
    private var transcriptRefreshError: String?
    var refreshError: String? { listRefreshError ?? transcriptRefreshError }
    var isRefreshing: Bool { refreshTask != nil }

    private(set) var transcriptState: LoadState<Transcript> = .idle
    private(set) var selectedBlockIDs: Set<Int> = []
    private(set) var expandedBlockIDs: Set<Int> = []
    // Empty after a manual edit. A hand-picked set may look exactly like a preset.
    @ObservationIgnored private var followedKinds: Set<MessageBlock.Kind> = []
    /// The row last clicked; a Shift-click selects everything between it and the new row.
    @ObservationIgnored private var selectionAnchor: Int?

    var options: ExportOptions
    private(set) var isExporting = false
    private(set) var exportedCount = 0
    var exportResult: ExportResult?

    init(sources: [any SessionSource] = AppModel.defaultSources(), defaults: UserDefaults = .standard) {
        self.sources = Dictionary(uniqueKeysWithValues: sources.map { ($0.kind, $0) })
        self.defaults = defaults
        expandedProjects = Set(defaults.stringArray(forKey: Self.expansionKey) ?? [])
        selectedSource = defaults.string(forKey: Self.sourceKey).flatMap(SourceKind.init(rawValue:)) ?? .codex
        if let data = defaults.data(forKey: Self.optionsKey),
           let saved = try? JSONDecoder().decode(ExportOptions.self, from: data) {
            options = saved
        } else {
            options = ExportOptions()
        }
    }

    nonisolated static func defaultSources() -> [any SessionSource] {
        [CodexSource(), ClaudeCodeSource(), AntigravitySource()]
    }

    // MARK: - Sessions

    /// Apply the archive preference before grouping, counting or selecting.
    /// Keep the unfiltered source cache so switching the preference needs no I/O.
    private func state(for kind: SourceKind) -> LoadState<[SessionSummary]> {
        switch sessionStates[kind] ?? .idle {
        case .idle: .idle
        case .loading: .loading
        case .failed(let message): .failed(message)
        case .loaded(let list): .loaded(showArchived ? list.all : list.unarchived)
        }
    }

    var sessionState: LoadState<[SessionSummary]> {
        selectedSource.map { state(for: $0) } ?? .idle
    }

    func sessionCount(for kind: SourceKind) -> Int? {
        state(for: kind).value?.count
    }

    private var query: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func rebuildGroups() {
        visibleGroups = SessionGroup.groups(in: sessionState.value ?? [], query: query)
    }

    func isExpanded(_ project: SessionProject) -> Bool {
        query.isEmpty ? expandedProjects.contains(project.id) : !collapsedSearchResults.contains(project.id)
    }

    func toggleProject(_ project: SessionProject) {
        // Search reveals its matches temporarily. Clearing it restores the saved outline.
        if query.isEmpty {
            expandedProjects.formSymmetricDifference([project.id])
            defaults.set(expandedProjects.sorted(), forKey: Self.expansionKey)
        } else {
            collapsedSearchResults.formSymmetricDifference([project.id])
        }
    }

    var selectedSessions: [SessionSummary] {
        (sessionState.value ?? []).filter { checkedSessionIDs.contains($0.id) }
    }

    var isBatch: Bool { checkedSessionIDs.count > 1 }
    var selectedSession: SessionSummary? {
        guard checkedSessionIDs.count == 1, let id = checkedSessionIDs.first else { return nil }
        return sessionState.value?.first { $0.id == id }
    }

    func appCheckState(_ kind: SourceKind) -> CheckState {
        guard kind == selectedSource else { return .off }
        if checkAllWhenLoaded { return .on }
        guard !checkedSessionIDs.isEmpty else { return .off }
        return checkedSessionIDs.count == sessionCount(for: kind) ? .on : .mixed
    }

    /// A list refresh can prune a batch to one check. Only user selection opens it.
    private func setChecked(_ ids: Set<SessionSummary.ID>, focusSingle: Bool = true) {
        guard ids != checkedSessionIDs else { return }
        transcriptTask?.cancel()
        transcriptTask = nil
        transcriptState = .idle
        transcriptRefreshError = nil
        selectedBlockIDs = []
        expandedBlockIDs = []
        followedKinds = []
        selectionAnchor = nil
        exportResult = nil
        checkedSessionIDs = ids
        focusedSessionID = focusSingle && ids.count == 1 ? ids.first : nil
    }

    /// An app checkbox that changes source selects from the incoming list,
    /// even when the sidebar already has a count from an earlier visit.
    func setApp(_ kind: SourceKind, checked: Bool) {
        let switching = selectedSource != kind
        selectedSource = kind
        let sessions = sessionState.value
        checkAllWhenLoaded = checked && (switching || sessions == nil)
        guard !checkAllWhenLoaded else { return }
        wholeProjects = checked ? Set((sessionStates[kind]?.value?.all ?? []).map { $0.project.id }) : []
        setChecked(checked ? Set((sessions ?? []).map(\.id)) : [])
    }

    func clearSessionSelection() {
        checkAllWhenLoaded = false
        wholeProjects.removeAll()
        setChecked([])
    }

    func setProject(_ group: SessionGroup, checked: Bool) {
        guard group.sessions.first?.source == selectedSource else { return }
        setSessions(group.sessions, checked: checked)
        if checked { wholeProjects.insert(group.id) }
    }

    func setSessions(_ sessions: [SessionSummary], checked: Bool) {
        let candidates = sessions.filter { $0.source == selectedSource && (showArchived || !$0.isArchived) }
        guard !candidates.isEmpty else { return }
        checkAllWhenLoaded = false
        wholeProjects.subtract(candidates.map { $0.project.id })
        let ids = candidates.map(\.id)
        setChecked(checked ? checkedSessionIDs.union(ids) : checkedSessionIDs.subtracting(ids))
    }

    /// A title click preserves one-click browsing. Use the adjacent checkboxes
    /// to add or remove conversations without replacing the selection.
    func openSession(_ session: SessionSummary) {
        guard session.source == selectedSource, showArchived || !session.isArchived else { return }
        checkAllWhenLoaded = false
        wholeProjects.removeAll()
        setChecked([session.id])
        if focusedSessionID == nil { focusedSessionID = session.id }
    }

    /// Sort lightweight metadata off the main actor. An identical list says
    /// nothing about the contents of the open conversation.
    private nonisolated static func readList(from source: any SessionSource, previous: SessionList?) async throws -> SessionList? {
        try Task.checkCancellation()
        var sessions = try await source.listSessions()
        try Task.checkCancellation()
        sessions.sort {
            let lhs = $0.listDate ?? .distantPast
            let rhs = $1.listDate ?? .distantPast
            return lhs == rhs ? $0.id < $1.id : lhs > rhs
        }
        return previous?.all == sessions ? nil : SessionList(sessions)
    }

    private func updateList(_ list: SessionList?, for kind: SourceKind) {
        if let list {
            sessionStates[kind] = .loaded(list)
            rebuildGroups()
        }
        if checkAllWhenLoaded {
            setApp(kind, checked: true)
        } else if let list, !checkedSessionIDs.isEmpty || !wholeProjects.isEmpty {
            // Refresh never silently adds new conversations to the export.
            let available = sessionState.value ?? []
            setChecked(checkedSessionIDs.intersection(available.map(\.id)), focusSingle: false)
            if !wholeProjects.isEmpty {
                wholeProjects.formIntersection(list.all.map { $0.project.id })
                for session in available where !checkedSessionIDs.contains(session.id) {
                    wholeProjects.remove(session.project.id)
                }
            }
        }
    }

    /// Launch and source navigation always fetch a fresh list, even on a return visit.
    func loadSessionsForSelectedSource() async {
        await refreshList(focusedID: nil)
    }

    /// Returning to the app and pressing Refresh use the same selection snapshot.
    func refresh(automatic: Bool = false) async {
        if isExporting {
            if automatic { refreshAfterExport = true }
            return
        }
        await refreshList(focusedID: focusedSessionID)
    }

    private func refreshList(focusedID: SessionSummary.ID?) async {
        guard let kind = selectedSource, !Task.isCancelled else { return }
        if let refreshTask {
            await refreshTask.value
            return
        }
        guard let source = sources[kind] else {
            checkAllWhenLoaded = false
            sessionStates[kind] = .failed(tr("找不到這個來源的讀取模組。", "No reader is available for this source."))
            return
        }

        let previous = sessionStates[kind]?.value
        if previous == nil { sessionStates[kind] = .loading }
        let task = Task {
            defer { if !Task.isCancelled { refreshTask = nil } }
            do {
                let list = try await Self.readList(from: source, previous: previous)
                guard !Task.isCancelled else { return }
                listRefreshError = nil
                updateList(list, for: kind)
            } catch {
                guard !Task.isCancelled else { return }
                checkAllWhenLoaded = false
                if previous == nil {
                    sessionStates[kind] = .failed(error.localizedDescription)
                } else {
                    listRefreshError = error.localizedDescription
                }
                return
            }

            // Use the refreshed locator only if the same session is still open.
            if let focusedID, focusedID == focusedSessionID {
                await readTranscript(for: focusedID)
            }
        }
        refreshTask = task
        await task.value
    }

    /// Other sources will get newly localized metadata on their next visit.
    func reloadAfterLanguageChange() async {
        if case .failure = exportResult { exportResult = nil }
        await refreshTask?.value
        await refresh(automatic: true)
    }

    // MARK: - Transcript

    var transcript: Transcript? { transcriptState.value }

    /// A click on a cached row may arrive before the current list read finishes.
    /// Wait for the new locator and reuse any preview that refresh already loaded.
    func loadSelectedTranscript() async {
        guard let id = focusedSessionID else { return }
        await refreshTask?.value
        guard !Task.isCancelled, focusedSessionID == id else { return }
        if let transcriptTask {
            await transcriptTask.value
            return
        }
        guard case .idle = transcriptState else { return }
        await readTranscript(for: id)
    }

    private func readTranscript(for id: SessionSummary.ID) async {
        guard !Task.isCancelled, let session = selectedSession, session.id == id,
              let source = sources[session.source] else { return }
        transcriptTask?.cancel()
        if transcript == nil { transcriptState = .loading }
        let task = Task {
            defer { if !Task.isCancelled { transcriptTask = nil } }
            do {
                try Task.checkCancellation()
                let fresh = try await source.loadTranscript(for: session)
                guard !Task.isCancelled else { return }
                if let current = transcript {
                    // Retain changes made while reading, including the Shift-click anchor.
                    let result = BlockSelection.refreshedSelection(
                        selectedBlockIDs, from: current.blocks, to: fresh.blocks,
                        expanded: expandedBlockIDs, anchor: selectionAnchor, following: followedKinds
                    )
                    if selectedBlockIDs != result.selected { selectedBlockIDs = result.selected }
                    if expandedBlockIDs != result.expanded { expandedBlockIDs = result.expanded }
                    selectionAnchor = result.anchor
                    followedKinds = result.following
                } else {
                    selectedBlockIDs = Set(fresh.blocks.indices)
                    followedKinds = [.question, .answer]
                }
                transcriptRefreshError = nil
                transcriptState = .loaded(fresh)
            } catch {
                guard !Task.isCancelled else { return }
                if transcript == nil {
                    transcriptState = .failed(error.localizedDescription)
                } else {
                    transcriptRefreshError = error.localizedDescription
                }
            }
        }
        transcriptTask = task
        await task.value
    }

    // MARK: - Selection

    /// Checks or unchecks one row; with `extendingRange` (Shift held) every row back to
    /// the previously clicked one gets the same state.
    func setSelected(_ index: Int, _ selected: Bool, extendingRange: Bool = false) {
        guard let blocks = transcript?.blocks, blocks.indices.contains(index) else { return }
        followedKinds = []
        if extendingRange, let anchor = selectionAnchor {
            selectedBlockIDs = BlockSelection.extend(selectedBlockIDs, blocks: blocks,
                                                     anchor: anchor, target: index, selected: selected)
        } else if selected {
            selectedBlockIDs.insert(index)
        } else {
            selectedBlockIDs.remove(index)
        }
        selectionAnchor = index
    }

    func apply(_ quick: QuickSelection) {
        let blocks = transcript?.blocks ?? []
        selectionAnchor = nil
        switch quick {
        case .all:
            followedKinds = [.question, .answer]
            selectedBlockIDs = Set(blocks.indices)
        case .questions, .answers:
            let kind: MessageBlock.Kind = quick == .questions ? .question : .answer
            followedKinds = [kind]
            selectedBlockIDs = Set(blocks.lazy.filter { $0.kind == kind }.map(\.id))
        case .none:
            followedKinds = []
            selectedBlockIDs = []
        case .invert:
            followedKinds = []
            selectedBlockIDs = Set(blocks.indices).subtracting(selectedBlockIDs)
        }
    }

    func toggleExpanded(_ index: Int) {
        guard transcript?.blocks.indices.contains(index) == true else { return }
        expandedBlockIDs.formSymmetricDifference([index])
    }

    // MARK: - Export

    func saveOptions() {
        if let data = try? JSONEncoder().encode(options) {
            defaults.set(data, forKey: Self.optionsKey)
        }
    }

    var canExport: Bool {
        guard !isExporting, !isRefreshing, refreshError == nil, sessionState.value != nil else { return false }
        if isBatch { return true }
        return transcript != nil && transcript?.session.id == focusedSessionID && !selectedBlockIDs.isEmpty
    }

    /// Builds the file off the main thread and writes it to the chosen URL. The export date is the time
    /// shown in the file; pass the one used for the suggested file name so the two match.
    func export(to url: URL, exportedAt: Date = Date()) async {
        guard canExport, let kind = selectedSource, let source = sources[kind] else { return }
        isExporting = true
        exportedCount = 0
        exportResult = nil
        do {
            if isBatch {
                let warnings = try await BatchExporter.write(selectedSessions, from: source, to: url,
                                                              format: options.format, exportedAt: exportedAt) { count in
                    await MainActor.run { self.exportedCount = count }
                }
                exportResult = .success(url, warnings: warnings)
            } else if let transcript {
                try await Self.writeSingle(transcript, selected: selectedBlockIDs, options: options,
                                           to: url, exportedAt: exportedAt)
                exportResult = .success(url, warnings: 0)
            }
        } catch is CancellationError {
            exportResult = nil
        } catch {
            exportResult = .failure(error.localizedDescription)
        }
        isExporting = false
        if refreshAfterExport {
            refreshAfterExport = false
            // A cancelled save should not cancel a pending foreground refresh.
            await Task { await refresh(automatic: true) }.value
        }
    }

    private nonisolated static func writeSingle(_ transcript: Transcript, selected: Set<Int>,
                                                options: ExportOptions, to url: URL, exportedAt: Date) async throws {
        let document = ExportDocument(transcript: transcript, selectedBlockIDs: selected,
                                      options: options, exportedAt: exportedAt)
        let data = try Exporters.exporter(for: options.format).export(document)
        try Task.checkCancellation()
        try data.write(to: url, options: .atomic)
    }
}
