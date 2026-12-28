import Foundation

/// A selectable row in the message selection panel: either one user question or
/// everything the assistant produced until the next question.
public struct MessageBlock: Identifiable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        case question
        case answer

        public var displayName: String {
            switch self {
            case .question: tr("問題", "Question")
            case .answer: tr("回答", "Answer")
            }
        }
    }

    /// Position in the transcript, starting at 0. Stable for a loaded transcript.
    public let id: Int
    public let kind: Kind
    /// 1-based question number. An answer shares the number of the question it follows;
    /// 0 means "before the first question".
    public let turn: Int
    public var entries: [TranscriptEntry]

    public init(id: Int, kind: Kind, turn: Int, entries: [TranscriptEntry]) {
        self.id = id
        self.kind = kind
        self.turn = turn
        self.entries = entries
    }

    public var timestamp: Date? { entries.first(where: { $0.timestamp != nil })?.timestamp }

    /// The transcript row shows the prompt or the final reply in conversation order.
    /// Look up the message before its date so an undated reply never borrows an
    /// earlier timestamp. Exports still use the first dated entry above.
    package var messageTimestamp: Date? {
        switch kind {
        case .question: entries.first?.timestamp
        case .answer: entries.last { $0.role == .assistant && $0.category == .message }?.timestamp
        }
    }

    /// A question and an answer are independent even if a source reuses an ID.
    /// The surrounding transcript supplies the session scope.
    fileprivate struct SelectionID: Hashable {
        let kind: Kind
        let messageID: String
    }

    // A tool or reasoning entry may precede the message shown in the row.
    private var primaryEntry: TranscriptEntry? {
        entries.first { $0.category == .message } ?? entries.first
    }

    fileprivate var selectionID: SelectionID? {
        guard let entry = primaryEntry else { return nil }
        let id = entry.sourceMessageID ?? entry.id
        return id.isEmpty ? nil : SelectionID(kind: kind, messageID: id)
    }

    /// Single-line preview: the first message text, or else the first entry's title / text.
    public var preview: String {
        let raw = primaryEntry.map { entry -> String in
            if entry.category == .message { return entry.preview ?? entry.text }
            // A block without a message (an error, a sub-agent): its title plus the first line of its text.
            guard let title = entry.title else { return entry.text }
            if entry.category == .system, let detail = Self.firstNonEmptyLine(entry.text) {
                return tr("\(title)：\(detail)", "\(title): \(detail)")
            }
            return title
        } ?? ""
        return Self.stripInlineMarkdown(Self.firstNonEmptyLine(raw) ?? "")
    }

    // Stop at the first useful line, even for multi-megabyte tool output.
    private static func firstNonEmptyLine(_ text: String) -> String? {
        var rest = text[...]
        while !rest.isEmpty {
            let line = rest.prefix { !$0.isNewline }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { return trimmed }
            rest = rest[line.endIndex...].dropFirst()
        }
        return nil
    }

    /// Removes the Markdown markers that make a one-line preview hard to read
    /// (headings, list bullets, emphasis, inline code, link targets). Export keeps the original text.
    static func stripInlineMarkdown(_ line: String) -> String {
        var text = line
        // "# Title", "> quote", "- item", "* item", "1. item"
        text = text.replacingOccurrences(of: #"^(#{1,6}\s+|>\s*|[-*+]\s+|\d+\.\s+)"#, with: "", options: .regularExpression)
        // [label](target) -> label
        text = text.replacingOccurrences(of: #"\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        for marker in ["**", "`"] {
            text = text.replacingOccurrences(of: marker, with: "")
        }
        return text.trimmingCharacters(in: .whitespaces)
    }

    /// Groups a flat entry list into question / answer blocks.
    public static func group(_ entries: [TranscriptEntry]) -> [MessageBlock] {
        var blocks: [MessageBlock] = []
        var turn = 0
        for entry in entries {
            if entry.isUserMessage {
                turn += 1
                blocks.append(MessageBlock(id: blocks.count, kind: .question, turn: turn, entries: [entry]))
            } else if blocks.last?.kind == .answer {
                blocks[blocks.count - 1].entries.append(entry)
            } else {
                blocks.append(MessageBlock(id: blocks.count, kind: .answer, turn: turn, entries: [entry]))
            }
        }
        return blocks
    }
}

