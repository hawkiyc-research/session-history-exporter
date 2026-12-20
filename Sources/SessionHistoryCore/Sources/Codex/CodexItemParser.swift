import Foundation

/// Result of parsing one Codex thread.
struct CodexParsedThread: Sendable {
    var entries: [TranscriptEntry]
    /// Sub-agent entries whose `children` still have to be loaded from another thread.
    var subagentSlots: [SubagentSlot]
    var warnings: [String]
    /// The thread was forked from another one, whose part is not included.
    var continuesAnotherThread = false

    struct SubagentSlot: Sendable {
        let entryIndex: Int
        let threadID: String
    }
}

/// Converts Codex `thread_items` rows (item_type + item_json) into transcript entries.
struct CodexItemParser {
    let agents: [String: CodexAgentInfo]

    private var entries: [TranscriptEntry] = []
    private var subagentSlots: [CodexParsedThread.SubagentSlot] = []
    private var warnings: [String] = []
    private var seenAgentThreads: Set<String> = []
    private var reportedUnknownTypes: Set<String> = []

    init(agents: [String: CodexAgentInfo]) {
        self.agents = agents
    }

    var result: CodexParsedThread {
        CodexParsedThread(entries: entries, subagentSlots: subagentSlots, warnings: warnings)
    }

    mutating func consume(itemID: String, createdAtMs: Int64?, type: String, json: String) {
        let date = createdAtMs.map(Date.init(milliseconds:))
        guard let item = JSONValue.object(json) else {
            warnings.append(tr("無法解析 Codex 項目 \(itemID)（類型 \(type)）。", "Could not parse Codex item \(itemID) (type \(type))."))
            return
        }

        func add(
            _ role: EntryRole,
            _ category: ContentCategory,
            title: String? = nil,
            text: String,
            style: TextStyle = .markdown,
            output: String? = nil,
            attributes: [EntryAttribute] = [],
            id: String = itemID
        ) {
            entries.append(TranscriptEntry(
                id: id, timestamp: date, role: role, category: category, title: title,
                text: text, textStyle: style, output: output, attributes: attributes
            ))
        }

        switch type {
        case "userMessage":
            let text = Self.userText(item["content"])
            entries.append(TranscriptEntry(
                id: itemID, timestamp: date, role: .user, category: .message,
                text: text, preview: Self.requestPreview(text)
            ))

        case "agentMessage":
            var attributes: [EntryAttribute] = []
            switch item["phase"] as? String {
            case "commentary": attributes.append(EntryAttribute(tr("階段", "Phase"), tr("過程說明", "Commentary")))
            case "final_answer": attributes.append(EntryAttribute(tr("階段", "Phase"), tr("最終回答", "Final answer")))
            default: break
            }
            add(.assistant, .message, text: item["text"] as? String ?? "", attributes: attributes)

        case "plan":
            add(.assistant, .message, text: tr("**計畫**\n\n", "**Plan**\n\n") + (item["text"] as? String ?? ""))

        case "reasoning":
            let parts = Self.texts(item["summary"]) + Self.texts(item["content"])
            let text = parts.joined(separator: "\n\n")
            if !text.isEmpty {
                add(.assistant, .reasoning, title: tr("推理摘要", "Reasoning summary"), text: text, style: .plain)
            }

        case "commandExecution":
            var attributes: [EntryAttribute] = []
            if let cwd = item["cwd"] as? String { attributes.append(EntryAttribute(tr("工作目錄", "Working directory"), cwd)) }
            if let status = item["status"] as? String { attributes.append(EntryAttribute(tr("狀態", "Status"), status)) }
            if let exitCode = item["exitCode"] as? Int { attributes.append(EntryAttribute(tr("結束碼", "Exit code"), String(exitCode))) }
            if let duration = item["durationMs"] as? Int { attributes.append(EntryAttribute(tr("耗時", "Duration"), Self.duration(duration))) }
            add(.tool, .toolCall, title: tr("執行指令", "Run command"), text: item["command"] as? String ?? "",
                style: .code(language: "bash"), output: item["aggregatedOutput"] as? String, attributes: attributes)

        case "fileChange":
            let status = item["status"] as? String
            for (index, change) in ((item["changes"] as? [[String: Any]]) ?? []).enumerated() {
                let kind = change["kind"] as? [String: Any]
                var attributes = [EntryAttribute(tr("類型", "Type"), Self.changeKind(kind?["type"] as? String))]
                if let movePath = kind?["move_path"] as? String { attributes.append(EntryAttribute(tr("移動至", "Moved to"), movePath)) }
                if let status { attributes.append(EntryAttribute(tr("狀態", "Status"), status)) }
                add(.tool, .fileChange, title: change["path"] as? String ?? tr("（未知檔案）", "(Unknown file)"),
                    text: change["diff"] as? String ?? "", style: .code(language: "diff"),
                    attributes: attributes, id: "\(itemID)#\(index)")
            }

        case "webSearch":
            var queries: [String] = []
            if let query = item["query"] as? String, !query.isEmpty { queries.append(query) }
            let action = item["action"] as? [String: Any]
            for query in (action?["queries"] as? [String]) ?? [] where !queries.contains(query) {
                queries.append(query)
            }
            let results = ((item["results"] as? [[String: Any]]) ?? []).map { result -> String in
                let title = result["title"] as? String ?? ""
                let url = result["url"] as? String ?? ""
                let snippet = (result["snippet"] as? String).map { "\n  \($0)" } ?? ""
                return "- \(title) (\(url))\(snippet)"
            }
            add(.tool, .toolCall, title: tr("網路搜尋", "Web search"), text: queries.joined(separator: "\n"), style: .plain,
                output: results.isEmpty ? nil : results.joined(separator: "\n"))

        case "mcpToolCall":
            let server = item["server"] as? String ?? "mcp"
            let tool = item["tool"] as? String ?? ""
            var attributes: [EntryAttribute] = []
            if let status = item["status"] as? String { attributes.append(EntryAttribute(tr("狀態", "Status"), status)) }
            let result = item["result"] as? [String: Any]
            var output = Self.contentText(result?["content"])
            if let structured = result?["structuredContent"], !(structured is NSNull), output.isEmpty {
                output = JSONValue.pretty(structured)
            }
            if let error = item["error"], !(error is NSNull) {
                output += (output.isEmpty ? "" : "\n\n") + tr("錯誤：", "Error: ") + JSONValue.pretty(error)
            }
            add(.tool, .toolCall, title: "\(server) · \(tool)", text: JSONValue.pretty(item["arguments"]),
                style: .code(language: "json"), output: output.isEmpty ? nil : output, attributes: attributes)

        case "dynamicToolCall":
            let name = [item["namespace"] as? String, item["tool"] as? String].compactMap { $0 }.joined(separator: " · ")
            var attributes: [EntryAttribute] = []
            if let status = item["status"] as? String { attributes.append(EntryAttribute(tr("狀態", "Status"), status)) }
            if let success = item["success"] as? Bool { attributes.append(EntryAttribute(tr("成功", "Succeeded"), success ? tr("是", "Yes") : tr("否", "No"))) }
            let output = Self.contentText(item["contentItems"])
            add(.tool, .toolCall, title: name, text: JSONValue.pretty(item["arguments"]),
                style: .code(language: "json"), output: output.isEmpty ? nil : output, attributes: attributes)

        case "functionCallOutput":
            add(.tool, .toolCall, title: item["name"] as? String ?? tr("函式輸出", "Function output"), text: "",
                output: item["output"] as? String)

        case "collabAgentToolCall":
            var attributes: [EntryAttribute] = []
            if let status = item["status"] as? String { attributes.append(EntryAttribute(tr("狀態", "Status"), status)) }
            if let receivers = item["receiverThreadIds"] as? [String], !receivers.isEmpty {
                attributes.append(EntryAttribute(tr("接收者", "Receivers"), receivers.joined(separator: ", ")))
            }
            if let model = item["model"] as? String { attributes.append(EntryAttribute(tr("模型", "Model"), model)) }
            add(.tool, .toolCall, title: tr("協作代理 · \(item["tool"] as? String ?? "")", "Collaboration agent · \(item["tool"] as? String ?? "")"),
                text: item["prompt"] as? String ?? "", style: .plain, attributes: attributes)

        case "subAgentActivity":
            consumeSubagentActivity(item, itemID: itemID, date: date)

        case "imageView":
            add(.tool, .toolCall, title: tr("檢視圖片", "View image"), text: item["path"] as? String ?? "", style: .plain)

        case "imageGeneration":
            var attributes: [EntryAttribute] = []
            if let path = item["savedPath"] as? String { attributes.append(EntryAttribute(tr("存檔路徑", "Saved to"), path)) }
            if let status = item["status"] as? String { attributes.append(EntryAttribute(tr("狀態", "Status"), status)) }
            // The base64 image in `result` is intentionally not exported.
            add(.tool, .toolCall, title: tr("產生圖片", "Generate image"), text: item["revisedPrompt"] as? String ?? "",
                style: .plain, attributes: attributes)

        case "contextCompaction":
            add(.system, .system, title: tr("上下文壓縮", "Context compaction"), text: tr("對話上下文已壓縮，較早的內容由模型摘要取代。", "The conversation context was compacted; earlier content was replaced by a model summary."), style: .plain)

        case "sleep":
            let duration = (item["durationMs"] as? Int).map(Self.duration) ?? ""
            add(.system, .system, title: tr("等待", "Wait"), text: tr("等待 \(duration)", "Waited \(duration)"), style: .plain)

        default:
            if reportedUnknownTypes.insert(type).inserted {
                warnings.append(tr("遇到尚未支援的 Codex 項目類型「\(type)」，已以原始 JSON 匯出。", "Found the unsupported Codex item type “\(type)”; it is exported as raw JSON."))
            }
            add(.system, .system, title: tr("未支援的項目：\(type)", "Unsupported item: \(type)"), text: JSONValue.pretty(item),
                style: .code(language: "json"))
        }
    }

