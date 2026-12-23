import Foundation

/// One conversation as shown in the session list. Holds only lightweight metadata;
/// the full content is loaded on demand through `locator`.
public struct SessionSummary: Identifiable, Hashable, Sendable {
    public var id: String { "\(source.rawValue):\(sessionID)" }

    public let source: SourceKind
    /// Source-specific identifier (thread id, session id or conversation id).
    public let sessionID: String
    /// Name shown in the source app's own sidebar.
    public var title: String
    /// Project / working directory the conversation belongs to, if known.
    public var workspace: String?
    /// An explicit assignment takes precedence over the working directory.
    private let assignedProject: SessionProject?
    public var project: SessionProject { assignedProject ?? .fromWorkspace(workspace, source: source) }
    public var createdAt: Date?
    /// Last activity, the date the source app sorts its sidebar by.
    public var updatedAt: Date?
    /// Last user or assistant message on the current conversation branch.
    public var lastMessageAt: Date?
    /// Older records may only have activity or creation metadata.
    public var listDate: Date? { lastMessageAt ?? updatedAt ?? createdAt }
    public var isArchived: Bool
    /// Extra one-line information for the list (model name, sub-agent count, ...).
    public var detail: String?
    /// Where to read the full transcript from.
    public var locator: SessionLocator

    public init(
        source: SourceKind,
        sessionID: String,
        title: String,
        workspace: String? = nil,
        project: SessionProject? = nil,
        createdAt: Date? = nil,
        updatedAt: Date? = nil,
        lastMessageAt: Date? = nil,
        isArchived: Bool = false,
        detail: String? = nil,
        locator: SessionLocator
    ) {
        self.source = source
        self.sessionID = sessionID
        self.title = title
        self.workspace = workspace
        self.assignedProject = project
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastMessageAt = lastMessageAt
        self.isArchived = isArchived
        self.detail = detail
        self.locator = locator
    }
}

/// Source-specific pointer to a conversation's content.
public enum SessionLocator: Hashable, Sendable {
    /// Codex thread id inside the Codex history database.
    case codex(threadID: String)
    /// Claude Code transcript files (JSONL), oldest first. A desktop session that was
    /// resumed several times spans more than one file; `forkPoints` maps a CLI session id to
    /// the line uuid the next file continued from (later lines of that file were rewound away).
    case claudeCode(transcriptPaths: [String], forkPoints: [String: String] = [:])
    /// Antigravity per-conversation SQLite database.
    case antigravity(databasePath: String)
}
