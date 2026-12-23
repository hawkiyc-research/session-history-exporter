import Foundation

/// Claude Code sessions: the CLI and the Code tab of the Claude desktop app.
///
/// Layout (verified with Claude Code 2.1.x and the Claude desktop app, 2026-12):
///   ~/.claude/projects/<encoded cwd>/<session id>.jsonl      one transcript per CLI session
///   ~/.claude/projects/<encoded cwd>/<session id>/subagents/agent-<id>.jsonl (+ .meta.json)
///   ~/.claude/projects/<encoded cwd>/<session id>/custom-title.json
///   ~/Library/Application Support/Claude/claude-code-sessions/<account>/<org>/local_<id>.json
///       desktop session records: sidebar title, archive flag, and the chain of CLI sessions
///       (`priorCliSessionIds` + `cliSessionId`) the desktop conversation is made of.
/// Some Claude Code versions used ~/.config/claude instead of ~/.claude; both are read.
/// Where older versions stored sub-agents is described at `subagentIndex`.
///
/// How the chain of files becomes one conversation is described in `ClaudeConversationAssembler`.
public struct ClaudeCodeSource: SessionSource {
    public let kind: SourceKind = .claudeCode
    public let configRoots: [URL]
    public let desktopSessionsRoot: URL?
    public let parallelism: ParallelismConfig

    static let maxSubagentDepth = 4
    /// Lines read and decoded together when loading a transcript (bounds memory).
    let decodeBatchSize: Int
    /// Bytes read from each end of a CLI transcript to find its title and first prompt.
    static let probeBytes = 512 << 10

    public init(
        configRoots: [URL] = ClaudeCodeSource.defaultConfigRoots(),
        desktopSessionsRoot: URL? = ClaudeCodeSource.defaultDesktopSessionsRoot(),
        parallelism: ParallelismConfig = .current(),
        decodeBatchSize: Int = 4096
    ) {
        self.configRoots = configRoots
        self.desktopSessionsRoot = desktopSessionsRoot
        self.parallelism = parallelism
        self.decodeBatchSize = max(1, decodeBatchSize)
    }

    /// `$CLAUDE_CONFIG_DIR` if set, otherwise `~/.claude` and `~/.config/claude`.
    public static func defaultConfigRoots() -> [URL] {
        if let custom = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], !custom.isEmpty {
            return [URL(fileURLWithPath: custom, isDirectory: true)]
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [home.appendingPathComponent(".claude", isDirectory: true),
                home.appendingPathComponent(".config/claude", isDirectory: true)]
    }

