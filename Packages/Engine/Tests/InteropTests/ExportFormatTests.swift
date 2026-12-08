import NodalCore
import NodalCRDT
import Testing
@testable import Interop

struct OutlineTests {
    func sample() throws -> CanvasState {
        var state = CanvasState(canvas: CanvasID())
        var b = OperationBuilder(canvas: state.canvas, clock: HybridLogicalClock(replica: ReplicaID()), now: 1)
        let root = CreateNode(frame: [0, 0, 100, 40], title: "Kế hoạch & mục tiêu")
        _ = try Transaction.perform(root, on: &state, builder: &b)
        _ = try Transaction.perform(CreateNode(frame: [200, 100, 100, 40], title: "Quý 2", parent: root.id), on: &state, builder: &b)
        _ = try Transaction.perform(CreateNode(frame: [200, 0, 100, 40], title: "Quý 1 <ưu tiên>", parent: root.id), on: &state, builder: &b)
        return state
    }

    @Test func markdownNestsChildrenInVisualOrder() throws {
        #expect(Outline.markdown(try sample(), title: "Dự án") == """
        # Dự án

        - Kế hoạch & mục tiêu
          - Quý 1 <ưu tiên>
          - Quý 2

        """)
    }

    @Test func opmlEscapesAndNests() throws {
        let opml = Outline.opml(try sample(), title: "Dự án")
        #expect(opml.contains("<outline text=\"Kế hoạch &amp; mục tiêu\">"))
        #expect(opml.contains("<outline text=\"Quý 1 &lt;ưu tiên&gt;\"/>"))
        #expect(opml.hasSuffix("</opml>\n"))
    }
}
