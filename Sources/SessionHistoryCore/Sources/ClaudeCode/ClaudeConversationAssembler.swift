import Foundation

/// Positions of the conversation lines of one transcript file (content is not kept).
struct ClaudeLineIndex: Sendable {
    struct Record: Sendable {
        let uuid: String
        /// A user or assistant line (counted when reporting skipped content).
        let isMessage: Bool
        let range: LineRange
    }

    let path: String
    /// CLI session id: the file name without `.jsonl`.
    var sessionID: String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }
    /// Lines with a `uuid` (the conversation tree), in file order. Sub-agent sidechains are excluded.
    let records: [Record]

    init(path: String) throws {
        self.path = path
        var records: [Record] = []
        try JSONLines.forEachLine(at: path) { data, range in
            let record: Record? = autoreleasepool {
                guard let line = JSONValue.object(data),
                      let uuid = line["uuid"] as? String,
                      line["isSidechain"] as? Bool != true else { return nil }
                let type = line["type"] as? String
                return Record(uuid: uuid, isMessage: type == "user" || type == "assistant", range: range)
            }
            if let record { records.append(record) }
        }
        self.records = records
    }

    init(path: String, records: [Record]) {
        self.path = path
        self.records = records
    }
}

/// Rebuilds the conversation the app shows from a chain of transcript files.
///
/// Verified against real data (2026-12):
/// - Files are append-only, so file order is chronological. A desktop conversation is a chain
///   of CLI sessions; each later file repeats part of the earlier one with the same line uuids.
/// - When the desktop app continues in a new CLI session it records the message it continued
///   from (`rewindEdges[].forkPoint`). Lines of the earlier file after that point were left
///   behind (the user rewound past them) and are not part of the visible conversation.
/// - Parent links inside a file are not reliable enough to cut branches: parallel tool results
///   hang off different parents, compactions often point to lines that no longer exist, and
///   app-injected messages can attach to an old line. Lines within a file are therefore all kept.
enum ClaudeConversationAssembler {
    struct Position: Sendable, Equatable {
        /// Index into the files passed to `assemble`.
        let file: Int
        let range: LineRange
    }

    struct Assembly: Sendable {
        /// Lines of the visible conversation, oldest first.
        let order: [Position]
        /// User / assistant lines left out because they come after a fork point.
        let droppedAfterForkPoints: Int
    }

    /// - Parameter forkPoints: CLI session id → uuid of the last line that the next session in
    ///   the chain continued from.
    static func assemble(_ files: [ClaudeLineIndex], forkPoints: [String: String]) -> Assembly {
        var seen: Set<String> = []
        var order: [Position] = []
        var dropped = 0
        for (fileIndex, file) in files.enumerated() {
            var records = file.records[...]
            if let forkPoint = forkPoints[file.sessionID],
               let cut = records.firstIndex(where: { $0.uuid == forkPoint }) {
                dropped += records[(cut + 1)...].filter { $0.isMessage && !seen.contains($0.uuid) }.count
                records = records[...cut]
            }
            for record in records where seen.insert(record.uuid).inserted {
                order.append(Position(file: fileIndex, range: record.range))
            }
        }
        return Assembly(order: order, droppedAfterForkPoints: dropped)
    }
}
