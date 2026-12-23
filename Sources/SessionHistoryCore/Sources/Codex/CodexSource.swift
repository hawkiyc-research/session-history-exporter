import Foundation

/// Codex threads of the ChatGPT / Codex desktop app.
///
/// Layout (verified with app version 26.1209):
///   ~/.codex/state_<n>.sqlite           table `threads`: id, name (sidebar title), cwd, timestamps,
///                                       archived flag; sub-agent threads carry their parent id in `source`.
///   ~/.codex/thread_history_<n>.sqlite  table `thread_items`: one JSON item per row, ordered by
///                                       `rollout_ordinal` within a history (see `CodexRolloutNames`).
///   ~/.codex/session_index.jsonl        conversation names of app versions without `threads.name`
/// The numeric suffixes are schema versions, so the highest one present is used.
///
/// Older Codex versions kept conversations only in files under ~/.codex/sessions. Current versions
/// convert those into the databases, without the commands that were run. Those files are not read.
public struct CodexSource: SessionSource {
    public let kind: SourceKind = .codex
    public let root: URL
    /// Folder of the databases; the same as `root` unless Codex was told otherwise.
    public let databaseRoot: URL
    public let parallelism: ParallelismConfig

    /// Sub-agents can spawn sub-agents; deeper levels are listed but not expanded.
    static let maxSubagentDepth = 4
    static var missingSubagentNote: String {
        tr("Codex 的資料庫裡沒有這個子代理的對話內容。",
           "The Codex database does not contain this sub-agent's conversation.")
    }
    /// Codex numbers the records of a conversation from its start. A first turn beyond this number
    /// means that the conversation continues another one. (Ordinary ones start below 10.)
    static let maxFirstTurnOrdinal: Int64 = 16

    public init(root: URL = CodexSource.defaultRoot(), databaseRoot: URL? = nil, parallelism: ParallelismConfig = .current()) {
        self.root = root
        self.databaseRoot = databaseRoot ?? Self.customDatabaseRoot() ?? root
        self.parallelism = parallelism
    }

