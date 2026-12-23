import AppKit
import SwiftUI
import UniformTypeIdentifiers
import SessionHistoryCore

/// Bottom bar: selection count, content options, format and the export button.
struct ExportFooter: View {
    @Environment(AppModel.self) private var model
    let total: Int
    @State private var exportTask: Task<Void, Never>?

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                if model.isBatch {
                    if model.isExporting {
                        ProgressView(value: Double(model.exportedCount), total: Double(total))
                            .frame(maxWidth: 150)
                        Text("\(model.exportedCount) / \(total)").monospacedDigit()
                    } else if let source = model.selectedSource {
                        Label(source.appName, systemImage: source.systemImage)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Toggle(isOn: allSelected) {
                        Text("\(model.selectedBlockIDs.count) / \(total)")
                            .monospacedDigit()
                    }
                    .toggleStyle(.checkbox)
                    .help(tr("全選或全不選", "Select all or none"))
                    .disabled(model.isExporting)
                }

                Spacer()

                if !model.isBatch { ContentOptionsMenu().disabled(model.isExporting) }

                Picker(tr("格式", "Format"), selection: $model.options.format) {
                    ForEach(ExportFormat.allCases) { format in
                        Text(format.displayName).tag(format)
                    }
                }
                .fixedSize()
                .disabled(model.isExporting)

                if model.isBatch && model.isExporting {
                    Button(tr("取消", "Cancel")) { exportTask?.cancel() }
                } else {
                    Button {
                        exportTask = Task { await chooseDestinationAndExport() }
                    } label: {
                        if model.isExporting {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(tr("匯出…", "Export…"))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canExport)
                    .keyboardShortcut("e", modifiers: .command)
                }
            }
            if let result = model.exportResult {
                ExportResultLine(result: result)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .onDisappear { exportTask?.cancel() }
    }

    private var allSelected: Binding<Bool> {
        Binding(
            get: { total > 0 && model.selectedBlockIDs.count == total },
            set: { model.apply($0 ? .all : .none) }
        )
    }

    private func chooseDestinationAndExport() async {
        let format = model.options.format
        let exportedAt = Date()
        guard model.canExport, let name = Exporters.suggestedFileName(for: model.selectedSessions,
                                                                     format: format, exportedAt: exportedAt) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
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

    /// "2,000" would read as "two" in German or Spanish, so the separator follows the
    /// interface language.
    private static func name(of limit: Int) -> String {
        let number = limit.formatted(.number.locale(AppLanguage.current.locale))
        return tr("每項 \(number) 字元", "\(number) characters each")
    }

    var body: some View {
        @Bindable var model = model
        Menu {
            Section(tr("要一併匯出的內容", "Also Export")) {
                ForEach(ContentCategory.optionalCategories, id: \.self) { category in
                    Toggle(category.displayName, isOn: binding(for: category))
                }
            }
            Section(tr("工具輸出長度上限", "Tool Output Limit")) {
                Picker(tr("工具輸出長度上限", "Tool Output Limit"), selection: $model.options.maxOutputCharacters) {
                    ForEach(Self.limits, id: \.self) { limit in
                        Text(limit.map(Self.name) ?? tr("不限制", "No limit")).tag(limit)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        } label: {
            Label(tr("內容選項", "Content"), systemImage: "slider.horizontal.3")
        }
        .fixedSize()
        .help(tr("選擇是否輸出推理、工具呼叫、檔案修改、子代理與系統訊息", "Choose whether to export reasoning, tool calls, file changes, sub-agents and system messages"))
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
        case .success(let url, let warnings):
            HStack(spacing: 8) {
                Label(tr("已匯出：\(url.lastPathComponent)", "Exported: \(url.lastPathComponent)"), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .lineLimit(1)
                Button(tr("在 Finder 中顯示", "Show in Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
                .buttonStyle(.link)
            }
            .font(.caption)
            if warnings > 0 {
                Label(tr("有 \(warnings) 段對話含讀取提示，詳見匯出檔。", "See the exported file for warnings about \(warnings) conversations."),
                      systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        case .failure(let message):
            Label(tr("匯出失敗：\(message)", "Export failed: \(message)"), systemImage: "xmark.octagon.fill")
                .foregroundStyle(.red)
                .font(.caption)
        }
    }
}
