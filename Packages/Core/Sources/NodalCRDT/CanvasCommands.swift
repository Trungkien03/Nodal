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
        // Connector nối vào nút bị xoá cũng xoá theo (cùng bước undo nên hoàn tác đưa về cả hai).
        for id in state.liveObjects where state.kind(of: id) == .edge {
            guard case let .object(s?)? = state.value(.source, of: id), case let .object(t?)? = state.value(.target, of: id) else { continue }
            if all.contains(s) || all.contains(t) { all.insert(id) }
        }
        for id in all.sorted(by: { $0.rawValue.uuidString < $1.rawValue.uuidString }) {
            b.set(id, .isDeleted, .bool(true))
        }
    }
}

/// Nối hai nút bằng connector (sơ đồ: BPMN, UML, ERD…). Đường đi được định tuyến khi vẽ,
/// không lưu: chỉ hai đầu là dữ liệu.
public struct CreateEdge: Command {
    public let id: ObjectID
    public var source: ObjectID
    public var target: ObjectID
    public var name: String { "Nối" }

    public init(id: ObjectID = ObjectID(), from source: ObjectID, to target: ObjectID) {
        self.id = id; self.source = source; self.target = target
    }

    public func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        for end in [source, target] where !state.isLive(end) { throw NodalError.objectNotFound(end) }
        let last = state.liveObjects.last.map(state.orderKey(of:))
        b.create(id, .edge)
        b.set(id, .source, .object(source))
        b.set(id, .target, .object(target))
        b.set(id, .orderKey, .string(FractionalIndex.between(last, nil, jitter: b.replica.jitter)))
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
    public var jitter: UInt64 {
        withUnsafeBytes(of: rawValue.uuid) { $0.load(as: UInt64.self) } | 1
    }
}

// MARK: Văn bản

/// Một chỗ sửa liền: thay các ký tự `range` (tính theo `Character`) bằng `replacement`.
public struct TextChange: Sendable, Equatable {
    public var range: Range<Int>
    public var replacement: String

    public init(range: Range<Int>, replacement: String) {
        self.range = range
        self.replacement = replacement
    }

    /// Khác biệt giữa hai chuỗi, gộp thành một chỗ sửa (bỏ phần đầu và phần cuối chung).
    /// Ô soạn thảo đổi chuỗi theo từng thao tác nên một chỗ sửa là đủ.
    public static func between(_ old: String, _ new: String) -> TextChange? {
        guard old != new else { return nil }
        let a = Array(old), b = Array(new)
        var prefix = 0
        while prefix < a.count, prefix < b.count, a[prefix] == b[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < a.count - prefix, suffix < b.count - prefix, a[a.count - 1 - suffix] == b[b.count - 1 - suffix] {
            suffix += 1
        }
        return TextChange(range: prefix ..< a.count - suffix, replacement: String(b[prefix ..< b.count - suffix]))
    }

    /// Dời chỗ sửa này (viết trên `base`) sang văn bản đã có thêm chỗ sửa `other` (cũng viết trên `base`),
    /// vì op từ máy khác tới trong lúc người dùng gõ.
    public func rebased(over other: TextChange) -> TextChange {
        let delta = other.replacement.count - other.range.count
        func map(_ p: Int, end: Bool) -> Int {
            if p < other.range.lowerBound || (p == other.range.lowerBound && !end) { return p }
            if p >= other.range.upperBound { return p + delta }
            return other.range.lowerBound + other.replacement.count
        }
        let lo = map(range.lowerBound, end: false)
        let hi = max(lo, map(range.upperBound, end: true))
        return TextChange(range: lo ..< hi, replacement: replacement)
    }
}

/// Sửa trường văn bản: ô soạn thảo gửi chuỗi trước (`base`) và sau (`new`) khi người dùng gõ.
///
/// Nếu state đã khác `base` (op từ máy khác tới giữa chừng), chỗ sửa được dời theo thay đổi đó
/// thay vì ghi đè lên nó.
public struct EditText: Command {
    public let object: ObjectID
    public let field: Field
    public let base: String
    public let new: String
    public var name: String { "Sửa ghi chú" }

    public init(_ object: ObjectID, field: Field = .body, from base: String, to new: String) {
        self.object = object
        self.field = field
        self.base = base
        self.new = new
    }

    public func makeOperations(on state: CanvasState, into builder: inout OperationBuilder) throws {
        guard var change = TextChange.between(base, new) else { return }
        let crdt = state.textCRDT(field, of: object) ?? TextCRDT()
        let current = crdt.string
        if current != base, let remote = TextChange.between(base, current) {
            change = change.rebased(over: remote)
        }
        let count = crdt.count
        let range = min(change.range.lowerBound, count) ..< min(change.range.upperBound, count)
        for op in crdt.makeDelete(range) { builder.text(object, field, op) }
        if let insert = crdt.makeInsert(change.replacement, at: range.lowerBound, replica: builder.replica,
                                        nextSeq: crdt.nextSeq(for: builder.replica)) {
            builder.text(object, field, insert)
        }
    }
}
