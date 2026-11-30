import Foundation
import OverdriveCore
import SQLite3

public enum PersistenceLocation {
    public static func defaultApplicationSupportDirectory(
        fileManager: FileManager = .default
    ) throws -> URL {
        let base = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return base.appendingPathComponent("OVERDRIVE", isDirectory: true)
    }

    public static func defaultDatabaseURL(fileManager: FileManager = .default) throws -> URL {
        try defaultApplicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("overdrive.sqlite3", isDirectory: false)
    }

    public static func defaultBackupsDirectory(fileManager: FileManager = .default) throws -> URL {
        try defaultApplicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("Backups", isDirectory: true)
    }
}

public enum SQLiteValue: Sendable, Equatable {
    case null
    case integer(Int64)
    case double(Double)
    case text(String)
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public final class SQLiteDatabase {
    private var handle: OpaquePointer?
    public let databasePath: String

    public init(path: String) throws {
        self.databasePath = path
        if path != ":memory:" {
            let parent = URL(fileURLWithPath: path).deletingLastPathComponent().path
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDir) {
                var st = stat()
                if lstat(path, &st) == 0 && (st.st_mode & S_IFMT) == S_IFLNK {
                    throw OverdriveError.permissionDenied("Refusing symlinked SQLite database path: \(path)")
                }
                if isDir.boolValue {
                    throw OverdriveError.malformedBenchmark("Database path points to directory: \(path)")
                }
            }
            try FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true)
        }

        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let rc = sqlite3_open_v2(path, &db, flags, nil)
        guard rc == SQLITE_OK, let opened = db else {
            let msg = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "sqlite3_open_v2 rc=\(rc)"
            if let db { sqlite3_close(db) }
            throw OverdriveError.permissionDenied("Unable to open SQLite database at \(path): \(msg)")
        }
        self.handle = opened

        try execute("PRAGMA foreign_keys = ON;")
        try execute("PRAGMA busy_timeout = 5000;")
        if path != ":memory:" {
            try execute("PRAGMA journal_mode = WAL;")
            try execute("PRAGMA synchronous = NORMAL;")
        }
    }

    deinit {
        if let db = handle {
            sqlite3_close_v2(db)
            handle = nil
        }
    }

    public func close() {
        if let db = handle {
            sqlite3_close_v2(db)
            handle = nil
        }
    }

    public func execute(_ sql: String, bindings: [SQLiteValue] = []) throws {
        guard let db = handle else {
            throw OverdriveError.malformedBenchmark("Database connection closed")
        }
        if bindings.isEmpty {
            var errPtr: UnsafeMutablePointer<CChar>?
            let rc = sqlite3_exec(db, sql, nil, nil, &errPtr)
            if rc != SQLITE_OK {
                let msg = errPtr.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(db))
                sqlite3_free(errPtr)
                throw OverdriveError.malformedBenchmark("SQLite error (\(rc)): \(msg)")
            }
            return
        }

        let stmt = try prepare(sql, bindings: bindings)
        defer { sqlite3_finalize(stmt) }
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else {
            let msg = String(cString: sqlite3_errmsg(db))
            throw OverdriveError.malformedBenchmark("SQLite step error (\(rc)): \(msg)")
        }
    }

    public func query(_ sql: String, bindings: [SQLiteValue] = []) throws -> [[String: SQLiteValue]] {
        guard let db = handle else {
            throw OverdriveError.malformedBenchmark("Database connection closed")
        }
        let stmt = try prepare(sql, bindings: bindings)
        defer { sqlite3_finalize(stmt) }

        var rows: [[String: SQLiteValue]] = []
        let colCount = sqlite3_column_count(stmt)
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_DONE { break }
            guard rc == SQLITE_ROW else {
                let msg = String(cString: sqlite3_errmsg(db))
                throw OverdriveError.malformedBenchmark("SQLite query step error (\(rc)): \(msg)")
            }
            var row: [String: SQLiteValue] = [:]
            for idx in 0..<colCount {
                let name = String(cString: sqlite3_column_name(stmt, idx))
                let ty = sqlite3_column_type(stmt, idx)
                switch ty {
                case SQLITE_NULL:
                    row[name] = .null
                case SQLITE_INTEGER:
                    row[name] = .integer(sqlite3_column_int64(stmt, idx))
                case SQLITE_FLOAT:
                    row[name] = .double(sqlite3_column_double(stmt, idx))
                case SQLITE_TEXT:
                    if let cStr = sqlite3_column_text(stmt, idx) {
                        row[name] = .text(String(cString: cStr))
                    } else {
                        row[name] = .text("")
                    }
                default:
                    row[name] = .null
                }
            }
            rows.append(row)
        }
        return rows
    }

    public func inTransaction<T>(_ body: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE TRANSACTION;")
        do {
            let res = try body()
            try execute("COMMIT;")
            return res
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    private func prepare(_ sql: String, bindings: [SQLiteValue]) throws -> OpaquePointer {
        guard let db = handle else {
            throw OverdriveError.malformedBenchmark("Database connection closed")
        }
        var stmt: OpaquePointer?
        let rc = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard rc == SQLITE_OK, let prepared = stmt else {
            let msg = String(cString: sqlite3_errmsg(db))
            throw OverdriveError.malformedBenchmark("SQLite prepare error (\(rc)): \(msg)")
        }

        for (zeroIdx, val) in bindings.enumerated() {
            let idx = Int32(zeroIdx + 1)
            let brc: Int32
            switch val {
            case .null:
                brc = sqlite3_bind_null(prepared, idx)
            case .integer(let i):
                brc = sqlite3_bind_int64(prepared, idx, i)
            case .double(let d):
                guard d.isFinite else {
                    sqlite3_finalize(prepared)
                    throw OverdriveError.invalidArgument("Non-finite Double cannot be persisted to SQLite")
                }
                brc = sqlite3_bind_double(prepared, idx, d)
            case .text(let s):
                brc = sqlite3_bind_text(prepared, idx, s, -1, SQLITE_TRANSIENT)
            }
            if brc != SQLITE_OK {
                let msg = String(cString: sqlite3_errmsg(db))
                sqlite3_finalize(prepared)
                throw OverdriveError.malformedBenchmark("SQLite bind error (\(brc)): \(msg)")
            }
        }
        return prepared
    }
}