/// A fully loaded conversation.
public struct Transcript: Sendable {
    public var session: SessionSummary
    public let entries: [TranscriptEntry]
    public let blocks: [MessageBlock]
    /// Non-fatal problems met while parsing (unknown record types, unreadable rows, ...).
    public var warnings: [String]

    public init(session: SessionSummary, entries: [TranscriptEntry], warnings: [String] = []) {
        self.session = session
        self.entries = entries
        self.blocks = MessageBlock.group(entries)
        self.warnings = warnings
    }
}

/// Checkbox logic of the message panel, kept free of UI code so it can be tested.
public enum BlockSelection {
    /// Count leading identities that stayed in place. Text and timestamps may change.
    public static func unchangedPrefix(of old: [MessageBlock], in new: [MessageBlock]) -> Int {
        var count = 0
        for (previous, current) in zip(old, new) {
            guard let id = previous.selectionID, id == current.selectionID else { break }
            count += 1
        }
        return count
    }

    /// Keep only checked question and answer IDs present in the fresh transcript.
    public static func carryOver(_ selected: Set<Int>, from old: [MessageBlock], to new: [MessageBlock]) -> Set<Int> {
        let valid = selected.filter { old.indices.contains($0) }
        return refreshedSelection(valid, from: old, to: new).selected
    }

    /// Row indices belong to one snapshot. Translate all row state together before
    /// publishing the fresh transcript, without retaining any old entry contents.
    package static func refreshedSelection(
        _ selected: Set<Int>, from old: [MessageBlock], to new: [MessageBlock],
        expanded: Set<Int> = [], anchor: Int? = nil, following: Set<MessageBlock.Kind> = []
    ) -> (selected: Set<Int>, expanded: Set<Int>, anchor: Int?, following: Set<MessageBlock.Kind>) {
        let known = unchangedPrefix(of: old, in: new)
        if known == old.count {
            // Only the default or an active preset can include appended rows.
            var checks = selected
            if !following.isEmpty {
                for block in new[known...] where following.contains(block.kind) {
                    checks.insert(block.id)
                }
            }
            return (checks, expanded, anchor, following)
        }

        // A deletion, replacement or reorder can move a surviving ID anywhere
        // in the changed suffix. A missing ID loses its check permanently.
        var positions: [MessageBlock.SelectionID: Int] = [:]
        positions.reserveCapacity(new.count - known)
        for block in new[known...] {
            if let id = block.selectionID { positions[id] = block.id }
        }
        func remap(_ index: Int) -> Int? {
            guard old.indices.contains(index) else { return nil }
            if index < known { return index }
            guard let id = old[index].selectionID else { return nil }
            return positions[id]
        }
        return (Set(selected.compactMap(remap)), Set(expanded.compactMap(remap)), anchor.flatMap(remap), [])
    }

    /// Sets every block from `anchor` to `target` (inclusive, in list order) to `selected`.
    /// Falls back to the target alone when the anchor is no longer in the list.
    public static func extend(_ current: Set<Int>, blocks: [MessageBlock], anchor: Int?, target: Int, selected: Bool) -> Set<Int> {
        guard let end = blocks.firstIndex(where: { $0.id == target }) else { return current }
        let start = anchor.flatMap { id in blocks.firstIndex { $0.id == id } } ?? end
        let ids = blocks[min(start, end)...max(start, end)].map(\.id)
        return selected ? current.union(ids) : current.subtracting(ids)
    }
}
