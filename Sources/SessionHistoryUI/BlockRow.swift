import AppKit
import SwiftUI
import SessionHistoryCore

/// One selectable question or answer. Clicking the summary toggles its detail.
struct BlockRow: View {
    @Environment(AppModel.self) private var model
    // Bindings capture just the row index. Capturing a block would make SwiftUI
    // compare all of its tool output and sub-agent conversations on refresh.
    let index: Int
    let showTimestamps: Bool
    // A pinned copy shares the controls but never builds a second detail.
    var pinnedIn: TranscriptScroll?

    private var isExpanded: Bool { model.expandedBlockIDs.contains(index) }

    var body: some View {
        if let blocks = model.transcript?.blocks, blocks.indices.contains(index) {
            content(for: blocks[index])
        }
    }

    private func content(for block: MessageBlock) -> some View {
        let preview = block.preview
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Toggle(isOn: Binding(
                    get: { model.selectedBlockIDs.contains(index) },
                    set: { checked in
                        // Use the modifiers carried by the click, even if Shift was released since.
                        let flags = NSApplication.shared.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
                        model.setSelected(index, checked, extendingRange: flags.contains(.shift))
                    }
                )) {
                    Text(title(for: block))
                }
                .toggleStyle(.checkbox)
                .labelsHidden()
                .help(tr("按住 Shift 再按，可連續勾選或取消一段範圍", "Shift-click to check or uncheck a range of rows"))

                // The checkbox and disclosure have disjoint hit targets.
                Button(action: toggleExpanded) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: block.kind == .question ? "person.crop.circle" : "sparkles")
                            .foregroundStyle(block.kind == .question ? Color.accentColor : Color.purple)
                            .frame(width: 16)

                        Text(title(for: block))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .frame(width: Self.titleWidth, alignment: .leading)

                        if showTimestamps {
                            MessageTimestamp(date: block.messageTimestamp)
                        }

                        Text(preview.isEmpty ? tr("（無文字）", "(No text)") : preview)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        CategoryBadges(badges: Badge.all(in: block.entries))

                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .foregroundStyle(.secondary)
                            .frame(width: 14)
                            .help(disclosureTitle)
                    }
                    .frame(height: pinnedIn == nil ? nil : TranscriptScroll.PinnedHeader.height)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(disclosureTitle)
            }

            if pinnedIn == nil && isExpanded {
                BlockDetail(blockIndex: index, count: block.entries.count, showTimestamps: showTimestamps)
                    .padding(.leading, 30)
            }
        }
        .padding(.vertical, pinnedIn == nil ? 2 : 0)
    }

    private var disclosureTitle: String {
        isExpanded ? tr("收合", "Collapse") : tr("展開完整內容", "Show full content")
    }

    private func toggleExpanded() {
        if let pinnedIn {
            guard isExpanded else { return }
            pinnedIn.revealPinnedRow(index)
        }
        model.toggleExpanded(index)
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

    private func title(for block: MessageBlock) -> String {
        block.turn > 0 ? "\(block.kind.displayName) \(block.turn)" : block.kind.displayName
    }
}

/// Small counters such as "工具 12" so long answers can be recognised at a glance.
private struct CategoryBadges: View {
    let badges: [Badge]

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
            ForEach(badges, id: \.label) { badge in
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
        var counts: [ContentCategory: Int] = [:]
        for entry in entries { counts[entry.category, default: 0] += 1 }
        return kinds.compactMap { category, label, symbol in
            guard let count = counts[category] else { return nil }
            return Badge(label: label, symbol: symbol, count: count)
        }
    }
}

/// Read-only preview of a block's entries. Long texts are cut to keep the list responsive;
/// the export itself always uses the full text.
private struct BlockDetail: View {
    let blockIndex: Int
    let count: Int
    let showTimestamps: Bool
    private static let maxEntries = 200

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(0..<min(count, Self.maxEntries), id: \.self) { index in
                EntryDetail(blockIndex: blockIndex, entryIndex: index, showTimestamps: showTimestamps)
            }
            if count > Self.maxEntries {
                Text(tr("…另有 \(count - Self.maxEntries) 項未顯示（匯出時會包含）", "… \(count - Self.maxEntries) more items not shown (included in the export)"))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 6))
    }
}

private struct EntryDetail: View {
    @Environment(AppModel.self) private var model
    let blockIndex: Int
    let entryIndex: Int
    let showTimestamps: Bool
    private static let maxCharacters = 4_000

    var body: some View {
        if let blocks = model.transcript?.blocks, blocks.indices.contains(blockIndex),
           blocks[blockIndex].entries.indices.contains(entryIndex) {
            let entry = blocks[blockIndex].entries[entryIndex]
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(entry.headingLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if showTimestamps {
                        MessageTimestamp(date: entry.timestamp)
                    }
                }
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
    }

    private static func clip(_ text: String) -> String {
        guard let end = text.index(text.startIndex, offsetBy: maxCharacters, limitedBy: text.endIndex),
              end != text.endIndex else { return text }
        return String(text[..<end]) + tr("\n…（預覽已截斷）", "\n… (preview truncated)")
    }

    private static func font(for style: TextStyle) -> Font {
        if case .code = style { return .system(.callout, design: .monospaced) }
        return .callout
    }
}
