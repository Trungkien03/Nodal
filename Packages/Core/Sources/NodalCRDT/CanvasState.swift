import NodalCore
import simd

/// Một đối tượng trên canvas ở dạng CRDT: loại + một thanh ghi LWW cho mỗi trường.
public struct ObjectRecord: Sendable, Equatable, Codable {
    /// nil khi op `set` tới trước op `create` (nhận op sai thứ tự).
    public internal(set) var kind: ObjectKind?
    public internal(set) var createdBy: OpID?
    public internal(set) var fields: [Field: LWWRegister<FieldValue>] = [:]
    /// Trường văn bản dài (CRDT chuỗi), tách khỏi thanh ghi LWW.
    public internal(set) var texts: [Field: TextCRDT] = [:]
    /// HLC lớn nhất trong các op văn bản đã áp, để đồng hồ cục bộ luôn đi sau chúng.
    public internal(set) var latestTextOp: OpID?

    init() {}

    enum CodingKeys: String, CodingKey { case kind, createdBy, fields, texts, latestTextOp }

    // Snapshot cũ (trước ADR-002) không có `texts`.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decodeIfPresent(ObjectKind.self, forKey: .kind)
        createdBy = try c.decodeIfPresent(OpID.self, forKey: .createdBy)
        fields = try c.decodeIfPresent([Field: LWWRegister<FieldValue>].self, forKey: .fields) ?? [:]
        texts = try c.decodeIfPresent([Field: TextCRDT].self, forKey: .texts) ?? [:]
        latestTextOp = try c.decodeIfPresent(OpID.self, forKey: .latestTextOp)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(kind, forKey: .kind)
        try c.encodeIfPresent(createdBy, forKey: .createdBy)
        try c.encode(fields, forKey: .fields)
        if !texts.isEmpty { try c.encode(texts, forKey: .texts) }
        try c.encodeIfPresent(latestTextOp, forKey: .latestTextOp)
    }
}

/// Trạng thái canvas: một giá trị (value type) được dựng hoàn toàn từ tập op.
///
/// Áp dụng op có tính giao hoán, kết hợp và lũy đẳng: hai replica nhận cùng tập op
/// (bất kể thứ tự, bất kể trùng lặp) luôn có `CanvasState` bằng nhau.
public struct CanvasState: Sendable, Equatable, Codable {
    public let canvas: CanvasID
    public private(set) var objects: [ObjectID: ObjectRecord]

    public init(canvas: CanvasID, objects: [ObjectID: ObjectRecord] = [:]) {
        self.canvas = canvas
        self.objects = objects
    }

    // MARK: Áp dụng op

    /// Trả về `true` nếu state thay đổi. Op của canvas khác bị bỏ qua.
    @discardableResult
    public mutating func apply(_ op: Operation) -> Bool {
        guard op.canvas == canvas else { return false }
        switch op.payload {
        case let .create(id, kind):
            var record = objects[id] ?? ObjectRecord()
            // Hai op create cùng ID (hiếm): op nhỏ nhất thắng để mọi máy cùng kết quả.
            guard record.createdBy.map({ op.id < $0 }) ?? true else { return false }
            record.kind = kind
            record.createdBy = op.id
            objects[id] = record
            return true

        case let .set(id, field, value):
            var record = objects[id] ?? ObjectRecord()
            if var register = record.fields[field] {
                guard register.set(value, at: op.id) else { return false }
                record.fields[field] = register
            } else {
                record.fields[field] = LWWRegister(value, at: op.id)
            }
            objects[id] = record
            return true

        case let .text(id, field, textOp):
            var record = objects.removeValue(forKey: id) ?? ObjectRecord()
            // Bỏ trống chỗ trong từ điển khi sửa để TextCRDT được sửa tại chỗ, không chép.
            var text = record.texts.removeValue(forKey: field) ?? TextCRDT()
            let changed = text.apply(textOp)
            record.texts[field] = text
            if changed, record.latestTextOp.map({ $0 < op.id }) ?? true { record.latestTextOp = op.id }
            objects[id] = record
            return changed
        }
    }

    @discardableResult
    public mutating func apply(_ ops: some Sequence<Operation>) -> Bool {
        var changed = false
        for op in ops { changed = apply(op) || changed }
        return changed
    }

    // MARK: Đọc

    public func value(_ field: Field, of id: ObjectID) -> FieldValue? {
        objects[id]?.fields[field]?.value
    }

    public func register(_ field: Field, of id: ObjectID) -> LWWRegister<FieldValue>? {
        objects[id]?.fields[field]
    }

    /// Đã được tạo và chưa bị xoá.
    public func isLive(_ id: ObjectID) -> Bool {
        guard let record = objects[id], record.kind != nil else { return false }
        if case .bool(true)? = record.fields[.isDeleted]?.value { return false }
        return true
    }

    public func kind(of id: ObjectID) -> ObjectKind? { objects[id]?.kind }

    public func title(of id: ObjectID) -> String? {
        if case let .string(s)? = value(.title, of: id) { return s }
        return nil
    }

    /// (x, y, width, height)
    public func frame(of id: ObjectID) -> SIMD4<Double>? {
        if case let .doubles(v)? = value(.frame, of: id), v.count == 4 { return SIMD4(v[0], v[1], v[2], v[3]) }
        return nil
    }

