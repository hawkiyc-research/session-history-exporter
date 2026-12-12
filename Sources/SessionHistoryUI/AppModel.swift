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
    case success(URL)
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

    var selectedSource: SourceKind?
    private(set) var sessionStates: [SourceKind: LoadState<[SessionSummary]>] = [:]
    var selectedSessionID: SessionSummary.ID?
    var searchText = ""
    var showArchived = true

    private(set) var transcriptState: LoadState<Transcript> = .idle
    var selectedBlockIDs: Set<Int> = []
    var expandedBlockIDs: Set<Int> = []
    /// The row last clicked; a Shift-click selects everything between it and the new row.
    @ObservationIgnored private var selectionAnchor: Int?

    var options: ExportOptions
    private(set) var isExporting = false
    var exportResult: ExportResult?

    init(sources: [any SessionSource] = AppModel.defaultSources(), defaults: UserDefaults = .standard) {
        self.sources = Dictionary(uniqueKeysWithValues: sources.map { ($0.kind, $0) })
        self.defaults = defaults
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

    var sessionState: LoadState<[SessionSummary]> {
        selectedSource.flatMap { sessionStates[$0] } ?? .idle
    }

    func sessionCount(for kind: SourceKind) -> Int? {
        sessionStates[kind]?.value?.count
    }

    /// Sessions of the selected source after the archive toggle and the search filter.
    var visibleSessions: [SessionSummary] {
        let all = sessionState.value ?? []
        let query = searchText.trimmingCharacters(in: .whitespaces)
        return all.filter { session in
            (showArchived || !session.isArchived)
                && (query.isEmpty
                    || session.title.localizedCaseInsensitiveContains(query)
                    || (session.workspace ?? "").localizedCaseInsensitiveContains(query))
        }
    }

    var selectedSession: SessionSummary? {
        guard let selectedSessionID else { return nil }
        return sessionState.value?.first { $0.id == selectedSessionID }
    }

    func loadSessionsForSelectedSource(force: Bool = false) async {
        guard let kind = selectedSource else { return }
        if !force, let state = sessionStates[kind] {
            switch state {
            case .loaded, .loading: return
            case .idle, .failed: break
            }
        }
        guard let source = sources[kind] else {
            sessionStates[kind] = .failed(tr("找不到這個來源的讀取模組。", "No reader is available for this source."))
            return
        }
        sessionStates[kind] = .loading
        do {
            sessionStates[kind] = .loaded(try await source.listSessions())
        } catch {
            sessionStates[kind] = .failed(error.localizedDescription)
        }
    }

    /// Text made while reading (names of untitled sessions, tool titles, warnings, error
    /// messages) is in the language of that moment, so read what is on screen again.
    /// Lists and the open conversation stay visible meanwhile, and the checked rows are kept.
    func reloadAfterLanguageChange() async {
        for (kind, state) in sessionStates {
            guard let source = sources[kind] else { continue }
            switch state {
            case .loaded:
                if let fresh = try? await source.listSessions() {
                    sessionStates[kind] = .loaded(fresh)
                }
            case .failed:
                sessionStates[kind] = nil
                if kind == selectedSource { await loadSessionsForSelectedSource() }
            case .idle, .loading:
                break
            }
        }
        if case .failure = exportResult { exportResult = nil }
        switch transcriptState {
        case .loaded(let current):
            guard let session = selectedSession, let source = sources[session.source] else { return }
            let selected = selectedBlockIDs
            let expanded = expandedBlockIDs
            guard let fresh = try? await source.loadTranscript(for: session),
                  selectedSessionID == session.id else { return }
            transcriptState = .loaded(fresh)
            if fresh.blocks.count == current.blocks.count {
                selectedBlockIDs = selected
                expandedBlockIDs = expanded
            } else {
                // The conversation changed on disk meanwhile: start over like a new load.
                selectedBlockIDs = Set(fresh.blocks.map(\.id))
                expandedBlockIDs = []
                selectionAnchor = nil
            }
        case .failed:
            await loadSelectedTranscript()
        case .idle, .loading:
            break
        }
    }

    // MARK: - Transcript

    var transcript: Transcript? { transcriptState.value }

    func loadSelectedTranscript() async {
        selectedBlockIDs = []
        expandedBlockIDs = []
        selectionAnchor = nil
        exportResult = nil
        guard let session = selectedSession, let source = sources[session.source] else {
            transcriptState = .idle
            return
        }
        transcriptState = .loading
        do {
            let transcript = try await source.loadTranscript(for: session)
            try Task.checkCancellation()
            transcriptState = .loaded(transcript)
            // Like the browser extension: everything starts selected.
            selectedBlockIDs = Set(transcript.blocks.map(\.id))
        } catch is CancellationError {
            // A newer selection replaced this load.
        } catch {
            transcriptState = .failed(error.localizedDescription)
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

    func saveSelectedSource() {
        defaults.set(selectedSource?.rawValue, forKey: Self.sourceKey)
    }

    func saveOptions() {
        if let data = try? JSONEncoder().encode(options) {
            defaults.set(data, forKey: Self.optionsKey)
        }
    }

    /// Builds the file off the main thread and writes it to `url`. `exportedAt` is the time
    /// shown in the file; pass the one used for the suggested file name so the two match.
    func export(to url: URL, exportedAt: Date = Date()) async {
        guard let transcript else { return }
        let selected = selectedBlockIDs
        let options = options
        isExporting = true
        defer { isExporting = false }
        do {
            let data = try await Task.detached(priority: .userInitiated) {
                let document = ExportDocument(
                    transcript: transcript, selectedBlockIDs: selected, options: options, exportedAt: exportedAt
                )
                return try Exporters.exporter(for: options.format).export(document)
            }.value
            try data.write(to: url, options: .atomic)
            exportResult = .success(url)
        } catch {
            exportResult = .failure(error.localizedDescription)
        }
    }
}
