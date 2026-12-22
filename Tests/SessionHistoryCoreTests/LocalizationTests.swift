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
        #expect(AppLanguage.matching(["es-MX"]) == .spanish)
        #expect(AppLanguage.matching(["de-AT"]) == .german)
        #expect(AppLanguage.matching(["fr-CA"]) == .french)
        #expect(AppLanguage.matching(["ja-JP"]) == .japanese)
        #expect(AppLanguage.matching(["ko-KR"]) == .korean)
        // Italian is not available, so the next preferred language wins.
        #expect(AppLanguage.matching(["it", "zh-Hant-TW", "en"]) == .traditionalChinese)
        // Nothing available: English, as macOS falls back to the development language.
        #expect(AppLanguage.matching(["it", "pt-BR"]) == .english)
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

    @Test(arguments: [
        (AppLanguage.spanish, "Pregunta", "2 de 5 seleccionados"),
        (.german, "Frage", "2 von 5 ausgewählt"),
        (.french, "Question", "2 sur 5 sélectionnés"),
        (.japanese, "質問", "5件中2件を選択"), // the values change places
        (.korean, "질문", "5개 중 2개 선택"),
    ])
    func looksUpTranslations(language: AppLanguage, question: String, selected: String) {
        AppLanguage.$override.withValue(language) {
            #expect(tr("問題", "Question") == question)
            #expect(tr("已選 \(2) / \(5) 則", "\(2) of \(5) selected") == selected)
            // No row in the table: English instead of an empty text.
            #expect(tr("沒有翻譯 \(1)", "Not translated \(1)") == "Not translated 1")
        }
    }

    @Test func insertedValuesAreNotTreatedAsPlaceholders() {
        AppLanguage.$override.withValue(.japanese) {
            #expect(tr("", "\("{2}") of \("{x}") selected") == "{x}件中{2}件を選択")
        }
    }

    /// Finds texts that were added or changed without their translations.
    @Test func everyTextInTheCodeIsTranslated() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Sources").standardizedFileURL
        let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        let used = try Set(files.flatMap { SourceTexts.englishKeys(in: try String(contentsOf: $0, encoding: .utf8)) })
        #expect(used.count > 200)
        #expect(used.subtracting(Translations.table.keys).sorted() == [], "add these to Translations.table")
        #expect(Set(Translations.table.keys).subtracting(used).sorted() == [], "no longer used, remove from Translations.table")
    }

    /// A lost `{1}`, line break or Markdown mark would drop a value or break the export.
    @Test func translationsKeepPlaceholdersAndMarkup() {
        func shape(_ text: String) -> [String] {
            text.matches(of: /\{\d\}|%\.1f|[\n|*`<]/).map { String($0.output) }.sorted()
        }
        for (key, translation) in Translations.table {
            for text in [translation.es, translation.de, translation.fr, translation.ja, translation.ko] {
                #expect(!text.isEmpty)
                #expect(shape(text) == shape(key), "\(key) → \(text)")
            }
        }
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

/// Reads the English texts of all `tr(…, …)` calls out of Swift source code, in the form
/// `Translations.table` uses as keys.
private enum SourceTexts {
    static func englishKeys(in source: String) -> [String] {
        source.matches(of: /(?:^|[^A-Za-z0-9_.])tr\(\s*(?=")/).compactMap { call in
            var rest = source[call.range.upperBound...]
            _ = literal(&rest) // Chinese
            guard let comma = rest.prefixMatch(of: /\s*,\s*/) else { return nil }
            rest = rest[comma.range.upperBound...]
            return literal(&rest)
        }
    }

    /// Consumes one string literal; interpolations become `{1}`, `{2}`, …
    private static func literal(_ rest: inout Substring) -> String {
        var text = ""
        var count = 0
        rest.removeFirst()
        while let character = rest.popFirst(), character != "\"" {
            guard character == "\\", let escaped = rest.popFirst() else {
                text.append(character)
                continue
            }
            switch escaped {
            case "(":
                skipInterpolation(&rest)
                count += 1
                text += "{\(count)}"
            case "n": text.append("\n")
            default: text.append(escaped)
            }
        }
        return text
    }

    private static func skipInterpolation(_ rest: inout Substring) {
        var depth = 1
        while depth > 0, let character = rest.first {
            if character == "\"" {
                _ = literal(&rest)
                continue
            }
            rest.removeFirst()
            depth += character == "(" ? 1 : character == ")" ? -1 : 0
        }
    }
}
