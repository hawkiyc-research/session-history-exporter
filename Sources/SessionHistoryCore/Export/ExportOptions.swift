import Foundation

public enum ExportFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case markdown
    case json
    case csv
    case text

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .markdown: "Markdown"
        case .json: "JSON"
        case .csv: "CSV"
        case .text: "Text"
        }
    }

    public var fileExtension: String {
        switch self {
        case .markdown: "md"
        case .json: "json"
        case .csv: "csv"
        case .text: "txt"
        }
    }
}

/// What to put into an exported file besides the selected question / answer rows.
public struct ExportOptions: Codable, Sendable, Equatable {
    public var format: ExportFormat
    public var includeReasoning: Bool
    public var includeToolCalls: Bool
    public var includeFileChanges: Bool
    public var includeSubagents: Bool
    public var includeSystem: Bool
    /// Upper bound for each tool / command output and each non-message text, in characters.
    /// `nil` exports everything.
    public var maxOutputCharacters: Int?

    public init(
        format: ExportFormat = .markdown,
        includeReasoning: Bool = true,
        includeToolCalls: Bool = true,
        includeFileChanges: Bool = true,
        includeSubagents: Bool = true,
        includeSystem: Bool = true,
        maxOutputCharacters: Int? = nil
    ) {
        self.format = format
        self.includeReasoning = includeReasoning
        self.includeToolCalls = includeToolCalls
        self.includeFileChanges = includeFileChanges
        self.includeSubagents = includeSubagents
        self.includeSystem = includeSystem
        self.maxOutputCharacters = maxOutputCharacters
    }

    public func includes(_ category: ContentCategory) -> Bool {
        switch category {
        case .message: true
        case .reasoning: includeReasoning
        case .toolCall: includeToolCalls
        case .fileChange: includeFileChanges
        case .subagent: includeSubagents
        case .system: includeSystem
        }
    }

    /// Display names of the enabled categories, in a fixed order.
    public var includedCategoryNames: [String] {
        ContentCategory.allCases.filter(includes).map(\.displayName)
    }
}
