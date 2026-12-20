import AppKit
import SwiftUI
import SessionHistoryCore

/// Three-column layout: sources | sessions | message selection.
public struct RootView: View {
    // @State owns the model for the lifetime of the window.
    @State private var model = AppModel()

    public init() {}

    /// Title of the main window (also shown in the Window menu), in the language chosen
    /// when the app starts.
    public static var windowTitle: String {
        tr("對話紀錄匯出工具", "Session History Exporter")
    }

    public var body: some View {
        NavigationSplitView {
            SourceSidebar()
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
        } content: {
            // Column widths are set on each column's root view.
            SessionListView()
                .navigationSplitViewColumnWidth(min: 300, ideal: 360, max: 520)
        } detail: {
            MessageSelectionView()
                .navigationSplitViewColumnWidth(min: 520, ideal: 760)
        }
        // Makes the model available to every child view via @Environment(AppModel.self).
        .environment(model)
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
        .onChange(of: model.selectedSource) {
            // A session id from another source would never match; start fresh.
            model.selectedSessionID = nil
            model.searchText = ""
            model.saveSelectedSource()
        }
    }
}

/// Left column: the three local tools.
struct SourceSidebar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // @Bindable turns the observable model into bindings such as $model.selectedSource.
        @Bindable var model = model
        List(SourceKind.allCases, selection: $model.selectedSource) { kind in
            HStack {
                Label(kind.displayName, systemImage: kind.systemImage)
                Spacer()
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
