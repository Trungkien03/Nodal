import CloudKit
import NodalCore

/// Zone và record type CloudKit (TDD §6). OpBatch bất biến, chỉ tác giả ghi,
/// nên không bao giờ có xung đột ở mức record; CRDT lo phần hợp nhất.
public enum CloudSchema {
    public static let libraryZone = CKRecordZone.ID(zoneName: "Library")

    public static func canvasZone(_ id: CanvasID) -> CKRecordZone.ID {
        CKRecordZone.ID(zoneName: "Canvas-\(id)")
    }

    public enum RecordType {
        public static let opBatch = "OpBatch"
        public static let snapshot = "Snapshot"
        public static let asset = "Asset"
    }
}

// TODO: bọc CKSyncEngine (delegate, lưu state serialization), CKShare theo zone canvas.