    /// `$CODEX_HOME` if set, otherwise `~/.codex`.
    public static func defaultRoot() -> URL {
        if let custom = ProcessInfo.processInfo.environment["CODEX_HOME"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex", isDirectory: true)
    }

    /// `$CODEX_SQLITE_HOME`, with which Codex keeps its databases in another folder.
    static func customDatabaseRoot() -> URL? {
        guard let custom = ProcessInfo.processInfo.environment["CODEX_SQLITE_HOME"], !custom.isEmpty else { return nil }
        return URL(fileURLWithPath: custom, isDirectory: true)
    }

    public var rootDescription: String { root.path }

    // MARK: - Listing

    public func listSessions() async throws -> [SessionSummary] {
        let db = try DatabaseSnapshot(of: try database(prefix: "state_")).open()
        let columns = try db.columnNames(of: "threads")
        let required: Set<String> = ["id", "title", "cwd", "created_at", "updated_at", "archived", "source"]
        guard required.isSubset(of: columns) else {
            let missing = required.subtracting(columns).sorted().joined(separator: ", ")
            throw SourceError.unsupportedSchema(detail: tr("threads 資料表缺少欄位：\(missing)", "the threads table is missing columns: \(missing)"))
        }
        func column(_ name: String, or fallback: String) -> String {
            columns.contains(name) ? "COALESCE(\(name), \(fallback))" : fallback
        }

        var subagentCounts: [String: Int] = [:]
        try db.query("""
            SELECT json_extract(source, '$.subagent.thread_spawn.parent_thread_id') AS parent, COUNT(*)
            FROM threads WHERE source LIKE '{"subagent"%' GROUP BY parent
            """) { row in
            if let parent = row.string(0) { subagentCounts[parent] = Int(row.int64(1) ?? 0) }
        }

        let sql = """
            SELECT id, \(columns.contains("name") ? "name" : "NULL"), title, cwd,
                   \(column("created_at_ms", or: "created_at * 1000")),
                   \(column("updated_at_ms", or: "updated_at * 1000")),
                   archived, \(columns.contains("model") ? "model" : "NULL"),
                   \(column("recency_at_ms", or: "updated_at * 1000")) AS recency,
                   \(columns.contains("project_id") ? "project_id" : "NULL"),
                   \(columns.contains("rollout_path") ? "rollout_path" : "NULL")
            FROM threads
            WHERE source NOT LIKE '{"subagent"%'
              \(columns.contains("preview") ? "AND preview <> ''" : "")
              \(columns.contains("attached_thread_parent_id") ? "AND attached_thread_parent_id IS NULL" : "")
            ORDER BY recency DESC
            """
        let indexedNames = Self.indexedNames(in: root)
        let projects = try CodexProjects(state: db, root: root)
        var sessions: [SessionSummary] = []
        var rollouts: [String] = []
        try db.query(sql) { row in
            guard let id = row.string(0) else { return }
            let current = row.string(10).flatMap { CodexRolloutNames.parse(($0 as NSString).lastPathComponent) }
            rollouts.append(current.flatMap { $0.thread == id ? $0.rollout : nil } ?? id)
            var name = row.string(1)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if name.isEmpty { name = indexedNames[id] ?? "" }
            let title = name.isEmpty ? Self.firstLine(row.string(2) ?? "", limit: 80) : name
            var details: [String] = []
            if let model = row.string(7), !model.isEmpty { details.append(model) }
            if let count = subagentCounts[id], count > 0 { details.append(tr("子代理 \(count) 個", "Sub-agents: \(count)")) }
            sessions.append(SessionSummary(
                source: .codex,
                sessionID: id,
                title: title.isEmpty ? tr("（無標題）", "(Untitled)") : title,
                workspace: row.string(3),
                project: projects.project(thread: id, id: row.string(9), workspace: row.string(3)),
                createdAt: row.int64(4).map(Date.init(milliseconds:)),
                // Codex sorts and dates its sidebar by recency (last interaction), not by updated_at,
                // which also moves when Codex rewrites metadata in the background.
                updatedAt: (row.int64(8) ?? row.int64(5)).map(Date.init(milliseconds:)),
                isArchived: (row.int64(6) ?? 0) != 0,
                detail: details.isEmpty ? nil : details.joined(separator: " · "),
                locator: .codex(threadID: id)
            ))
        }
        // Older installations may have only the thread index. In that case
        // keep the original activity dates and the list available for browsing.
        if !rollouts.isEmpty, let file = Self.latestDatabase(in: databaseRoot, prefix: "thread_history_"),
           let history = try? DatabaseSnapshot(of: file),
           let fields = try? history.open().columnNames(of: "thread_items"),
           fields.isSuperset(of: ["thread_id", "item_type", "rollout_ordinal", "created_at_ms"]) {
            let dates = try await lastMessageDates(rollouts, in: history)
            for index in sessions.indices { sessions[index].lastMessageAt = dates[index] }
        }
        return sessions
    }

    /// Seek backward on the current rollout. This skips abandoned turns and
    /// avoids fetching message bodies or scanning every tool result in history.
    private func lastMessageDates(_ rollouts: [String], in history: DatabaseSnapshot) async throws -> [Date?] {
        let width = parallelism.batchWidth()
        let chunk = (rollouts.count + width - 1) / width
        let slices = stride(from: 0, to: rollouts.count, by: chunk).map {
            rollouts[$0..<min($0 + chunk, rollouts.count)]
        }
        let dates = try await concurrentMap(slices, limit: width) { slice in
            let db = try history.open()
            return try slice.map { id -> Date? in
                try Task.checkCancellation()
                var date: Date?
                try db.query("""
                    SELECT created_at_ms FROM thread_items
                    WHERE thread_id = ? AND item_type IN ('userMessage', 'agentMessage', 'plan')
                      AND created_at_ms > 0
                    ORDER BY rollout_ordinal DESC LIMIT 1
                    """, [.text(id)]) { date = $0.int64(0).map(Date.init(milliseconds:)) }
                return date
            }
        }
        return dates.flatMap { $0 }
    }

    /// Thread id → name from `session_index.jsonl`. Codex appends a line per rename; the last one counts.
    static func indexedNames(in root: URL) -> [String: String] {
        let path = root.appendingPathComponent("session_index.jsonl").path
        guard FileManager.default.fileExists(atPath: path) else { return [:] }
        var names: [String: String] = [:]
        try? JSONLines.forEachLine(at: path) { data, _ in
            guard let line = JSONValue.object(data), let id = line["id"] as? String,
                  let name = line["thread_name"] as? String else { return }
            names[id] = name.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return names
    }

    // MARK: - Loading

    public func loadTranscript(for session: SessionSummary) async throws -> Transcript {
        try await makeBatchReader()(session)
    }

    public func makeBatchReader() throws -> TranscriptReader {
        let history = try DatabaseSnapshot(of: try database(prefix: "thread_history_"))
        let historyDB = try history.open()
        let historyColumns = try historyDB.columnNames(of: "thread_items")
        let required: Set<String> = ["thread_id", "item_id", "item_type", "item_json", "rollout_ordinal", "created_at_ms"]
        guard required.isSubset(of: historyColumns) else {
            let missing = required.subtracting(historyColumns).sorted().joined(separator: ", ")
            throw SourceError.unsupportedSchema(detail: tr("thread_items 資料表缺少欄位：\(missing)", "the thread_items table is missing columns: \(missing)"))
        }

        let turnColumns = try historyDB.tableNames().contains("thread_turns") ? historyDB.columnNames(of: "thread_turns") : []
        let directory = try loadThreadDirectory()
        let context = LoadContext(
            history: history,
            agents: directory.agents,
            rollouts: CodexRolloutNames(root: root, currentPaths: directory.rolloutPaths),
            hasTurns: historyColumns.contains("turn_id")
                && Set(["thread_id", "turn_id", "rollout_ordinal", "rollout_end_ordinal"]).isSubset(of: turnColumns),
            workerCount: parallelism.workerCount
        )
        return { session in try await Self.read(session, context: context) }
    }

    private static func read(_ session: SessionSummary, context: LoadContext) async throws -> Transcript {
        guard case .codex(let threadID) = session.locator else { throw SourceError.wrongLocator }
        let parsed = try await loadThread(threadID, depth: 0, context: context)
        var warnings = parsed.warnings
        if parsed.entries.isEmpty {
            warnings.insert(tr("Codex 的資料庫裡沒有這段對話的內容。", "The Codex database does not contain this conversation's content."), at: 0)
        }
        if parsed.continuesAnotherThread {
            warnings.insert(tr("這段對話是從另一段對話分支出來的，這裡只有分支之後的內容；分支之前的內容請從原本的對話匯出。", "This conversation was forked from another one and contains only what came after the fork; export the original conversation for the earlier part."), at: 0)
        }
        return Transcript(session: session, entries: parsed.entries, warnings: warnings)
    }

    struct LoadContext: Sendable {
        let history: DatabaseSnapshot
        let agents: [String: CodexAgentInfo]
        let rollouts: CodexRolloutNames
        /// Whether `thread_turns` can tell where each turn starts and ends.
        let hasTurns: Bool
        let workerCount: Int
    }

    /// Reads one thread, then its sub-agent threads (in parallel at the top level).
    static func loadThread(_ threadID: String, depth: Int, context: LoadContext) async throws -> CodexParsedThread {
        var parsed = try readThread(threadID, context: context)
        guard depth < maxSubagentDepth, !parsed.subagentSlots.isEmpty else { return parsed }

        let slots = parsed.subagentSlots
        // Only the top level fans out; nested levels run sequentially to keep the task count bounded.
        let limit = depth == 0 ? context.workerCount : 1
        let children = try await concurrentMap(slots, limit: limit) { slot in
            try await loadThread(slot.threadID, depth: depth + 1, context: context)
        }
        var missing = 0
        for (slot, child) in zip(slots, children) {
            if child.entries.isEmpty {
                // Not every sub-agent thread is in the database; say so instead of exporting an empty section.
                parsed.entries[slot.entryIndex].text = Self.missingSubagentNote
                missing += 1
            } else {
                parsed.entries[slot.entryIndex].attachSubagentConversation(child.entries)
            }
            parsed.warnings.append(contentsOf: child.warnings)
        }
        if missing > 0 {
            parsed.warnings.append(tr("有 \(missing) 個子代理的對話內容不在 Codex 的資料庫裡，匯出時只會列出名稱與路徑。", "The conversations of \(missing) sub-agent(s) are not in the Codex database; the export lists only their names and paths."))
        }
        return parsed
    }

    static func readThread(_ threadID: String, context: LoadContext) throws -> CodexParsedThread {
        // Each reader opens its own connection; SQLite connections are not shared across tasks.
        let db = try context.history.open()
        var parser = CodexItemParser(agents: context.agents)
        let segments = try segments(of: threadID, in: db, context: context)
        for segment in segments.reversed() {
            try db.query(segment.sql, segment.parameters) { row in
                try Task.checkCancellation()
                // Ids such as "item-1" start again in every rollout.
                let itemID = row.string(0) ?? UUID().uuidString
                parser.consume(
                    itemID: segment.rollout == threadID ? itemID : "\(segment.rollout):\(itemID)",
                    createdAtMs: row.int64(1),
                    type: row.string(2) ?? "",
                    json: row.string(3) ?? ""
                )
            }
        }
        var result = parser.result
        result.continuesAnotherThread = (segments.last?.start ?? 0) > maxFirstTurnOrdinal
        return result
    }

    /// The query for the visible part of one rollout, and the number of the first record from it on.
    struct Segment {
        let rollout: String
        let sql: String
        let parameters: [SQLiteValue]
        let start: Int64?
    }

    /// The rollouts of a thread, newest first. Each one continues an earlier one from some record
    /// on, and what the earlier one holds from there was abandoned by the user.
    ///
    /// The database does not store where that point is. It lies a few records before the first
    /// turn of the later rollout, and it is where the first abandoned turn starts. So of the
    /// earlier rollout, turns that end before the later one starts are kept, as are turns that
    /// started well before it (the turn still running when it was interrupted).
    /// Checked against the rollout files of 11 such threads (2026-12): every item matched.
    static func segments(of threadID: String, in db: SQLiteDatabase, context: LoadContext) throws -> [Segment] {
        let base = "SELECT i.item_id, i.created_at_ms, i.item_type, i.item_json FROM thread_items i"
        var segments: [Segment] = []
        var limit: Int64?
        for rollout in context.rollouts.rollouts(of: threadID).reversed() {
            let start = try firstOrdinal(of: rollout, in: db, context: context)
            let oldest = [limit, start].compactMap { $0 }.min()
            if let limit {
                let turns = context.hasTurns
                segments.append(Segment(
                    rollout: rollout,
                    sql: """
                        \(base)
                        \(turns ? "LEFT JOIN thread_turns t ON t.thread_id = i.thread_id AND t.turn_id = i.turn_id" : "")
                        WHERE i.thread_id = ?1 AND i.rollout_ordinal < ?2
                        \(turns ? "AND (t.rollout_ordinal IS NULL OR t.rollout_end_ordinal < ?2 OR t.rollout_ordinal < ?2 - \(maxFirstTurnOrdinal))" : "")
                        ORDER BY i.rollout_ordinal
                        """,
                    parameters: [.text(rollout), .integer(limit)],
                    start: oldest
                ))
            } else {
                segments.append(Segment(
                    rollout: rollout,
                    sql: "\(base) WHERE i.thread_id = ?1 ORDER BY i.rollout_ordinal",
                    parameters: [.text(rollout)],
                    start: oldest
                ))
            }
            limit = oldest
        }
        return segments
    }

    /// Number of the record with which the first turn of a rollout starts; nil if it has none.
    static func firstOrdinal(of rollout: String, in db: SQLiteDatabase, context: LoadContext) throws -> Int64? {
        var ordinal: Int64?
        for table in context.hasTurns ? ["thread_turns", "thread_items"] : ["thread_items"] where ordinal == nil {
            try db.query("SELECT MIN(rollout_ordinal) FROM \(table) WHERE thread_id = ?", [.text(rollout)]) { row in
                ordinal = row.int64(0)
            }
        }
        return ordinal
    }

    /// Nicknames / paths of sub-agent threads (to label sub-agent sections), and the history in
    /// use of every thread.
    private func loadThreadDirectory() throws -> (agents: [String: CodexAgentInfo], rolloutPaths: [String: String]) {
        let db = try DatabaseSnapshot(of: try database(prefix: "state_")).open()
        let columns = try db.columnNames(of: "threads")
        func optional(_ name: String) -> String { columns.contains(name) ? name : "NULL" }
        var agents: [String: CodexAgentInfo] = [:]
        var rolloutPaths: [String: String] = [:]
        try db.query("""
            SELECT id, \(optional("agent_nickname")), \(optional("agent_role")), \(optional("agent_path")),
                   source LIKE '{"subagent"%', \(optional("rollout_path"))
            FROM threads
            """) { row in
            guard let id = row.string(0) else { return }
            if row.int64(4) == 1 {
                agents[id] = CodexAgentInfo(nickname: row.string(1), role: row.string(2), path: row.string(3))
            }
            rolloutPaths[id] = row.string(5)
        }
        return (agents, rolloutPaths)
    }

    // MARK: - Helpers

    private func database(prefix: String) throws -> URL {
        if let url = Self.latestDatabase(in: databaseRoot, prefix: prefix) { return url }
        let path = databaseRoot.appendingPathComponent("\(prefix)*.sqlite").path
        // Conversations without databases: written by a Codex version that did not have them yet.
        let hasSessions = FileManager.default.fileExists(atPath: root.appendingPathComponent("sessions").path)
        throw hasSessions ? SourceError.needsAppUpdate(app: "ChatGPT / Codex", path: path) : SourceError.notFound(path: path)
    }

    /// Returns "<prefix><n>.sqlite" with the highest n.
    static func latestDatabase(in root: URL, prefix: String) -> URL? {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        let versions = names.compactMap { name -> (Int, String)? in
            guard name.hasPrefix(prefix), name.hasSuffix(".sqlite") else { return nil }
            let middle = name.dropFirst(prefix.count).dropLast(".sqlite".count)
            return Int(middle).map { ($0, name) }
        }
        return versions.max { $0.0 < $1.0 }.map { root.appendingPathComponent($0.1) }
    }

    static func firstLine(_ text: String, limit: Int) -> String {
        let line = text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first(where: { !$0.isEmpty }) ?? ""
        return line.count > limit ? String(line.prefix(limit)) + "…" : line
    }
}

struct CodexAgentInfo: Sendable {
    let nickname: String?
    let role: String?
    let path: String?

    var displayName: String? {
        if let nickname, !nickname.isEmpty { return nickname }
        return path.map { ($0 as NSString).lastPathComponent }
    }
}
