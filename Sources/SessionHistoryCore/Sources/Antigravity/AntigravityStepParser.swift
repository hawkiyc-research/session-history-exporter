import Foundation

/// One row of a conversation database's `steps` table.
struct AntigravityStep: Sendable {
    let index: Int
    let type: Int
    let status: Int
    let message: ProtoMessage?
}

/// Result of parsing one conversation (main or sub-agent).
struct AntigravityParsedConversation: Sendable {
    var entries: [TranscriptEntry]
    /// Sub-agent entries and the conversation ids their results name.
    var subagentSlots: [Slot]
    var warnings: [String]

    struct Slot: Sendable {
        let entryIndex: Int
        let conversationIDs: [String]
    }
}

/// Converts Antigravity conversation steps into entries.
///
/// Step layout (identified from Antigravity 2.39 data, 2026-12; there is no published schema):
///   every step   field 1 step type, field 4 status (3 done, 6 canceled, 7 error),
///                field 5 metadata: 5.1 created time {1 seconds, 2 nanos},
///                5.4 the tool call a tool result answers {1 id, 2 name, 3 JSON arguments}
///   type 14      user input: 19.2 text
///   type 15      model response: 20.1 visible text, 20.3 thinking, 20.7 tool calls {1 id, 2 name, 3 JSON}
///   type 17      error: 24.3.1 message, 24.3.2 code and message
///   type 23      checkpoint (context compaction): 30.5 summary
///   type 101     message from another agent or a task: 114.2.1 title, 114.4.3 sender, 114.4.4 body
///   type 132     tool result: 140.2.1 output text
struct AntigravityStepParser {
    enum StepType {
        static let userInput = 14
        static let modelResponse = 15
        static let error = 17
        static let checkpoint = 23
        static let agentMessage = 101
        static let toolResult = 132
    }

    let conversationID: String
    /// Messages from this conversation are the sub-agent's task (shown as the question).
    let parentConversationID: String?

    private var entries: [TranscriptEntry] = []
    private var slots: [AntigravityParsedConversation.Slot] = []
    private var toolEntries: [String: Int] = [:]
    /// Calls of a transcript log that have no result yet. The log has no call ids; results follow in order.
    private var openLogCalls: [String] = []
    private var unsupported: [Int: Int] = [:]
    private var undecodable = 0

    init(conversationID: String, parentConversationID: String?) {
        self.conversationID = conversationID
        self.parentConversationID = parentConversationID
    }

    var result: AntigravityParsedConversation {
        var warnings: [String] = []
        if undecodable > 0 {
            warnings.append(tr("有 \(undecodable) 個步驟無法解碼，已略過。", "Skipped \(undecodable) step(s) that could not be decoded."))
        }
        if !unsupported.isEmpty {
            let kinds = unsupported.keys.sorted().map { tr("類型 \($0)（\(unsupported[$0]!) 個）", "type \($0) (\(unsupported[$0]!))") }.joined(separator: tr("、", ", "))
            warnings.append(tr("有尚未支援的步驟已略過：\(kinds)。", "Skipped unsupported steps: \(kinds)."))
        }
        return AntigravityParsedConversation(entries: entries, subagentSlots: slots, warnings: warnings)
    }

    mutating func consume(_ step: AntigravityStep) {
        guard let message = step.message else { undecodable += 1; return }
        let id = "\(conversationID):\(step.index)"
        let date = Self.time(message.message(at: [5, 1]))
        switch step.type {
        case StepType.userInput:
            let text = message.string(at: [19, 2]) ?? message.message(19)?.messages(3).compactMap { $0.string(1) }.joined(separator: "\n") ?? ""
            if !text.isEmpty {
                entries.append(TranscriptEntry(id: id, timestamp: date, role: .user, category: .message, text: text))
            }
        case StepType.modelResponse:
            consumeResponse(message.message(20), id: id, date: date)
        case StepType.toolResult:
            consumeToolResult(message, status: step.status, id: id, date: date)
        case StepType.error:
            let error = message.message(at: [24, 3])
            let text = error?.string(1) ?? error?.string(2) ?? ""
            addSystem(id, date, title: tr("錯誤", "Error"), text: text)
        case StepType.checkpoint:
            addSystem(id, date, title: tr("對話壓縮摘要", "Conversation compaction summary"), text: message.string(at: [30, 5]) ?? "")
        case StepType.agentMessage:
            consumeAgentMessage(message.message(114), id: id, date: date)
        default:
            unsupported[step.type, default: 0] += 1
        }
    }

