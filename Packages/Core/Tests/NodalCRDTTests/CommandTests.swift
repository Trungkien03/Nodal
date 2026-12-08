import NodalCore
import Testing
@testable import NodalCRDT

struct CommandTests {
    let canvas = CanvasID()
    var state: CanvasState
    var builder: OperationBuilder

    init() {
        state = CanvasState(canvas: canvas)
        builder = OperationBuilder(canvas: canvas, clock: HybridLogicalClock(replica: ReplicaID()), now: 100)
    }

    mutating func run(_ c: some Command) throws -> Transaction {
        try Transaction.perform(c, on: &state, builder: &builder)
    }

    @Test mutating func undoCreateDeletesAndRedoRestores() throws {
        let create = CreateNode(frame: [0, 0, 100, 40], title: "Gốc")
        let tx = try run(create)
        #expect(state.liveObjects == [create.id])

        let undo = try run(tx.inverse())
        #expect(state.liveObjects.isEmpty)

        _ = try run(undo.inverse())
        #expect(state.liveObjects == [create.id])
        #expect(state.title(of: create.id) == "Gốc")
    }

    @Test mutating func undoMoveRestoresFrame() throws {
        let create = CreateNode(frame: [0, 0, 100, 40], title: "A")
        _ = try run(create)
        let move = try run(SetFrames([create.id: [50, 60, 100, 40]]))
        _ = try run(move.inverse())
        #expect(state.frame(of: create.id) == [0, 0, 100, 40])
    }

    @Test mutating func selectiveUndoKeepsOtherUsersLaterEdit() throws {
        let create = CreateNode(frame: [0, 0, 100, 40], title: "A")
        _ = try run(create)
        let rename = try run(SetTitle(create.id, "Của tôi"))

        // Người khác đổi tên sau đó.
        var other = OperationBuilder(canvas: canvas, clock: HybridLogicalClock(replica: ReplicaID()), now: 10_000)
        other.set(create.id, .title, .string("Của bạn"))
        state.apply(other.operations)

        _ = try run(rename.inverse())
        #expect(state.title(of: create.id) == "Của bạn")
    }

    @Test mutating func deleteRemovesDescendantsAndUndoBringsThemBack() throws {
        let root = CreateNode(frame: [0, 0, 1, 1], title: "Gốc")
        _ = try run(root)
        let child = CreateNode(frame: [0, 0, 1, 1], title: "Con", parent: root.id)
        _ = try run(child)
        let grandchild = CreateNode(frame: [0, 0, 1, 1], title: "Cháu", parent: child.id)
        _ = try run(grandchild)

        let delete = try run(DeleteObjects([root.id]))
        #expect(state.liveObjects.isEmpty)
        _ = try run(delete.inverse())
        #expect(Set(state.liveObjects) == [root.id, child.id, grandchild.id])
        #expect(state.effectiveParent(of: grandchild.id) == child.id)
    }

    @Test mutating func reparentRejectsLocalCycle() throws {
        let a = CreateNode(frame: [0, 0, 1, 1], title: "A")
        _ = try run(a)
        let b = CreateNode(frame: [0, 0, 1, 1], title: "B", parent: a.id)
        _ = try run(b)
        #expect(throws: NodalError.cycleDetected(a.id)) { try run(Reparent(a.id, to: b.id)) }
    }

    @Test mutating func newNodesAppendToZOrder() throws {
        let ids = try (0 ..< 5).map { i -> ObjectID in
            let c = CreateNode(frame: [0, 0, 1, 1], title: "\(i)")
            _ = try run(c)
            return c.id
        }
        #expect(state.liveObjects == ids)
    }
}
