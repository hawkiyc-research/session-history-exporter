import SwiftUI
import SessionHistoryCore

/// Right column: pick the question / answer rows to export, modelled on the
/// browser extension's "select messages" panel.
struct MessageSelectionView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        content
            .task(id: model.focusedSessionID) {
                await model.loadSelectedTranscript()
            }
    }

    @ViewBuilder
    private var content: some View {
        if model.isBatch {
            BatchSelectionView(sessions: model.selectedSessions)
        } else if model.focusedSessionID == nil, let session = model.selectedSession {
            // A batch lost all but one session during refresh. Let the user open it.
            ContentUnavailableView {
                Label(session.title, systemImage: "text.bubble")
            } actions: {
                Button(tr("開啟對話", "Open Conversation")) { model.openSession(session) }
            }
        } else if model.focusedSessionID == nil {
            ContentUnavailableView(
                tr("尚未選擇對話", "No Conversation Selected"),
                systemImage: "checklist",
                description: Text(tr("點專案名稱展開清單，再點一段對話挑選問答。勾選 App、專案或多段對話可整批匯出。",
                                     "Expand a project and open a conversation to choose messages. Check an app, a project or multiple conversations to export them together."))
            )
        } else {
            switch model.transcriptState {
            case .idle, .loading:
                ProgressView(tr("讀取對話內容…", "Loading conversation…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                ContentUnavailableView {
                    Label(tr("無法讀取這段對話", "Could Not Read This Conversation"), systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                }
            case .loaded(let transcript):
                VStack(spacing: 0) {
                    TranscriptHeader(session: transcript.session, warnings: transcript.warnings)
                    QuickSelectionBar()
                        .disabled(model.isExporting)
                    Divider()
                    TranscriptList(indices: transcript.blocks.indices)
                        .id(transcript.session.id)
                        .disabled(model.isExporting)
                    Divider()
                    ExportFooter(total: transcript.blocks.count)
                }
            }
        }
    }
}

/// Keep transcript entries out of SwiftUI's view and binding comparisons.
private struct TranscriptList: View {
    let indices: Range<Int>
    @AppStorage(AppModel.showTimestampsKey) private var showTimestamps = true
    @State private var scroll = TranscriptScroll()

    var body: some View {
        List(indices, id: \.self) { index in
            BlockRow(index: index, showTimestamps: showTimestamps)
                .background {
                    if index == indices.first { TranscriptScrollAnchor(scroll: scroll) }
                }
        }
        .listStyle(.inset)
        .overlay { TranscriptOverlay(scroll: scroll, showTimestamps: showTimestamps) }
    }
}

/// Isolate scroll changes from the List and its variable-height details.
private struct TranscriptOverlay: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    let scroll: TranscriptScroll
    let showTimestamps: Bool

    var body: some View {
        let expanded = model.expandedBlockIDs
        let header = scroll.pinnedHeader.flatMap { expanded.contains($0.index) ? $0 : nil }
        ZStack(alignment: .top) {
            TranscriptScrollButtons(scroll: scroll)
                .padding(.top, header?.visibleHeight ?? 0)
            if let header {
                BlockRow(index: header.index, showTimestamps: showTimestamps, pinnedIn: scroll)
                    .id(header.index)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity)
                    .frame(height: TranscriptScroll.PinnedHeader.height)
                    .frame(height: header.visibleHeight, alignment: .bottom)
                    .clipped()
                    .contentShape(Rectangle())
                    .background {
                        Rectangle()
                            .fill(colorScheme == .dark ? Color(white: 0.19) : Color(nsColor: .windowBackgroundColor))
                            .shadow(color: .black.opacity(0.22), radius: 3, y: 2)
                    }
                    .overlay(alignment: .bottom) { Divider() }
            }
        }
        .onChange(of: expanded, initial: true) { _, rows in
            scroll.trackExpandedRows(rows)
        }
    }
}

/// Shows the actual export order even when search or disclosure hides a checked row.
private struct BatchSelectionView: View {
    @Environment(AppModel.self) private var model
    let sessions: [SessionSummary]

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(tr("已選取 \(sessions.count) 段對話", "\(sessions.count) conversations selected"))
                        .font(.title3.weight(.semibold))
                    Spacer()
                    Button(tr("清除選取", "Clear Selection")) { model.clearSessionSelection() }
                        .disabled(model.isExporting)
                }
                Label(tr("將合併為一個檔案，包含所有問答、推理、工具輸出、檔案修改、子代理與系統訊息，不限長度。",
                         "One file will include all messages, reasoning, tool output, file changes, sub-agents and system messages without length limits."),
                      systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    // Allow wrapping at the actual column width. A fixed vertical size
                    // makes the split view measure one character per line at zero width.
                    .layoutPriority(1)
            }
            .padding(14)
            Divider()
            List(sessions) { session in
                HStack(spacing: 10) {
                    SessionCheckbox(session: session)
                        .disabled(model.isExporting)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(session.title).fontWeight(.medium).lineLimit(2)
                        HStack(spacing: 10) {
                            Label(session.project.name, systemImage: "folder")
                                .lineLimit(1)
                                .help(session.workspace ?? session.project.name)
                            if let date = session.listDate {
                                Text(date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened,
                                                                     locale: AppLanguage.current.locale)))
                            }
                            if session.isArchived { Text(tr("已封存", "Archived")) }
                        }
                        .foregroundStyle(.secondary)
                        .font(.caption)
                    }
                }
                .padding(.vertical, 5)
            }
            .listStyle(.inset)
            Divider()
            ExportFooter(total: sessions.count)
        }
    }
}

private struct TranscriptHeader: View {
    let session: SessionSummary
    let warnings: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(session.title)
                .font(.title3.weight(.semibold))
                .lineLimit(2)
            HStack(spacing: 10) {
                Text(session.source.displayName)
                if let workspace = session.workspace, !workspace.isEmpty {
                    Text(workspace).lineLimit(1).truncationMode(.middle)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            ForEach(warnings, id: \.self) { warning in
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

private struct QuickSelectionBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 8) {
            ForEach(QuickSelection.allCases, id: \.self) { quick in
                Button {
                    model.apply(quick)
                } label: {
                    // The frame goes on the label so the bordered button itself stretches.
                    Text(quick.title).frame(maxWidth: .infinity)
                }
            }
        }
        .controlSize(.small)
        .buttonStyle(.bordered)
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }
}
