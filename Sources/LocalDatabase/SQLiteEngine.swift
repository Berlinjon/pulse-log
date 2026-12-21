import Foundation
import SQLite3

private let SQLITE_TRANSIENT_DESTRUCTOR = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public enum SQLiteError: Error, Equatable, Sendable {
    case openFailed(code: Int32, message: String)
    case prepareFailed(code: Int32, message: String, sql: String)
    case stepFailed(code: Int32, message: String, sql: String)
    case constraintViolation(message: String)
    case backupFailed(code: Int32, message: String)
    case invalidRow(column: String)
    case closed
}

public enum SQLiteValue: Sendable, Equatable {
    case null
    case int64(Int64)
    case double(Double)
    case text(String)
    case blob(Data)

    public static func int(_ value: Int) -> SQLiteValue {
        .int64(Int64(value))
    }

    public static func bool(_ value: Bool) -> SQLiteValue {
        .int64(value ? 1 : 0)
    }

    public static func optionalText(_ value: String?) -> SQLiteValue {
        value.map(SQLiteValue.text) ?? .null
    }

    public static func optionalInt(_ value: Int?) -> SQLiteValue {
        value.map { .int64(Int64($0)) } ?? .null
    }

    public static func optionalInt64(_ value: Int64?) -> SQLiteValue {
        value.map(SQLiteValue.int64) ?? .null
    }

    public static func optionalDouble(_ value: Double?) -> SQLiteValue {
        value.map(SQLiteValue.double) ?? .null
    }
}

public struct SQLiteRow: Sendable {
    private let values: [String: SQLiteValue]

    public init(values: [String: SQLiteValue]) {
        self.values = values
    }

    public func string(_ column: String) -> String? {
        guard case let .text(v) = values[column] else { return nil }
        return v
    }

    public func requiredString(_ column: String) throws -> String {
        guard let v = string(column) else { throw SQLiteError.invalidRow(column: column) }
        return v
    }

    public func int64(_ column: String) -> Int64? {
        guard case let .int64(v) = values[column] else { return nil }
        return v
    }

    public func requiredInt64(_ column: String) throws -> Int64 {
        guard let v = int64(column) else { throw SQLiteError.invalidRow(column: column) }
        return v
    }

    public func int(_ column: String) -> Int? {
        int64(column).map(Int.init)
    }

    public func requiredInt(_ column: String) throws -> Int {
        guard let v = int(column) else { throw SQLiteError.invalidRow(column: column) }
        return v
    }

    public func double(_ column: String) -> Double? {
        switch values[column] {
        case let .double(v): return v
        case let .int64(v): return Double(v)
        default: return nil
        }
    }

    public func requiredDouble(_ column: String) throws -> Double {
        guard let v = double(column) else { throw SQLiteError.invalidRow(column: column) }
        return v
    }

    public func bool(_ column: String) -> Bool {
        (int64(column) ?? 0) != 0
    }
}

public final class SQLiteConnection {
    private var handle: OpaquePointer?