    private mutating func consumeSubagentActivity(_ item: [String: Any], itemID: String, date: Date?) {
        guard let threadID = item["agentThreadId"] as? String else { return }
        let info = agents[threadID]
        let path = item["agentPath"] as? String ?? info?.path
        let name = info?.displayName ?? path.map { ($0 as NSString).lastPathComponent } ?? threadID

        if seenAgentThreads.insert(threadID).inserted {
            var attributes: [EntryAttribute] = []
            if let path { attributes.append(EntryAttribute(tr("路徑", "Path"), path)) }
            if let role = info?.role, !role.isEmpty { attributes.append(EntryAttribute(tr("角色", "Role"), role)) }
            attributes.append(EntryAttribute(tr("對話 ID", "Conversation ID"), threadID))
            subagentSlots.append(.init(entryIndex: entries.count, threadID: threadID))
            entries.append(TranscriptEntry(
                id: itemID, timestamp: date, role: .assistant, category: .subagent,
                title: name, text: "", attributes: attributes
            ))
        }

        switch item["kind"] as? String {
        case "completed":
            entries.append(TranscriptEntry(id: "\(itemID)#done", timestamp: date, role: .system, category: .system,
                                           title: tr("子代理完成", "Sub-agent finished"), text: tr("子代理 \(name) 已完成。", "Sub-agent \(name) finished."), textStyle: .plain))
        case "interrupted":
            entries.append(TranscriptEntry(id: "\(itemID)#stop", timestamp: date, role: .system, category: .system,
                                           title: tr("子代理中斷", "Sub-agent interrupted"), text: tr("子代理 \(name) 已中斷。", "Sub-agent \(name) was interrupted."), textStyle: .plain))
        default:
            break
        }
    }

