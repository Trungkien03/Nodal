import Foundation
import NodalCore

/// Mỗi canvas chỉ có một `CanvasDocument` mở tại một thời điểm (một log, một snapshot), dùng chung
/// giữa màn hình sửa và đồng bộ nền. Đếm số người dùng; người cuối trả thì đóng (ghi snapshot).
public actor DocumentPool {
    public typealias Opener = @Sendable (CanvasID) async throws -> CanvasDocument

    private let opener: Opener
    private var entries: [CanvasID: (document: Task<CanvasDocument, Error>, users: Int)] = [:]
    /// Đang đóng: lần mở kế tiếp phải chờ đóng xong, không được mở trùng file.
    private var closing: [CanvasID: Task<Void, Never>] = [:]

    public init(opener: @escaping Opener) {
        self.opener = opener
    }

    public var openCanvases: [CanvasID] { Array(entries.keys) }

    /// Lấy document (mở nếu chưa mở). Mỗi lần `checkout` phải có một lần `release`.
    public func checkout(_ id: CanvasID) async throws -> CanvasDocument {
        if var entry = entries[id] {
            entry.users += 1
            entries[id] = entry
            do { return try await entry.document.value } catch {
                await release(id)
                throw error
            }
        }
        if let pending = closing[id] { await pending.value }
        if var entry = entries[id] { // ai đó đã mở trong lúc chờ
            entry.users += 1
            entries[id] = entry
            return try await entry.document.value
        }
        let opener = self.opener
        let task = Task { try await opener(id) }
        entries[id] = (task, 1)
        do {
            return try await task.value
        } catch {
            entries[id] = nil
            throw error
        }
    }

    public func release(_ id: CanvasID) async {
        guard var entry = entries[id] else { return }
        entry.users -= 1
        guard entry.users <= 0 else { entries[id] = entry; return }
        entries[id] = nil
        let task = Task {
            if let document = try? await entry.document.value { try? await document.close() }
        }
        closing[id] = task
        await task.value
        closing[id] = nil
    }

    /// Mượn document trong thời gian chạy `body`.
    public func withDocument<T: Sendable>(_ id: CanvasID, _ body: (CanvasDocument) async throws -> T) async throws -> T {
        let document = try await checkout(id)
        do {
            let result = try await body(document)
            await release(id)
            return result
        } catch {
            await release(id)
            throw error
        }
    }
}
