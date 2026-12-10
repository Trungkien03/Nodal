import DocumentStore
import Foundation
import NodalCore

/// Các lô op đã xếp hàng gửi lên CloudKit, theo canvas.
///
/// CKSyncEngine gửi và báo xác nhận theo từng record, không theo thứ tự. Con trỏ upload của canvas
/// chỉ được tiến qua phần đầu hàng đợi đã xác nhận liền mạch, để không bỏ sót lô thất bại ở giữa.
public struct CloudOutbox: Sendable {
    public struct Item: Sendable {
        public var batch: OpBatch
        public var through: LogPosition
        public init(batch: OpBatch, through: LogPosition) {
            self.batch = batch
            self.through = through
        }
    }

    private var queues: [CanvasID: [Item]] = [:]
    private var canvasOf: [String: CanvasID] = [:]
    private var acknowledged: Set<String> = []
    /// Vị trí log cuối cùng đã xếp hàng, để lần sau chỉ lấy phần mới.
    public private(set) var enqueuedThrough: [CanvasID: LogPosition] = [:]

    public init() {}

    public var count: Int { canvasOf.count }

    /// Thêm lô; trả về tên các lô mới (bỏ lô đã có).
    @discardableResult
    public mutating func enqueue(_ items: [Item], canvas: CanvasID) -> [String] {
        var added: [String] = []
        for item in items where canvasOf[item.batch.id] == nil {
            queues[canvas, default: []].append(item)
            canvasOf[item.batch.id] = canvas
            added.append(item.batch.id)
            enqueuedThrough[canvas] = max(enqueuedThrough[canvas] ?? item.through, item.through)
        }
        return added
    }

    public func batch(named name: String) -> OpBatch? {
        guard let canvas = canvasOf[name] else { return nil }
        return queues[canvas]?.first { $0.batch.id == name }?.batch
    }

    public func canvas(ofBatch name: String) -> CanvasID? { canvasOf[name] }

    /// Server đã lưu lô `name`. Trả về vị trí log mới có thể xác nhận cho canvas (nếu phần đầu
    /// hàng đợi vừa liền mạch thêm), và gỡ các lô đó khỏi hàng.
    public mutating func acknowledge(_ name: String) -> (canvas: CanvasID, through: LogPosition)? {
        guard let canvas = canvasOf[name] else { return nil }
        acknowledged.insert(name)
        var through: LogPosition?
        while let first = queues[canvas]?.first, acknowledged.contains(first.batch.id) {
            through = first.through
            queues[canvas]!.removeFirst()
            acknowledged.remove(first.batch.id)
            canvasOf[first.batch.id] = nil
        }
        return through.map { (canvas, $0) }
    }

    /// Bỏ hết (đổi tài khoản iCloud).
    public mutating func reset() { self = CloudOutbox() }
}
