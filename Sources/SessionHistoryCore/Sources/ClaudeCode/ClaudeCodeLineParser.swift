import Foundation

/// Where the conversation of one Claude Code sub-agent is stored.
struct ClaudeSubagentFile: Sendable {
    let path: String
    var agentType: String?
    var description: String?
    /// Lines of `path` that belong to the sub-agent; nil when the whole file does.
    var lines: [LineRange]?
}

/// The sub-agents of a conversation, by what can identify the tool call that started them.
/// See `ClaudeCodeSource.subagentIndex` for the file layouts.
struct ClaudeSubagentIndex: Sendable {
    /// `toolUseId` of the `.meta.json` file.
    var byToolUseID: [String: ClaudeSubagentFile] = [:]
    /// Agent id in the file name; the tool result repeats it.
    var byAgentID: [String: ClaudeSubagentFile] = [:]
    /// Task text, for sub-agents stored inside the main transcript. Equal tasks in the order they started.
    var byPrompt: [String: [ClaudeSubagentFile]] = [:]
}

/// Result of parsing one transcript (main session or sub-agent).
struct ClaudeParsedTranscript: Sendable {
    var entries: [TranscriptEntry]
    var subagentSlots: [Slot]
    var warnings: [String]

    struct Slot: Sendable {
        let entryIndex: Int
        let file: ClaudeSubagentFile
    }
}

/// Converts Claude Code JSONL records (already ordered along the conversation) into entries.
///
/// Record kinds handled (verified with Claude Code 2.1.x, CLI and desktop app):
///   user        typed prompts, "!" shell commands, tool results, compaction summaries,
///               notifications injected by the app (origin.kind = task-notification / peer)
///   assistant   one content block per line: text, thinking, tool_use
///   system      compact_boundary, api_error, informational, local_command
///   attachment  only `queued_command`: a prompt sent while Claude was busy is stored here,
///               not as a user line
struct ClaudeCodeLineParser {
    private var subagents: ClaudeSubagentIndex

    private var entries: [TranscriptEntry] = []
    private var slots: [ClaudeParsedTranscript.Slot] = []
    private var warnings: [String] = []
    /// tool_use id → index of the entry that receives the tool result.
    private var toolEntries: [String: Int] = [:]

    init(subagents: ClaudeSubagentIndex = ClaudeSubagentIndex()) {
        self.subagents = subagents
    }

    /// Sub-agents stored inside the main transcript whose tool call was not found.
    var unlinkedInlineSubagents: Int { subagents.byPrompt.values.reduce(0) { $0 + $1.count } }

    var result: ClaudeParsedTranscript {
        ClaudeParsedTranscript(entries: entries, subagentSlots: slots, warnings: warnings)
    }

    mutating func consume(_ line: [String: Any]) {
        let uuid = line["uuid"] as? String ?? UUID().uuidString
        let date = (line["timestamp"] as? String).flatMap(TextHelpers.parseISODate)
        switch line["type"] as? String {
        case "user": consumeUser(line, uuid: uuid, date: date)
        case "assistant": consumeAssistant(line, uuid: uuid, date: date)
        case "system": consumeSystem(line, uuid: uuid, date: date)
        case "attachment": consumeAttachment(line, uuid: uuid, date: date)
        default: break
        }
    }

    // MARK: - User lines

    private mutating func consumeUser(_ line: [String: Any], uuid: String, date: Date?) {
        if line["isMeta"] as? Bool == true { return } // caveats and image notes the app adds for the model
        let message = line["message"] as? [String: Any] ?? [:]
        let content = message["content"]

        if line["isCompactSummary"] as? Bool == true {
            let summary = Self.stripSystemReminders(Self.plainText(content)).trimmingCharacters(in: .whitespacesAndNewlines)
            addSystem(uuid, date, title: tr("對話壓縮摘要", "Conversation compaction summary"), text: summary)
            return
        }

        var textParts: [String] = []
        var imageCount = 0
        if let blocks = content as? [[String: Any]] {
            for block in blocks {
                switch block["type"] as? String {
                case "tool_result": applyToolResult(block, line: line)
                case "text": textParts.append(block["text"] as? String ?? "")
                case "image": imageCount += 1
                default: break
                }
            }
        } else if let text = content as? String {
            textParts.append(text)
        }
        let origin = (line["origin"] as? [String: Any])?["kind"] as? String
        consumePrompt(textParts: textParts, imageCount: imageCount, origin: origin, uuid: uuid, date: date)
    }