    public init(path: String, readOnly: Bool = false) throws {
        var db: OpaquePointer?
        let flags: Int32 = readOnly
            ? (SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX)
            : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX)
        let rc = sqlite3_open_v2(path, &db, flags, nil)
        guard rc == SQLITE_OK, let opened = db else {
            let msg = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unknown open error"
            if let db { sqlite3_close_v2(db) }
            throw SQLiteError.openFailed(code: rc, message: msg)
        }
        self.handle = opened
    }

    deinit {
        close()
    }

    public func close() {
        if let db = handle {
            sqlite3_close_v2(db)
            handle = nil
        }
    }

    public func executeScript(_ sql: String) throws {
        guard let db = handle else { throw SQLiteError.closed }
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        if rc != SQLITE_OK {
            let message = errMsg.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(db))
            if let errMsg { sqlite3_free(errMsg) }
            if rc == SQLITE_CONSTRAINT || (rc & 0xFF) == SQLITE_CONSTRAINT {
                throw SQLiteError.constraintViolation(message: message)
            }
            throw SQLiteError.stepFailed(code: rc, message: message, sql: sql)
        }
    }

    @discardableResult
    public func execute(_ sql: String, arguments: [SQLiteValue] = []) throws -> Int {
        guard let db = handle else { throw SQLiteError.closed }
        let stmt = try prepare(sql, db: db)
        defer { sqlite3_finalize(stmt) }
        try bind(arguments, to: stmt, db: db, sql: sql)

        let rc = sqlite3_step(stmt)
        if rc != SQLITE_DONE && rc != SQLITE_ROW {
            let msg = String(cString: sqlite3_errmsg(db))
            if rc == SQLITE_CONSTRAINT || (rc & 0xFF) == SQLITE_CONSTRAINT {
                throw SQLiteError.constraintViolation(message: msg)
            }
            throw SQLiteError.stepFailed(code: rc, message: msg, sql: sql)
        }
        return Int(sqlite3_changes(db))
    }

    public func query(_ sql: String, arguments: [SQLiteValue] = []) throws -> [SQLiteRow] {
        guard let db = handle else { throw SQLiteError.closed }
        let stmt = try prepare(sql, db: db)
        defer { sqlite3_finalize(stmt) }
        try bind(arguments, to: stmt, db: db, sql: sql)

        var rows: [SQLiteRow] = []
        let colCount = sqlite3_column_count(stmt)
        let colNames: [String] = (0..<colCount).map { idx in
            if let namePtr = sqlite3_column_name(stmt, idx) {
                return String(cString: namePtr)
            }
            return "col_\(idx)"
        }

        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                var dict: [String: SQLiteValue] = [:]
                dict.reserveCapacity(Int(colCount))
                for idx in 0..<colCount {
                    let name = colNames[Int(idx)]
                    switch sqlite3_column_type(stmt, idx) {
                    case SQLITE_NULL:
                        dict[name] = .null
                    case SQLITE_INTEGER:
                        dict[name] = .int64(sqlite3_column_int64(stmt, idx))
                    case SQLITE_FLOAT:
                        dict[name] = .double(sqlite3_column_double(stmt, idx))
                    case SQLITE_TEXT:
                        if let ptr = sqlite3_column_text(stmt, idx) {
                            dict[name] = .text(String(cString: ptr))
                        } else {
                            dict[name] = .text("")
                        }
                    case SQLITE_BLOB:
                        let length = Int(sqlite3_column_bytes(stmt, idx))
                        if let ptr = sqlite3_column_blob(stmt, idx), length > 0 {
                            dict[name] = .blob(Data(bytes: ptr, count: length))
                        } else {
                            dict[name] = .blob(Data())
                        }
                    default:
                        dict[name] = .null
                    }
                }
                rows.append(SQLiteRow(values: dict))
            } else if rc == SQLITE_DONE {
                break
            } else {
                let msg = String(cString: sqlite3_errmsg(db))
                throw SQLiteError.stepFailed(code: rc, message: msg, sql: sql)
            }
        }
        return rows
    }

    public func queryOne(_ sql: String, arguments: [SQLiteValue] = []) throws -> SQLiteRow? {
        try query(sql, arguments: arguments).first
    }

    public func queryScalarInt(_ sql: String, arguments: [SQLiteValue] = []) throws -> Int? {
        guard let db = handle else { throw SQLiteError.closed }
        let stmt = try prepare(sql, db: db)
        defer { sqlite3_finalize(stmt) }
        try bind(arguments, to: stmt, db: db, sql: sql)
        let rc = sqlite3_step(stmt)
        if rc == SQLITE_ROW {
            if sqlite3_column_type(stmt, 0) == SQLITE_NULL { return nil }
            return Int(sqlite3_column_int64(stmt, 0))
        } else if rc == SQLITE_DONE {
            return nil
        } else {
            let msg = String(cString: sqlite3_errmsg(db))
            if rc == SQLITE_CONSTRAINT || (rc & 0xFF) == SQLITE_CONSTRAINT {
                throw SQLiteError.constraintViolation(message: msg)
            }
            throw SQLiteError.stepFailed(code: rc, message: msg, sql: sql)
        }
    }

    public func queryScalarString(_ sql: String, arguments: [SQLiteValue] = []) throws -> String? {
        guard let db = handle else { throw SQLiteError.closed }
        let stmt = try prepare(sql, db: db)
        defer { sqlite3_finalize(stmt) }
        try bind(arguments, to: stmt, db: db, sql: sql)
        let rc = sqlite3_step(stmt)
        if rc == SQLITE_ROW {
            guard let ptr = sqlite3_column_text(stmt, 0) else { return nil }
            return String(cString: ptr)
        } else if rc == SQLITE_DONE {
            return nil
        } else {
            let msg = String(cString: sqlite3_errmsg(db))
            if rc == SQLITE_CONSTRAINT || (rc & 0xFF) == SQLITE_CONSTRAINT {
                throw SQLiteError.constraintViolation(message: msg)
            }
            throw SQLiteError.stepFailed(code: rc, message: msg, sql: sql)
        }
    }

    public func transaction<T>(_ body: (SQLiteConnection) throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE TRANSACTION;")
        do {
            let result = try body(self)
            try execute("COMMIT;")
            return result
        } catch {
            _ = try? execute("ROLLBACK;")
            throw error
        }
    }

    /// WAL-safe online backup using SQLite's native backup API.
    public func backup(to destinationPath: String) throws {
        guard let sourceDB = handle else { throw SQLiteError.closed }
        let destConn = try SQLiteConnection(path: destinationPath)
        defer { destConn.close() }
        guard let destDB = destConn.handle else { throw SQLiteError.closed }

        guard let backupHandle = sqlite3_backup_init(destDB, "main", sourceDB, "main") else {
            let msg = String(cString: sqlite3_errmsg(destDB))
            throw SQLiteError.backupFailed(code: sqlite3_errcode(destDB), message: msg)
        }
        let rc = sqlite3_backup_step(backupHandle, -1)
        let finishRc = sqlite3_backup_finish(backupHandle)
        if rc != SQLITE_DONE || finishRc != SQLITE_OK {
            let msg = String(cString: sqlite3_errmsg(destDB))
            throw SQLiteError.backupFailed(code: rc != SQLITE_DONE ? rc : finishRc, message: msg)
        }
        // Convert exported backup to standalone DELETE journal mode so the single .sqlite file is portable
        // and can be inspected read-only without requiring -wal/-shm sidecars.
        try destConn.executeScript("PRAGMA journal_mode = DELETE;")
    }

    private func prepare(_ sql: String, db: OpaquePointer) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        let rc = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard rc == SQLITE_OK, let prepared = stmt else {
            let msg = String(cString: sqlite3_errmsg(db))
            throw SQLiteError.prepareFailed(code: rc, message: msg, sql: sql)
        }
        return prepared
    }

    private func bind(_ arguments: [SQLiteValue], to stmt: OpaquePointer, db: OpaquePointer, sql: String) throws {
        for (index, value) in arguments.enumerated() {
            let col = Int32(index + 1)
            let rc: Int32
            switch value {
            case .null:
                rc = sqlite3_bind_null(stmt, col)
            case let .int64(v):
                rc = sqlite3_bind_int64(stmt, col, v)
            case let .double(v):
                rc = sqlite3_bind_double(stmt, col, v)
            case let .text(v):
                rc = v.withCString { cstr in
                    sqlite3_bind_text(stmt, col, cstr, -1, SQLITE_TRANSIENT_DESTRUCTOR)
                }
            case let .blob(data):
                rc = data.withUnsafeBytes { rawBuf in
                    sqlite3_bind_blob(stmt, col, rawBuf.baseAddress, Int32(data.count), SQLITE_TRANSIENT_DESTRUCTOR)
                }
            }
            if rc != SQLITE_OK {
                let msg = String(cString: sqlite3_errmsg(db))
                throw SQLiteError.prepareFailed(code: rc, message: msg, sql: sql)
            }
        }
    }
}
