import Foundation

/// The local tools whose conversation history can be exported.
public enum SourceKind: String, CaseIterable, Codable, Sendable, Identifiable {
    /// Codex threads inside the merged ChatGPT / Codex desktop app (~/.codex).
    case codex
    /// Claude Code sessions, both CLI and the Claude desktop app's Code tab (~/.claude).
    case claudeCode
    /// Google Antigravity agent conversations (~/.gemini/antigravity).
    case antigravity

    public var id: String { rawValue }

    /// Stable across interface languages and independent of the reader's name.
    public var appName: String {
        switch self {
        case .codex: "ChatGPT"
        case .claudeCode: "Claude"
        case .antigravity: "Antigravity"
        }
    }

    /// Name shown in the sidebar.
    public var displayName: String {
        switch self {
        case .codex: tr("ChatGPT（Codex）", "ChatGPT (Codex)")
        case .claudeCode: tr("Claude（Claude Code）", "Claude (Claude Code)")
        case .antigravity: "Antigravity"
        }
    }

    /// SF Symbol used for the sidebar row.
    public var systemImage: String {
        switch self {
        case .codex: "bubble.left.and.text.bubble.right"
        case .claudeCode: "sparkles"
        case .antigravity: "arrow.up.circle"
        }
    }
}
