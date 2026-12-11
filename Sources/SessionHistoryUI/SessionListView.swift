import SwiftUI
import SessionHistoryCore

/// Middle column: conversations of the selected source, by the names the source app shows.
struct SessionListView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        content
            .navigationTitle(model.selectedSource?.displayName ?? "對話")
            .navigationSplitViewColumnWidth(min: 280, ideal: 360)
            .searchable(text: $model.searchText, prompt: "搜尋名稱或目錄")
            .toolbar {
                ToolbarItemGroup {
                    Toggle(isOn: $model.showArchived) {
                        Label("顯示已封存", systemImage: "archivebox")
                    }
                    .help("顯示或隱藏已封存的對話")
                    Button {
                        Task { await model.loadSessionsForSelectedSource(force: true) }
                    } label: {
                        Label("重新整理", systemImage: "arrow.clockwise")
                    }
                    .help("重新讀取對話清單")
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
            ProgressView("讀取對話清單…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ContentUnavailableView {
                Label("無法讀取對話清單", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            }
        case .loaded:
            let sessions = model.visibleSessions
            if sessions.isEmpty {
                ContentUnavailableView(
                    model.searchText.isEmpty ? "沒有對話" : "找不到符合的對話",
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
                    Text("已封存")
                        .font(.caption2)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.quaternary, in: Capsule())
                }
            }
            HStack(spacing: 8) {
                if let date = session.updatedAt ?? session.createdAt {
                    Text(date.formatted(date: .abbreviated, time: .shortened))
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
