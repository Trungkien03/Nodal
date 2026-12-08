import NodalCore

/// Tạo một node (shape/mindmap/sticky…), đặt ở cuối z-order hoặc cuối danh sách con của `parent`.
public struct CreateNode: Command {
    public let id: ObjectID
    public var kind: ObjectKind
    public var frame: SIMD4<Double>
    public var title: String
    public var parent: ObjectID?
    public var fill: UInt32?
    public var name: String { "Thêm nút" }

    public init(id: ObjectID = ObjectID(), kind: ObjectKind = .mindmapNode, frame: SIMD4<Double>,
                title: String, parent: ObjectID? = nil, fill: UInt32? = nil) {
        self.id = id; self.kind = kind; self.frame = frame; self.title = title; self.parent = parent; self.fill = fill
    }

    public func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        if let parent, !state.isLive(parent) { throw NodalError.objectNotFound(parent) }
        let last = state.liveObjects.last.map(state.orderKey(of:))
        b.create(id, kind)
        b.set(id, .frame, .doubles([frame.x, frame.y, frame.z, frame.w]))
        b.set(id, .title, .string(title))
        b.set(id, .orderKey, .string(FractionalIndex.between(last, nil, jitter: b.replica.jitter)))
        if let parent { b.set(id, .parent, .object(parent)) }
        if let fill { b.set(id, .fill, .int(Int64(fill))) }
    }
}

/// Đặt frame mới cho nhiều đối tượng (kết thúc một lần kéo).
public struct SetFrames: Command {
    public var frames: [ObjectID: SIMD4<Double>]
    public var name: String

    public init(_ frames: [ObjectID: SIMD4<Double>], name: String = "Di chuyển") {
        self.frames = frames
        self.name = name
    }

    public func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        for (id, f) in frames.sorted(by: { $0.key.rawValue.uuidString < $1.key.rawValue.uuidString }) {
            guard state.isLive(id) else { throw NodalError.objectNotFound(id) }
            b.set(id, .frame, .doubles([f.x, f.y, f.z, f.w]))
        }
    }
}

public struct SetTitle: Command {
    public var id: ObjectID
    public var title: String
    public var name: String { "Đổi tên" }

    public init(_ id: ObjectID, _ title: String) { self.id = id; self.title = title }

    public func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        guard state.isLive(id) else { throw NodalError.objectNotFound(id) }
        b.set(id, .title, .string(title))
    }
}

/// Xoá đối tượng cùng toàn bộ con cháu (tombstone, undo được).
public struct DeleteObjects: Command {
    public var ids: Set<ObjectID>
    public var name: String { "Xoá" }

    public init(_ ids: Set<ObjectID>) { self.ids = ids }

    public func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        var all = Set<ObjectID>()
        var stack = Array(ids.filter(state.isLive))
        while let id = stack.popLast() {
            if all.insert(id).inserted { stack += state.children(of: id) }
        }
        for id in all.sorted(by: { $0.rawValue.uuidString < $1.rawValue.uuidString }) {
            b.set(id, .isDeleted, .bool(true))
        }
    }
}

/// Đổi cha (mindmap). Từ chối nếu tạo chu trình trên máy này; chu trình do sửa đồng thời
/// được `CanvasState.effectiveParent` giải.
public struct Reparent: Command {
    public var id: ObjectID
    public var parent: ObjectID?
    public var name: String { "Đổi nút cha" }

    public init(_ id: ObjectID, to parent: ObjectID?) { self.id = id; self.parent = parent }

    public func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        guard state.isLive(id) else { throw NodalError.objectNotFound(id) }
        if let parent {
            guard state.isLive(parent) else { throw NodalError.objectNotFound(parent) }
            if parent == id || state.isAncestor(id, of: parent) { throw NodalError.cycleDetected(id) }
        }
        b.set(id, .parent, .object(parent))
    }
}

extension ReplicaID {
    /// Số ổn định suy từ ReplicaID, dùng làm hậu tố khoá thứ tự.
    var jitter: UInt64 {
        withUnsafeBytes(of: rawValue.uuid) { $0.load(as: UInt64.self) } | 1
    }
}
