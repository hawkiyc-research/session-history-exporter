import Foundation

/// Result of parsing one Codex thread.
struct CodexParsedThread: Sendable {
    var entries: [TranscriptEntry]
    /// Sub-agent entries whose `children` still have to be loaded from another thread.
    var subagentSlots: [SubagentSlot]
    var warnings: [String]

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
            warnings.append("無法解析 Codex 項目 \(itemID)（類型 \(type)）。")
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
            case "commentary": attributes.append(EntryAttribute("階段", "過程說明"))
            case "final_answer": attributes.append(EntryAttribute("階段", "最終回答"))
            default: break
            }
            add(.assistant, .message, text: item["text"] as? String ?? "", attributes: attributes)

        case "plan":
            add(.assistant, .message, text: "**計畫**\n\n" + (item["text"] as? String ?? ""))

        case "reasoning":
            let parts = Self.texts(item["summary"]) + Self.texts(item["content"])
            let text = parts.joined(separator: "\n\n")
            if !text.isEmpty {
                add(.assistant, .reasoning, title: "推理摘要", text: text, style: .plain)
            }

        case "commandExecution":
            var attributes: [EntryAttribute] = []
            if let cwd = item["cwd"] as? String { attributes.append(EntryAttribute("工作目錄", cwd)) }
            if let status = item["status"] as? String { attributes.append(EntryAttribute("狀態", status)) }
            if let exitCode = item["exitCode"] as? Int { attributes.append(EntryAttribute("結束碼", String(exitCode))) }
            if let duration = item["durationMs"] as? Int { attributes.append(EntryAttribute("耗時", Self.duration(duration))) }
            add(.tool, .toolCall, title: "執行指令", text: item["command"] as? String ?? "",
                style: .code(language: "bash"), output: item["aggregatedOutput"] as? String, attributes: attributes)

        case "fileChange":
            let status = item["status"] as? String
            for (index, change) in ((item["changes"] as? [[String: Any]]) ?? []).enumerated() {
                let kind = change["kind"] as? [String: Any]
                var attributes = [EntryAttribute("類型", Self.changeKind(kind?["type"] as? String))]
                if let movePath = kind?["move_path"] as? String { attributes.append(EntryAttribute("移動至", movePath)) }
                if let status { attributes.append(EntryAttribute("狀態", status)) }
                add(.tool, .fileChange, title: change["path"] as? String ?? "（未知檔案）",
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
            add(.tool, .toolCall, title: "網路搜尋", text: queries.joined(separator: "\n"), style: .plain,
                output: results.isEmpty ? nil : results.joined(separator: "\n"))

        case "mcpToolCall":
            let server = item["server"] as? String ?? "mcp"
            let tool = item["tool"] as? String ?? ""
            var attributes: [EntryAttribute] = []
            if let status = item["status"] as? String { attributes.append(EntryAttribute("狀態", status)) }
            let result = item["result"] as? [String: Any]
            var output = Self.contentText(result?["content"])
            if let structured = result?["structuredContent"], !(structured is NSNull), output.isEmpty {
                output = JSONValue.pretty(structured)
            }
            if let error = item["error"], !(error is NSNull) {
                output += (output.isEmpty ? "" : "\n\n") + "錯誤：" + JSONValue.pretty(error)
            }
            add(.tool, .toolCall, title: "\(server) · \(tool)", text: JSONValue.pretty(item["arguments"]),
                style: .code(language: "json"), output: output.isEmpty ? nil : output, attributes: attributes)

        case "dynamicToolCall":
            let name = [item["namespace"] as? String, item["tool"] as? String].compactMap { $0 }.joined(separator: " · ")
            var attributes: [EntryAttribute] = []
            if let status = item["status"] as? String { attributes.append(EntryAttribute("狀態", status)) }
            if let success = item["success"] as? Bool { attributes.append(EntryAttribute("成功", success ? "是" : "否")) }
            let output = Self.contentText(item["contentItems"])
            add(.tool, .toolCall, title: name, text: JSONValue.pretty(item["arguments"]),
                style: .code(language: "json"), output: output.isEmpty ? nil : output, attributes: attributes)

        case "functionCallOutput":
            add(.tool, .toolCall, title: item["name"] as? String ?? "函式輸出", text: "",
                output: item["output"] as? String)

        case "collabAgentToolCall":
            var attributes: [EntryAttribute] = []
            if let status = item["status"] as? String { attributes.append(EntryAttribute("狀態", status)) }
            if let receivers = item["receiverThreadIds"] as? [String], !receivers.isEmpty {
                attributes.append(EntryAttribute("接收者", receivers.joined(separator: ", ")))
            }
            if let model = item["model"] as? String { attributes.append(EntryAttribute("模型", model)) }
            add(.tool, .toolCall, title: "協作代理 · \(item["tool"] as? String ?? "")",
                text: item["prompt"] as? String ?? "", style: .plain, attributes: attributes)

        case "subAgentActivity":
            consumeSubagentActivity(item, itemID: itemID, date: date)

        case "imageView":
            add(.tool, .toolCall, title: "檢視圖片", text: item["path"] as? String ?? "", style: .plain)

        case "imageGeneration":
            var attributes: [EntryAttribute] = []
            if let path = item["savedPath"] as? String { attributes.append(EntryAttribute("存檔路徑", path)) }
            if let status = item["status"] as? String { attributes.append(EntryAttribute("狀態", status)) }
            // The base64 image in `result` is intentionally not exported.
            add(.tool, .toolCall, title: "產生圖片", text: item["revisedPrompt"] as? String ?? "",
                style: .plain, attributes: attributes)

        case "contextCompaction":
            add(.system, .system, title: "上下文壓縮", text: "對話上下文已壓縮，較早的內容由模型摘要取代。", style: .plain)

        case "sleep":
            let duration = (item["durationMs"] as? Int).map(Self.duration) ?? ""
            add(.system, .system, title: "等待", text: "等待 \(duration)", style: .plain)

        default:
            if reportedUnknownTypes.insert(type).inserted {
                warnings.append("遇到尚未支援的 Codex 項目類型「\(type)」，已以原始 JSON 匯出。")
            }
            add(.system, .system, title: "未支援的項目：\(type)", text: JSONValue.pretty(item),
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
            if let path { attributes.append(EntryAttribute("路徑", path)) }
            if let role = info?.role, !role.isEmpty { attributes.append(EntryAttribute("角色", role)) }
            attributes.append(EntryAttribute("對話 ID", threadID))
            subagentSlots.append(.init(entryIndex: entries.count, threadID: threadID))
            entries.append(TranscriptEntry(
                id: itemID, timestamp: date, role: .assistant, category: .subagent,
                title: name, text: "", attributes: attributes
            ))
        }

        switch item["kind"] as? String {
        case "completed":
            entries.append(TranscriptEntry(id: "\(itemID)#done", timestamp: date, role: .system, category: .system,
                                           title: "子代理完成", text: "子代理 \(name) 已完成。", textStyle: .plain))
        case "interrupted":
            entries.append(TranscriptEntry(id: "\(itemID)#stop", timestamp: date, role: .system, category: .system,
                                           title: "子代理中斷", text: "子代理 \(name) 已中斷。", textStyle: .plain))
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
            return answers.isEmpty ? nil : "（回覆提問）" + answers.joined(separator: "；")
        }
        return nil
    }

    static func userText(_ content: Any?) -> String {
        let parts = ((content as? [[String: Any]]) ?? []).compactMap { part -> String? in
            switch part["type"] as? String {
            case "localImage": return "[圖片：\(part["path"] as? String ?? "")]"
            case "image": return "[圖片：內嵌圖片，未匯出]"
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
            case "image", "inputImage": return "[圖片]"
            default: return part["text"] as? String
            }
        }.joined(separator: "\n")
    }

    static func changeKind(_ type: String?) -> String {
        switch type {
        case "add": "新增"
        case "update": "修改"
        case "delete": "刪除"
        default: type ?? "未知"
        }
    }

    static func duration(_ milliseconds: Int) -> String {
        milliseconds < 1000 ? "\(milliseconds) 毫秒" : String(format: "%.1f 秒", Double(milliseconds) / 1000)
    }
}
