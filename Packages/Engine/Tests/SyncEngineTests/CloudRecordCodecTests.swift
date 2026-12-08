import CloudKit
import NodalCore
import NodalCRDT
import Testing
@testable import SyncEngine

@Test func opBatchRoundTripsThroughCKRecord() throws {
    let canvas = CanvasID(), replica = ReplicaID()
    var b = OperationBuilder(canvas: canvas, clock: HybridLogicalClock(replica: replica), now: 42)
    let id = ObjectID()
    b.create(id, .mindmapNode)
    b.set(id, .title, .string("Đồng bộ tiếng Việt"))
    b.set(id, .frame, .doubles([1, 2, 3, 4]))
    let batch = OpBatch(id: "r-1", canvas: canvas, replica: replica, operations: b.operations)

    let record = try CloudRecordCodec.record(for: batch)
    #expect(record.recordID.zoneID.zoneName == "Canvas-\(canvas)")
    #expect(record.recordType == "OpBatch")
    #expect(try CloudRecordCodec.batch(from: record) == batch)
}
