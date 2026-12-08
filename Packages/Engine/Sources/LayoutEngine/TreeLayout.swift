import Geometry
import NodalCore

/// Bố cục cây mindmap theo chiều ngang: gốc bên trái, con xếp thành cột bên phải.
///
/// Mỗi độ sâu là một cột rộng bằng nút rộng nhất ở độ sâu đó; mỗi cây con chiếm một dải dọc
/// đủ cho toàn bộ con cháu, nút cha căn giữa dải của các con. Không có hai nút nào chồng nhau.
/// TODO: thêm bố cục radial và fishbone (TDD §7); Walker/van der Ploeg cho cây gọn hơn.
public struct TreeLayout: Sendable {
    public struct Node: Sendable {
        public var size: Size
        public var children: [ObjectID]

        public init(size: Size, children: [ObjectID]) {
            self.size = size
            self.children = children
        }
    }

    public var horizontalGap: Double
    public var verticalGap: Double

    public init(horizontalGap: Double = 80, verticalGap: Double = 16) {
        self.horizontalGap = horizontalGap
        self.verticalGap = verticalGap
    }

    /// Frame của mọi nút trong cây. Gốc giữ nguyên góc trên-trái `rootOrigin`.
    public func layout(root: ObjectID, nodes: [ObjectID: Node], rootOrigin: Point) -> [ObjectID: Rect] {
        guard let rootNode = nodes[root] else { return [:] }

        // Độ rộng cột theo độ sâu, chiều cao dải của từng cây con (duyệt sau, không đệ quy).
        var columnWidth: [Double] = []
        var depth: [ObjectID: Int] = [root: 0]
        var order: [ObjectID] = []
        var stack = [root]
        var visited: Set<ObjectID> = []
        while let id = stack.popLast() {
            guard visited.insert(id).inserted, let node = nodes[id] else { continue }
            order.append(id)
            let d = depth[id]!
            if columnWidth.count <= d { columnWidth.append(0) }
            columnWidth[d] = max(columnWidth[d], node.size.width)
            for child in node.children.reversed() where nodes[child] != nil && !visited.contains(child) {
                depth[child] = d + 1
                stack.append(child)
            }
        }
        var band: [ObjectID: Double] = [:]
        for id in order.reversed() {
            let node = nodes[id]!
            let kids = node.children.filter { band[$0] != nil && depth[$0] == depth[id]! + 1 }
            let stacked = kids.reduce(0) { $0 + band[$1]! } + Double(max(kids.count - 1, 0)) * verticalGap
            band[id] = max(node.size.height, stacked)
        }

        var columnX: [Double] = [rootOrigin.x]
        for d in columnWidth.indices.dropLast() { columnX.append(columnX[d] + columnWidth[d] + horizontalGap) }

        // Đặt từ trên xuống: dải của nút bắt đầu tại `top`.
        var frames: [ObjectID: Rect] = [:]
        let rootTop = rootOrigin.y - (band[root]! - rootNode.size.height) / 2
        var queue: [(ObjectID, Double)] = [(root, rootTop)]
        while let (id, top) = queue.popLast() {
            let node = nodes[id]!, d = depth[id]!
            frames[id] = Rect(x: columnX[d], y: top + (band[id]! - node.size.height) / 2,
                              width: node.size.width, height: node.size.height)
            let kids = node.children.filter { depth[$0] == d + 1 && frames[$0] == nil && band[$0] != nil }
            let stacked = kids.reduce(0) { $0 + band[$1]! } + Double(max(kids.count - 1, 0)) * verticalGap
            var y = top + (band[id]! - stacked) / 2
            for child in kids {
                queue.append((child, y))
                y += band[child]! + verticalGap
            }
        }
        return frames
    }
}
