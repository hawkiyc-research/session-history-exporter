import Foundation

/// JSON output with one schema for all sources. Dates are ISO 8601 in the local time zone.
public struct JSONExporter: DocumentExporter {
    public init() {}

    public func export(_ document: ExportDocument) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        return try encoder.encode(DocumentDTO(document))
    }

    // MARK: - Data transfer objects

    struct DocumentDTO: Encodable {
        let formatVersion = 1
        let source: String
        let sourceName: String
        let sessionID: String
        let title: String
        let workspace: String?
        let project: String?
        let warnings: [String]?
        let createdAt: String?
        let updatedAt: String?
        let exportedAt: String?
        let selectedBlockCount: Int
        let totalBlockCount: Int
        let includedCategories: [String]
        let maxOutputCharacters: Int?
        let blocks: [BlockDTO]

        enum CodingKeys: String, CodingKey {
            case formatVersion = "format_version"
            case source
            case sourceName = "source_name"
            case sessionID = "session_id"
            case title, workspace, project, warnings
            case createdAt = "created_at"
            case updatedAt = "updated_at"
            case exportedAt = "exported_at"
            case selectedBlockCount = "selected_block_count"
            case totalBlockCount = "total_block_count"
            case includedCategories = "included_categories"
            case maxOutputCharacters = "max_output_characters"
            case blocks
        }

        init(_ document: ExportDocument) {
            let session = document.session
            source = session.source.rawValue
            sourceName = session.source.displayName
            sessionID = session.sessionID
            title = session.title
            workspace = session.workspace
            project = document.batchProject
            warnings = document.warnings.isEmpty ? nil : document.warnings
            createdAt = ExportDateFormat.iso8601(session.createdAt)
            updatedAt = ExportDateFormat.iso8601(session.updatedAt)
            exportedAt = ExportDateFormat.iso8601(document.exportedAt)
            selectedBlockCount = document.selectedBlockCount
            totalBlockCount = document.totalBlockCount
            includedCategories = ContentCategory.allCases.filter(document.options.includes).map(\.rawValue)
            maxOutputCharacters = document.options.maxOutputCharacters
            blocks = document.blocks.map(BlockDTO.init)
        }
    }

    struct BlockDTO: Encodable {
        let index: Int
        let kind: String
        let turn: Int
        let timestamp: String?
        let entries: [EntryDTO]

        init(_ block: MessageBlock) {
            index = block.id
            kind = block.kind.rawValue
            turn = block.turn
            timestamp = ExportDateFormat.iso8601(block.timestamp)
            entries = block.entries.map(EntryDTO.init)
        }
    }

    struct EntryDTO: Encodable {
        let id: String
        let timestamp: String?
        let role: String
        let category: String
        let title: String?
        let text: String
        let textFormat: String
        let output: String?
        let attributes: [EntryAttribute]
        let children: [EntryDTO]

        enum CodingKeys: String, CodingKey {
            case id, timestamp, role, category, title, text
            case textFormat = "text_format"
            case output, attributes, children
        }

        init(_ entry: TranscriptEntry) {
            id = entry.id
            timestamp = ExportDateFormat.iso8601(entry.timestamp)
            role = entry.role.rawValue
            category = entry.category.rawValue
            title = entry.title
            text = entry.text
            switch entry.textStyle {
            case .markdown: textFormat = "markdown"
            case .plain: textFormat = "plain"
            case .code(let language): textFormat = language.isEmpty ? "code" : language
            }
            output = entry.output
            attributes = entry.attributes
            children = entry.children.map(EntryDTO.init)
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(id, forKey: .id)
            try container.encodeIfPresent(timestamp, forKey: .timestamp)
            try container.encode(role, forKey: .role)
            try container.encode(category, forKey: .category)
            try container.encodeIfPresent(title, forKey: .title)
            try container.encode(text, forKey: .text)
            try container.encode(textFormat, forKey: .textFormat)
            try container.encodeIfPresent(output, forKey: .output)
            if !attributes.isEmpty { try container.encode(attributes, forKey: .attributes) }
            if !children.isEmpty { try container.encode(children, forKey: .children) }
        }
    }
}
