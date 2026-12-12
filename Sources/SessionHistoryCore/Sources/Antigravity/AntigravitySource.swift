import Foundation

/// Google Antigravity agent conversations.
///
/// Layout (verified with Antigravity 2.39, 2026-12):
///   ~/.gemini/antigravity/conversation_summaries.db   one row per conversation: title, workspace,
///       last modified time, and `parent_conversation_id` for sub-agent conversations
///   ~/.gemini/antigravity/conversations/<id>.db       the conversation's steps (protobuf rows)
/// The Antigravity CLI uses the same layout under ~/.gemini/antigravity-cli.
/// Login tokens in ~/.gemini are never read.
public struct AntigravitySource: SessionSource {
    public let kind: SourceKind = .antigravity
    /// Data folders, each with its own summaries database and conversations folder.
    public let roots: [URL]
    public let parallelism: ParallelismConfig

    static let maxSubagentDepth = 4
    /// Steps decoded together; bounds memory for long conversations.
    static let decodeBatchSize = 512

    public init(roots: [URL] = AntigravitySource.defaultRoots(), parallelism: ParallelismConfig = .current()) {
        self.roots = roots
        self.parallelism = parallelism
    }

    /// `$ANTIGRAVITY_HOME` if set, otherwise ~/.gemini/antigravity and ~/.gemini/antigravity-cli.
    public static func defaultRoots() -> [URL] {
        if let custom = ProcessInfo.processInfo.environment["ANTIGRAVITY_HOME"], !custom.isEmpty {
            return [URL(fileURLWithPath: custom, isDirectory: true)]
        }
        let gemini = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini", isDirectory: true)
        return [gemini.appendingPathComponent("antigravity", isDirectory: true),
                gemini.appendingPathComponent("antigravity-cli", isDirectory: true)]
    }

    public var rootDescription: String { roots.first?.path ?? "" }

    // MARK: - Summaries

    struct SummaryRow: Sendable {
        let id: String
        let title: String
        let preview: String
        let lastModified: Date?
        let workspace: String?
        let parentID: String
        let agentName: String
    }

    static let summaryColumns: Set<String> = ["conversation_id", "title", "preview", "last_modified_time",
                                              "workspace_uris", "parent_conversation_id"]

    static func summaries(in root: URL) throws -> [SummaryRow] {
        let snapshot = try DatabaseSnapshot(of: root.appendingPathComponent("conversation_summaries.db"))
        let db = try snapshot.open()
        let columns = try db.columnNames(of: "conversation_summaries")
        guard summaryColumns.isSubset(of: columns) else {
            let missing = summaryColumns.subtracting(columns).sorted().joined(separator: ", ")
            throw SourceError.unsupportedSchema(detail: tr("conversation_summaries 資料表缺少欄位：\(missing)", "the conversation_summaries table is missing columns: \(missing)"))
        }
        let agentColumn = columns.contains("agent_name") ? "agent_name" : "''"
        var rows: [SummaryRow] = []
        try db.query("""
            SELECT conversation_id, title, preview, last_modified_time, workspace_uris, parent_conversation_id, \(agentColumn)
            FROM conversation_summaries
            """) { row in
            guard let id = row.string(0) else { return }
            rows.append(SummaryRow(
                id: id,
                title: row.string(1) ?? "",
                preview: row.string(2) ?? "",
                lastModified: row.string(3).flatMap(parseTime),
                workspace: row.string(4).flatMap(firstWorkspace),
                parentID: row.string(5) ?? "",
                agentName: row.string(6) ?? ""
            ))
        }
        return rows
    }

    static func conversationPath(_ id: String, in root: URL) -> String {
        root.appendingPathComponent("conversations/\(id).db").path
    }

    // MARK: - Listing

