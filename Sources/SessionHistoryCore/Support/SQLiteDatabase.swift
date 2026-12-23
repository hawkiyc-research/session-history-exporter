import Foundation
import SQLite3

public enum SQLiteError: Error, LocalizedError {
    case open(path: String, message: String)
    case prepare(sql: String, message: String)
    case step(message: String)

    public var errorDescription: String? {
        switch self {
        case .open(let path, let message): tr("無法開啟資料庫 \(path)：\(message)", "Could not open the database \(path): \(message)")
        case .prepare(_, let message): tr("資料庫查詢失敗：\(message)", "Database query failed: \(message)")
        case .step(let message): tr("讀取資料庫時發生錯誤：\(message)", "Error while reading the database: \(message)")
        }
    }
}

/// Values that can be bound to a statement parameter.
enum SQLiteValue {
    case text(String)
    case integer(Int64)
    case blob(Data)
}

/// Minimal wrapper around the system SQLite library. One instance must stay on one
/// task; open a separate instance per concurrent reader.
final class SQLiteDatabase {
    private let handle: OpaquePointer
    /// Object that must outlive this connection (e.g. the snapshot owning the file).
    private let keepAlive: AnyObject?

    /// - Parameter create: create the file if missing (only used by tests for fixtures).
    init(path: String, readOnly: Bool = true, create: Bool = false, keepAlive: AnyObject? = nil) throws {
        self.keepAlive = keepAlive
        var db: OpaquePointer?
        var flags = (readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE) | SQLITE_OPEN_NOMUTEX
        if create && !readOnly { flags |= SQLITE_OPEN_CREATE }
        let status = sqlite3_open_v2(path, &db, flags, nil)
        guard status == SQLITE_OK, let db else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "code \(status)"
            if let db { sqlite3_close_v2(db) }
            throw SQLiteError.open(path: path, message: message)
        }
        handle = db
        sqlite3_busy_timeout(handle, 10_000)
    }

    deinit {
        sqlite3_close_v2(handle)
    }

    /// Runs a query and calls `row` for every result row.
    func query(_ sql: String, _ parameters: [SQLiteValue] = [], row: (SQLiteRow) throws -> Void) throws {
        try scan(sql, parameters) { result in
            try row(result)
            return true
        }
    }

    /// Stop stepping as soon as the caller has the row it needs.
    func scan(_ sql: String, _ parameters: [SQLiteValue] = [], continueWhile: (SQLiteRow) throws -> Bool) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw SQLiteError.prepare(sql: sql, message: String(cString: sqlite3_errmsg(handle)))
        }
        defer { sqlite3_finalize(statement) }

        // SQLITE_TRANSIENT tells SQLite to copy the bound bytes.
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (offset, parameter) in parameters.enumerated() {
            let index = Int32(offset + 1)
            switch parameter {
            case .text(let value): sqlite3_bind_text(statement, index, value, -1, transient)
            case .integer(let value): sqlite3_bind_int64(statement, index, value)
            case .blob(let value):
                _ = value.withUnsafeBytes { buffer in
                    sqlite3_bind_blob(statement, index, buffer.baseAddress, Int32(buffer.count), transient)
                }
            }
        }

        while true {
            let status = sqlite3_step(statement)
            if status == SQLITE_ROW {
                if try !continueWhile(SQLiteRow(statement: statement)) { return }
            } else if status == SQLITE_DONE {
                return
            } else {
                throw SQLiteError.step(message: String(cString: sqlite3_errmsg(handle)))
            }
        }
    }

    /// Runs a statement that returns no rows (used by tests to build fixture databases).
    func execute(_ sql: String, _ parameters: [SQLiteValue] = []) throws {
        try query(sql, parameters) { _ in }
    }

    func tableNames() throws -> Set<String> {
        var names = Set<String>()
        try query("SELECT name FROM sqlite_master WHERE type IN ('table', 'view')") { row in
            if let name = row.string(0) { names.insert(name) }
        }
        return names
    }

    func columnNames(of table: String) throws -> Set<String> {
        var names = Set<String>()
        try query("SELECT name FROM pragma_table_info(?)", [.text(table)]) { row in
            if let name = row.string(0) { names.insert(name) }
        }
        return names
    }
}

/// Read accessors for the current result row.
struct SQLiteRow {
    let statement: OpaquePointer

    func isNull(_ index: Int32) -> Bool {
        sqlite3_column_type(statement, index) == SQLITE_NULL
    }

    func string(_ index: Int32) -> String? {
        guard let text = sqlite3_column_text(statement, index) else { return nil }
        return String(cString: text)
    }

    func int64(_ index: Int32) -> Int64? {
        isNull(index) ? nil : sqlite3_column_int64(statement, index)
    }

    func double(_ index: Int32) -> Double? {
        isNull(index) ? nil : sqlite3_column_double(statement, index)
    }

    func data(_ index: Int32) -> Data? {
        guard let bytes = sqlite3_column_blob(statement, index) else { return nil }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, index)))
    }
}
