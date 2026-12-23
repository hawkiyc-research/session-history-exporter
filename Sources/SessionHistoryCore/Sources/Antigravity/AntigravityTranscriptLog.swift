import Foundation

/// The plain-text log that Antigravity keeps next to a conversation:
///   <root>/brain/<id>/.system_generated/logs/transcript_full.jsonl   (or transcript.jsonl, shortened)
/// It is only read for conversations without a database, i.e. those of older versions, whose own
/// `.pb` files have no documented format.
///
/// Line layout (Antigravity 2.39 data, 2026-12): `step_index`, `type`, `source`, `status`,
/// `created_at`, `content` / `error`, and for PLANNER_RESPONSE `thinking` and `tool_calls` {name, args}.
/// Lines are only ever appended: after the user goes back to an earlier message, `step_index`
/// continues from that step, and the lines written before for it and later steps are obsolete.
enum AntigravityTranscriptLog {
    static func path(of conversation: String, in root: URL) -> String? {
        let logs = root.appendingPathComponent("brain/\(conversation)/.system_generated/logs", isDirectory: true)
        return ["transcript_full.jsonl", "transcript.jsonl"]
            .map { logs.appendingPathComponent($0).path }
            .first { FileManager.default.isReadableFile(atPath: $0) }
    }

    static func parse(_ path: String, conversationID: String, parentID: String?) throws -> AntigravityParsedConversation {
        // First find the lines that still count, then parse only those (keeps one line in memory).
        var current: [(step: Int, range: LineRange)] = []
        var position = 0
        try JSONLines.forEachLine(at: path) { data, range in
            let step = autoreleasepool { (JSONValue.object(data)?["step_index"] as? NSNumber)?.intValue }
            if let step {
                while let last = current.last, last.step >= step { current.removeLast() }
            }
            current.append((step ?? current.last?.step ?? position, range))
            position += 1
        }
        var parser = AntigravityStepParser(conversationID: conversationID, parentConversationID: parentID)
        for (position, line) in current.enumerated() {
            let data = try JSONLines.readLines(at: path, ranges: [line.range]).first ?? Data()
            autoreleasepool { parser.consume(logLine: JSONValue.object(data), position: position) }
        }
        return parser.result
    }

    /// Time of the first line and the first user prompt, read from the start of the log.
    static func firstLines(_ path: String) -> (date: Date?, prompt: String?) {
        var parser = AntigravityStepParser(conversationID: "", parentConversationID: nil)
        for (position, data) in ((try? JSONLines.head(at: path, maxBytes: 256 << 10)) ?? []).enumerated() {
            parser.consume(logLine: JSONValue.object(data), position: position)
        }
        let entries = parser.result.entries
        return (entries.first?.timestamp, entries.first(where: \.isUserMessage)?.text)
    }

    /// A rewind replaces the previous steps at and beyond its index.
    static func lastMessageDate(_ path: String) throws -> Date? {
        var before = Int.max
        return try JSONLines.lastValue(at: path) { data in
            guard let line = JSONValue.object(data) else { return nil }
            if let step = (line["step_index"] as? NSNumber)?.intValue {
                guard step < before else { return nil }
                before = step
            }
            var parser = AntigravityStepParser(conversationID: "", parentConversationID: nil)
            parser.consume(logLine: line, position: 0)
            return parser.result.entries.last { $0.category == .message }?.timestamp
        }
    }

    /// The typed text of a user line, which wraps it together with settings for the model.
    static func request(in content: String) -> String {
        guard let start = content.range(of: "<USER_REQUEST>"),
              let end = content.range(of: "</USER_REQUEST>", options: .backwards, range: start.upperBound..<content.endIndex)
        else { return content }
        return content[start.upperBound..<end.lowerBound].trimmingCharacters(in: .newlines)
    }
}
