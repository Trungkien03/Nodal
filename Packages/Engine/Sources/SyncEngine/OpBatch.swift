import DocumentStore
import Foundation
import NodalCore
import NodalCRDT

public typealias Operation = NodalCRDT.Operation

/// Đơn vị đồng bộ: một lô op của một replica. Bất biến và chỉ tác giả ghi, nên ở mức record
/// không bao giờ có xung đột; hợp nhất do CRDT lo (TDD §6).
public struct OpBatch: Sendable, Codable, Hashable {
    public var id: String
    public var canvas: CanvasID
    public var replica: ReplicaID
    public var operations: [Operation]

    public init(id: String, canvas: CanvasID, replica: ReplicaID, operations: [Operation]) {
        self.id = id
        self.canvas = canvas
        self.replica = replica
        self.operations = operations
    }
}

/// Một trang thay đổi từ server, kèm token để lần sau lấy tiếp.
public struct ServerChanges: Sendable {
    public var batches: [OpBatch]
    public var token: Data
    public var moreComing: Bool

    public init(batches: [OpBatch], token: Data, moreComing: Bool) {
        self.batches = batches
        self.token = token
        self.moreComing = moreComing
    }
}

/// Phía server, tách khỏi CloudKit để kiểm thử: bản thật bọc CKSyncEngine, bản test chạy trong bộ nhớ.
public protocol SyncServer: Sendable {
    /// Lưu lô. Lũy đẳng: lô cùng `id` đã có thì coi như thành công.
    func save(_ batch: OpBatch) async throws
    /// Các lô của canvas kể từ `token` (nil = từ đầu). Có thể trả trùng hoặc sai thứ tự.
    func fetchChanges(canvas: CanvasID, since token: Data?) async throws -> ServerChanges
}

public struct SyncError: Error, Equatable, CustomStringConvertible {
    public var description: String
    public init(_ description: String) { self.description = description }
}
