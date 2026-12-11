import AppKit
import SwiftUI
import UniformTypeIdentifiers
import SessionHistoryCore

/// Bottom bar: selection count, content options, format and the export button.
struct ExportFooter: View {
    @Environment(AppModel.self) private var model
    let total: Int

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Toggle(isOn: allSelected) {
                    Text("\(model.selectedBlockIDs.count) / \(total)")
                        .monospacedDigit()
                }
                .toggleStyle(.checkbox)
                .help("全選或全不選")

                Spacer()

                ContentOptionsMenu()

                Picker("格式", selection: $model.options.format) {
                    ForEach(ExportFormat.allCases) { format in
                        Text(format.displayName).tag(format)
                    }
                }
                .fixedSize()

                Button {
                    Task { await chooseDestinationAndExport() }
                } label: {
                    if model.isExporting {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("匯出…")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.selectedBlockIDs.isEmpty || model.isExporting)
                .keyboardShortcut("e", modifiers: .command)
            }
            if let result = model.exportResult {
                ExportResultLine(result: result)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var allSelected: Binding<Bool> {
        Binding(
            get: { total > 0 && model.selectedBlockIDs.count == total },
            set: { model.apply($0 ? .all : .none) }
        )
    }

    private func chooseDestinationAndExport() async {
        guard let session = model.selectedSession else { return }
        let format = model.options.format
        let exportedAt = Date()
        let panel = NSSavePanel()
        panel.nameFieldStringValue = Exporters.suggestedFileName(for: session, format: format, exportedAt: exportedAt)
        if let type = UTType(filenameExtension: format.fileExtension) {
            panel.allowedContentTypes = [type]
        }
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        await model.export(to: url, exportedAt: exportedAt)
    }
}

/// Menu with one checkbox per optional content category plus the output length cap.
private struct ContentOptionsMenu: View {
    @Environment(AppModel.self) private var model

    private static let limits: [Int?] = [nil, 2_000, 10_000, 50_000]

    var body: some View {
        @Bindable var model = model
        Menu {
            Section("要一併匯出的內容") {
                ForEach(ContentCategory.optionalCategories, id: \.self) { category in
                    Toggle(category.displayName, isOn: binding(for: category))
                }
            }
            Section("工具輸出長度上限") {
                Picker("工具輸出長度上限", selection: $model.options.maxOutputCharacters) {
                    ForEach(Self.limits, id: \.self) { limit in
                        Text(limit.map { "每項 \($0.formatted()) 字元" } ?? "不限制").tag(limit)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        } label: {
            Label("內容選項", systemImage: "slider.horizontal.3")
        }
        .fixedSize()
        .help("選擇是否輸出推理、工具呼叫、檔案修改、子代理與系統訊息")
    }

    private func binding(for category: ContentCategory) -> Binding<Bool> {
        Binding(
            get: { model.options.includes(category) },
            set: { newValue in
                switch category {
                case .reasoning: model.options.includeReasoning = newValue
                case .toolCall: model.options.includeToolCalls = newValue
                case .fileChange: model.options.includeFileChanges = newValue
                case .subagent: model.options.includeSubagents = newValue
                case .system: model.options.includeSystem = newValue
                case .message: break
                }
            }
        )
    }
}

private struct ExportResultLine: View {
    let result: ExportResult

    var body: some View {
        switch result {
        case .success(let url):
            HStack(spacing: 8) {
                Label("已匯出：\(url.lastPathComponent)", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .lineLimit(1)
                Button("在 Finder 中顯示") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
                .buttonStyle(.link)
            }
            .font(.caption)
        case .failure(let message):
            Label("匯出失敗：\(message)", systemImage: "xmark.octagon.fill")
                .foregroundStyle(.red)
                .font(.caption)
        }
    }
}
