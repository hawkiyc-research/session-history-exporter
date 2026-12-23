import AppKit
import SwiftUI
import SessionHistoryCore

/// Three-column layout: sources | sessions | message selection.
public struct RootView: View {
    // @State owns the model for the lifetime of the window.
    @State private var model = AppModel()
    @AppStorage(AppModel.showArchivedKey) private var showArchived = true

    public init() {}

    /// Title of the main window (also shown in the Window menu), in the language chosen
    /// when the app starts.
    public static var windowTitle: String {
        tr("對話紀錄匯出工具", "Session History Exporter")
    }

    public var body: some View {
        NavigationSplitView {
            SourceSidebar()
                .disabled(model.isExporting)
                .navigationSplitViewColumnWidth(min: 222, ideal: 252, max: 320)
        } content: {
            // Column widths are set on each column's root view.
            SessionListView()
                .disabled(model.isExporting)
                .navigationSplitViewColumnWidth(min: 300, ideal: 360, max: 520)
        } detail: {
            MessageSelectionView()
                .navigationSplitViewColumnWidth(min: 520, ideal: 760)
        }
        // Makes the model available to every child view via @Environment(AppModel.self).
        .environment(model)
        // A running export keeps the selection confirmed in its save panel.
        .onChange(of: model.isExporting ? nil : showArchived, initial: true) { _, value in
            if let value { model.showArchived = value }
        }
        .onChange(of: model.options) {
            model.saveOptions()
        }
        // Views redraw by themselves (they read the language through tr()); text that
        // was produced while reading data has to be read again.
        .onChange(of: LanguageSettings.shared.language) {
            Task { await model.reloadAfterLanguageChange() }
        }
        // Coming back from the chat app: show what was said there meanwhile.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.refresh(automatic: true) }
        }
        // A source's metadata load can finish and be cached after navigating away.
        // The model coalesces repeated requests while it is in flight.
        .onChange(of: model.selectedSource, initial: true) {
            Task { await model.loadSessionsForSelectedSource() }
        }
    }
}

/// Left column: the three local tools.
struct SourceSidebar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let selection = Binding(get: { model.selectedSource }, set: { if let kind = $0 { model.selectedSource = kind } })
        List(SourceKind.allCases, selection: selection) { kind in
            HStack(spacing: 7) {
                ScopeCheckbox(state: model.appCheckState(kind), name: kind.displayName) { checked in
                    model.setApp(kind, checked: checked)
                    if checked && model.sessionCount(for: kind) == nil {
                        Task { await model.loadSessionsForSelectedSource() }
                    }
                }
                .disabled(model.sessionCount(for: kind) == 0)
                Image(systemName: kind.systemImage)
                    .foregroundStyle(.tint)
                    .frame(width: 18)
                Text(kind.displayName).lineLimit(1)
                Spacer(minLength: 0)
                if let count = model.sessionCount(for: kind) {
                    Text("\(count)")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .tag(kind)
        }
        .navigationTitle(tr("來源", "Sources"))
    }
}

/// Two representative values suffice for SwiftUI's native mixed checkbox.
/// Updating the whole scope once avoids a UI mutation per conversation.
struct ScopeCheckbox: View {
    @Environment(AppModel.self) private var model
    let state: CheckState
    let name: String
    let setChecked: (Bool) -> Void

    var body: some View {
        let value = Binding(get: { state == .on }, set: { setChecked(state == .mixed || $0) })
        let bindings = state == .mixed ? [value, .constant(true)] : [value]
        let label = model.showArchived
            ? tr("選取「\(name)」的所有對話，包含已封存及篩選隱藏的對話",
                 "Select all conversations in \(name), including archived and filtered conversations")
            : tr("選取「\(name)」的所有未封存對話，包含搜尋隱藏的對話",
                 "Select all unarchived conversations in \(name), including those hidden by search")
        Toggle(sources: bindings, isOn: \.self) {
            Text(label)
        }
        .labelsHidden()
        .toggleStyle(.checkbox)
        .help(label)
        // macOS can merge a mixed checkbox into its row. Expose "select all"
        // separately from navigation and announce a partial selection.
        .accessibilityRepresentation {
            let title = state == .mixed
                ? tr("已選取部分對話。\(label)", "Some conversations are selected. \(label)")
                : label
            Toggle(title, isOn: value)
                .toggleStyle(.checkbox)
                .labelsHidden()
        }
    }
}
