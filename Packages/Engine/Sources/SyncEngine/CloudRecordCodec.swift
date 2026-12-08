import CloudKit
import Foundation
import NodalCore

/// Ánh xạ OpBatch ↔ CKRecord (TDD §6). Zone `Canvas-<id>`, record type `OpBatch`,
/// payload JSON nén LZFSE. Kiểm thử được không cần tài khoản iCloud.
public enum CloudRecordCodec {
    public static let libraryZone = CKRecordZone.ID(zoneName: "Library")
    public static let recordType = "OpBatch"
    /// Giới hạn field của CloudKit là 1 MB; lớn hơn ngưỡng này cần chuyển sang CKAsset.
    public static let maxInlinePayload = 900_000

    public enum Field {
        static let canvas = "canvas", replica = "replica", payload = "payload", count = "opCount", format = "format"
    }

    public static func zone(for canvas: CanvasID) -> CKRecordZone.ID {
        CKRecordZone.ID(zoneName: "Canvas-\(canvas)")
    }

    public static func record(for batch: OpBatch) throws -> CKRecord {
        let id = CKRecord.ID(recordName: batch.id, zoneID: zone(for: batch.canvas))
        let record = CKRecord(recordType: recordType, recordID: id)
        let payload = try (JSONEncoder().encode(batch.operations) as NSData).compressed(using: .lzfse) as Data
        guard payload.count <= maxInlinePayload else {
            throw SyncError("Lô \(batch.id) quá lớn (\(payload.count) byte); cần CKAsset") // TODO: CKAsset
        }
        record[Field.canvas] = batch.canvas.description
        record[Field.replica] = batch.replica.description
        record[Field.payload] = payload
        record[Field.count] = batch.operations.count
        record[Field.format] = 1
        return record
    }

    public static func batch(from record: CKRecord) throws -> OpBatch {
        guard record.recordType == recordType,
              let canvas = (record[Field.canvas] as? String).flatMap(UUID.init(uuidString:)),
              let replica = (record[Field.replica] as? String).flatMap(UUID.init(uuidString:)),
              let payload = record[Field.payload] as? Data
        else { throw SyncError("Record \(record.recordID.recordName) không phải OpBatch hợp lệ") }
        let json = try (payload as NSData).decompressed(using: .lzfse) as Data
        return OpBatch(id: record.recordID.recordName, canvas: CanvasID(canvas), replica: ReplicaID(replica),
                       operations: try JSONDecoder().decode([Operation].self, from: json))
    }
}

// TODO(S2, cần Development Team + iCloud container): CloudKitSyncServer bọc CKSyncEngine —
// delegate handleEvent (fetchedRecordZoneChanges → ServerChanges, sentRecordZoneChanges → xác nhận),
// lưu CKSyncEngine.State.Serialization, CKShare theo zone canvas.
