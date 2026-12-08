import Geometry
import NodalCore
import Testing
@testable import LayoutEngine

struct TreeLayoutTests {
    /// Cây ngẫu nhiên: nút i có cha là một nút đứng trước.
    static func randomTree(_ count: Int, seed: UInt64) -> (ObjectID, [ObjectID: TreeLayout.Node]) {
        var rng = SystemRandomNumberGenerator()
        _ = seed
        let ids = (0 ..< count).map { _ in ObjectID() }
        var nodes: [ObjectID: TreeLayout.Node] = [:]
        for (i, id) in ids.enumerated() {
            nodes[id] = TreeLayout.Node(size: Size(width: .random(in: 80 ... 220, using: &rng), height: .random(in: 30 ... 90, using: &rng)), children: [])
            if i > 0 { nodes[ids[Int.random(in: 0 ..< i, using: &rng)]]!.children.append(id) }
        }
        return (ids[0], nodes)
    }

    @Test(arguments: [1, 2, 10, 200])
    func noOverlapChildrenToTheRightRootPinned(count: Int) {
        let (root, nodes) = Self.randomTree(count, seed: UInt64(count))
        let frames = TreeLayout().layout(root: root, nodes: nodes, rootOrigin: Point(100, 50))
        #expect(frames.count == count)
        #expect(frames[root]!.origin == Point(100, 50))
        let all = Array(frames.values)
        for i in all.indices { for j in all.indices where i < j {
            #expect(!all[i].insetBy(dx: 0.5, dy: 0.5).intersects(all[j].insetBy(dx: 0.5, dy: 0.5)))
        } }
        for (id, node) in nodes { for child in node.children {
            #expect(frames[child]!.minX >= frames[id]!.maxX + 80 - 1e-9)
        } }
    }

    @Test func parentCenteredOnChildren() {
        let a = ObjectID(), b = ObjectID(), c = ObjectID()
        let size = Size(width: 100, height: 40)
        let nodes = [a: TreeLayout.Node(size: size, children: [b, c]),
                     b: TreeLayout.Node(size: size, children: []), c: TreeLayout.Node(size: size, children: [])]
        let f = TreeLayout(horizontalGap: 50, verticalGap: 20).layout(root: a, nodes: nodes, rootOrigin: .zero)
        #expect(f[b]!.minY < f[c]!.minY) // giữ thứ tự con
        #expect(abs(f[a]!.midY - (f[b]!.midY + f[c]!.midY) / 2) < 1e-9)
        #expect(f[b]!.minX == 150)
    }
}
