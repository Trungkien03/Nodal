import Foundation
import Geometry
import NodalCore
import NodalCRDT

/// Đặt một thuộc tính kiểu dáng (màu, nét, cỡ chữ, kiểu đường…) cho nhiều đối tượng.
struct SetStyle: Command {
    var ids: Set<ObjectID>
    var field: Field
    var value: FieldValue
    var name: String

    func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        for id in ids.sorted(by: { $0.rawValue.uuidString < $1.rawValue.uuidString }) where state.isLive(id) {
            b.set(id, field, value)
        }
    }
}

/// Nét vẽ tay (bút): frame bao quanh và các điểm chuẩn hoá theo frame (đổi kích thước là co giãn nét).
struct CreateInk: Command {
    let id = ObjectID()
    var frame: Rect
    var normalized: [Double]
    var color: UInt32
    var width: Double
    var name: String { "Vẽ tay" }

    /// `points` toạ độ thế giới; frame nới thêm nửa nét.
    init?(points: [Point], color: UInt32, width: Double) {
        guard points.count >= 2, var box = Rect.bounding(points) else { return nil }
        box = box.insetBy(dx: -width / 2, dy: -width / 2)
        frame = box
        normalized = points.flatMap { [($0.x - box.minX) / box.size.width, ($0.y - box.minY) / box.size.height] }
        self.color = color
        self.width = width
    }

    func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        let last = state.liveObjects.last.map(state.orderKey(of:))
        b.create(id, .ink)
        b.set(id, .frame, .doubles([frame.minX, frame.minY, frame.size.width, frame.size.height]))
        b.set(id, .points, .doubles(normalized))
        b.set(id, .stroke, .int(Int64(color)))
        b.set(id, .strokeWidth, .double(width))
        b.set(id, .orderKey, .string(FractionalIndex.between(last, nil, jitter: b.replica.jitter)))
    }
}

/// Kéo connector từ cổng nối ra chỗ trống: tạo nút mới và nối vào trong một bước undo.
struct CreateConnectedNode: Command {
    var node: CreateNode
    var source: ObjectID
    var edge = ObjectID()
    var name: String { "Thêm nút nối tiếp" }

    func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        guard state.isLive(source) else { throw NodalError.objectNotFound(source) }
        try node.makeOperations(on: state, into: &b)
        // Khoá thứ tự sau nút mới: connector nằm trên cùng.
        let last = state.liveObjects.last.map(state.orderKey(of:))
        let nodeKey = FractionalIndex.between(last, nil, jitter: b.replica.jitter)
        b.create(edge, .edge)
        b.set(edge, .source, .object(source))
        b.set(edge, .target, .object(node.id))
        b.set(edge, .orderKey, .string(FractionalIndex.between(nodeKey, nil, jitter: b.replica.jitter &+ 1)))
    }
}

// MARK: Phạm vi trang / lớp

/// Bọc một lệnh: mọi đối tượng nó tạo ra được đặt vào trang và lớp đang làm việc.
struct Scoped<Inner: Command>: Command {
    var inner: Inner
    var page: ObjectID?
    var layer: ObjectID?
    var name: String { inner.name }

    func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        let start = b.operations.count
        try inner.makeOperations(on: state, into: &b)
        guard page != nil || layer != nil else { return }
        var created: [(ObjectID, ObjectKind)] = []
        for op in b.operations[start...] {
            if case let .create(id, kind) = op.payload, kind != .page { created.append((id, kind)) }
        }
        for (id, kind) in created {
            if let page { b.set(id, .page, .object(page)) }
            if let layer, kind != .layer, kind != .comment { b.set(id, .layer, .object(layer)) }
        }
    }
}

// MARK: Connector

/// Tạo connector; mỗi đầu gắn vào nút hoặc là điểm tự do.
struct CreateConnector: Command {
    let id = ObjectID()
    var from: SceneBuilder.End
    var to: SceneBuilder.End
    var name: String { "Nối" }

    func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        let last = state.liveObjects.last.map(state.orderKey(of:))
        b.create(id, .edge)
        SetEdgeEnd.write(from, source: true, of: id, into: &b)
        SetEdgeEnd.write(to, source: false, of: id, into: &b)
        b.set(id, .orderKey, .string(FractionalIndex.between(last, nil, jitter: b.replica.jitter)))
    }
}

/// Gắn lại / tháo một đầu connector.
struct SetEdgeEnd: Command {
    var edge: ObjectID
    var source: Bool
    var end: SceneBuilder.End
    var name: String { "Nối lại" }

    func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        guard state.isLive(edge) else { throw NodalError.objectNotFound(edge) }
        Self.write(end, source: source, of: edge, into: &b)
    }

    static func write(_ end: SceneBuilder.End, source: Bool, of id: ObjectID, into b: inout OperationBuilder) {
        let (objectField, pointField): (Field, Field) = source ? (.source, .sourcePoint) : (.target, .targetPoint)
        switch end {
        case let .node(n):
            b.set(id, objectField, .object(n))
        case let .point(p):
            b.set(id, objectField, .object(nil))
            b.set(id, pointField, .doubles([p.x, p.y]))
        }
    }
}

/// Dời đầu tự do của các connector (kéo cả đường).
struct ShiftEdges: Command {
    var points: [ObjectID: (source: Point?, target: Point?)]
    var name: String { "Di chuyển" }