    public static func defaultDesktopSessionsRoot() -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Claude/claude-code-sessions", isDirectory: true)
    }

    var projectsRoots: [URL] { configRoots.map { $0.appendingPathComponent("projects", isDirectory: true) } }
    public var rootDescription: String { projectsRoots.first?.path ?? "" }

    // MARK: - Listing

    public func listSessions() async throws -> [SessionSummary] {
        let transcripts = try transcriptFiles()
        let desktop = desktopRecords()

        var sessions: [SessionSummary] = []
        var claimed: Set<String> = []
        for record in desktop {
            let chain = record.chain.filter { transcripts[$0] != nil }
            guard !chain.isEmpty else { continue }
            claimed.formUnion(chain)
            let paths = chain.compactMap { transcripts[$0] }
            var details = [tr("Claude 桌面版", "Claude desktop app")]
            if let model = record.model, !model.isEmpty { details.append(model) }
            let agents = paths.reduce(0) { $0 + Self.subagentCount(forTranscript: $1) }
            if agents > 0 { details.append(tr("子代理 \(agents) 個", "Sub-agents: \(agents)")) }
            sessions.append(SessionSummary(
                source: .claudeCode,
                sessionID: record.id,
                title: record.title,
                workspace: record.cwd,
                createdAt: record.createdAt,
                updatedAt: record.lastActivityAt,
                isArchived: record.isArchived,
                detail: details.joined(separator: " · "),
                locator: .claudeCode(transcriptPaths: paths, forkPoints: record.forkPoints)
            ))
        }

        // Sessions that only exist in the CLI. Reading each file's ends is I/O-bound: run in parallel.
        let cliIDs = transcripts.keys.filter { !claimed.contains($0) }.sorted()
        let probes = try await concurrentMap(cliIDs, limit: parallelism.workerCount) { id in
            Self.probeCLISession(id: id, path: transcripts[id]!)
        }
        sessions.append(contentsOf: probes.compactMap { $0 })

        // Desktop titles can be empty right after a session starts.
        for index in sessions.indices where sessions[index].title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if case .claudeCode(let paths, _) = sessions[index].locator, let last = paths.last {
                sessions[index].title = Self.probeCLISession(id: sessions[index].sessionID, path: last)?.title ?? tr("（無標題）", "(Untitled)")
            }
        }
        let dates = try await concurrentMap(sessions, limit: parallelism.batchWidth()) { session in
            try Self.lastMessageDate(for: session)
        }
        for index in sessions.indices { sessions[index].lastMessageAt = dates[index] }
        return sessions.sorted { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }
    }

    /// Start with the newest CLI file. On an older branch, skip everything
    /// written after the point where the user rewound the conversation.
    static func lastMessageDate(for session: SessionSummary) throws -> Date? {
        guard case .claudeCode(let paths, let forks) = session.locator else { return nil }
        for path in paths.reversed() {
            let file = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            var cut = forks[file]
            let latest: Date? = try JSONLines.lastValue(at: path) { data in
                guard let line = JSONValue.object(data), line["isSidechain"] as? Bool != true else { return nil }
                if let point = cut {
                    guard line["uuid"] as? String == point else { return nil }
                    cut = nil
                }
                switch line["type"] as? String {
                case "user", "assistant", "attachment":
                    var parser = ClaudeCodeLineParser()
                    parser.consume(line)
                    return parser.result.entries.last { $0.category == .message }?.timestamp
                default:
                    return nil
                }
            }
            if let latest { return latest }
        }
        return nil
    }

    /// Session id → transcript path for every `<project>/<id>.jsonl`.
    func transcriptFiles() throws -> [String: String] {
        let fm = FileManager.default
        let folders = projectsRoots.compactMap { try? fm.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) }
        guard !folders.isEmpty else { throw SourceError.notFound(path: rootDescription) }
        var files: [String: String] = [:]
        for project in folders.joined() {
            guard let names = try? fm.contentsOfDirectory(atPath: project.path) else { continue }
            // "agent-<id>.jsonl" here is a sub-agent of an older version, not a conversation.
            for name in names where name.hasSuffix(".jsonl") && !name.hasPrefix("agent-") {
                let id = String(name.dropLast(".jsonl".count))
                let path = project.appendingPathComponent(name).path
                // The same id in two project folders: keep the larger file.
                if let existing = files[id], Self.fileSize(existing) >= Self.fileSize(path) { continue }
                files[id] = path
            }
        }
        return files
    }

    struct DesktopRecord {
        let id: String
        let title: String
        let cwd: String?
        let createdAt: Date?
        let lastActivityAt: Date?
        let isArchived: Bool
        let model: String?
        /// CLI session ids, oldest first.
        let chain: [String]
        /// CLI session id → uuid of the line the next session in the chain continued from.
        let forkPoints: [String: String]
    }

    func desktopRecords() -> [DesktopRecord] {
        guard let root = desktopSessionsRoot,
              let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
        else { return [] }
        var records: [DesktopRecord] = []
        for case let url as URL in enumerator
        where url.lastPathComponent.hasPrefix("local_") && url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url), let json = JSONValue.object(data),
                  let current = json["cliSessionId"] as? String else { continue }
            var chain = json["priorCliSessionIds"] as? [String] ?? []
            chain.removeAll { $0 == current }
            chain.append(current)
            func date(_ key: String) -> Date? {
                (json[key] as? NSNumber).map { Date(milliseconds: $0.int64Value) }
            }
            var forkPoints: [String: String] = [:]
            for edge in json["rewindEdges"] as? [[String: Any]] ?? [] {
                guard let parent = edge["parent"] as? String, let child = edge["child"] as? String,
                      let point = edge["forkPoint"] as? String, chain.contains(child) else { continue }
                forkPoints[parent] = point
            }
            records.append(DesktopRecord(
                id: json["sessionId"] as? String ?? url.deletingPathExtension().lastPathComponent,
                title: json["title"] as? String ?? "",
                cwd: json["cwd"] as? String,
                createdAt: date("createdAt"),
                lastActivityAt: date("lastActivityAt") ?? date("createdAt"),
                isArchived: json["isArchived"] as? Bool ?? false,
                model: json["model"] as? String,
                chain: chain,
                forkPoints: forkPoints
            ))
        }
        return records
    }

    /// Title, folder and dates of a CLI-only session, read from the two ends of its transcript.
    static func probeCLISession(id: String, path: String) -> SessionSummary? {
        let head = (try? JSONLines.head(at: path, maxBytes: probeBytes)) ?? []
        let tail = (try? JSONLines.tail(at: path, maxBytes: probeBytes)) ?? []

        var cwd: String?
        var created: Date?
        var firstPrompt: String?
        for data in head {
            guard let line = JSONValue.object(data) else { continue }
            if cwd == nil { cwd = line["cwd"] as? String }
            if created == nil { created = (line["timestamp"] as? String).flatMap(TextHelpers.parseISODate) }
            if firstPrompt == nil, line["type"] as? String == "user", line["isMeta"] as? Bool != true {
                var parser = ClaudeCodeLineParser()
                parser.consume(line)
                if let entry = parser.result.entries.first(where: \.isUserMessage) {
                    firstPrompt = entry.preview ?? entry.text
                }
            }
            if cwd != nil, created != nil, firstPrompt != nil { break }
        }
        // A file with no conversation at all (only bookkeeping lines) is not listed.
        guard created != nil || firstPrompt != nil else { return nil }

        var title = customTitle(forTranscript: path)
        if title == nil {
            for data in tail.reversed() {
                guard let line = JSONValue.object(data) else { continue }
                if let custom = line["customTitle"] as? String, !custom.isEmpty { title = custom; break }
                if line["type"] as? String == "summary", let summary = line["summary"] as? String { title = summary; break }
            }
        }
        let fallback = firstPrompt.map { firstLine($0, limit: 80) } ?? ""
        let resolved = (title ?? fallback).trimmingCharacters(in: .whitespacesAndNewlines)

        let modified = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate]) as? Date
        let agents = subagentCount(forTranscript: path)
        var details = ["Claude Code CLI"]
        if agents > 0 { details.append(tr("子代理 \(agents) 個", "Sub-agents: \(agents)")) }
        return SessionSummary(
            source: .claudeCode,
            sessionID: id,
            title: resolved.isEmpty ? tr("（無標題）", "(Untitled)") : resolved,
            workspace: cwd,
            createdAt: created,
            updatedAt: modified ?? created,
            detail: details.joined(separator: " · "),
            locator: .claudeCode(transcriptPaths: [path])
        )
    }

    static func customTitle(forTranscript path: String) -> String? {
        let url = URL(fileURLWithPath: String(path.dropLast(".jsonl".count)), isDirectory: true)
            .appendingPathComponent("custom-title.json")
        guard let data = try? Data(contentsOf: url), let json = JSONValue.object(data),
              let title = json["customTitle"] as? String, !title.isEmpty else { return nil }
        return title
    }

    static func subagentCount(forTranscript path: String) -> Int {
        let folder = String(path.dropLast(".jsonl".count)) + "/subagents"
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        return names.filter { $0.hasPrefix("agent-") && $0.hasSuffix(".jsonl") }.count
    }

    // MARK: - Loading

    public func loadTranscript(for session: SessionSummary) async throws -> Transcript {
        guard case .claudeCode(let paths, let forkPoints) = session.locator else { throw SourceError.wrongLocator }
        let existing = paths.filter { FileManager.default.fileExists(atPath: $0) }
        guard !existing.isEmpty else { throw SourceError.notFound(path: paths.first ?? rootDescription) }
        let workers = parallelism.workerCount

        // Pass 1 (parallel per file): record every line's links and position, without keeping content.
        let indexes = try await concurrentMap(existing, limit: workers) { path in
            try ClaudeLineIndex(path: path)
        }
        let assembly = ClaudeConversationAssembler.assemble(indexes, forkPoints: forkPoints)

        // Pass 2: read only the lines on the visible conversation, in bounded batches.
        // Decoding JSON is CPU-bound and runs in parallel; the parser is stateful and consumes
        // the decoded lines in order. At most one batch of raw and decoded lines is in memory.
        let subagents = Self.subagentIndex(for: indexes)
        var parser = ClaudeCodeLineParser(subagents: subagents)
        var unreadable = 0
        let order = assembly.order
        for batchStart in stride(from: 0, to: order.count, by: decodeBatchSize) {
            let batch = order[batchStart..<min(batchStart + decodeBatchSize, order.count)]
            // `order` is grouped by file and ascending within a file, so each run is one sequential read.
            var raw: [Data] = []
            raw.reserveCapacity(batch.count)
            var runStart = batch.startIndex
            while runStart < batch.endIndex {
                let file = batch[runStart].file
                var runEnd = runStart
                while runEnd < batch.endIndex && batch[runEnd].file == file { runEnd += 1 }
                raw += try JSONLines.readLines(at: existing[file], ranges: batch[runStart..<runEnd].map(\.range))
                runStart = runEnd
            }
            let sliceSize = max(64, (raw.count + workers - 1) / workers)
            let slices = stride(from: 0, to: raw.count, by: sliceSize).map { Array(raw[$0..<min($0 + sliceSize, raw.count)]) }
            let decoded = try await concurrentMap(slices, limit: workers) { slice in
                // Drain Foundation's temporary objects per line instead of per task.
                slice.map { data in autoreleasepool { DecodedLine(object: JSONValue.object(data)) } }
            }
            for line in decoded.joined() {
                guard let object = line.object else { unreadable += 1; continue }
                parser.consume(object)
            }
        }
        // Sub-agents stored inside the main transcript have no sub-agents of their own.
        var nested = subagents
        nested.byPrompt = [:]
        var parsed = try await Self.fillSubagents(parser.result, depth: 0, index: nested, workers: workers)

        if parser.unlinkedInlineSubagents > 0 {
            parsed.warnings.append(tr("有 \(parser.unlinkedInlineSubagents) 段子代理對話找不到啟動它的步驟，未匯出。", "\(parser.unlinkedInlineSubagents) sub-agent conversation(s) were not exported because the step that started them was not found."))
        }
        let workflowAgents = existing.reduce(0) { $0 + Self.workflowAgentCount(forTranscript: $1) }
        if workflowAgents > 0 {
            parsed.warnings.append(tr("有 \(workflowAgents) 個由 Workflow 工具啟動的代理，其對話內容未匯出。", "The conversations of \(workflowAgents) agent(s) started by the Workflow tool were not exported."))
        }
        if unreadable > 0 {
            parsed.warnings.append(tr("有 \(unreadable) 行紀錄無法解析，已略過（檔案可能正在寫入）。", "Skipped \(unreadable) line(s) that could not be parsed (the file may still be being written)."))
        }
        if assembly.droppedAfterForkPoints > 0 {
            parsed.warnings.append(tr("已略過 \(assembly.droppedAfterForkPoints) 則在「倒回」後被放棄的訊息，與 app 畫面一致。", "Skipped \(assembly.droppedAfterForkPoints) message(s) abandoned after a rewind, matching what the app shows."))
        }
        if parsed.entries.isEmpty {
            parsed.warnings.insert(tr("這段對話沒有可匯出的內容。", "This conversation has nothing to export."), at: 0)
        }
        return Transcript(session: session, entries: parsed.entries, warnings: parsed.warnings)
    }

    /// The sub-agents of every transcript in the chain. Where they are stored depends on the
    /// Claude Code version that ran them:
    ///   <session>/subagents/agent-<id>.jsonl + .meta.json   the meta file names the tool call
    ///   <session>/subagents/agent-<id>.jsonl                the tool result names the agent id
    ///   <project>/agent-<id>.jsonl                          same, next to the session's transcript
    ///   lines with `isSidechain` in the transcript itself   only the task text connects the two
    static func subagentIndex(for transcripts: [ClaudeLineIndex]) -> ClaudeSubagentIndex {
        let fm = FileManager.default
        var index = ClaudeSubagentIndex()
        var sidechainIDs: Set<String> = []
        for transcript in transcripts {
            let project = (transcript.path as NSString).deletingLastPathComponent
            for folder in [project, String(transcript.path.dropLast(".jsonl".count)) + "/subagents"] {
                for name in (try? fm.contentsOfDirectory(atPath: folder)) ?? []
                where name.hasPrefix("agent-") && name.hasSuffix(".jsonl") {
                    let base = String(name.dropLast(".jsonl".count))
                    var file = ClaudeSubagentFile(path: folder + "/" + name)
                    if let data = fm.contents(atPath: "\(folder)/\(base).meta.json"), let meta = JSONValue.object(data) {
                        file.agentType = meta["agentType"] as? String
                        file.description = meta["description"] as? String
                        if let toolUseID = meta["toolUseId"] as? String { index.byToolUseID[toolUseID] = file }
                    }
                    index.byAgentID[String(base.dropFirst("agent-".count))] = file
                }
            }
            // Later files of a chain repeat lines of the earlier ones.
            for sidechain in transcript.sidechains where sidechainIDs.insert(sidechain.id).inserted {
                index.byPrompt[sidechain.prompt, default: []].append(
                    ClaudeSubagentFile(path: transcript.path, lines: sidechain.ranges))
            }
        }
        return index
    }

    /// Agents of the Workflow tool: `<session>/subagents/workflows/<run>/agent-<id>.jsonl`.
    static func workflowAgentCount(forTranscript path: String) -> Int {
        let folder = String(path.dropLast(".jsonl".count)) + "/subagents/workflows"
        guard let names = FileManager.default.enumerator(atPath: folder) else { return 0 }
        return names.reduce(0) { count, item in
            let name = ((item as? String ?? "") as NSString).lastPathComponent
            return count + (name.hasPrefix("agent-") && name.hasSuffix(".jsonl") ? 1 : 0)
        }
    }

    /// Loads the children of every sub-agent entry (in parallel at the top level only).
    static func fillSubagents(_ transcript: ClaudeParsedTranscript, depth: Int, index: ClaudeSubagentIndex, workers: Int) async throws -> ClaudeParsedTranscript {
        var transcript = transcript
        guard depth < maxSubagentDepth, !transcript.subagentSlots.isEmpty else { return transcript }
        let slots = transcript.subagentSlots
        let children = try await concurrentMap(slots, limit: depth == 0 ? workers : 1) { slot in
            try await loadSubagent(slot.file, depth: depth + 1, index: index, workers: workers)
        }
        for (slot, child) in zip(slots, children) {
            transcript.entries[slot.entryIndex].attachSubagentConversation(child.entries)
            transcript.warnings.append(contentsOf: child.warnings)
        }
        return transcript
    }

    /// A sub-agent transcript is linear (no rewinds), so it is read top to bottom. The index of the
    /// conversation also holds nested sub-agents: their files are next to those of their parents.
    static func loadSubagent(_ file: ClaudeSubagentFile, depth: Int, index: ClaudeSubagentIndex, workers: Int) async throws -> ClaudeParsedTranscript {
        var parser = ClaudeCodeLineParser(subagents: index)
        var seen: Set<String> = []
        func consume(_ data: Data) {
            guard let line = JSONValue.object(data) else { return }
            if let uuid = line["uuid"] as? String {
                guard seen.insert(uuid).inserted else { return }
            }
            parser.consume(line)
        }
        if let lines = file.lines {
            for range in lines { try JSONLines.readLines(at: file.path, ranges: [range]).forEach(consume) }
        } else {
            try JSONLines.forEachLine(at: file.path) { data, _ in consume(data) }
        }
        return try await fillSubagents(parser.result, depth: depth, index: index, workers: workers)
    }

    // MARK: - Helpers

    static func fileSize(_ path: String) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: path)[.size]) as? NSNumber)?.intValue ?? 0
    }

    static func firstLine(_ text: String, limit: Int) -> String {
        let line = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first(where: { !$0.isEmpty }) ?? ""
        return line.count > limit ? String(line.prefix(limit)) + "…" : line
    }
}

/// A decoded JSONL line handed from a decoding task to the parser. The dictionary comes from
/// JSONSerialization, is never mutated afterwards, and is read by one task at a time.
struct DecodedLine: @unchecked Sendable {
    let object: [String: Any]?
}
