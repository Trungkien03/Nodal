import Foundation
import SQLite3

/// Bọc tối thiểu quanh SQLite C API cho snapshot.
final class SQLiteDatabase {
    struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    private var db: OpaquePointer?
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(url: URL) throws {
        guard sqlite3_open_v2(url.path(percentEncoded: false), &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK
        else { throw Failure(description: "Không mở được \(url.lastPathComponent)") }
        try execute("PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;")
    }

    deinit { sqlite3_close_v2(db) }

    func execute(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw error() }
    }

    /// Chạy `sql` với các tham số (Data hoặc String); gọi `row` cho mỗi dòng kết quả.
    func run(_ sql: String, _ params: [Any] = [], row: ((Statement) -> Void)? = nil) throws {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw error() }
        defer { sqlite3_finalize(stmt) }
        for (i, p) in params.enumerated() {
            let index = Int32(i + 1)
            switch p {
            case let s as String: sqlite3_bind_text(stmt, index, s, -1, Self.transient)
            case let d as Data: _ = d.withUnsafeBytes { sqlite3_bind_blob(stmt, index, $0.baseAddress, Int32(d.count), Self.transient) }
            default: throw Failure(description: "Kiểu tham số không hỗ trợ")
            }
        }
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_ROW: row?(Statement(stmt: stmt))
            case SQLITE_DONE: return
            default: throw error()
            }
        }
    }

    func transaction(_ body: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            try body()
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    struct Statement {
        let stmt: OpaquePointer?
        func data(_ column: Int32) -> Data {
            guard let p = sqlite3_column_blob(stmt, column) else { return Data() }
            return Data(bytes: p, count: Int(sqlite3_column_bytes(stmt, column)))
        }
        func string(_ column: Int32) -> String {
            sqlite3_column_text(stmt, column).map { String(cString: $0) } ?? ""
        }
    }

    private func error() -> Failure {
        Failure(description: String(cString: sqlite3_errmsg(db)))
    }
}