    /// Shared by user lines and queued prompts.
    private mutating func consumePrompt(textParts: [String], imageCount: Int, origin: String?, uuid: String, date: Date?) {
        let raw = textParts.joined(separator: "\n\n")
        let cleaned = Self.stripSystemReminders(raw).trimmingCharacters(in: .whitespacesAndNewlines)

        switch origin {
        case "task-notification":
            addSystem(uuid, date, title: tr("背景工作通知", "Background task notification"), text: cleaned, style: .code(language: "xml"))
            return
        case "peer":
            addSystem(uuid, date, title: tr("其他對話或子代理傳來的訊息", "Message from another conversation or sub-agent"), text: cleaned)
            return
        default:
            break
        }

        if cleaned.isEmpty && imageCount == 0 {
            // Only injected reminders. From the user they are context for the model; from the app
            // (no human origin) they report events such as a side session finishing.
            let reminder = Self.reminderText(raw)
            if origin != "human", !reminder.isEmpty {
                addSystem(uuid, date, title: tr("系統提醒", "System reminder"), text: reminder)
            }
            return
        }

        if cleaned.hasPrefix("<bash-input>") {
            let command = Self.tag("bash-input", in: cleaned) ?? cleaned
            let output = [Self.tag("bash-stdout", in: cleaned), Self.tag("bash-stderr", in: cleaned)]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
            entries.append(TranscriptEntry(
                id: uuid, timestamp: date, role: .user, category: .message,
                text: command, textStyle: .code(language: "bash"),
                output: output.isEmpty ? nil : output,
                attributes: [EntryAttribute(tr("類型", "Type"), tr("使用者在終端機執行的指令", "Command the user ran in the terminal"))],
                preview: "$ " + (command.split(whereSeparator: \.isNewline).first.map(String.init) ?? command)
            ))
            return
        }
        if cleaned.hasPrefix("<command-name>") {
            let name = Self.tag("command-name", in: cleaned) ?? ""
            let args = Self.tag("command-args", in: cleaned) ?? ""
            addSystem(uuid, date, title: tr("指令：\(name)", "Command: \(name)"), text: args)
            return
        }
        if cleaned.hasPrefix("<local-command-stdout>") {
            addSystem(uuid, date, title: tr("指令輸出", "Command output"), text: Self.tag("local-command-stdout", in: cleaned) ?? cleaned)
            return
        }
        if cleaned.hasPrefix("<local-command-caveat>") { return }
        if cleaned.hasPrefix("[Request interrupted by user") {
            addSystem(uuid, date, title: tr("使用者中斷", "Interrupted by user"), text: cleaned)
            return
        }
        if cleaned.hasPrefix("<task-notification>") {
            addSystem(uuid, date, title: tr("背景工作通知", "Background task notification"), text: cleaned, style: .code(language: "xml"))
            return
        }
        if cleaned.hasPrefix("<side-sessions-event") {
            // The desktop app reports that a session started from this one finished a turn.
            addSystem(uuid, date, title: tr("其他對話的狀態通知", "Status notification from another conversation"), text: cleaned, style: .code(language: "xml"))
            return
        }
        if cleaned.hasPrefix("<cross-session-message") || cleaned.hasPrefix("<agent-message") {
            addSystem(uuid, date, title: tr("其他對話或子代理傳來的訊息", "Message from another conversation or sub-agent"), text: cleaned)
            return
        }

        var text = Self.convertPastedContent(cleaned)
        if imageCount > 0 {
            let images = Array(repeating: tr("[圖片：內嵌圖片，未匯出]", "[Image: embedded image, not exported]"), count: imageCount).joined(separator: "\n")
            text = text.isEmpty ? images : text + "\n\n" + images
        }
        entries.append(TranscriptEntry(id: uuid, timestamp: date, role: .user, category: .message, text: text,
                                       preview: Self.pastedPreview(cleaned)))
    }

