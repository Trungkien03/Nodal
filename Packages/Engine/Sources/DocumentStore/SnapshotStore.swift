import Foundation
import NodalCore
import NodalCRDT

/// Snapshot `state.sqlite`: state đã vật chất hóa (kèm HLC từng trường) + vị trí log đã gộp vào.
///
/// Mỗi đối tượng một dòng; chỉ dòng của đối tượng đổi từ lần snapshot trước được ghi lại.
final class SnapshotStore {
    static let formatVersion = 1
    private let db: SQLiteDatabase

    init(url: URL) throws {
        db = try SQLiteDatabase(url: url)
        try db.execute("""
            CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value BLOB NOT NULL);
            CREATE TABLE IF NOT EXISTS objects(id TEXT PRIMARY KEY, record BLOB NOT NULL);
            """)
    }

    func load(canvas: CanvasID) throws -> (state: CanvasState, position: LogPosition) {
        let decoder = JSONDecoder()
        var objects: [ObjectID: ObjectRecord] = [:]
        var failure: Error?
        try db.run("SELECT id, record FROM objects") { row in
            do {
                guard let uuid = UUID(uuidString: row.string(0)) else { return }
                objects[ObjectID(uuid)] = try decoder.decode(ObjectRecord.self, from: row.data(1))
            } catch { failure = error }
        }
        if let failure { throw failure }

        var position = LogPosition.start
        try db.run("SELECT value FROM meta WHERE key = 'logPosition'") { row in
            position = (try? decoder.decode(LogPosition.self, from: row.data(0))) ?? .start
        }
        return (CanvasState(canvas: canvas, objects: objects), position)
    }

    /// Giá trị phụ (con trỏ upload, token server…) ghi ngay, độc lập với snapshot.
    func metaValue(_ key: String) throws -> Data? {
        var value: Data?
        try db.run("SELECT value FROM meta WHERE key = ?", [key]) { value = $0.data(0) }
        return value
    }

    func setMetaValue(_ key: String, _ value: Data?) throws {
        if let value {
            try db.run("INSERT OR REPLACE INTO meta(key, value) VALUES(?, ?)", [key, value])
        } else {
            try db.run("DELETE FROM meta WHERE key = ?", [key])
        }
    }

    func save(_ state: CanvasState, objects ids: some Collection<ObjectID>, position: LogPosition) throws {
        let encoder = JSONEncoder()
        try db.transaction {
            for id in ids {
                guard let record = state.objects[id] else { continue }
                try db.run("INSERT OR REPLACE INTO objects(id, record) VALUES(?, ?)",
                           [id.rawValue.uuidString, try encoder.encode(record)])
            }
            try db.run("INSERT OR REPLACE INTO meta(key, value) VALUES('logPosition', ?)", [try encoder.encode(position)])
            try db.run("INSERT OR REPLACE INTO meta(key, value) VALUES('formatVersion', ?)",
                       [Data(String(Self.formatVersion).utf8)])
        }
    }
}
