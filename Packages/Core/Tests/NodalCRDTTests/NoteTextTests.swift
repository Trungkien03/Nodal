import Foundation

typealias Operation = NodalCRDT.Operation
import NodalCore
import Testing
@testable import NodalCRDT

/// Văn bản ghi chú trong CanvasState: op `.text`, lệnh EditText, mã hoá, snapshot.
struct NoteTextTests {
    let canvas = CanvasID()
    let node = ObjectID()

    struct Device {
        var state: CanvasState
        var builder: OperationBuilder
        init(canvas: CanvasID, now: UInt64 = 100) {
            state = CanvasState(canvas: canvas)
            builder = OperationBuilder(canvas: canvas, clock: HybridLogicalClock(replica: ReplicaID()), now: now)
        }
        mutating func edit(_ id: ObjectID, from base: String, to new: String) throws -> [Operation] {
            try Transaction.perform(EditText(id, from: base, to: new), on: &state, builder: &builder).operations
        }
        /// Gõ như ô soạn thảo: mỗi bước một lần sửa so với văn bản hiện tại.
        mutating func type(_ id: ObjectID, _ steps: [String]) throws -> [Operation] {
            var ops: [Operation] = []
            for s in steps { ops += try edit(id, from: state.text(.body, of: id), to: s) }
            return ops
        }
    }

    @Test func diffFindsSingleChange() {
        #expect(TextChange.between("xin chào", "xin chào bạn") == TextChange(range: 8 ..< 8, replacement: " bạn"))
        #expect(TextChange.between("xin chào bạn", "xin bạn") == TextChange(range: 4 ..< 9, replacement: ""))
        #expect(TextChange.between("aaa", "aaaa") == TextChange(range: 3 ..< 3, replacement: "a"))
        #expect(TextChange.between("Viet", "Việt") == TextChange(range: 2 ..< 3, replacement: "ệ"))
        #expect(TextChange.between("same", "same") == nil)
    }

    @Test func typingAndUndoStack() throws {
        var d = Device(canvas: canvas)
        _ = try d.type(node, ["X", "Xi", "Xin", "Xin chào", "Xin chao", "Xin chào!"])
        #expect(d.state.text(.body, of: node) == "Xin chào!")
        // Sửa văn bản không tạo bước undo của canvas.
        let tx = try Transaction.perform(EditText(node, from: "Xin chào!", to: ""), on: &d.state, builder: &d.builder)
        #expect(tx.previous.isEmpty && tx.created.isEmpty)
        #expect(d.state.text(.body, of: node).isEmpty)
    }

    @Test func concurrentEditsConvergeAndRebase() throws {
        var a = Device(canvas: canvas), b = Device(canvas: canvas)
        let base = try a.type(node, ["ghi chú"])
        b.state.apply(base)

        // A gõ thêm cuối; B chèn đầu. Cả hai nhận op của nhau theo thứ tự ngược.
        let opsA = try a.type(node, ["ghi chú của tôi"])
        let opsB = try b.type(node, ["Một ghi chú"])
        a.state.apply(opsB.reversed())
        b.state.apply(opsA)
        #expect(a.state.text(.body, of: node) == "Một ghi chú của tôi")
        #expect(a.state == b.state)

        // Ô soạn thảo của A còn giữ chuỗi cũ khi op của B tới: lần sửa kế tiếp được dời theo.
        let opsB2 = try b.type(node, ["Một ghi chú của tôi."])
        let staleBase = a.state.text(.body, of: node)
        a.state.apply(opsB2)
        _ = try a.edit(node, from: staleBase, to: "Hai ghi chú của tôi")
        #expect(a.state.text(.body, of: node) == "Hai ghi chú của tôi.")
    }

    @Test func rebaseCases() {
        let local = TextChange(range: 5 ..< 5, replacement: "X")
        #expect(local.rebased(over: TextChange(range: 0 ..< 0, replacement: "ab")).range == 7 ..< 7)
        #expect(local.rebased(over: TextChange(range: 6 ..< 8, replacement: "")).range == 5 ..< 5)
        // Vùng xoá cục bộ chồng lên vùng bên kia đã thay: không xoá chữ của họ.
        let del = TextChange(range: 2 ..< 6, replacement: "")
        #expect(del.rebased(over: TextChange(range: 4 ..< 8, replacement: "zz")).range == 2 ..< 6)
    }

    @Test func textOpCodingIsCompactAndRoundTrips() throws {
        let r = ReplicaID()
        let ops: [TextOp] = [
            .insert(start: CharID(replica: r, seq: 300), parent: CharID(replica: ReplicaID(), seq: 7), side: .left, text: "Tiếng Việt 😀"),
            .insert(start: CharID(replica: r, seq: 0), parent: nil, side: .right, text: "a"),
            .delete(replica: r, seqs: 5 ... 5),
            .delete(replica: r, seqs: 70_000 ... 70_123),
        ]
        let data = try JSONEncoder().encode(ops)
        #expect(try JSONDecoder().decode([TextOp].self, from: data) == ops)
        let oneKey = try JSONEncoder().encode(TextOp.insert(start: CharID(replica: r, seq: 9), parent: CharID(replica: r, seq: 8), side: .right, text: "a"))
        #expect(oneKey.count < 64)
    }

    @Test func recordSnapshotRoundTripAndLegacyDecode() throws {
        var d = Device(canvas: canvas)
        d.state.apply([Operation(id: d.builder.clock.last, canvas: canvas, payload: .create(node, .mindmapNode))])
        _ = try d.type(node, ["Một", "Một hai", "Một hai ba", "Một ba"])
        let record = try #require(d.state.objects[node])
        let copy = try JSONDecoder().decode(ObjectRecord.self, from: JSONEncoder().encode(record))
        #expect(copy == record)
        #expect(copy.texts[.body]?.string == "Một ba")

        // Snapshot cũ không có texts.
        var legacy = record
        legacy.texts = [:]; legacy.latestTextOp = nil
        let json = String(decoding: try JSONEncoder().encode(legacy), as: UTF8.self)
        #expect(!json.contains("texts"))
        #expect(try JSONDecoder().decode(ObjectRecord.self, from: Data(json.utf8)) == legacy)
    }

    @Test func latestTimestampCoversTextOps() throws {
        var d = Device(canvas: canvas, now: 5_000)
        let ops = try d.type(node, ["abc"])
        #expect(d.state.latestTimestamp == ops.last?.id)
    }

    @Test func duplicateTextOpIsNotAChange() throws {
        var d = Device(canvas: canvas)
        let ops = try d.type(node, ["abc"])
        #expect(d.state.apply(ops[0]) == false)
    }
}
