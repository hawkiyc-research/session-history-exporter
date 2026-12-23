import Darwin
import Foundation

/// Writes one ordered file. Only a bounded group of conversations is resident at
/// a time. A slow first reader cannot cause later groups to accumulate in RAM.
public enum BatchExporter {
    /// Returns the number of conversations with reader warnings. The warnings
    /// themselves stay with the affected conversation in all four formats.
    public static func write(
        _ sessions: [SessionSummary], from source: any SessionSource, to destination: URL,
        format: ExportFormat, exportedAt: Date, parallelism: ParallelismConfig = .current(),
        progress: @Sendable (Int) async -> Void = { _ in }
    ) async throws -> Int {
        guard sessions.count > 1, sessions.allSatisfy({ $0.source == source.kind }) else {
            throw SourceError.wrongLocator
        }
        try Task.checkCancellation()
        let reader = try source.makeBatchReader()
        let language = AppLanguage.current
        let file = try StagedExport(destination: destination)
        try file.write(format.batchHeader)
        var start = 0
        var warnings = 0
        while start < sessions.count {
            try Task.checkCancellation()
            let width = parallelism.batchWidth()
            let end = min(start + width, sessions.count)
            let batch = Array(sessions[start..<end])
            let results = try await concurrentMap(batch, limit: width) { session in
                try await AppLanguage.$override.withValue(language) {
                    try await ParallelismConfig.$readingBatch.withValue(true) {
                        try await render(session, using: reader, format: format, exportedAt: exportedAt)
                    }
                }
            }
            for (data, warned) in results {
                try Task.checkCancellation()
                if start > 0 { try file.write(format.batchSeparator) }
                try file.write(data)
                if warned { warnings += 1 }
                start += 1
                await progress(start)
            }
        }
        try Task.checkCancellation()
        try file.write(format.batchFooter)
        try file.commit()
        return warnings
    }

    private static func render(_ session: SessionSummary, using reader: TranscriptReader,
                               format: ExportFormat, exportedAt: Date) async throws -> (Data, Bool) {
        do {
            try Task.checkCancellation()
            let transcript = try await reader(session)
            try Task.checkCancellation()
            let document = ExportDocument(complete: transcript, format: format, exportedAt: exportedAt)
            let data = try autoreleasepool {
                if format == .csv { return try CSVExporter().batchRows(document) }
                return try Exporters.exporter(for: format).export(document)
            }
            return (data, !transcript.warnings.isEmpty)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw SourceError.readFailed(detail: "\(session.title) — \(error.localizedDescription)")
        }
    }
}

private extension ExportFormat {
    var batchHeader: Data {
        switch self {
        case .csv: CSVExporter.batchHeader
        case .json: Data("[\n".utf8)
        case .text, .markdown: Data()
        }
    }

    var batchSeparator: Data {
        switch self {
        case .csv: Data()
        case .json: Data(",\n".utf8)
        case .markdown: Data("\n---\n\n".utf8)
        case .text: Data(("\n" + String(repeating: "=", count: 60) + "\n\n").utf8)
        }
    }

    var batchFooter: Data { self == .json ? Data("\n]\n".utf8) : Data() }
}

/// The temporary file is private, exclusive and on the destination volume.
/// Rename only after all readers and writes succeed, even when replacing a file.
private final class StagedExport {
    private let destination: URL
    private let replacementDirectory: URL
    private let temporary: URL
    private let handle: FileHandle

    init(destination: URL) throws {
        self.destination = destination
        // A save panel can grant access to the selected file alone. Use the
        // system's private replacement directory on the same volume, so siblings
        // of the selected file never need to be accessible.
        replacementDirectory = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                                            appropriateFor: destination, create: true)
        temporary = replacementDirectory.appendingPathComponent("export.tmp")
        let fd = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard fd >= 0 else {
            let error = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            try? FileManager.default.removeItem(at: replacementDirectory)
            throw error
        }
        handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    func write(_ data: Data) throws {
        if !data.isEmpty { try handle.write(contentsOf: data) }
    }

    func commit() throws {
        try handle.close()
        try Task.checkCancellation()
        guard rename(temporary.path, destination.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    deinit {
        try? FileManager.default.removeItem(at: replacementDirectory)
    }
}
