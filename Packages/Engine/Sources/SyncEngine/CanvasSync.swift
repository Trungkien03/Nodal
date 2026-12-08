import DocumentStore
import Foundation
import NodalCore

/// Đồng bộ một canvas với server: đẩy outbox, kéo thay đổi.
///
/// An toàn khi bị ngắt ở bất kỳ bước nào:
/// - Đẩy: con trỏ upload chỉ tiến sau khi server xác nhận. Mất phản hồi → gửi lại cùng tên lô.
/// - Kéo: token chỉ lưu sau khi op đã ghi vào log. Mất token → nhận lại, CRDT bỏ qua trùng.
public actor CanvasSync {
    public let document: CanvasDocument
    public let server: any SyncServer
    public let maxOperationsPerBatch: Int

    public init(document: CanvasDocument, server: any SyncServer, maxOperationsPerBatch: Int = 400) {
        self.document = document
        self.server = server
        self.maxOperationsPerBatch = maxOperationsPerBatch
    }

    /// Gửi hết outbox. Trả về số lô đã gửi.
    @discardableResult
    public func push() async throws -> Int {
        var sent = 0
        while let upload = await document.nextUpload(maxOperations: maxOperationsPerBatch) {
            let batch = OpBatch(id: upload.id, canvas: document.canvas, replica: document.replica,
                                operations: upload.operations)
            try await server.save(batch)
            try await document.confirmUpload(through: upload.through)
            sent += 1
        }
        return sent
    }

    /// Nhận mọi thay đổi mới. Trả về số op làm state đổi.
    @discardableResult
    public func pull() async throws -> Int {
        var applied = 0
        var token = try await document.serverToken()
        while true {
            let changes = try await server.fetchChanges(canvas: document.canvas, since: token)
            for batch in changes.batches where batch.replica != document.replica {
                applied += try await document.receive(batch.operations)
            }
            token = changes.token
            try await document.saveServerToken(token)
            if !changes.moreComing { return applied }
        }
    }

    public func sync() async throws {
        try await pull()
        try await push()
    }
}
