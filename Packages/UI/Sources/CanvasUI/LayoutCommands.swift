import Geometry
import LayoutEngine
import NodalCore
import NodalCRDT
import simd

/// Gốc của cây chứa `id` (theo cha hiệu lực).
func treeRoot(of id: ObjectID, in state: CanvasState) -> ObjectID {
    var current = id
    var steps = 0
    while let parent = state.effectiveParent(of: current), steps < state.objects.count {
        current = parent
        steps += 1
    }
    return current
}

/// Sắp xếp lại toàn bộ cây chứa `node` bằng `TreeLayout`; chỉ ghi frame của nút thực sự đổi chỗ.
///
/// Tạm thời vị trí sau sắp xếp được lưu như vị trí thường (một bước undo). TDD §7 dự kiến vị trí
/// auto-layout là dữ liệu dẫn xuất + `manualOffset`; chuyển sang mô hình đó khi làm layout tự động liên tục.
struct ArrangeTree: Command {
    var node: ObjectID
    var layout = TreeLayout()
    var name: String { "Sắp xếp nhánh" }

    func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        guard state.isLive(node) else { throw NodalError.objectNotFound(node) }
        let root = treeRoot(of: node, in: state)
        guard let rootFrame = state.frame(of: root) else { return }

        var children: [ObjectID: [ObjectID]] = [:]
        for (child, parent) in state.effectiveParents() { children[parent, default: []].append(child) }
        var nodes: [ObjectID: TreeLayout.Node] = [:]
        var stack = [root]
        while let id = stack.popLast(), nodes[id] == nil {
            guard let f = state.frame(of: id) else { continue }
            // Con theo thứ tự dọc hiện tại: người dùng kéo nhánh lên/xuống thì giữ ý đó.
            let kids = (children[id] ?? []).sorted { (state.frame(of: $0)?.y ?? 0, state.orderKey(of: $0)) < (state.frame(of: $1)?.y ?? 0, state.orderKey(of: $1)) }
            nodes[id] = TreeLayout.Node(size: Size(width: f.z, height: f.w), children: kids)
            stack += kids
        }
        let frames = layout.layout(root: root, nodes: nodes, rootOrigin: Point(rootFrame.x, rootFrame.y))
        var changed: [ObjectID: SIMD4<Double>] = [:]
        for (id, r) in frames {
            let new = SIMD4(r.minX, r.minY, r.size.width, r.size.height)
            if let old = state.frame(of: id), simd_reduce_max(simd_abs(old - new)) > 0.5 { changed[id] = new }
        }
        guard !changed.isEmpty else { return }
        try SetFrames(changed).makeOperations(on: state, into: &b)
    }
}

/// Thêm nhánh con rồi sắp xếp cây trong cùng một bước undo.
struct AddChildArranged: Command {
    var node: CreateNode
    var name: String { "Thêm nhánh" }

    func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        let start = b.operations.count
        try node.makeOperations(on: state, into: &b)
        var next = state
        next.apply(b.operations[start...])
        try ArrangeTree(node: node.id).makeOperations(on: next, into: &b)
    }
}