    private mutating func applyToolResult(_ block: [String: Any], line: [String: Any]) {
        guard let id = block["tool_use_id"] as? String, let index = toolEntries[id] else { return }
        var output = Self.plainText(block["content"])
        let structured = line["toolUseResult"] as? [String: Any]

        if let structured {
            // Shell results carry stdout / stderr separately.
            if let stdout = structured["stdout"] as? String {
                let stderr = structured["stderr"] as? String ?? ""
                output = [stdout, stderr].filter { !$0.isEmpty }.joined(separator: "\n")
            }
            // Edits carry the applied patch; it is a better "text" than the tool input.
            if entries[index].category == .fileChange,
               let patch = structured["structuredPatch"] as? [[String: Any]], !patch.isEmpty {
                entries[index].text = Self.unifiedDiff(patch)
                entries[index].textStyle = .code(language: "diff")
            }
            if entries[index].category == .fileChange, let kind = structured["type"] as? String {
                let label = kind == "create" ? tr("新增", "Add") : (kind == "update" ? tr("修改", "Update") : kind)
                entries[index].attributes.removeAll { $0.key == tr("類型", "Type") }
                entries[index].attributes.insert(EntryAttribute(tr("類型", "Type"), label), at: 0)
            }
        }
        if block["is_error"] as? Bool == true {
            entries[index].attributes.append(EntryAttribute(tr("狀態", "Status"), tr("錯誤", "Error")))
        }
        if entries[index].category == .subagent {
            // A sub-agent's result repeats its last message, which is already in its children.
            if slots.contains(where: { $0.entryIndex == index }) { return }
            // Without a `.meta.json` file only the result tells which sub-agent the call started.
            if let agentID = structured?["agentId"] as? String, let file = subagents.byAgentID[agentID] {
                slots.append(ClaudeParsedTranscript.Slot(entryIndex: index, file: file))
                return
            }
        }
        if !output.isEmpty { entries[index].output = output }
    }

    // MARK: - Assistant lines