    public func listSessions() async throws -> [SessionSummary] {
        let fm = FileManager.default
        let available = roots.filter { fm.fileExists(atPath: $0.appendingPathComponent("conversation_summaries.db").path) }
        guard !available.isEmpty else {
            throw SourceError.notFound(path: rootDescription + "/conversation_summaries.db")
        }

        var candidates: [(root: URL, row: SummaryRow, children: Int)] = []
        for root in available {
            let rows = try Self.summaries(in: root)
            let childCounts = Dictionary(grouping: rows.filter { !$0.parentID.isEmpty }, by: \.parentID).mapValues(\.count)
            for row in rows where row.parentID.isEmpty
            && fm.fileExists(atPath: Self.conversationPath(row.id, in: root)) {
                candidates.append((root, row, childCounts[row.id] ?? 0))
            }
        }

        // The first step gives the start time (and a title when the summary has none).
        // Opening each database is I/O-bound: run in parallel.
        let firsts = try await concurrentMap(candidates.map { Self.conversationPath($0.row.id, in: $0.root) },
                                             limit: parallelism.workerCount) { path in
            Self.firstStepInfo(path: path)
        }

        var sessions: [SessionSummary] = []
        for (candidate, first) in zip(candidates, firsts) {
            let row = candidate.row
            let title = [row.title, row.preview, first.prompt.flatMap { TextHelpers.firstLine($0) } ?? ""]
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? tr("（無標題）", "(Untitled)")
            var details = [candidate.root.lastPathComponent == "antigravity-cli" ? "Antigravity CLI" : "Antigravity"]
            if candidate.children > 0 { details.append(tr("子代理 \(candidate.children) 個", "Sub-agents: \(candidate.children)")) }
            sessions.append(SessionSummary(
                source: .antigravity,
                sessionID: row.id,
                title: title,
                workspace: row.workspace,
                createdAt: first.date,
                updatedAt: row.lastModified ?? first.date,
                detail: details.joined(separator: " · "),
                locator: .antigravity(databasePath: Self.conversationPath(row.id, in: candidate.root))
            ))
        }
        return sessions.sorted { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }
    }

    /// Time of the first step and the first user prompt, read from the first few steps.
    static func firstStepInfo(path: String) -> (date: Date?, prompt: String?) {
        guard let snapshot = try? DatabaseSnapshot(of: URL(fileURLWithPath: path)),
              let db = try? snapshot.open() else { return (nil, nil) }
        var date: Date?
        var prompt: String?
        try? db.query("SELECT step_type, step_payload FROM steps ORDER BY idx LIMIT 20") { row in
            guard let data = row.data(1), let message = ProtoMessage(data) else { return }
            if date == nil { date = AntigravityStepParser.time(message.message(at: [5, 1])) }
            if prompt == nil, row.int64(0) == Int64(AntigravityStepParser.StepType.userInput) {
                prompt = message.string(at: [19, 2])
            }
        }
        return (date, prompt)
    }

    // MARK: - Loading

    public func loadTranscript(for session: SessionSummary) async throws -> Transcript {
        guard case .antigravity(let path) = session.locator else { throw SourceError.wrongLocator }
        let conversations = URL(fileURLWithPath: path).deletingLastPathComponent()
        let root = conversations.deletingLastPathComponent()
        let id = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent

        let rows = (try? Self.summaries(in: root)) ?? []
        let context = LoadContext(
            root: root,
            childrenByParent: Dictionary(grouping: rows.filter { !$0.parentID.isEmpty }, by: \.parentID),
            workerCount: parallelism.workerCount
        )
        var parsed = try await Self.loadConversation(id, parentID: nil, depth: 0, context: context)
        if parsed.entries.isEmpty {
            parsed.warnings.insert(tr("這段對話沒有可匯出的內容。", "This conversation has nothing to export."), at: 0)
        }
        return Transcript(session: session, entries: parsed.entries, warnings: parsed.warnings)
    }

    struct LoadContext: Sendable {
        let root: URL
        let childrenByParent: [String: [SummaryRow]]
        let workerCount: Int
    }

