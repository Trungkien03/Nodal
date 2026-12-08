/// R-tree tĩnh, đóng gói theo Sort-Tile-Recursive (STR). Dùng cho culling vùng nhìn và hit-test.
///
/// Spike S1 dựng lại cả cây khi display list đổi (5.000 node: vài ms).
/// TODO: chèn/xoá tăng dần theo op (TDD §4.2) khi DocumentActor có luồng op.
public struct RTree: Sendable {
    public static let nodeCapacity = 16

    private struct Node: Sendable {
        var bounds: Rect
        var first: Int
        var count: Int
        var isLeaf: Bool
    }

    private var nodes: [Node] = []
    private var itemIDs: [Int] = []
    private var itemBounds: [Rect] = []
    private var root = -1

    public var count: Int { itemIDs.count }

    public init() {}

    public init(_ entries: [(id: Int, bounds: Rect)]) {
        guard !entries.isEmpty else { return }
        let packed = Self.strOrder(entries.map { ($0.bounds, $0.id) })
        itemIDs = packed.map(\.1)
        itemBounds = packed.map(\.0)

        var level = Self.group(itemBounds, firstIndex: 0, isLeaf: true)
        while level.count > 1 {
            let ordered = Self.strOrder(level.map { ($0.bounds, $0) }).map(\.1)
            let base = nodes.count
            nodes.append(contentsOf: ordered)
            level = Self.group(ordered.map(\.bounds), firstIndex: base, isLeaf: false)
        }
        root = nodes.count
        nodes.append(level[0])
    }

    /// Thêm ID của mọi phần tử giao với `rect` vào `result` (không theo thứ tự).
    public func query(_ rect: Rect, into result: inout [Int]) {
        guard root >= 0 else { return }
        var stack = [root]
        while let i = stack.popLast() {
            let node = nodes[i]
            guard node.bounds.intersects(rect) else { continue }
            let range = node.first ..< node.first + node.count
            if node.isLeaf {
                for k in range where itemBounds[k].intersects(rect) {
                    result.append(itemIDs[k])
                }
            } else {
                stack.append(contentsOf: range)
            }
        }
    }

    private static func group(_ bounds: [Rect], firstIndex: Int, isLeaf: Bool) -> [Node] {
        stride(from: 0, to: bounds.count, by: nodeCapacity).map { start in
            let end = min(start + nodeCapacity, bounds.count)
            let box = bounds[start + 1 ..< end].reduce(bounds[start]) { $0.union($1) }
            return Node(bounds: box, first: firstIndex + start, count: end - start, isLeaf: isLeaf)
        }
    }

    /// Sắp theo x thành các lát dọc, rồi theo y trong từng lát.
    private static func strOrder<T>(_ items: [(Rect, T)]) -> [(Rect, T)] {
        let pages = (items.count + nodeCapacity - 1) / nodeCapacity
        let sliceSize = Int(Double(pages).squareRoot().rounded(.up)) * nodeCapacity
        let byX = items.sorted { $0.0.midX < $1.0.midX }
        var out: [(Rect, T)] = []
        out.reserveCapacity(items.count)
        for start in stride(from: 0, to: byX.count, by: sliceSize) {
            out += byX[start ..< min(start + sliceSize, byX.count)].sorted { $0.0.midY < $1.0.midY }
        }
        return out
    }
}
