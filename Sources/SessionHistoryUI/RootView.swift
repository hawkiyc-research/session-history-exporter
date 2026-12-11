import SwiftUI
import SessionHistoryCore

/// Three-column layout: sources | sessions | message selection.
public struct RootView: View {
    // @State owns the model for the lifetime of the window.
    @State private var model = AppModel()

    public init() {}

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
        .navigationTitle("來源")
    }
}
