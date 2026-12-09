import Foundation
import NodalCore
import SQLite3

/// Chỉ mục tìm kiếm toàn thư viện (TDD §7): SQLite FTS5, tokenizer `unicode61 remove_diacritics 2`,
/// cộng chuẩn hoá đ → d để gõ không dấu vẫn ra kết quả có dấu. Tìm theo tiền tố từng từ.
///
/// Tìm trong cả tiêu đề và nội dung ghi chú; kết quả hiện tiêu đề.
///
/// TODO: Core Spotlight (CSSearchableIndex) + deep link nodal://canvas/<id>/node/<id>.
public actor SearchIndex {
    public struct Hit: Sendable, Hashable {
        public var canvas: CanvasID
        public var object: ObjectID
        public var title: String
    }

    private let db: OpaquePointer

    public init(url: URL?) throws {
        var handle: OpaquePointer?
        let path = url?.path(percentEncoded: false) ?? ":memory:"
        guard sqlite3_open_v2(path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK,
              let handle else { throw SearchError("Không mở được chỉ mục tìm kiếm") }
        db = handle
        try Self.exec(handle, """
            PRAGMA journal_mode=WAL;
            CREATE VIRTUAL TABLE IF NOT EXISTS nodes USING fts5(
                canvas UNINDEXED, object UNINDEXED, title UNINDEXED, folded,
                tokenize = 'unicode61 remove_diacritics 2');
            """)
    }

    isolated deinit { sqlite3_close_v2(db) }

    /// Thay toàn bộ mục của một canvas.
    public func index(canvas: CanvasID, entries: [(object: ObjectID, title: String)]) throws {
        try index(canvas: canvas, entries: entries.map { ($0.object, $0.title, "") })
    }

    /// Thay toàn bộ mục của một canvas; `body` là nội dung ghi chú của nút.
    public func index(canvas: CanvasID, entries: [(object: ObjectID, title: String, body: String)]) throws {
        try Self.exec(db, "BEGIN IMMEDIATE")
        do {
            try run("DELETE FROM nodes WHERE canvas = ?", [canvas.description])
            for entry in entries where !entry.title.isEmpty || !entry.body.isEmpty {
                let text = entry.body.isEmpty ? entry.title : entry.title + "\n" + entry.body
                try run("INSERT INTO nodes(canvas, object, title, folded) VALUES(?, ?, ?, ?)",
                        [canvas.description, entry.object.description, entry.title, SearchNormalizer.fold(text)])
            }
            try Self.exec(db, "COMMIT")
        } catch {
            try? Self.exec(db, "ROLLBACK")
            throw error
        }
    }

    public func remove(canvas: CanvasID) throws {
        try run("DELETE FROM nodes WHERE canvas = ?", [canvas.description])
    }

    public func search(_ query: String, limit: Int = 50) throws -> [Hit] {
        // Mỗi từ thành một chuỗi tiền tố trong ngoặc kép: không cho cú pháp FTS lọt vào từ người dùng.
        let terms = SearchNormalizer.fold(query)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .map { "\"\($0)\"*" }
        guard !terms.isEmpty else { return [] }
        var hits: [Hit] = []
        try run("SELECT canvas, object, title FROM nodes WHERE nodes MATCH ? ORDER BY rank LIMIT ?",
                [terms.joined(separator: " "), String(limit)]) { stmt in
            guard let c = UUID(uuidString: String(cString: sqlite3_column_text(stmt, 0))),
                  let o = UUID(uuidString: String(cString: sqlite3_column_text(stmt, 1))) else { return }
            hits.append(Hit(canvas: CanvasID(c), object: ObjectID(o), title: String(cString: sqlite3_column_text(stmt, 2))))
        }
        return hits
    }

    // MARK: SQLite

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private static func exec(_ db: OpaquePointer, _ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw SearchError(String(cString: sqlite3_errmsg(db))) }
    }

    private func run(_ sql: String, _ params: [String], row: ((OpaquePointer) -> Void)? = nil) throws {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw SearchError(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        for (i, p) in params.enumerated() { sqlite3_bind_text(stmt, Int32(i + 1), p, -1, Self.transient) }
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_ROW: row?(stmt)
            case SQLITE_DONE: return
            default: throw SearchError(String(cString: sqlite3_errmsg(db)))
            }
        }
    }
}

public struct SearchError: Error, CustomStringConvertible {
    public var description: String
    init(_ description: String) { self.description = description }
}