    static func loadConversation(_ id: String, parentID: String?, depth: Int, context: LoadContext) async throws -> AntigravityParsedConversation {
        let path = conversationPath(id, in: context.root)
        guard FileManager.default.fileExists(atPath: path) else {
            return AntigravityParsedConversation(entries: [], subagentSlots: [],
                                                 warnings: [tr("子代理對話 \(id) 的內容檔不在本機，只列出名稱。", "The content file of sub-agent conversation \(id) is not on this Mac; only its name is listed.")])
        }
        let snapshot = try DatabaseSnapshot(of: URL(fileURLWithPath: path))
        let db = try snapshot.open()
        let columns = try db.columnNames(of: "steps")
        let required: Set<String> = ["idx", "step_type", "status", "step_payload"]
        guard required.isSubset(of: columns) else {
            let missing = required.subtracting(columns).sorted().joined(separator: ", ")
            throw SourceError.unsupportedSchema(detail: tr("steps 資料表缺少欄位：\(missing)", "the steps table is missing columns: \(missing)"))
        }

        var raw: [(index: Int, type: Int, status: Int, payload: Data)] = []
        try db.query("SELECT idx, step_type, status, step_payload FROM steps ORDER BY idx") { row in
            raw.append((Int(row.int64(0) ?? 0), Int(row.int64(1) ?? 0), Int(row.int64(2) ?? 0), row.data(3) ?? Data()))
        }

        // Decoding is CPU-bound: decode batches in parallel, then parse in order (the parser is stateful).
        var parser = AntigravityStepParser(conversationID: id, parentConversationID: parentID)
        for batchStart in stride(from: 0, to: raw.count, by: decodeBatchSize) {
            let batch = Array(raw[batchStart..<min(batchStart + decodeBatchSize, raw.count)])
            let sliceSize = max(32, (batch.count + context.workerCount - 1) / context.workerCount)
            let slices = stride(from: 0, to: batch.count, by: sliceSize).map { Array(batch[$0..<min($0 + sliceSize, batch.count)]) }
            let decoded = try await concurrentMap(slices, limit: context.workerCount) { slice in
                slice.map { AntigravityStep(index: $0.index, type: $0.type, status: $0.status, message: ProtoMessage($0.payload)) }
            }
            for step in decoded.joined() { parser.consume(step) }
        }
        var parsed = parser.result
        guard depth < maxSubagentDepth else { return parsed }

        // Sub-agents named by invoke_subagent results, then any other children of this
        // conversation (their invoking step may no longer exist), placed by start time.
        var jobs: [(slot: Int?, row: SummaryRow?, id: String)] = []
        var linked: Set<String> = []
        for (slotIndex, slot) in parsed.subagentSlots.enumerated() {
            for child in slot.conversationIDs where linked.insert(child).inserted {
                jobs.append((slotIndex, nil, child))
            }
        }
        for row in context.childrenByParent[id] ?? [] where !linked.contains(row.id) {
            jobs.append((nil, row, row.id))
        }
        guard !jobs.isEmpty else { return parsed }

        let children = try await concurrentMap(jobs.map(\.id), limit: depth == 0 ? context.workerCount : 1) { child in
            try await loadConversation(child, parentID: id, depth: depth + 1, context: context)
        }
        var unlinked: [TranscriptEntry] = []
        for (job, child) in zip(jobs, children) {
            parsed.warnings.append(contentsOf: child.warnings)
            if let slotIndex = job.slot {
                let entryIndex = parsed.subagentSlots[slotIndex].entryIndex
                parsed.entries[entryIndex].attachSubagentConversation(child.entries)
            } else {
                let name = job.row?.agentName ?? ""
                unlinked.append(TranscriptEntry(
                    id: "\(id):subagent:\(job.id)",
                    timestamp: child.entries.first?.timestamp,
                    role: .tool, category: .subagent,
                    title: name.isEmpty ? tr("子代理", "Sub-agent") : tr("子代理（\(name)）", "Sub-agent (\(name))"),
                    text: "", textStyle: .plain,
                    attributes: name.isEmpty ? [] : [EntryAttribute(tr("代理類型", "Agent type"), name)],
                    children: child.entries
                ))
            }
        }
        if !unlinked.isEmpty {
            parsed.warnings.append(tr("有 \(unlinked.count) 個子代理找不到啟動它的步驟（Antigravity 只留下子代理本身的紀錄），已依開始時間放進對話中。", "No starting step was found for \(unlinked.count) sub-agent(s) (Antigravity kept only the sub-agents' own records); they were placed in the conversation by start time."))
        }
        for entry in unlinked {
            let position = entry.timestamp.flatMap { time in
                parsed.entries.firstIndex { ($0.timestamp ?? .distantFuture) > time }
            } ?? parsed.entries.count
            parsed.entries.insert(entry, at: position)
        }
        return parsed
    }

    // MARK: - Helpers

    /// "2026-11-26 08:09:58.050806+00:00" (Go's time format in SQLite). Year 1 means unset.
    static func parseTime(_ text: String) -> Date? {
        var value = text.replacingOccurrences(of: " ", with: "T", options: [], range: text.range(of: " "))
        if let dot = value.firstIndex(of: "."),
           let zone = value[dot...].firstIndex(where: { $0 == "+" || $0 == "-" || $0 == "Z" }) {
            let fraction = String(value[value.index(after: dot)..<zone].prefix(3))
            value = String(value[..<dot]) + "." + fraction.padding(toLength: 3, withPad: "0", startingAt: 0) + String(value[zone...])
        }
        guard let date = TextHelpers.parseISODate(value), date.timeIntervalSince1970 > 0 else { return nil }
        return date
    }

    /// First folder of a JSON list of `file://` URIs.
    static func firstWorkspace(_ json: String) -> String? {
        guard let data = json.data(using: .utf8),
              let list = try? JSONSerialization.jsonObject(with: data) as? [String],
              let first = list.first else { return nil }
        return URL(string: first)?.path ?? first
    }
}
