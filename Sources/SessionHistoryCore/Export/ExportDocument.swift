import Foundation

/// The exact content that goes into one exported file: the selected blocks with
/// entries filtered and truncated according to the export options.
public struct ExportDocument: Sendable {
    public let session: SessionSummary
    public let blocks: [MessageBlock]
    public let options: ExportOptions
    public let exportedAt: Date
    /// Number of rows the user selected and the total number of rows in the transcript.
    public let selectedBlockCount: Int
    public let totalBlockCount: Int
    /// Batch metadata is omitted from the legacy single-conversation formats.
    let batchProject: String?
    let warnings: [String]

    public init(
        transcript: Transcript,
        selectedBlockIDs: Set<Int>,
        options: ExportOptions,
        exportedAt: Date = Date()
    ) {
        self.session = transcript.session
        self.options = options
        self.exportedAt = exportedAt
        self.totalBlockCount = transcript.blocks.count
        self.batchProject = nil
        self.warnings = []

        let selected = transcript.blocks.filter { selectedBlockIDs.contains($0.id) }
        self.selectedBlockCount = selected.count
        self.blocks = selected.compactMap { block in
            var copy = block
            copy.entries = Self.filter(block.entries, options: options)
            return copy.entries.isEmpty ? nil : copy
        }
    }

    /// Batch output always includes every entry without filtering or clipping.
    init(complete transcript: Transcript, format: ExportFormat, exportedAt: Date) {
        session = transcript.session
        blocks = transcript.blocks
        options = ExportOptions(format: format)
        self.exportedAt = exportedAt
        totalBlockCount = blocks.count
        selectedBlockCount = blocks.count
        batchProject = session.project.name
        warnings = transcript.warnings
    }

    /// Drops disabled categories (recursively for sub-agents) and applies the length cap.
    static func filter(_ entries: [TranscriptEntry], options: ExportOptions) -> [TranscriptEntry] {
        entries.compactMap { entry in
            guard options.includes(entry.category) else { return nil }
            var copy = entry
            if let limit = options.maxOutputCharacters {
                copy.output = copy.output.map { truncate($0, to: limit) }
                if copy.category != .message {
                    copy.text = truncate(copy.text, to: limit)
                }
            }
            copy.children = filter(entry.children, options: options)
            return copy
        }
    }

    static func truncate(_ text: String, to limit: Int) -> String {
        guard limit > 0, text.count > limit else { return text }
        let kept = text.prefix(limit)
        return tr("\(kept)\n…（已截斷，原長度 \(text.count) 字元）", "\(kept)\n… (truncated, originally \(text.count) characters)")
    }
}

/// Shared date formatting for exporters (local time zone).
enum ExportDateFormat {
    /// e.g. 2026-12-12 03:12:45
    static func display(_ date: Date?) -> String {
        guard let date else { return "" }
        let style = Date.VerbatimFormatStyle(
            format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
            timeZone: .current,
            calendar: Calendar(identifier: .gregorian)
        )
        return date.formatted(style)
    }

    /// e.g. 20261212031245, for file names.
    static func fileStamp(_ date: Date) -> String {
        let style = Date.VerbatimFormatStyle(
            format: "\(year: .padded(4))\(month: .twoDigits)\(day: .twoDigits)\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)",
            timeZone: .current,
            calendar: Calendar(identifier: .gregorian)
        )
        return date.formatted(style)
    }

    /// e.g. 2026-12-12T03:12:45+08:00
    static func iso8601(_ date: Date?) -> String? {
        guard let date else { return nil }
        return date.formatted(Date.ISO8601FormatStyle(timeZone: .current))
    }
}
