import Foundation
import Testing
@testable import SessionHistoryCore

/// Tests pick a language with `AppLanguage.$override`, which applies to the current task
/// only, so tests running in parallel still see the default (Traditional Chinese).
@Suite struct LocalizationTests {
    @Test func followsMacLocalizationRules() {
        #expect(AppLanguage.matching(["zh-Hant-TW"]) == .traditionalChinese)
        #expect(AppLanguage.matching(["zh-HK"]) == .traditionalChinese)
        #expect(AppLanguage.matching(["en-GB"]) == .english)
        // Japanese is not available, so the next preferred language wins.
        #expect(AppLanguage.matching(["ja", "zh-Hant-TW", "en"]) == .traditionalChinese)
        // Nothing available: English, as macOS falls back to the development language.
        #expect(AppLanguage.matching(["ja", "fr"]) == .english)
        #expect(AppLanguage.matching([]) == .english)
    }

    @Test func overrideSwitchesTextForThisTaskOnly() {
        #expect(tr("問題", "Question") == "問題")
        AppLanguage.$override.withValue(.english) {
            #expect(tr("問題", "Question") == "Question")
            #expect(MessageBlock.Kind.answer.displayName == "Answer")
        }
        #expect(AppLanguage.current == .traditionalChinese)
    }

    @Test func localeKeepsRegionAndChangesLanguage() {
        #expect(AppLanguage.english.locale.language.languageCode == .english)
        #expect(AppLanguage.traditionalChinese.locale.language.languageCode == .chinese)
        #expect(AppLanguage.traditionalChinese.locale.language.script == .hanTraditional)
    }

    @Test func markdownAndTextUseEnglishLabels() throws {
        try AppLanguage.$override.withValue(.english) {
            let markdown = Fixtures.string(try MarkdownExporter().export(Fixtures.document()))
            #expect(markdown.contains("| Field | Value |"))
            #expect(markdown.contains("| Source | ChatGPT (Codex) |"))
            #expect(markdown.contains("## Question 1"))
            #expect(markdown.contains("**User:**"))
            #expect(markdown.contains("<summary>Output</summary>"))
            // The fixture's attribute name is data and stays as written; the separator is English.
            #expect(markdown.contains("結束碼: `0`"))
            #expect(!markdown.contains("使用者"))

            let text = Fixtures.string(try TextExporter().export(Fixtures.document()))
            #expect(text.hasPrefix("Conversation: "))
            #expect(text.contains("Range: 4 of 4 selected"))
        }
    }

    @Test func parsersLabelEntriesInTheCurrentLanguage() throws {
        let item = #"{"type":"commandExecution","command":"ls","cwd":"/tmp","exitCode":0,"durationMs":1500}"#
        let english = AppLanguage.$override.withValue(.english) { () -> TranscriptEntry? in
            var parser = CodexItemParser(agents: [:])
            parser.consume(itemID: "1", createdAtMs: nil, type: "commandExecution", json: item)
            return parser.result.entries.first
        }
        let entry = try #require(english)
        #expect(entry.title == "Run command")
        #expect(entry.attributes.contains(EntryAttribute("Working directory", "/tmp")))
        #expect(entry.attributes.contains(EntryAttribute("Duration", "1.5 s")))

        var parser = CodexItemParser(agents: [:])
        parser.consume(itemID: "1", createdAtMs: nil, type: "commandExecution", json: item)
        #expect(parser.result.entries.first?.title == "執行指令")
    }
}
