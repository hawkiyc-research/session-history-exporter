import Foundation

/// A source can rename a project or give two different folders the same name.
/// Selection, disclosure and file naming therefore use the identity, not the label.
public struct SessionProject: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let path: String?

    init(source: SourceKind, key: String, name: String, path: String?) {
        id = "\(source.rawValue):\(key)"
        self.name = name
        self.path = path
    }

    package static func headless(_ source: SourceKind) -> Self {
        Self(source: source, key: "headless", name: "headless", path: nil)
    }

    /// Keep the original working directory in the transcript even for scratch sessions.
    static func fromWorkspace(_ workspace: String?, source: SourceKind) -> Self {
        guard var path = workspace?.trimmingCharacters(in: .whitespacesAndNewlines),
              !path.isEmpty, path != "/", path != ".", path != "~" else { return .headless(source) }
        while path.hasSuffix("/") { path.removeLast() }
        switch source {
        case .claudeCode:
            if path.contains("/Claude/scratch-workspaces/") { return .headless(source) }
            if let worktree = path.range(of: "/.claude/worktrees/") {
                path = String(path[..<worktree.lowerBound])
            }
        case .codex:
            // Older projectless threads have a generated cwd but no membership table.
            if path.contains(/\/Documents\/Codex\/\d{4}-\d{2}-\d{2}\//) { return .headless(source) }
        case .antigravity:
            break
        }
        let name = (path as NSString).lastPathComponent
        guard !name.isEmpty else { return .headless(source) }
        return Self(source: source, key: "folder:\(path)", name: name, path: path)
    }
}