    // MARK: - Field helpers

    /// Heading lines after which Codex places the text the person typed
    /// (both spellings occur in real data).
    static let requestMarkers: Set<String> = ["## My request for Codex:", "## My request:"]
    static let questionReplyTag = "<send_user_message_question_reply>"

    /// The part of a user message the person actually typed, when Codex prepended
    /// IDE context or wrapped an answer to one of its own questions.
    static func requestPreview(_ text: String) -> String? {
        let lines = text.components(separatedBy: "\n")
        if let marker = lines.lastIndex(where: { requestMarkers.contains($0.trimmingCharacters(in: .whitespaces)) }) {
            return lines[(marker + 1)...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if text.hasPrefix(questionReplyTag) {
            let body = text.dropFirst(questionReplyTag.count)
            let json = body.components(separatedBy: "</send_user_message_question_reply>").first ?? ""
            let replies = ((try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [[String: Any]]) ?? []
            let answers = replies.compactMap { $0["answer"] as? String }
            return answers.isEmpty ? nil : tr("（回覆提問）", "(Answers) ") + answers.joined(separator: tr("；", "; "))
        }
        return nil
    }

    static func userText(_ content: Any?) -> String {
        let parts = ((content as? [[String: Any]]) ?? []).compactMap { part -> String? in
            switch part["type"] as? String {
            case "localImage": return tr("[圖片：\(part["path"] as? String ?? "")]", "[Image: \(part["path"] as? String ?? "")]")
            case "image": return tr("[圖片：內嵌圖片，未匯出]", "[Image: embedded image, not exported]")
            default: return part["text"] as? String
            }
        }
        return parts.joined(separator: "\n\n")
    }

    /// Accepts both ["text", ...] and [{"text": ...}, ...].
    static func texts(_ value: Any?) -> [String] {
        ((value as? [Any]) ?? []).compactMap { element in
            if let text = element as? String { return text }
            return (element as? [String: Any])?["text"] as? String
        }.filter { !$0.isEmpty }
    }

    /// Text of MCP-style content arrays; images become a placeholder instead of base64.
    static func contentText(_ value: Any?) -> String {
        ((value as? [[String: Any]]) ?? []).compactMap { part -> String? in
            switch part["type"] as? String {
            case "image", "inputImage": return tr("[圖片]", "[Image]")
            default: return part["text"] as? String
            }
        }.joined(separator: "\n")
    }

    static func changeKind(_ type: String?) -> String {
        switch type {
        case "add": tr("新增", "Add")
        case "update": tr("修改", "Update")
        case "delete": tr("刪除", "Delete")
        default: type ?? tr("未知", "Unknown")
        }
    }

    static func duration(_ milliseconds: Int) -> String {
        milliseconds < 1000 ? tr("\(milliseconds) 毫秒", "\(milliseconds) ms") : String(format: tr("%.1f 秒", "%.1f s"), Double(milliseconds) / 1000)
    }
}
