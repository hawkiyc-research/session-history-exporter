import Foundation

/// Google Antigravity agent conversations.
///
/// Layout (verified with Antigravity 2.39, 2026-12):
///   ~/.gemini/antigravity/conversation_summaries.db   one row per conversation: title, workspace,
///       last modified time, and `parent_conversation_id` for sub-agent conversations
///   ~/.gemini/antigravity/conversations/<id>.db       the conversation's steps (protobuf rows)
/// The Antigravity CLI uses the same layout under ~/.gemini/antigravity-cli, and some versions of
/// the app use ~/.gemini/antigravity-ide. Older versions stored conversations as <id>.pb, a format
/// this tool cannot read; `AntigravityTranscriptLog` is used for those when it exists.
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

    /// `$ANTIGRAVITY_HOME` if set, otherwise the `antigravity`, `antigravity-ide` and
    /// `antigravity-cli` folders in ~/.gemini.
    public static func defaultRoots() -> [URL] {
        if let custom = ProcessInfo.processInfo.environment["ANTIGRAVITY_HOME"], !custom.isEmpty {
            return [URL(fileURLWithPath: custom, isDirectory: true)]
        }
        let gemini = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini", isDirectory: true)
        return ["antigravity", "antigravity-ide", "antigravity-cli"].map { gemini.appendingPathComponent($0, isDirectory: true) }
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

    /// Conversation id → whether it only exists in the old `.pb` format.
    static func storedConversations(in root: URL) -> [String: Bool]? {
        let folder = root.appendingPathComponent("conversations", isDirectory: true)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return nil }
        var found: [String: Bool] = [:]
        for name in names where name.hasSuffix(".pb") { found[String(name.dropLast(3))] = true }
        for name in names where name.hasSuffix(".db") { found[String(name.dropLast(3))] = false }
        return found
    }

    // MARK: - Listing

    public func listSessions() async throws -> [SessionSummary] {
        var candidates: [(root: URL, row: SummaryRow, children: Int, isOldFormat: Bool)] = []
        var foundFolder = false
        for root in roots {
            guard let stored = Self.storedConversations(in: root) else { continue }
            foundFolder = true
            let hasSummaries = FileManager.default.fileExists(atPath: root.appendingPathComponent("conversation_summaries.db").path)
            var rows = hasSummaries ? try Self.summaries(in: root) : []
            // Conversations the summaries do not mention (older versions had no such database).
            let known = Set(rows.map(\.id))
            rows += stored.keys.filter { !known.contains($0) }.sorted().map {
                SummaryRow(id: $0, title: "", preview: "", lastModified: nil, workspace: nil, parentID: "", agentName: "")
            }
            let childCounts = Dictionary(grouping: rows.filter { !$0.parentID.isEmpty }, by: \.parentID).mapValues(\.count)
            for row in rows where row.parentID.isEmpty {
                guard let isOldFormat = stored[row.id] else { continue }
                candidates.append((root, row, childCounts[row.id] ?? 0, isOldFormat))
            }
        }
        guard foundFolder else { throw SourceError.notFound(path: rootDescription + "/conversations") }

        // Read both ends of each conversation from the same private snapshot.
        let details = try await concurrentMap(candidates.map { ($0.root, $0.row.id, $0.isOldFormat) },
                                              limit: parallelism.batchWidth()) { root, id, isOldFormat in
            if !isOldFormat { return try Self.stepInfo(path: Self.conversationPath(id, in: root)) }
            let path = AntigravityTranscriptLog.path(of: id, in: root)
            let log = path.map(AntigravityTranscriptLog.firstLines)
            let file = root.appendingPathComponent("conversations/\(id).pb").path
            let modified = (try? FileManager.default.attributesOfItem(atPath: file)[.modificationDate]) as? Date
            return (date: log?.date ?? modified, prompt: log?.prompt,
                    lastMessage: try path.flatMap(AntigravityTranscriptLog.lastMessageDate))
        }

        var sessions: [SessionSummary] = []
        for (candidate, info) in zip(candidates, details) {
            let row = candidate.row
            let title = [row.title, row.preview, info.prompt.flatMap { TextHelpers.firstLine($0) } ?? ""]
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? tr("（無標題）", "(Untitled)")
            let products = ["antigravity-cli": "Antigravity CLI", "antigravity-ide": "Antigravity IDE"]
            var details = [products[candidate.root.lastPathComponent] ?? "Antigravity"]
            if candidate.isOldFormat { details.append(tr("舊格式", "Old format")) }
            if candidate.children > 0 { details.append(tr("子代理 \(candidate.children) 個", "Sub-agents: \(candidate.children)")) }
            sessions.append(SessionSummary(
                source: .antigravity,
                sessionID: row.id,
                title: title,
                workspace: row.workspace,
                createdAt: info.date,
                updatedAt: row.lastModified ?? info.date,
                lastMessageAt: info.lastMessage,
                detail: details.joined(separator: " · "),
                locator: .antigravity(databasePath: Self.conversationPath(row.id, in: candidate.root))
            ))
        }
        return sessions.sorted { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }
    }

    /// Ignore tool-only responses and later bookkeeping when dating a conversation.
    static func stepInfo(path: String) throws -> (date: Date?, prompt: String?, lastMessage: Date?) {
        guard let snapshot = try? DatabaseSnapshot(of: URL(fileURLWithPath: path)),
              let db = try? snapshot.open() else { return (nil, nil, nil) }
        var date: Date?
        var prompt: String?
        try? db.query("SELECT step_type, step_payload FROM steps ORDER BY idx LIMIT 20") { row in
            guard let data = row.data(1), let message = ProtoMessage(data) else { return }
            if date == nil { date = AntigravityStepParser.time(message.message(at: [5, 1])) }
            if prompt == nil, row.int64(0) == Int64(AntigravityStepParser.StepType.userInput) {
                prompt = message.string(at: [19, 2])
            }
        }
        var lastMessage: Date?
        do {
            try db.scan("""
                SELECT step_type, step_payload FROM steps WHERE step_type IN
                (\(AntigravityStepParser.StepType.userInput), \(AntigravityStepParser.StepType.modelResponse))
                ORDER BY idx DESC
                """) { row in
                try Task.checkCancellation()
                guard let type = row.int64(0), let data = row.data(1) else { return true }
                var parser = AntigravityStepParser(conversationID: "", parentConversationID: nil)
                parser.consume(AntigravityStep(index: 0, type: Int(type), status: 0, message: ProtoMessage(data)))
                lastMessage = parser.result.entries.last { $0.category == .message }?.timestamp
                return lastMessage == nil
            }
        } catch is SQLiteError {
            // Keep browsing available for old databases without readable steps.
            return (date, prompt, nil)
        }
        return (date, prompt, lastMessage)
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

    /// The steps of one conversation, without those of its sub-agents.
    static func loadSteps(_ id: String, parentID: String?, context: LoadContext) async throws -> AntigravityParsedConversation {
        let path = conversationPath(id, in: context.root)
        if !FileManager.default.fileExists(atPath: path) {
            if let log = AntigravityTranscriptLog.path(of: id, in: context.root) {
                return try AntigravityTranscriptLog.parse(log, conversationID: id, parentID: parentID)
            }
            if storedConversations(in: context.root)?[id] != nil {
                return AntigravityParsedConversation(entries: [], subagentSlots: [],
                                                     warnings: [tr("這段對話以舊版 Antigravity 的 .pb 格式儲存，這個工具無法讀取，本機也沒有可替代的純文字紀錄。", "This conversation is stored in the .pb format of older Antigravity versions, which this tool cannot read, and there is no plain-text log of it on this Mac.")])
            }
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
            try Task.checkCancellation()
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
        return parser.result
    }

    static func loadConversation(_ id: String, parentID: String?, depth: Int, context: LoadContext) async throws -> AntigravityParsedConversation {
        var parsed = try await loadSteps(id, parentID: parentID, context: context)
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