    private mutating func consumeAssistant(_ line: [String: Any], uuid: String, date: Date?) {
        let message = line["message"] as? [String: Any] ?? [:]
        let blocks = message["content"] as? [[String: Any]] ?? []
        if line["isApiErrorMessage"] as? Bool == true {
            addSystem(uuid, date, title: tr("API 錯誤", "API error"), text: Self.plainText(blocks))
            return
        }
        let start = entries.count
        for (offset, block) in blocks.enumerated() {
            let id = blocks.count == 1 ? uuid : "\(uuid)#\(offset)"
            switch block["type"] as? String {
            case "text":
                let text = block["text"] as? String ?? ""
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    entries.append(TranscriptEntry(id: id, timestamp: date, role: .assistant, category: .message, text: text))
                }
            case "thinking":
                // Recent versions often store only a signature; empty thinking is skipped.
                let text = block["thinking"] as? String ?? ""
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    entries.append(TranscriptEntry(id: id, timestamp: date, role: .assistant, category: .reasoning, text: text, textStyle: .plain))
                }
            case "tool_use":
                addToolUse(block, id: id, date: date)
            default:
                break
            }
        }
        // Content offsets can change when a reply gains or loses a thinking block.
        if blocks.count > 1 {
            for index in start..<entries.count { entries[index].sourceMessageID = uuid }
        }
    }

    private mutating func addToolUse(_ block: [String: Any], id: String, date: Date?) {
        let name = block["name"] as? String ?? tr("工具", "Tool")
        let toolID = block["id"] as? String ?? id
        let input = block["input"] as? [String: Any] ?? [:]
        func string(_ key: String) -> String? { input[key] as? String }

        var entry: TranscriptEntry
        switch name {
        case "Bash":
            var attributes: [EntryAttribute] = []
            if let description = string("description"), !description.isEmpty { attributes.append(EntryAttribute(tr("說明", "Description"), description)) }
            if input["run_in_background"] as? Bool == true { attributes.append(EntryAttribute(tr("背景執行", "Runs in background"), tr("是", "Yes"))) }
            entry = TranscriptEntry(id: id, timestamp: date, role: .tool, category: .toolCall, title: tr("執行指令", "Run command"),
                                    text: string("command") ?? "", textStyle: .code(language: "bash"), attributes: attributes)
        case "Edit", "MultiEdit":
            let edits = name == "Edit" ? [input] : (input["edits"] as? [[String: Any]] ?? [])
            let diff = edits.map { TextHelpers.simpleDiff(old: $0["old_string"] as? String ?? "", new: $0["new_string"] as? String ?? "") }
                .joined(separator: "\n")
            entry = TranscriptEntry(id: id, timestamp: date, role: .tool, category: .fileChange,
                                    title: string("file_path") ?? "", text: diff, textStyle: .code(language: "diff"),
                                    attributes: [EntryAttribute(tr("類型", "Type"), tr("修改", "Update"))])
        case "Write":
            entry = TranscriptEntry(id: id, timestamp: date, role: .tool, category: .fileChange,
                                    title: string("file_path") ?? "", text: string("content") ?? "",
                                    textStyle: .code(language: TextHelpers.language(forPath: string("file_path") ?? "")),
                                    attributes: [EntryAttribute(tr("類型", "Type"), tr("寫入", "Write"))])
        case "NotebookEdit":
            entry = TranscriptEntry(id: id, timestamp: date, role: .tool, category: .fileChange,
                                    title: string("notebook_path") ?? "", text: string("new_source") ?? "",
                                    textStyle: .code(language: "python"),
                                    attributes: [EntryAttribute(tr("類型", "Type"), string("edit_mode") ?? tr("修改", "Update"))])
        case "Read":
            var detail = string("file_path") ?? ""
            if let offset = input["offset"] {
                detail += input["limit"].map { tr("（從第 \(offset) 行起，共 \($0) 行）", " (from line \(offset), \($0) lines)") }
                    ?? tr("（從第 \(offset) 行起）", " (from line \(offset))")
            }
            entry = TranscriptEntry(id: id, timestamp: date, role: .tool, category: .toolCall, title: tr("讀取檔案", "Read file"),
                                    text: detail, textStyle: .plain)
        case "WebSearch":
            entry = TranscriptEntry(id: id, timestamp: date, role: .tool, category: .toolCall, title: tr("網路搜尋", "Web search"),
                                    text: string("query") ?? JSONValue.pretty(input), textStyle: .plain)
        case "WebFetch":
            let text = [string("url"), string("prompt")].compactMap { $0 }.joined(separator: "\n")
            entry = TranscriptEntry(id: id, timestamp: date, role: .tool, category: .toolCall, title: tr("讀取網頁", "Fetch web page"),
                                    text: text, textStyle: .plain)
        case "Agent", "Task":
            var file = subagents.byToolUseID[toolID]
            if file == nil, let prompt = string("prompt")?.trimmingCharacters(in: .whitespacesAndNewlines),
               let inline = subagents.byPrompt[prompt], !inline.isEmpty {
                file = subagents.byPrompt[prompt]?.removeFirst()
            }
            var attributes: [EntryAttribute] = []
            if let type = string("subagent_type") ?? file?.agentType { attributes.append(EntryAttribute(tr("代理類型", "Agent type"), type)) }
            entry = TranscriptEntry(id: id, timestamp: date, role: .tool, category: .subagent,
                                    title: string("description") ?? file?.description ?? tr("子代理", "Sub-agent"),
                                    text: string("prompt") ?? "", textStyle: .plain, attributes: attributes)
            if let file {
                slots.append(ClaudeParsedTranscript.Slot(entryIndex: entries.count, file: file))
            }
        default:
            entry = TranscriptEntry(id: id, timestamp: date, role: .tool, category: .toolCall, title: name,
                                    text: input.isEmpty ? "" : JSONValue.pretty(input), textStyle: .code(language: "json"))
        }
        toolEntries[toolID] = entries.count
        entries.append(entry)
    }

    // MARK: - System and attachment lines

    private mutating func consumeSystem(_ line: [String: Any], uuid: String, date: Date?) {
        let content = line["content"] as? String ?? ""
        switch line["subtype"] as? String {
        case "compact_boundary":
            var attributes: [EntryAttribute] = []
            if let metadata = line["compactMetadata"] as? [String: Any] {
                if let trigger = metadata["trigger"] as? String { attributes.append(EntryAttribute(tr("觸發方式", "Trigger"), trigger == "auto" ? tr("自動", "Automatic") : trigger)) }
                if let tokens = metadata["preTokens"] { attributes.append(EntryAttribute(tr("壓縮前 tokens", "Tokens before compaction"), "\(tokens)")) }
            }
            entries.append(TranscriptEntry(id: uuid, timestamp: date, role: .system, category: .system,
                                           title: tr("對話已壓縮", "Conversation compacted"), text: "", textStyle: .plain, attributes: attributes))
        case "api_error":
            let error = line["error"] as? [String: Any]
            let text = error?["formatted"] as? String ?? error?["message"] as? String ?? content
            addSystem(uuid, date, title: tr("API 錯誤", "API error"), text: text)
        case "informational":
            addSystem(uuid, date, title: tr("系統提示", "Notice"), text: content)
        case "local_command":
            let command = (line["commandRun"] as? [String: Any])?["command"] as? String
            let text = Self.tag("local-command-stdout", in: content) ?? content
            addSystem(uuid, date, title: command.map { tr("本機指令：\($0)", "Local command: \($0)") } ?? tr("本機指令", "Local command"), text: text)
        default:
            break // hook summaries and similar bookkeeping
        }
    }

    private mutating func consumeAttachment(_ line: [String: Any], uuid: String, date: Date?) {
        guard let attachment = line["attachment"] as? [String: Any],
              attachment["type"] as? String == "queued_command" else { return }
        let origin = (attachment["origin"] as? [String: Any])?["kind"] as? String
            ?? (attachment["commandMode"] as? String == "task-notification" ? "task-notification" : nil)
        var parts: [String] = []
        var images = 0
        if let prompt = attachment["prompt"] as? String {
            parts.append(prompt)
        } else if let blocks = attachment["prompt"] as? [[String: Any]] {
            for block in blocks {
                if block["type"] as? String == "text" { parts.append(block["text"] as? String ?? "") }
                if block["type"] as? String == "image" { images += 1 }
            }
        }
        let stamp = (attachment["timestamp"] as? String).flatMap(TextHelpers.parseISODate) ?? date
        consumePrompt(textParts: parts, imageCount: images, origin: origin, uuid: uuid, date: stamp)
    }

    private mutating func addSystem(_ id: String, _ date: Date?, title: String, text: String, style: TextStyle = .plain) {
        entries.append(TranscriptEntry(id: id, timestamp: date, role: .system, category: .system,
                                       title: title, text: text, textStyle: style))
    }

    // MARK: - Text helpers

    private static let reminderPattern = try! NSRegularExpression(
        pattern: "<system-reminder>[\\s\\S]*?</system-reminder>", options: [])

    static func stripSystemReminders(_ text: String) -> String {
        guard text.contains("<system-reminder>") else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return reminderPattern.stringByReplacingMatches(in: text, range: range, withTemplate: "")
    }

    /// Inner text of all system reminders in `text`.
    static func reminderText(_ text: String) -> String {
        let range = NSRange(text.startIndex..., in: text)
        return reminderPattern.matches(in: text, range: range).compactMap { match in
            Range(match.range, in: text).map {
                String(text[$0])
                    .replacingOccurrences(of: "<system-reminder>", with: "")
                    .replacingOccurrences(of: "</system-reminder>", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }.joined(separator: "\n\n")
    }

    /// Content of the first `<name>…</name>` element.
    static func tag(_ name: String, in text: String) -> String? {
        guard let open = text.range(of: "<\(name)>") else { return nil }
        let rest = text[open.upperBound...]
        let end = rest.range(of: "</\(name)>")?.lowerBound ?? rest.endIndex
        return String(rest[..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `<pasted_content id="…">…</pasted_content id="…">` becomes labelled plain text.
    /// (The desktop app repeats the id on the closing tag.)
    static func convertPastedContent(_ text: String) -> String {
        guard text.contains("<pasted_content") else { return text }
        return text
            .replacingOccurrences(of: "<pasted_content[^>]*>", with: tr("［貼上的內容］\n", "[Pasted content]\n"), options: .regularExpression)
            .replacingOccurrences(of: "</pasted_content[^>]*>", with: tr("\n［貼上的內容結束］", "\n[End of pasted content]"), options: .regularExpression)
    }

    /// One-line preview of a prompt with pasted content: the typed words if any, otherwise the
    /// first line of what was pasted. `nil` when nothing was pasted (the default preview applies).
    static func pastedPreview(_ text: String) -> String? {
        guard text.contains("<pasted_content") else { return nil }
        let typed = text.replacingOccurrences(of: "<pasted_content[^>]*>[\\s\\S]*?</pasted_content[^>]*>", with: "",
                                              options: .regularExpression)
        if let line = firstNonEmptyLine(typed) { return line }
        let pasted = text.replacingOccurrences(of: "</?pasted_content[^>]*>", with: "\n", options: .regularExpression)
        return tr("［貼上］", "[Pasted] ") + (firstNonEmptyLine(pasted) ?? "")
    }

    static func firstNonEmptyLine(_ text: String) -> String? {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
    }

    /// Text of a string or a list of content blocks; images become placeholders.
    static func plainText(_ content: Any?) -> String {
        if let text = content as? String { return text }
        guard let blocks = content as? [[String: Any]] else { return "" }
        return blocks.compactMap { block -> String? in
            switch block["type"] as? String {
            case "text": return block["text"] as? String
            case "image": return tr("[圖片]", "[Image]")
            default: return nil
            }
        }.joined(separator: "\n")
    }

    /// Unified diff text from Claude Code's `structuredPatch` hunks.
    static func unifiedDiff(_ hunks: [[String: Any]]) -> String {
        hunks.map { hunk in
            let header = "@@ -\(hunk["oldStart"] ?? 0),\(hunk["oldLines"] ?? 0) +\(hunk["newStart"] ?? 0),\(hunk["newLines"] ?? 0) @@"
            let lines = hunk["lines"] as? [String] ?? []
            return ([header] + lines).joined(separator: "\n")
        }.joined(separator: "\n")
    }
}
