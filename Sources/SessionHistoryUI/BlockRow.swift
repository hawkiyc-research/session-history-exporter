import AppKit
import SwiftUI
import SessionHistoryCore

/// One selectable question / answer row. Clicking the chevron shows the full content.
struct BlockRow: View {
    @Environment(AppModel.self) private var model
    let block: MessageBlock

    private var isExpanded: Bool { model.expandedBlockIDs.contains(block.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Toggle(isOn: Binding(
                    get: { model.isSelected(block) },
                    // Reads the Shift key at click time for range selection.
                    set: { model.setSelected(block, $0, extendingRange: NSEvent.modifierFlags.contains(.shift)) }
                )) {
                    EmptyView()
                }
                .toggleStyle(.checkbox)
                .labelsHidden()
                .help(tr("按住 Shift 再按，可連續勾選或取消一段範圍", "Shift-click to check or uncheck a range of rows"))

                Image(systemName: block.kind == .question ? "person.crop.circle" : "sparkles")
                    .foregroundStyle(block.kind == .question ? Color.accentColor : Color.purple)
                    .frame(width: 16)

                Text(title)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(width: Self.titleWidth, alignment: .leading)

                Text(block.preview.isEmpty ? tr("（無文字）", "(No text)") : block.preview)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                CategoryBadges(entries: block.entries)

                Button {
                    model.toggleExpanded(block)
                } label: {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .frame(width: 14)
                }
                .buttonStyle(.borderless)
                .help(isExpanded ? tr("收合", "Collapse") : tr("展開完整內容", "Show full content"))
            }
            .contentShape(Rectangle())
            .onTapGesture { model.toggleExpanded(block) }

            if isExpanded {
                BlockDetail(entries: block.entries)
                    .padding(.leading, 30)
            }
        }
        .padding(.vertical, 2)
    }

    /// Room for a four-digit number: "Respuesta 1234" is longer than "Question 1234" or
    /// "問題 1234".
    private static var titleWidth: CGFloat {
        switch AppLanguage.current {
        case .traditionalChinese, .japanese, .korean: 58
        case .spanish: 90
        case .english, .german, .french: 82
        }
    }

    private var title: String {
        block.turn > 0 ? "\(block.kind.displayName) \(block.turn)" : block.kind.displayName
    }
}

/// Small counters such as "工具 12" so long answers can be recognised at a glance.
private struct CategoryBadges: View {
    let entries: [TranscriptEntry]

    var body: some View {
        // Uses the first version that fits: names where there is room, else symbols, so that
        // long words never wrap inside a badge.
        ViewThatFits(in: .horizontal) {
            row { Text("\($0.label) \($0.count)") }
            row { badge in
                HStack(spacing: 3) {
                    Image(systemName: badge.symbol)
                    Text("\(badge.count)")
                }
            }
        }
    }

    private func row(@ViewBuilder content: @escaping (Badge) -> some View) -> some View {
        HStack(spacing: 4) {
            ForEach(Badge.all(in: entries), id: \.label) { badge in
                content(badge)
                    .font(.caption2.monospacedDigit())
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(.quaternary, in: Capsule())
                    .foregroundStyle(.secondary)
                    .help("\(badge.label) \(badge.count)")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(badge.label) \(badge.count)")
            }
        }
    }
}

/// One counter: how many entries of a content category a block has.
private struct Badge {
    let label: String
    let symbol: String
    let count: Int

    static func all(in entries: [TranscriptEntry]) -> [Badge] {
        let kinds: [(ContentCategory, String, String)] = [
            (.reasoning, tr("推理", "Reasoning"), "brain"),
            (.toolCall, tr("工具", "Tools"), "wrench.and.screwdriver"),
            (.fileChange, tr("檔案", "Files"), "doc.text"),
            (.subagent, tr("子代理", "Sub-agents"), "person.2"),
        ]
        return kinds.compactMap { category, label, symbol in
            let count = entries.count { $0.category == category }
            return count > 0 ? Badge(label: label, symbol: symbol, count: count) : nil
        }
    }
}

/// Read-only preview of a block's entries. Long texts are cut to keep the list responsive;
/// the export itself always uses the full text.
private struct BlockDetail: View {
    let entries: [TranscriptEntry]
    private static let maxEntries = 200
    private static let maxCharacters = 4_000

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(entries.prefix(Self.maxEntries)) { entry in
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.headingLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if !entry.text.isEmpty {
                        Text(Self.clip(entry.text))
                            .font(Self.font(for: entry.textStyle))
                            .textSelection(.enabled)
                    }
                    if let output = entry.output, !output.isEmpty {
                        Text(Self.clip(output))
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    if !entry.children.isEmpty {
                        Text(tr("子代理對話共 \(entry.children.count) 項（匯出時包含完整內容）", "Sub-agent conversation: \(entry.children.count) items (exported in full)"))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            if entries.count > Self.maxEntries {
                Text(tr("…另有 \(entries.count - Self.maxEntries) 項未顯示（匯出時會包含）", "… \(entries.count - Self.maxEntries) more items not shown (included in the export)"))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 6))
    }

    private static func clip(_ text: String) -> String {
        text.count > maxCharacters ? String(text.prefix(maxCharacters)) + tr("\n…（預覽已截斷）", "\n… (preview truncated)") : text
    }

    private static func font(for style: TextStyle) -> Font {
        if case .code = style { return .system(.callout, design: .monospaced) }
        return .callout
    }
}
