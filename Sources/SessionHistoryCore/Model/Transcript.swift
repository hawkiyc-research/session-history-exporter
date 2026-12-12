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

    /// Single-line preview: the first message text, or else the first entry's title / text.
    public var preview: String {
        let source = entries.first(where: { $0.category == .message })
            ?? entries.first
        let raw = source.map { entry -> String in
            if entry.category == .message { return entry.preview ?? entry.text }
            // A block without a message (an error, a sub-agent): its title plus the first line of its text.
            let detail = entry.text.split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .first(where: { !$0.isEmpty })
            switch (entry.title, detail) {
            case (let title?, let detail?) where entry.category == .system: return tr("\(title)：\(detail)", "\(title): \(detail)")
            case (let title?, _): return title
            default: return entry.text
            }
        } ?? ""
        let line = raw
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first(where: { !$0.isEmpty }) ?? ""
        return Self.stripInlineMarkdown(line)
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
            } else if let last = blocks.last, last.kind == .answer {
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

/// Checkbox range selection (Shift-click), kept free of UI code so it can be tested.
public enum BlockSelection {
    /// Sets every block from `anchor` to `target` (inclusive, in list order) to `selected`.
    /// Falls back to the target alone when the anchor is no longer in the list.
    public static func extend(_ current: Set<Int>, blocks: [MessageBlock], anchor: Int?, target: Int, selected: Bool) -> Set<Int> {
        guard let end = blocks.firstIndex(where: { $0.id == target }) else { return current }
        let start = anchor.flatMap { id in blocks.firstIndex { $0.id == id } } ?? end
        let ids = blocks[min(start, end)...max(start, end)].map(\.id)
        return selected ? current.union(ids) : current.subtracting(ids)
    }
}