    /// A line of the plain-text log (see `AntigravityTranscriptLog`).
    mutating func consume(logLine line: [String: Any]?, position: Int) {
        guard let line, let type = line["type"] as? String else { undecodable += 1; return }
        let id = "\(conversationID):\((line["step_index"] as? NSNumber)?.intValue ?? position)"
        let date = (line["created_at"] as? String).flatMap(TextHelpers.parseISODate)
        let content = line["content"] as? String ?? ""
        switch type {
        case "USER_INPUT":
            let text = AntigravityTranscriptLog.request(in: content)
            if !text.isEmpty { entries.append(TranscriptEntry(id: id, timestamp: date, role: .user, category: .message, text: text)) }
        case "PLANNER_RESPONSE":
            addResponse(thinking: line["thinking"] as? String, text: content, id: id, date: date)
            openLogCalls = []
            for (offset, call) in (line["tool_calls"] as? [[String: Any]] ?? []).enumerated() {
                let callID = "\(id)#tool\(offset)"
                addTool(name: call["name"] as? String ?? tr("工具", "Tool"), arguments: JSONValue.pretty(call["args"]),
                        callID: callID, id: callID, date: date)
                openLogCalls.append(callID)
            }
        case "CHECKPOINT":
            addSystem(id, date, title: tr("對話壓縮摘要", "Conversation compaction summary"), text: content)
        case "ERROR_MESSAGE":
            addSystem(id, date, title: tr("錯誤", "Error"), text: line["error"] as? String ?? content)
        default:
            guard line["source"] as? String == "MODEL", !openLogCalls.isEmpty else {
                if !content.isEmpty { addSystem(id, date, title: tr("系統訊息", "System message"), text: content) }
                return
            }
            let status = ["ERROR": 7, "CANCELED": 6, "CANCELLED": 6][line["status"] as? String ?? ""] ?? 3
            let output = [content, line["error"] as? String ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
            applyResult(output, status: status, callID: openLogCalls.removeFirst())
        }
    }

    // MARK: - Step kinds

    private mutating func consumeResponse(_ response: ProtoMessage?, id: String, date: Date?) {
        guard let response else { return }
        addResponse(thinking: response.string(3), text: response.string(1), id: id, date: date)
        for (offset, call) in response.messages(7).enumerated() {
            let callID = call.string(1) ?? "\(id)#tool\(offset)"
            addTool(name: call.string(2) ?? tr("工具", "Tool"), arguments: call.string(3) ?? "", callID: callID,
                    id: "\(id)#tool\(offset)", date: date)
        }
    }

    private mutating func addResponse(thinking: String?, text: String?, id: String, date: Date?) {
        if let thinking, !thinking.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            entries.append(TranscriptEntry(id: id + "#thinking", timestamp: date, role: .assistant, category: .reasoning,
                                           text: thinking, textStyle: .plain))
        }
        if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            entries.append(TranscriptEntry(id: id, timestamp: date, role: .assistant, category: .message, text: text))
        }
    }

    private mutating func consumeToolResult(_ message: ProtoMessage, status: Int, id: String, date: Date?) {
        let call = message.message(at: [5, 4])
        let callID = call?.string(1) ?? id
        if toolEntries[callID] == nil {
            // The call was not in a model response we read (or had no id): show it from the result.
            addTool(name: call?.string(2) ?? tr("工具", "Tool"), arguments: call?.string(3) ?? "", callID: callID, id: id, date: date)
        }
        applyResult(message.string(at: [140, 2, 1]) ?? "", status: status, callID: callID)
    }

    private mutating func applyResult(_ output: String, status: Int, callID: String) {
        guard let index = toolEntries[callID] else { return }
        switch status {
        case 7: entries[index].attributes.append(EntryAttribute(tr("狀態", "Status"), tr("錯誤", "Error")))
        case 6: entries[index].attributes.append(EntryAttribute(tr("狀態", "Status"), tr("已取消", "Canceled")))
        default: break
        }

        switch entries[index].category {
        case .fileChange:
            // Edit results carry the applied diff between markers; it replaces the requested change.
            if let diff = Self.diffBlock(in: output) {
                entries[index].text = diff
                entries[index].textStyle = .code(language: "diff")
            } else if !output.isEmpty {
                entries[index].output = output
            }
        case .subagent:
            let ids = Self.conversationIDs(in: output)
            if !ids.isEmpty {
                slots.append(AntigravityParsedConversation.Slot(entryIndex: index, conversationIDs: ids))
            }
        default:
            if !output.isEmpty { entries[index].output = output }
        }
    }

    private mutating func consumeAgentMessage(_ message: ProtoMessage?, id: String, date: Date?) {
        guard let message else { return }
        let envelope = message.message(4)
        let body = envelope?.string(4) ?? message.string(at: [2, 10, 1]) ?? message.string(1) ?? ""
        if let parent = parentConversationID, envelope?.string(3) == parent {
            // The task a parent agent gave this sub-agent: the sub-agent's "question".
            entries.append(TranscriptEntry(id: id, timestamp: date, role: .user, category: .message, text: body,
                                           attributes: [EntryAttribute(tr("來源", "From"), tr("父代理", "Parent agent"))]))
            return
        }
        let title = message.string(at: [2, 1]) ?? tr("其他代理傳來的訊息", "Message from another agent")
        addSystem(id, date, title: title, text: body)
    }

    // MARK: - Tools

    private mutating func addTool(name: String, arguments: String, callID: String, id: String, date: Date?) {
        let input = JSONValue.object(arguments) ?? [:]
        func string(_ key: String) -> String? { input[key] as? String }
        var attributes: [EntryAttribute] = []
        if let summary = string("toolSummary"), !summary.isEmpty { attributes.append(EntryAttribute(tr("說明", "Description"), summary)) }

        var entry: TranscriptEntry
        switch name {
        case "run_command":
            if let cwd = string("Cwd"), !cwd.isEmpty { attributes.append(EntryAttribute(tr("工作目錄", "Working directory"), cwd)) }
            entry = TranscriptEntry(id: id, timestamp: date, role: .tool, category: .toolCall, title: tr("執行指令", "Run command"),
                                    text: string("CommandLine") ?? "", textStyle: .code(language: "bash"), attributes: attributes)
        case "view_file", "read_file":
            var detail = string("AbsolutePath") ?? string("Path") ?? ""
            if let start = input["StartLine"], let end = input["EndLine"] { detail += tr("（第 \(start)–\(end) 行）", " (lines \(start)–\(end))") }
            entry = TranscriptEntry(id: id, timestamp: date, role: .tool, category: .toolCall, title: tr("讀取檔案", "Read file"),
                                    text: detail, textStyle: .plain, attributes: attributes)
        case "search_web":
            entry = TranscriptEntry(id: id, timestamp: date, role: .tool, category: .toolCall, title: tr("網路搜尋", "Web search"),
                                    text: string("query") ?? string("Query") ?? "", textStyle: .plain, attributes: attributes)
        case "replace_file_content", "multi_replace_file_content", "edit_file":
            let chunks = input["ReplacementChunks"] as? [[String: Any]] ?? [input]
            let diff = chunks.map {
                TextHelpers.simpleDiff(old: $0["TargetContent"] as? String ?? $0["Target"] as? String ?? "",
                                       new: $0["ReplacementContent"] as? String ?? $0["Replacement"] as? String ?? "")
            }.joined(separator: "\n")
            if let description = string("Description"), !description.isEmpty { attributes.append(EntryAttribute(tr("修改說明", "Change description"), description)) }
            attributes.insert(EntryAttribute(tr("類型", "Type"), tr("修改", "Update")), at: 0)
            entry = TranscriptEntry(id: id, timestamp: date, role: .tool, category: .fileChange,
                                    title: string("TargetFile") ?? string("Path") ?? "", text: diff,
                                    textStyle: .code(language: "diff"), attributes: attributes)
        case "write_to_file":
            let path = string("TargetFile") ?? string("Path") ?? ""
            attributes.insert(EntryAttribute(tr("類型", "Type"), input["Overwrite"] as? Bool == true ? tr("覆寫", "Overwrite") : tr("寫入", "Write")), at: 0)
            entry = TranscriptEntry(id: id, timestamp: date, role: .tool, category: .fileChange, title: path,
                                    text: string("CodeContent") ?? "", textStyle: .code(language: TextHelpers.language(forPath: path)),
                                    attributes: attributes)
        case "invoke_subagent":
            let agents = input["Subagents"] as? [[String: Any]] ?? []
            let prompts = agents.compactMap { $0["Prompt"] as? String }.joined(separator: "\n\n---\n\n")
            entry = TranscriptEntry(id: id, timestamp: date, role: .tool, category: .subagent,
                                    title: string("toolSummary") ?? tr("子代理", "Sub-agent"), text: prompts, textStyle: .plain)
        default:
            var shown = input
            shown["toolSummary"] = nil
            shown["toolAction"] = nil
            entry = TranscriptEntry(id: id, timestamp: date, role: .tool, category: .toolCall, title: name,
                                    text: shown.isEmpty ? arguments : JSONValue.pretty(shown),
                                    textStyle: .code(language: "json"), attributes: attributes)
        }
        toolEntries[callID] = entries.count
        entries.append(entry)
    }

    private mutating func addSystem(_ id: String, _ date: Date?, title: String, text: String) {
        entries.append(TranscriptEntry(id: id, timestamp: date, role: .system, category: .system,
                                       title: title, text: text, textStyle: .plain))
    }

    // MARK: - Helpers

    /// A protobuf Timestamp {1 seconds, 2 nanos}.
    static func time(_ message: ProtoMessage?) -> Date? {
        guard let seconds = message?.int(1), seconds > 0 else { return nil }
        let nanos = Double(message?.int(2) ?? 0) / 1_000_000_000
        return Date(timeIntervalSince1970: Double(seconds) + nanos)
    }

    /// Text between `[diff_block_start]` and `[diff_block_end]`.
    static func diffBlock(in output: String) -> String? {
        guard let start = output.range(of: "[diff_block_start]") else { return nil }
        let rest = output[start.upperBound...]
        let end = rest.range(of: "[diff_block_end]")?.lowerBound ?? rest.endIndex
        let diff = rest[..<end].trimmingCharacters(in: .newlines)
        return diff.isEmpty ? nil : diff
    }

    /// Conversation ids named in an invoke_subagent result (`"conversationId": "<uuid>"`).
    static func conversationIDs(in output: String) -> [String] {
        let pattern = #""conversationId"\s*:\s*"([^"\s]+)""#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(output.startIndex..., in: output)
        return regex.matches(in: output, range: range).compactMap { match in
            Range(match.range(at: 1), in: output).map { String(output[$0]) }
        }
    }
}
