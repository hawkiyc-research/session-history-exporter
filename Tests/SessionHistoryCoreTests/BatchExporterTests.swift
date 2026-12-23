import Foundation
import Testing
@testable import SessionHistoryCore

private struct BatchFixture: SessionSource {
    let kind = SourceKind.codex
    let rootDescription = "fixture"
    var count = 5
    var failingID: String?
    var large = false
    var sessions: [SessionSummary] {
        (0..<count).map { index in
            SessionSummary(source: kind, sessionID: "\(index)", title: "Chat, \(index)",
                           workspace: index == 0 ? nil : "/a/repo", locator: .codex(threadID: "\(index)"))
        }
    }

    func listSessions() async throws -> [SessionSummary] { sessions }

    func loadTranscript(for session: SessionSummary) async throws -> Transcript {
        if session.sessionID == failingID { throw SourceError.wrongLocator }
        if session.sessionID == "0" { try await Task.sleep(for: .milliseconds(10)) }
        var entries = Fixtures.entries
        if large {
            let megabytes = session.sessionID == "0" ? 120 : 6
            entries[2].output = String(repeating: "A", count: megabytes << 20)
        }
        return Transcript(session: session, entries: entries, warnings: session.sessionID == "1" ? ["notice"] : [])
    }
}

@Suite struct BatchExporterTests {
    @Test(arguments: ExportFormat.allCases)
    func exportsEveryEntryIncludingSubagentsInOrder(_ format: ExportFormat) async throws {
        let directory = try TestDirectory.make(prefix: "batch")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("out." + format.fileExtension)
        let source = BatchFixture()
        let count = try await BatchExporter.write(source.sessions, from: source, to: url, format: format,
                                                  exportedAt: FileNameTests.date, parallelism: .init(workerCount: 2))
        #expect(count == 1)
        let data = try Data(contentsOf: url)
        let text = Fixtures.string(data)
        #expect(text.contains("notice"))
        #expect(text.contains("headless") && text.contains("repo"))
        for value in ["第一個問題", "第二個回答", "先想一想", "子代理推理", "file.txt", "+new"] {
            #expect(text.components(separatedBy: value).count == source.count + 1)
        }
        let positions = try source.sessions.map { session in try #require(text.range(of: session.title)).lowerBound }
        #expect(positions == positions.sorted())
        switch format {
        case .json:
            let objects = try #require(try JSONSerialization.jsonObject(with: data) as? [[String: Any]])
            #expect(objects.compactMap { $0["session_id"] as? String } == source.sessions.map(\.sessionID))
            #expect(objects.allSatisfy { ($0["blocks"] as? [Any])?.count == 4 })
            #expect(objects.allSatisfy { $0["max_output_characters"] == nil })
        case .csv:
            #expect(data.starts(with: CSVExporter.batchHeader))
            #expect(text.components(separatedBy: "\u{FEFF}").count == 2)
            #expect(text.components(separatedBy: "block_index,block_kind").count == 2)
            #expect(text.contains("codex,repo,3,\"Chat, 3\",/a/repo,,3,answer,2,1,Reviewer,"))
            #expect(ExportRobustnessTests.csvRecordCount(text) == 1 + source.count * (Fixtures.entries.count + 3))
        case .markdown:
            #expect(text.components(separatedBy: "# Chat, ").count == source.count + 1)
        case .text:
            #expect(text.components(separatedBy: "對話紀錄：Chat, ").count == source.count + 1)
        }
    }

    @Test func failureAndCancellationLeaveExistingFileUntouched() async throws {
        let directory = try TestDirectory.make(prefix: "batch-errors")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("existing.md")
        try Data("original".utf8).write(to: url)
        let source = BatchFixture(failingID: "4")
        await #expect(throws: SourceError.self) {
            _ = try await BatchExporter.write(source.sessions, from: source, to: url, format: .markdown,
                                               exportedAt: Date(), parallelism: .init(workerCount: 2))
        }
        let task = Task {
            try await BatchExporter.write(source.sessions, from: source, to: url, format: .markdown,
                                          exportedAt: Date()) { _ in withUnsafeCurrentTask { $0?.cancel() } }
        }
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        #expect(try Data(contentsOf: url) == Data("original".utf8))
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["existing.md"])
    }

    @Test func rejectsOtherAppsBeforeCreatingAFile() async throws {
        let source = BatchFixture()
        let other = SessionSummary(source: .claudeCode, sessionID: "0", title: "other", locator: .claudeCode(transcriptPaths: []))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        await #expect(throws: SourceError.self) {
            _ = try await BatchExporter.write(source.sessions + [other], from: source, to: url,
                                               format: .markdown, exportedAt: Date())
        }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func limitsWorkerMemoryAndRespectsOverrides() {
        let config = ParallelismConfig(workerCount: 16)
        #expect(config.batchWidth(availableBytes: 0) == 1)
        #expect(config.batchWidth(availableBytes: 4 << 30) == 2)
        #expect(config.batchWidth(availableBytes: 64 << 30) == ParallelismConfig.maxConcurrentReaders)
        #expect(ParallelismConfig(workerCount: 1).batchWidth(availableBytes: 64 << 30) == 1)
    }

    /// Opt in to a 420 MiB export without reading any private conversations.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SESSION_EXPORTER_STRESS_TEST"] == "1"))
    func largeBatch() async throws {
        let directory = try TestDirectory.make(prefix: "batch-stress")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("large.json")
        let source = BatchFixture(count: 51, large: true)
        let config = ParallelismConfig.current()
        let width = config.batchWidth()
        _ = try await BatchExporter.write(source.sessions, from: source, to: url, format: .json,
                                          exportedAt: Date(), parallelism: config)
        let size = try #require(try url.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        print("Conversations: \(source.count), initial worker limit: \(width), bytes: \(size), peak RSS: \(usage.ru_maxrss)")
        #expect(size > 420 << 20)
    }
}
