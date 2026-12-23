import SwiftUI
import SessionHistoryCore

/// Middle column: each project has independent disclosure and selection controls.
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
                    .disabled(model.isRefreshing || model.isExporting)
                    .help(tr("重新讀取對話清單與目前開啟的對話（⌘R）", "Reload the conversation list and the open conversation (⌘R)"))
                }
            }
    }

    @ViewBuilder
    private var content: some View {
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
            let groups = model.visibleGroups
            if groups.isEmpty {
                ContentUnavailableView(
                    model.searchText.isEmpty ? tr("沒有對話", "No Conversations") : tr("找不到符合的對話", "No Matching Conversations"),
                    systemImage: "tray"
                )
            } else {
                List(selection: currentSession) {
                    ForEach(groups) { group in
                        ProjectRow(group: group)
                            .selectionDisabled()
                        if model.isExpanded(group.project) {
                            ForEach(group.visible) { session in
                                SelectableSessionRow(session: session)
                                    .tag(session.id)
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    /// Keep native keyboard navigation. Hiding a selected row by collapsing its
    /// parent or changing the search must never clear a checked conversation.
    private var currentSession: Binding<SessionSummary.ID?> {
        Binding(
            get: { model.selectedSessionID },
            set: { id in
                guard let id, let session = model.sessionState.value?.first(where: { $0.id == id }) else { return }
                model.openSession(session)
            }
        )
    }
}

private struct ProjectRow: View {
    @Environment(AppModel.self) private var model
    let group: SessionGroup

    var body: some View {
        let expanded = model.isExpanded(group.project)
        HStack(spacing: 8) {
            ScopeCheckbox(state: CheckState(group.sessions, checked: model.checkedSessionIDs),
                          name: group.project.name) { checked in
                model.setSessions(group.sessions, checked: checked)
            }
            Button {
                model.toggleProject(group.project)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 12)
                    Image(systemName: expanded ? "folder.fill" : "folder")
                        .foregroundStyle(.tint)
                    Text(group.project.name)
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? tr("已展開", "Expanded") : tr("已收合", "Collapsed"))
            .help(group.project.path ?? group.project.name)
        }
    }
}

private struct SelectableSessionRow: View {
    let session: SessionSummary

    var body: some View {
        HStack(spacing: 8) {
            SessionCheckbox(session: session)
            SessionRow(session: session)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(tr("只開啟這段對話。使用勾選框可複選。", "Open just this conversation. Use checkboxes to select multiple conversations."))
        }
        .padding(.leading, 20)
    }
}

struct SessionCheckbox: View {
    @Environment(AppModel.self) private var model
    let session: SessionSummary

    var body: some View {
        Toggle(session.title, isOn: Binding(
            get: { model.checkedSessionIDs.contains(session.id) },
            set: { model.setSessions([session], checked: $0) }
        ))
        .toggleStyle(.checkbox)
        .labelsHidden()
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
