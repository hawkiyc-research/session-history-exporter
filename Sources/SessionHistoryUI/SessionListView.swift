import SwiftUI
import SessionHistoryCore

/// Middle column: conversations of the selected source, by the names the source app shows.
struct SessionListView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        content
            .navigationTitle(model.selectedSource?.displayName ?? tr("對話", "Conversations"))
            .searchable(text: $model.searchText, prompt: tr("搜尋名稱或目錄", "Search names or folders"))
            .toolbar {
                ToolbarItemGroup {
                    Toggle(isOn: $model.showArchived) {
                        Label(tr("顯示已封存", "Show Archived"), systemImage: "archivebox")
                    }
                    .help(tr("顯示或隱藏已封存的對話", "Show or hide archived conversations"))
                    Button {
                        Task { await model.refresh() }
                    } label: {
                        Label(tr("重新整理", "Refresh"), systemImage: "arrow.clockwise")
                    }
                    .keyboardShortcut("r")
                    .disabled(model.isRefreshing)
                    .help(tr("重新讀取對話清單與目前開啟的對話（⌘R）", "Reload the conversation list and the open conversation (⌘R)"))
                }
            }
            // Runs when the view appears and again whenever the selected source changes;
            // SwiftUI cancels the previous task automatically.
            .task(id: model.selectedSource) {
                await model.loadSessionsForSelectedSource()
            }
    }

    @ViewBuilder
    private var content: some View {
        @Bindable var model = model
        switch model.sessionState {
        case .idle, .loading:
            ProgressView(tr("讀取對話清單…", "Loading conversations…"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ContentUnavailableView {
                Label(tr("無法讀取對話清單", "Could Not Read Conversations"), systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            }
        case .loaded:
            let sessions = model.visibleSessions
            if sessions.isEmpty {
                ContentUnavailableView(
                    model.searchText.isEmpty ? tr("沒有對話", "No Conversations") : tr("找不到符合的對話", "No Matching Conversations"),
                    systemImage: "tray"
                )
            } else {
                List(sessions, selection: $model.selectedSessionID) { session in
                    SessionRow(session: session)
                }
            }
        }
    }
}

struct SessionRow: View {
    let session: SessionSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(session.title)
                    .font(.body.weight(.medium))
                    .lineLimit(2)
                if session.isArchived {
                    Text(tr("已封存", "Archived"))
                        .font(.caption2)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.quaternary, in: Capsule())
                }
            }
            HStack(spacing: 8) {
                if let date = session.updatedAt ?? session.createdAt {
                    Text(date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: AppLanguage.current.locale)))
                }
                if let workspace = session.workspace, !workspace.isEmpty {
                    Label((workspace as NSString).lastPathComponent, systemImage: "folder")
                        .lineLimit(1)
                        .help(workspace)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            if let detail = session.detail {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 3)
    }
}
