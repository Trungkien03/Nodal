import DocumentStore
import Foundation
import NodalCore
import NodalCRDT
import Testing
@testable import SyncEngine

struct CloudOutboxTests {
    let canvas = CanvasID(), replica = ReplicaID()

    func item(_ name: String, _ offset: UInt64) -> CloudOutbox.Item {
        .init(batch: OpBatch(id: name, canvas: canvas, replica: replica, operations: []),
              through: LogPosition(segment: 1, offset: offset))
    }

    @Test func cursorAdvancesOnlyOverContiguousAcknowledgements() {
        var o = CloudOutbox()
        #expect(o.enqueue([item("a", 10), item("b", 20), item("c", 30)], canvas: canvas) == ["a", "b", "c"])
        #expect(o.enqueue([item("b", 20)], canvas: canvas).isEmpty) // trùng
        #expect(o.enqueuedThrough[canvas] == LogPosition(segment: 1, offset: 30))

        // b xong trước a: chưa được tiến (a có thể đang lỗi).
        #expect(o.acknowledge("b") == nil)
        #expect(o.batch(named: "b") != nil)
        // a xong: tiến qua cả a và b.
        let r = o.acknowledge("a")
        #expect(r?.through == LogPosition(segment: 1, offset: 20))
        #expect(o.batch(named: "a") == nil && o.batch(named: "b") == nil)
        #expect(o.acknowledge("c")?.through == LogPosition(segment: 1, offset: 30))
        #expect(o.count == 0)
        #expect(o.acknowledge("lạ") == nil)
    }
}
