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

    var selectedSource: SourceKind? {
        didSet {
            guard selectedSource != oldValue else { return }
            clearSessionSelection()
            searchText = ""
            defaults.set(selectedSource?.rawValue, forKey: Self.sourceKey)
        }
    }
    private(set) var sessionStates: [SourceKind: LoadState<[SessionSummary]>] = [:]
    private(set) var checkedSessionIDs: Set<SessionSummary.ID> = [] {
        didSet {
            guard checkedSessionIDs != oldValue else { return }
            transcriptState = .idle
            selectedBlockIDs = []
            expandedBlockIDs = []
            selectionAnchor = nil
            exportResult = nil
        }
    }
    private var checkAllWhenLoaded = false
    // Only explicit parent checks should grow when archives become visible.
    // Opening the only visible conversation in a project is still a single selection.
    private var wholeProjects: Set<SessionProject.ID> = []
    private var expandedProjects: Set<SessionProject.ID>
    private var collapsedSearchResults: Set<SessionProject.ID> = []
    var searchText = "" {
        didSet { if searchText != oldValue { collapsedSearchResults = [] } }
    }
    var showArchived = true {
        didSet {
            guard showArchived != oldValue, let sessions = sessionState.value else { return }
            if showArchived {
                let restored = sessions.filter { $0.isArchived && wholeProjects.contains($0.project.id) }
                checkedSessionIDs.formUnion(restored.map(\.id))
            } else {
                checkedSessionIDs.formIntersection(sessions.map(\.id))
            }
        }
    }
    private(set) var isRefreshing = false

    private(set) var transcriptState: LoadState<Transcript> = .idle
    var selectedBlockIDs: Set<Int> = []
    var expandedBlockIDs: Set<Int> = []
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
        let state = sessionStates[kind] ?? .idle
        guard !showArchived, let sessions = state.value else { return state }
        return .loaded(sessions.filter { !$0.isArchived })
    }

    var sessionState: LoadState<[SessionSummary]> {
        selectedSource.map { state(for: $0) } ?? .idle
    }

    func sessionCount(for kind: SourceKind) -> Int? {
        state(for: kind).value?.count
    }

    private var query: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }

    var visibleGroups: [SessionGroup] {
        SessionGroup.groups(in: sessionState.value ?? [], query: query)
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
    var selectedSessionID: SessionSummary.ID? { checkedSessionIDs.count == 1 ? checkedSessionIDs.first : nil }

    var selectedSession: SessionSummary? {
        guard let selectedSessionID else { return nil }
        return sessionState.value?.first { $0.id == selectedSessionID }
    }

    func appCheckState(_ kind: SourceKind) -> CheckState {
        guard kind == selectedSource else { return .off }
        if checkAllWhenLoaded { return .on }
        return CheckState(sessionState.value ?? [], checked: checkedSessionIDs)
    }

    /// The app checkbox also navigates to the source. Fulfill a request for
    /// an unread source after loading unless the user has already switched away.
    func setApp(_ kind: SourceKind, checked: Bool) {
        selectedSource = kind
        let sessions = sessionState.value
        checkAllWhenLoaded = checked && sessions == nil
        wholeProjects = checked ? Set((sessionStates[kind]?.value ?? []).map { $0.project.id }) : []
        checkedSessionIDs = checked ? Set((sessions ?? []).map(\.id)) : []
    }

    func clearSessionSelection() {
        checkAllWhenLoaded = false
        wholeProjects.removeAll()
        checkedSessionIDs = []
    }

    func setProject(_ group: SessionGroup, checked: Bool) {
        guard group.sessions.first?.source == selectedSource else { return }
        setSessions(group.sessions, checked: checked)
        if checked { wholeProjects.insert(group.id) }
    }

    func setSessions(_ sessions: [SessionSummary], checked: Bool) {
        let candidates = sessions.filter { $0.source == selectedSource && (showArchived || !$0.isArchived) }
        wholeProjects.subtract(candidates.map { $0.project.id })
        let ids = candidates.map(\.id)
        if checked { checkedSessionIDs.formUnion(ids) }
        else { checkedSessionIDs.subtract(ids) }
    }

    /// A title click preserves one-click browsing. Use the adjacent checkboxes
    /// to add or remove conversations without replacing the selection.
    func openSession(_ session: SessionSummary) {
        guard session.source == selectedSource, showArchived || !session.isArchived else { return }
        wholeProjects.removeAll()
        checkedSessionIDs = [session.id]
    }

    private func updateList(_ sessions: [SessionSummary], for kind: SourceKind) {
        // Filtering preserves this order. Each project's first eligible row is
        // its newest conversation, including after the archive setting changes.
        sessionStates[kind] = .loaded(sessions.sorted {
            let lhs = $0.listDate ?? .distantPast
            let rhs = $1.listDate ?? .distantPast
            return lhs == rhs ? $0.id < $1.id : lhs > rhs
        })
        guard kind == selectedSource else { return }
        if checkAllWhenLoaded {
            setApp(kind, checked: true)
        } else {
            // Refresh never silently adds new conversations to the export.
            let available = sessionState.value ?? []
            checkedSessionIDs.formIntersection(available.map(\.id))
            if !wholeProjects.isEmpty {
                wholeProjects.formIntersection(sessions.map { $0.project.id })
                for session in available where !checkedSessionIDs.contains(session.id) {
                    wholeProjects.remove(session.project.id)
                }
            }
        }
    }

    func loadSessionsForSelectedSource(force: Bool = false) async {
        guard let kind = selectedSource else { return }
        if case .loading = sessionStates[kind] { return }
        if !force, let state = sessionStates[kind] {
            switch state {
            case .loaded, .loading: return
            case .idle, .failed: break
            }
        }
        guard let source = sources[kind] else {
            checkAllWhenLoaded = false
            sessionStates[kind] = .failed(tr("找不到這個來源的讀取模組。", "No reader is available for this source."))
            return
        }
        sessionStates[kind] = .loading
        do {
            updateList(try await source.listSessions(), for: kind)
        } catch {
            if kind == selectedSource { checkAllWhenLoaded = false }
            sessionStates[kind] = .failed(error.localizedDescription)
        }
    }

    /// Reads the list and the open conversation again, for messages added since they were loaded.
    /// Both stay visible meanwhile and the checked rows are kept.
    /// - Parameter automatic: true when the app does this by itself (the user came back to its
    ///   window); a failure then leaves the current list alone instead of replacing it.
    func refresh(automatic: Bool = false) async {
        guard let kind = selectedSource, let source = sources[kind], !isRefreshing, !isExporting else { return }
        guard sessionStates[kind]?.value != nil else {
            // Nothing on screen yet (or the last attempt failed): a normal load.
            if !automatic { await loadSessionsForSelectedSource(force: true) }
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let sessions = try await source.listSessions()
            guard !isExporting else { return }
            updateList(sessions, for: kind)
        } catch {
            if !automatic && !isExporting {
                if kind == selectedSource { clearSessionSelection() }
                sessionStates[kind] = .failed(error.localizedDescription)
            }
            return
        }
        guard kind == selectedSource else { return }
        await reloadOpenTranscript()
    }

    /// Text made while reading (names of untitled sessions, tool titles, warnings, error
    /// messages) is in the language of that moment, so read what is on screen again.
    func reloadAfterLanguageChange() async {
        for (kind, state) in sessionStates {
            guard let source = sources[kind] else { continue }
            switch state {
            case .loaded:
                if let fresh = try? await source.listSessions() {
                    updateList(fresh, for: kind)
                }
            case .failed:
                sessionStates[kind] = nil
                if kind == selectedSource { await loadSessionsForSelectedSource() }
            case .idle, .loading:
                break
            }
        }
        if case .failure = exportResult { exportResult = nil }
        await reloadOpenTranscript()
    }

    // MARK: - Transcript

    var transcript: Transcript? { transcriptState.value }

    func loadSelectedTranscript() async {
        guard let session = selectedSession, let source = sources[session.source] else {
            transcriptState = .idle
            return
        }
        transcriptState = .loading
        do {
            let transcript = try await source.loadTranscript(for: session)
            try Task.checkCancellation()
            guard selectedSessionID == session.id else { return }
            transcriptState = .loaded(transcript)
            // Like the browser extension: everything starts selected.
            selectedBlockIDs = Set(transcript.blocks.map(\.id))
        } catch is CancellationError {
            // A newer selection replaced this load.
        } catch {
            guard !Task.isCancelled, selectedSessionID == session.id else { return }
            transcriptState = .failed(error.localizedDescription)
        }
    }

    /// Replaces the open conversation with what is on disk now. The old one stays on screen
    /// until the new one is ready, and rows keep their checked and expanded state.
    private func reloadOpenTranscript() async {
        switch transcriptState {
        case .loaded:
            guard let session = selectedSession, let source = sources[session.source],
                  let fresh = try? await source.loadTranscript(for: session),
                  // The user may have picked another conversation, or changed checkboxes, meanwhile.
                  selectedSessionID == session.id, let current = transcriptState.value,
                  current.session.id == session.id
            else { return }
            let known = BlockSelection.unchangedPrefix(of: current.blocks, in: fresh.blocks)
            selectedBlockIDs = BlockSelection.carryOver(selectedBlockIDs, from: current.blocks, to: fresh.blocks)
            expandedBlockIDs = expandedBlockIDs.filter { $0 < known }
            if let anchor = selectionAnchor, anchor >= known { selectionAnchor = nil }
            transcriptState = .loaded(fresh)
        case .failed:
            await loadSelectedTranscript()
        case .idle, .loading:
            break
        }
    }

    // MARK: - Selection

    func isSelected(_ block: MessageBlock) -> Bool {
        selectedBlockIDs.contains(block.id)
    }

    /// Checks or unchecks one row; with `extendingRange` (Shift held) every row back to
    /// the previously clicked one gets the same state.
    func setSelected(_ block: MessageBlock, _ selected: Bool, extendingRange: Bool = false) {
        if extendingRange, let anchor = selectionAnchor {
            selectedBlockIDs = BlockSelection.extend(selectedBlockIDs, blocks: transcript?.blocks ?? [],
                                                     anchor: anchor, target: block.id, selected: selected)
        } else if selected {
            selectedBlockIDs.insert(block.id)
        } else {
            selectedBlockIDs.remove(block.id)
        }
        selectionAnchor = block.id
    }

    func apply(_ quick: QuickSelection) {
        let blocks = transcript?.blocks ?? []
        selectionAnchor = nil
        switch quick {
        case .all: selectedBlockIDs = Set(blocks.map(\.id))
        case .questions: selectedBlockIDs = Set(blocks.filter { $0.kind == .question }.map(\.id))
        case .answers: selectedBlockIDs = Set(blocks.filter { $0.kind == .answer }.map(\.id))
        case .none: selectedBlockIDs = []
        case .invert: selectedBlockIDs = Set(blocks.map(\.id)).subtracting(selectedBlockIDs)
        }
    }

    func toggleExpanded(_ block: MessageBlock) {
        if expandedBlockIDs.contains(block.id) {
            expandedBlockIDs.remove(block.id)
        } else {
            expandedBlockIDs.insert(block.id)
        }
    }

    // MARK: - Export

    func saveOptions() {
        if let data = try? JSONEncoder().encode(options) {
            defaults.set(data, forKey: Self.optionsKey)
        }
    }

    var canExport: Bool {
        guard !isExporting, sessionState.value != nil else { return false }
        if isBatch { return true }
        return transcript != nil && transcript?.session.id == selectedSessionID && !selectedBlockIDs.isEmpty
    }

    /// Builds the file off the main thread and writes it to the chosen URL. The export date is the time
    /// shown in the file; pass the one used for the suggested file name so the two match.
    func export(to url: URL, exportedAt: Date = Date()) async {
        guard canExport, let kind = selectedSource, let source = sources[kind] else { return }
        isExporting = true
        exportedCount = 0
        exportResult = nil
        defer { isExporting = false }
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
