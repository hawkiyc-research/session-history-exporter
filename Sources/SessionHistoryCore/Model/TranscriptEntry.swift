import Foundation

/// Who produced an entry.
public enum EntryRole: String, Codable, Sendable, CaseIterable {
    case user
    case assistant
    case tool
    case system

    public var displayName: String {
        switch self {
        case .user: tr("使用者", "User")
        case .assistant: tr("助理", "Assistant")
        case .tool: tr("工具", "Tool")
        case .system: tr("系統", "System")
        }
    }
}

/// Content category. `message` is always exported; every other category can be
/// switched on or off in the export options.
public enum ContentCategory: String, Codable, Sendable, CaseIterable {
    /// User prompts and assistant text replies.
    case message
    /// Thinking / reasoning text or summaries.
    case reasoning
    /// Tool invocations, command executions, web searches and their outputs.
    case toolCall
    /// File edits and diffs.
    case fileChange
    /// A sub-agent conversation (its entries are stored in `children`).
    case subagent
    /// System notices, errors, context compaction summaries.
    case system

    /// Categories that the user can toggle.
    public static let optionalCategories: [ContentCategory] = [.reasoning, .toolCall, .fileChange, .subagent, .system]

    public var displayName: String {
        switch self {
        case .message: tr("訊息", "Messages")
        case .reasoning: tr("推理", "Reasoning")
        case .toolCall: tr("工具呼叫與指令輸出", "Tool calls and command output")
        case .fileChange: tr("檔案修改內容", "File changes")
        case .subagent: tr("子代理對話", "Sub-agent conversations")
        case .system: tr("系統訊息與錯誤", "System messages and errors")
        }
    }
}

/// How `TranscriptEntry.text` should be rendered in Markdown.
public enum TextStyle: Codable, Sendable, Equatable {
    /// Already Markdown (user prompts, assistant replies): emitted as-is.
    case markdown
    /// Plain prose that must not be interpreted as Markdown structure.
    case plain
    /// Source code or structured data, emitted in a fenced block with this language tag.
    case code(language: String)
}

/// Ordered key/value metadata such as exit code, duration or status.
public struct EntryAttribute: Codable, Sendable, Equatable {
    public var key: String
    public var value: String

    public init(_ key: String, _ value: String) {
        self.key = key
        self.value = value
    }
}

/// One item of a conversation in a source-independent shape.
public struct TranscriptEntry: Identifiable, Sendable, Equatable {
    public var id: String
    /// The original message ID when a reader splits a message into several
    /// independently exported entries. Selection follows the message.
    var sourceMessageID: String?
    public var timestamp: Date?
    public var role: EntryRole
    public var category: ContentCategory
    /// Short label: tool name, command, file path, sub-agent name.
    public var title: String?
    /// Main content (message text, tool input, diff, ...).
    public var text: String
    public var textStyle: TextStyle
    /// Tool / command output, if any.
    public var output: String?
    public var attributes: [EntryAttribute]
    /// Entries of a sub-agent conversation (only for `.subagent`).
    public var children: [TranscriptEntry]
    /// Short text for the selection list when `text` starts with tool-injected context
    /// (e.g. IDE state before the actual request). Not exported.
    public var preview: String?

    public init(
        id: String,
        timestamp: Date? = nil,
        role: EntryRole,
        category: ContentCategory,
        title: String? = nil,
        text: String,
        textStyle: TextStyle = .markdown,
        output: String? = nil,
        attributes: [EntryAttribute] = [],
        children: [TranscriptEntry] = [],
        preview: String? = nil
    ) {
        self.preview = preview
        self.id = id
        self.timestamp = timestamp
        self.role = role
        self.category = category
        self.title = title
        self.text = text
        self.textStyle = textStyle
        self.output = output
        self.attributes = attributes
        self.children = children
    }

    /// Attaches a sub-agent's conversation. When it opens with the same task text that this
    /// entry already shows, this entry's copy is dropped so the task appears once.
    mutating func attachSubagentConversation(_ conversation: [TranscriptEntry]) {
        children.append(contentsOf: conversation)
        if let first = children.first, first.isUserMessage,
           first.text.trimmingCharacters(in: .whitespacesAndNewlines) == text.trimmingCharacters(in: .whitespacesAndNewlines) {
            text = ""
        }
    }

    /// True for the entries that start a new "question" row.
    public var isUserMessage: Bool { role == .user && category == .message }

    /// Label used in exports and the detail view, e.g. "工具呼叫：執行指令".
    public var headingLabel: String {
        let kind: String
        switch category {
        case .message: kind = role.displayName
        case .reasoning: kind = tr("推理", "Reasoning")
        case .toolCall: kind = tr("工具呼叫", "Tool call")
        case .fileChange: kind = tr("檔案修改", "File change")
        case .subagent: kind = tr("子代理", "Sub-agent")
        case .system: kind = tr("系統訊息", "System message")
        }
        guard let title, !title.isEmpty else { return kind }
        return tr("\(kind)：\(title)", "\(kind): \(title)")
    }
}