    func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        for (id, p) in points.sorted(by: { $0.key.rawValue.uuidString < $1.key.rawValue.uuidString }) where state.isLive(id) {
            if let s = p.source { b.set(id, .sourcePoint, .doubles([s.x, s.y])) }
            if let t = p.target { b.set(id, .targetPoint, .doubles([t.x, t.y])) }
        }
    }
}

/// Nhiều lệnh thành một bước undo.
struct Batch: Command {
    var commands: [any Command]
    var name: String

    func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        for c in commands { try c.makeOperations(on: state, into: &b) }
    }
}

// MARK: Thứ tự

/// Đưa lên trên cùng / xuống dưới cùng (giữ thứ tự tương đối trong vùng chọn).
struct Reorder: Command {
    var ids: [ObjectID] // theo z-order hiện tại
    var toFront: Bool
    var name: String { toFront ? "Đưa lên trên cùng" : "Đưa xuống dưới cùng" }

    func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        let all = state.liveObjects
        if toFront {
            var key = all.last.map(state.orderKey(of:))
            for id in ids where state.isLive(id) {
                key = FractionalIndex.between(key, nil, jitter: b.replica.jitter)
                b.set(id, .orderKey, .string(key!))
            }
        } else {
            var key = all.first.map(state.orderKey(of:))
            for id in ids.reversed() where state.isLive(id) {
                key = FractionalIndex.between(nil, key, jitter: b.replica.jitter)
                b.set(id, .orderKey, .string(key!))
            }
        }
    }
}

// MARK: Trang, lớp, bình luận

/// Thêm trang. Lần đầu thêm thì tạo luôn đối tượng cho trang ngầm định ("Trang 1") để giữ thứ tự.
struct AddPage: Command {
    let id = ObjectID()
    let firstID = ObjectID()
    var title: String
    var name: String { "Thêm trang" }

    func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        let pages = state.liveObjects.filter { state.kind(of: $0) == .page }
        if pages.isEmpty {
            // Trang ngầm định thành trang thật, đứng trước mọi thứ.
            b.create(firstID, .page)
            b.set(firstID, .title, .string("Trang 1"))
            b.set(firstID, .orderKey, .string(FractionalIndex.between(nil, state.liveObjects.first.map(state.orderKey(of:)),
                                                                      jitter: b.replica.jitter)))
        }
        b.create(id, .page)
        b.set(id, .title, .string(title))
        b.set(id, .orderKey, .string(FractionalIndex.between(state.liveObjects.last.map(state.orderKey(of:)), nil,
                                                             jitter: b.replica.jitter)))
    }
}

/// Xoá trang cùng mọi đối tượng trên đó (một bước undo).
struct DeletePage: Command {
    var page: ObjectID
    var name: String { "Xoá trang" }

    func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        let structure = DocumentStructure(state)
        guard structure.pages.count > 1 else { return }
        var ids = [page]
        for id in state.liveObjects where id != page && state.kind(of: id) != .page && structure.page(of: id) == page {
            ids.append(id)
        }
        for id in ids { b.set(id, .isDeleted, .bool(true)) }
    }
}

struct AddLayer: Command {
    let id = ObjectID()
    var title: String
    var page: ObjectID?
    var name: String { "Thêm lớp" }

    func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        let last = state.liveObjects.last.map(state.orderKey(of:))
        b.create(id, .layer)
        b.set(id, .title, .string(title))
        b.set(id, .orderKey, .string(FractionalIndex.between(last, nil, jitter: b.replica.jitter)))
        if let page { b.set(id, .page, .object(page)) }
    }
}

struct AddComment: Command {
    let id = ObjectID()
    var target: ObjectID?
    var parent: ObjectID?
    var text: String
    var author: String
    var date: Date
    var page: ObjectID?
    var name: String { parent == nil ? "Thêm bình luận" : "Trả lời bình luận" }

    func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        let last = state.liveObjects.last.map(state.orderKey(of:))
        b.create(id, .comment)
        b.set(id, .title, .string(text))
        b.set(id, .author, .string(author))
        b.set(id, .createdAt, .double(date.timeIntervalSince1970))
        b.set(id, .orderKey, .string(FractionalIndex.between(last, nil, jitter: b.replica.jitter)))
        if let target { b.set(id, .target, .object(target)) }
        if let parent { b.set(id, .parent, .object(parent)) }
        if let page { b.set(id, .page, .object(page)) }
    }
}

// MARK: Cạnh cây → connector

/// Biến cạnh cây (cha → con) thành connector thật để chọn, đổi kiểu, gắn nhãn như mọi connector khác.
/// Giữ nguyên quan hệ cha–con (sắp xếp cây vẫn chạy); giao diện giống cạnh cây cũ.
struct LinkTree: Command {
    var parent: ObjectID
    var child: ObjectID
    var edge = ObjectID()
    var name: String { "Chọn nhánh" }

    func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        guard state.isLive(parent), state.isLive(child) else { throw NodalError.objectNotFound(child) }
        let last = state.liveObjects.last.map(state.orderKey(of:))
        b.create(edge, .edge)
        b.set(edge, .source, .object(parent))
        b.set(edge, .target, .object(child))
        b.set(edge, .lineStyle, .string("orthogonal"))
        b.set(edge, .endMarker, .string("none"))
        b.set(edge, .stroke, .int(0x9DB4E8))
        b.set(edge, .strokeWidth, .double(2))
        b.set(edge, .orderKey, .string(FractionalIndex.between(last, nil, jitter: b.replica.jitter)))
    }
}