    /// Hai đầu của connector, nếu đối tượng là connector còn sống và cả hai đầu còn sống.
    public func edgeEnds(of id: ObjectID) -> (source: ObjectID, target: ObjectID)? {
        guard kind(of: id) == .edge, isLive(id),
              case let .object(s?)? = value(.source, of: id), case let .object(t?)? = value(.target, of: id),
              isLive(s), isLive(t) else { return nil }
        return (s, t)
    }

    /// Văn bản của trường dạng văn bản (`.body`…); rỗng nếu chưa có.
    public func text(_ field: Field, of id: ObjectID) -> String {
        objects[id]?.texts[field]?.string ?? ""
    }

    public func textCRDT(_ field: Field, of id: ObjectID) -> TextCRDT? {
        objects[id]?.texts[field]
    }

    public func orderKey(of id: ObjectID) -> String {
        if case let .string(s)? = value(.orderKey, of: id) { return s }
        return ""
    }

    /// Đối tượng còn sống, theo z-order: orderKey rồi tới ObjectID (phá hòa tất định).
    public var liveObjects: [ObjectID] {
        // Lấy khoá một lần cho mỗi đối tượng, không tra từ điển trong mỗi lần so sánh.
        var keyed: [(key: String, id: ObjectID)] = []
        keyed.reserveCapacity(objects.count)
        for (id, record) in objects where record.kind != nil {
            if case .bool(true)? = record.fields[.isDeleted]?.value { continue }
            let key: String = if case let .string(k)? = record.fields[.orderKey]?.value { k } else { "" }
            keyed.append((key, id))
        }
        keyed.sort { $0.key != $1.key ? $0.key < $1.key : $0.id.rawValue.uuidString < $1.id.rawValue.uuidString }
        return keyed.map(\.id)
    }

    /// Dấu thời gian lớn nhất trong state, để đồng hồ cục bộ luôn đi sau mọi op đã thấy.
    public var latestTimestamp: Timestamp? {
        objects.values.lazy.flatMap { r in
            r.fields.values.map(\.timestamp) + [r.createdBy, r.latestTextOp].compactMap { $0 }
        }.max()
    }

    // MARK: Cây (mindmap)

    /// Cha hiệu lực sau khi giải chu trình.
    ///
    /// Hai lệnh di chuyển đồng thời có thể tạo chu trình (A dưới B, B dưới A). Trong mỗi chu trình,
    /// cạnh có HLC nhỏ nhất bị bỏ (nút đó thành gốc). Kết quả chỉ phụ thuộc state nên mọi máy giống nhau.
    /// Cha đã bị xoá cũng coi như không có cha.
    public func effectiveParent(of id: ObjectID) -> ObjectID? {
        guard let parent = storedParent(of: id) else { return nil }
        var path: [ObjectID] = [id]
        var current = parent
        while true {
            if current == id {
                let weakest = path.min { parentTimestamp($0) < parentTimestamp($1) }
                return weakest == id ? nil : parent
            }
            if path.contains(current) { return parent } // chu trình phía trên, không chứa id
            path.append(current)
            guard let next = storedParent(of: current) else { return parent }
            current = next
        }
    }

    /// Cha hiệu lực của mọi đối tượng còn sống trong một lượt O(n) — dùng khi dựng cả scene.
    /// Kết quả trùng với gọi `effectiveParent(of:)` cho từng đối tượng.
    public func effectiveParents() -> [ObjectID: ObjectID] {
        var stored: [ObjectID: ObjectID] = [:]
        for id in objects.keys where isLive(id) {
            if let p = storedParent(of: id) { stored[id] = p }
        }
        // Tìm chu trình trên đồ thị "mỗi nút một cha": 0 = chưa thăm, 1 = đang trên đường đi, 2 = xong.
        var mark: [ObjectID: UInt8] = [:]
        var dropped = Set<ObjectID>()
        for start in stored.keys where mark[start] == nil {
            var path: [ObjectID] = []
            var current: ObjectID? = start
            while let c = current, mark[c] == nil {
                mark[c] = 1
                path.append(c)
                current = stored[c]
            }
            if let c = current, mark[c] == 1, let i = path.firstIndex(of: c) {
                // path[i...] là một chu trình: bỏ cạnh có HLC nhỏ nhất.
                if let weakest = path[i...].min(by: { parentTimestamp($0) < parentTimestamp($1) }) {
                    dropped.insert(weakest)
                }
            }
            for p in path { mark[p] = 2 }
        }
        for id in dropped { stored[id] = nil }
        return stored
    }

    /// Con trực tiếp (theo cha hiệu lực), theo orderKey.
    public func children(of id: ObjectID?) -> [ObjectID] {
        liveObjects.filter { effectiveParent(of: $0) == id }
    }

    /// `ancestor` có phải tổ tiên (hiệu lực) của `id` không.
    public func isAncestor(_ ancestor: ObjectID, of id: ObjectID) -> Bool {
        var current = effectiveParent(of: id)
        var steps = 0
        while let c = current, steps <= objects.count {
            if c == ancestor { return true }
            current = effectiveParent(of: c)
            steps += 1
        }
        return false
    }

    private func storedParent(of id: ObjectID) -> ObjectID? {
        guard case let .object(p?)? = value(.parent, of: id), p != id, isLive(p) else { return nil }
        return p
    }

    private func parentTimestamp(_ id: ObjectID) -> Timestamp {
        register(.parent, of: id)!.timestamp
    }
}
