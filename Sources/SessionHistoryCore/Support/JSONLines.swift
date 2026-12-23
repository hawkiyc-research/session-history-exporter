import Foundation

/// Byte range of one line inside a JSONL file.
struct LineRange: Sendable, Hashable {
    let offset: UInt64
    let length: Int
}

/// Streaming reader for JSON Lines files. Files can be hundreds of MB, so they are read in
/// fixed-size chunks and never loaded whole.
enum JSONLines {
    static let chunkSize = 4 << 20

    /// Calls `body` with every non-empty line and its byte range. A trailing line without a
    /// newline is included (a file that is still being written may end mid-line; such a line
    /// simply fails to parse later).
    static func forEachLine(at path: String, _ body: (Data, LineRange) throws -> Void) throws {
        guard let handle = FileHandle(forReadingAtPath: path) else {
            throw SourceError.readFailed(detail: tr("無法開啟 \(path)", "Could not open \(path)"))
        }
        defer { try? handle.close() }

        var pending = Data()
        var pendingOffset: UInt64 = 0
        while true {
            try Task.checkCancellation()
            let chunk = try handle.read(upToCount: chunkSize) ?? Data()
            if chunk.isEmpty { break }
            pending.append(chunk)
            var start = pending.startIndex
            while let newline = pending[start...].firstIndex(of: 0x0A) {
                let length = newline - start
                if length > 0 {
                    let offset = pendingOffset + UInt64(start - pending.startIndex)
                    try body(Data(pending[start..<newline]), LineRange(offset: offset, length: length))
                }
                start = newline + 1
            }
            pendingOffset += UInt64(start - pending.startIndex)
            pending = Data(pending[start...])
        }
        if !pending.isEmpty {
            try body(pending, LineRange(offset: pendingOffset, length: pending.count))
        }
    }

    /// Reads the given lines (in the order given) without scanning the rest of the file.
    static func readLines(at path: String, ranges: [LineRange]) throws -> [Data] {
        guard let handle = FileHandle(forReadingAtPath: path) else {
            throw SourceError.readFailed(detail: tr("無法開啟 \(path)", "Could not open \(path)"))
        }
        defer { try? handle.close() }
        return try ranges.map { range in
            try handle.seek(toOffset: range.offset)
            return try handle.read(upToCount: range.length) ?? Data()
        }
    }

    /// Complete lines within the first `maxBytes` of the file.
    static func head(at path: String, maxBytes: Int) throws -> [Data] {
        guard let handle = FileHandle(forReadingAtPath: path) else { return [] }
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maxBytes) ?? Data()
        var lines = split(data)
        if data.count == maxBytes, data.last != 0x0A, !lines.isEmpty {
            lines.removeLast() // cut mid-line
        }
        return lines
    }

    /// Complete lines within the last `maxBytes` of the file.
    static func tail(at path: String, maxBytes: Int) throws -> [Data] {
        guard let handle = FileHandle(forReadingAtPath: path) else { return [] }
        defer { try? handle.close() }
        let size = try handle.seekToEnd()
        let start = size > UInt64(maxBytes) ? size - UInt64(maxBytes) : 0
        try handle.seek(toOffset: start)
        let data = try handle.read(upToCount: maxBytes) ?? Data()
        var lines = split(data)
        if start > 0, !lines.isEmpty {
            lines.removeFirst() // starts mid-line
        }
        return lines
    }

    private static func split(_ data: Data) -> [Data] {
        data.split(separator: 0x0A, omittingEmptySubsequences: true).map { Data($0) }
    }
}
