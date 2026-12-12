import Foundation

/// Codex threads of the ChatGPT / Codex desktop app.
///
/// Layout (verified with app version 26.1209):
///   ~/.codex/state_<n>.sqlite           table `threads`: id, name (sidebar title), cwd, timestamps,
///                                       archived flag; sub-agent threads carry their parent id in `source`.
///   ~/.codex/thread_history_<n>.sqlite  table `thread_items`: one JSON item per row, ordered by
///                                       `rollout_ordinal` within a thread.
/// The numeric suffixes are schema versions, so the highest one present is used.
public struct CodexSource: SessionSource {
    public let kind: SourceKind = .codex
    public let root: URL
    public let parallelism: ParallelismConfig

    /// Sub-agents can spawn sub-agents; deeper levels are listed but not expanded.
    static let maxSubagentDepth = 4
    static var missingSubagentNote: String {
        tr("本機沒有保存這個子代理的對話內容（Codex 未保留或已清除）。",
           "This sub-agent's conversation is not stored on this Mac (Codex did not keep it or has cleared it).")
    }

    public init(root: URL = CodexSource.defaultRoot(), parallelism: ParallelismConfig = .current()) {
        self.root = root
        self.parallelism = parallelism
    }

    /// `$CODEX_HOME` if set, otherwise `~/.codex`.
    public static func defaultRoot() -> URL {
        if let custom = ProcessInfo.processInfo.environment["CODEX_HOME"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex", isDirectory: true)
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
                   \(column("recency_at_ms", or: "updated_at * 1000")) AS recency
            FROM threads
            WHERE source NOT LIKE '{"subagent"%'
              \(columns.contains("preview") ? "AND preview <> ''" : "")
              \(columns.contains("attached_thread_parent_id") ? "AND attached_thread_parent_id IS NULL" : "")
            ORDER BY recency DESC
            """
        var sessions: [SessionSummary] = []
        try db.query(sql) { row in
            guard let id = row.string(0) else { return }
            let name = row.string(1)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let title = name.isEmpty ? Self.firstLine(row.string(2) ?? "", limit: 80) : name
            var details: [String] = []
            if let model = row.string(7), !model.isEmpty { details.append(model) }
            if let count = subagentCounts[id], count > 0 { details.append(tr("子代理 \(count) 個", "Sub-agents: \(count)")) }
            sessions.append(SessionSummary(
                source: .codex,
                sessionID: id,
                title: title.isEmpty ? tr("（無標題）", "(Untitled)") : title,
                workspace: row.string(3),
                createdAt: row.int64(4).map(Date.init(milliseconds:)),
                // Codex sorts and dates its sidebar by recency (last interaction), not by updated_at,
                // which also moves when Codex rewrites metadata in the background.
                updatedAt: (row.int64(8) ?? row.int64(5)).map(Date.init(milliseconds:)),
                isArchived: (row.int64(6) ?? 0) != 0,
                detail: details.isEmpty ? nil : details.joined(separator: " · "),
                locator: .codex(threadID: id)
            ))
        }
        return sessions
    }

    // MARK: - Loading

    public func loadTranscript(for session: SessionSummary) async throws -> Transcript {
        guard case .codex(let threadID) = session.locator else { throw SourceError.wrongLocator }

        let history = try DatabaseSnapshot(of: try database(prefix: "thread_history_"))
        let historyColumns = try history.open().columnNames(of: "thread_items")
        let required: Set<String> = ["thread_id", "item_id", "item_type", "item_json", "rollout_ordinal", "created_at_ms"]
        guard required.isSubset(of: historyColumns) else {
            let missing = required.subtracting(historyColumns).sorted().joined(separator: ", ")
            throw SourceError.unsupportedSchema(detail: tr("thread_items 資料表缺少欄位：\(missing)", "the thread_items table is missing columns: \(missing)"))
        }

        let context = LoadContext(
            historyPath: history.path,
            agents: try loadAgentDirectory(),
            workerCount: parallelism.workerCount
        )
        let parsed = try await Self.loadThread(threadID, depth: 0, context: context)
        // Keep the snapshot files until every reader has finished.
        withExtendedLifetime(history) {}

        var warnings = parsed.warnings
        if parsed.entries.isEmpty {
            warnings.insert(tr("這段對話在本機沒有任何內容紀錄（可能已封存，或內容已被 Codex 清除）。", "This conversation has no content stored on this Mac (it may be archived, or Codex has cleared its content)."), at: 0)
        }
        return Transcript(session: session, entries: parsed.entries, warnings: warnings)
    }

    struct LoadContext: Sendable {
        let historyPath: String
        let agents: [String: CodexAgentInfo]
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
                // Codex does not keep every sub-agent thread; say so instead of exporting an empty section.
                parsed.entries[slot.entryIndex].text = Self.missingSubagentNote
                missing += 1
            } else {
                parsed.entries[slot.entryIndex].attachSubagentConversation(child.entries)
            }
            parsed.warnings.append(contentsOf: child.warnings)
        }
        if missing > 0 {
            parsed.warnings.append(tr("有 \(missing) 個子代理在本機沒有保存對話內容，匯出時只會列出名稱與路徑。", "\(missing) sub-agent(s) have no conversation stored on this Mac; the export lists only their names and paths."))
        }
        return parsed
    }

    static func readThread(_ threadID: String, context: LoadContext) throws -> CodexParsedThread {
        // Each reader opens its own connection; SQLite connections are not shared across tasks.
        let db = try SQLiteDatabase(path: context.historyPath, readOnly: false)
        var parser = CodexItemParser(agents: context.agents)
        try db.query(
            "SELECT item_id, created_at_ms, item_type, item_json FROM thread_items WHERE thread_id = ? ORDER BY rollout_ordinal",
            [.text(threadID)]
        ) { row in
            parser.consume(
                itemID: row.string(0) ?? UUID().uuidString,
                createdAtMs: row.int64(1),
                type: row.string(2) ?? "",
                json: row.string(3) ?? ""
            )
        }
        return parser.result
    }

    /// Nicknames / paths of sub-agent threads, used to label sub-agent sections.
    private func loadAgentDirectory() throws -> [String: CodexAgentInfo] {
        let db = try DatabaseSnapshot(of: try database(prefix: "state_")).open()
        let columns = try db.columnNames(of: "threads")
        func optional(_ name: String) -> String { columns.contains(name) ? name : "NULL" }
        var agents: [String: CodexAgentInfo] = [:]
        try db.query("""
            SELECT id, \(optional("agent_nickname")), \(optional("agent_role")), \(optional("agent_path"))
            FROM threads WHERE source LIKE '{"subagent"%'
            """) { row in
            guard let id = row.string(0) else { return }
            agents[id] = CodexAgentInfo(nickname: row.string(1), role: row.string(2), path: row.string(3))
        }
        return agents
    }

    // MARK: - Helpers

    private func database(prefix: String) throws -> URL {
        guard let url = Self.latestDatabase(in: root, prefix: prefix) else {
            throw SourceError.notFound(path: root.appendingPathComponent("\(prefix)*.sqlite").path)
        }
        return url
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
