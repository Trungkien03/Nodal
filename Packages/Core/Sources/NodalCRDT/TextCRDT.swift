import Foundation
import NodalCore

/// ID của một ký tự: replica + số thứ tự tăng dần trong replica đó.
/// Thứ tự toàn phần (seq, replica) dùng để xếp các ký tự anh em.
public struct CharID: Hashable, Sendable, Codable, Comparable {
    public var replica: ReplicaID
    public var seq: UInt32

    public init(replica: ReplicaID, seq: UInt32) {
        self.replica = replica
        self.seq = seq
    }

    public static func < (a: CharID, b: CharID) -> Bool {
        a.seq != b.seq ? a.seq < b.seq : a.replica.rawValue.uuidString < b.replica.rawValue.uuidString
    }
}

/// Op văn bản. Chèn được gộp thành "đoạn": ký tự thứ k > 0 có id seq+k và là con phải của ký tự
/// liền trước, nên gõ liền một đoạn dài chỉ tốn một op.
public enum TextOp: Sendable, Hashable {
    case insert(start: CharID, parent: CharID?, side: TextCRDT.Side, text: String)
    case delete(replica: ReplicaID, seqs: ClosedRange<UInt32>)
}

/// Mã hoá nhị phân gọn (trong JSON là một chuỗi base64), vì mỗi phím gõ là một op trong log.
/// Chèn: 0x00 | side<<1 | (có cha)<<2 · UUID · varint seq · [UUID cha · varint seq cha] · UTF-8.
/// Xoá: 0x01 · UUID · varint seq đầu · varint độ dài - 1.
extension TextOp: Codable {
    public init(from decoder: Decoder) throws {
        let data = try decoder.singleValueContainer().decode(Data.self)
        var r = ByteReader(data: [UInt8](data))
        func uuid() throws -> ReplicaID {
            ReplicaID(UUID(uuid: try r.bytes(16).withUnsafeBytes { $0.loadUnaligned(as: uuid_t.self) }))
        }
        func seq() throws -> UInt32 {
            guard let v = UInt32(exactly: try r.varint()) else { throw TextCRDTError.corruptSnapshot }
            return v
        }
        let tag = try r.bytes(1).first!
        if tag & 1 == 1 {
            let replica = try uuid(), lo = try seq(), extra = try seq()
            guard lo <= UInt32.max - extra else { throw TextCRDTError.corruptSnapshot }
            self = .delete(replica: replica, seqs: lo ... lo + extra)
        } else {
            let start = CharID(replica: try uuid(), seq: try seq())
            let parent = tag & 4 != 0 ? CharID(replica: try uuid(), seq: try seq()) : nil
            let text = String(decoding: try r.bytes(r.data.count - r.offset), as: UTF8.self)
            self = .insert(start: start, parent: parent, side: tag & 2 != 0 ? .right : .left, text: text)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var w = ByteWriter()
        func uuid(_ r: ReplicaID) { withUnsafeBytes(of: r.rawValue.uuid) { w.bytes(Array($0)) } }
        switch self {
        case let .insert(start, parent, side, text):
            w.bytes([(side == .right ? 2 : 0) | (parent != nil ? 4 : 0)])
            uuid(start.replica); w.varint(UInt64(start.seq))
            if let parent { uuid(parent.replica); w.varint(UInt64(parent.seq)) }
            w.bytes(Array(text.utf8))
        case let .delete(replica, seqs):
            w.bytes([1])
            uuid(replica); w.varint(UInt64(seqs.lowerBound)); w.varint(UInt64(seqs.upperBound - seqs.lowerBound))
        }
        var c = encoder.singleValueContainer()
        try c.encode(Data(w.data))
    }
}

public enum TextCRDTError: Error { case corruptSnapshot }

/// CRDT chuỗi văn bản theo thuật toán Fugue (Weidner & Kleppmann, 2023).
///
/// Mỗi ký tự là một nút cây: con trái hoặc con phải của một ký tự khác. Thứ tự văn bản là duyệt
/// trung thứ tự (con trái → nút → con phải; anh em theo CharID). Hai người gõ cùng chỗ cùng lúc thì
/// đoạn của mỗi người đứng liền nhau, không xen kẽ từng ký tự. Ký tự xoá thành bia mộ (tombstone).
///
/// Bố cục nội bộ (để mở ghi chú dài nhanh):
/// - ID ký tự là `UInt64` = chỉ số replica (đã intern) << 32 | seq.
/// - Phần tử theo thứ tự văn bản nằm trong các khối ≤ 1024 phần tử; mỗi khối nhớ số ký tự hiển thị,
///   nên tìm vị trí theo offset và chèn đều gần O(√n) thay vì O(n).
/// - Snapshot là nhị phân, gộp các đoạn gõ liền thành một bản ghi (varint + UTF-8).
public struct TextCRDT: Sendable {
    public enum Side: UInt8, Sendable, Codable { case left, right }

    typealias Key = UInt64
    static let root: Key = .max
    static let maxBlock = 1024

    struct Block: Sendable {
        var keys: [Key] = []
        var parents: [Key] = []
        var sides: [Side] = []
        var chars: [Character] = []
        var deleted: [Bool] = []
        var visible = 0
    }

    private var replicas: [ReplicaID] = []
    private var replicaOrder: [UInt128] = []            // byte UUID theo big-endian: so sánh = so uuidString
    private var replicaIndex: [ReplicaID: UInt32] = [:]

    private var blocks: [Block] = []                     // theo id khối (ổn định)
    private var order: [Int] = []                        // id khối theo thứ tự văn bản
    private var rank: [Int] = []                         // id khối → vị trí trong `order`
    private var blockOf: [Key: Int32] = [:]
    /// Con của mỗi nút (`root` = gốc ảo), đã sắp theo CharID.
    private var left: [Key: [Key]] = [:]
    private var right: [Key: [Key]] = [:]
    /// Op tới trước ký tự cha / ký tự cần xoá (nhận sai thứ tự): giữ lại, áp khi đủ.
    private var waitingInserts: [Key: [(Key, Side, Character)]] = [:]
    private var waitingDeletes: Set<Key> = []

    public init() {}

    // MARK: Đọc

    public var string: String {
        var s = String()
        for bid in order {
            let b = blocks[bid]
            for i in b.chars.indices where !b.deleted[i] { s.append(b.chars[i]) }
        }
        return s
    }

    public var count: Int { order.reduce(0) { $0 + blocks[$1].visible } }
    /// Số phần tử kể cả bia mộ.
    public var elementsCount: Int { blocks.reduce(0) { $0 + $1.keys.count } }

    // MARK: ID

    private mutating func intern(_ r: ReplicaID) -> UInt32 {
        if let i = replicaIndex[r] { return i }
        let i = UInt32(replicas.count)
        replicas.append(r)
        replicaIndex[r] = i
        replicaOrder.append(withUnsafeBytes(of: r.rawValue.uuid) { UInt128(bigEndian: $0.loadUnaligned(as: UInt128.self)) })
        return i
    }

    private mutating func key(_ id: CharID) -> Key { Key(intern(id.replica)) << 32 | Key(id.seq) }
    private func charID(_ k: Key) -> CharID { CharID(replica: replicas[Int(k >> 32)], seq: UInt32(truncatingIfNeeded: k)) }

    private static func less(_ a: Key, _ b: Key, _ order: [UInt128]) -> Bool {
        let sa = UInt32(truncatingIfNeeded: a), sb = UInt32(truncatingIfNeeded: b)
        return sa != sb ? sa < sb : order[Int(a >> 32)] < order[Int(b >> 32)]
    }

    // MARK: Vị trí trong các khối

    private typealias Location = (o: Int, i: Int)

    private func locate(_ k: Key) -> Location? {
        guard let b = blockOf[k] else { return nil }
        let bid = Int(b)
        return (rank[bid], blocks[bid].keys.firstIndex(of: k)!)
    }

    private func keyAt(_ l: Location) -> Key { blocks[order[l.o]].keys[l.i] }

    private func next(_ l: Location) -> Location? {
        if l.i + 1 < blocks[order[l.o]].keys.count { return (l.o, l.i + 1) }
        return l.o + 1 < order.count ? (l.o + 1, 0) : nil
    }

    private var end: Location { order.isEmpty ? (0, 0) : (order.count - 1, blocks[order.last!].keys.count) }

    private func visibleLocation(_ offset: Int) -> Location? {
        var remaining = offset
        for (o, bid) in order.enumerated() {
            let b = blocks[bid]
            if remaining >= b.visible { remaining -= b.visible; continue }
            for i in b.deleted.indices where !b.deleted[i] {
                if remaining == 0 { return (o, i) }
                remaining -= 1
            }
        }
        return nil
    }

    private mutating func insertElement(_ k: Key, parent: Key, side: Side, char: Character, deleted: Bool, at l: Location) {
        if order.isEmpty { blocks.append(Block()); order = [0]; rank = [0] }
        let bid = order[l.o]
        blocks[bid].keys.insert(k, at: l.i)
        blocks[bid].parents.insert(parent, at: l.i)
        blocks[bid].sides.insert(side, at: l.i)
        blocks[bid].chars.insert(char, at: l.i)
        blocks[bid].deleted.insert(deleted, at: l.i)
        if !deleted { blocks[bid].visible += 1 }
        blockOf[k] = Int32(bid)
        if blocks[bid].keys.count > Self.maxBlock { split(at: l.o) }
    }

    private mutating func split(at o: Int) {
        let bid = order[o]
        let half = blocks[bid].keys.count / 2
        var nb = Block()
        nb.keys = Array(blocks[bid].keys[half...]); blocks[bid].keys.removeSubrange(half...)
        nb.parents = Array(blocks[bid].parents[half...]); blocks[bid].parents.removeSubrange(half...)
        nb.sides = Array(blocks[bid].sides[half...]); blocks[bid].sides.removeSubrange(half...)
        nb.chars = Array(blocks[bid].chars[half...]); blocks[bid].chars.removeSubrange(half...)
        nb.deleted = Array(blocks[bid].deleted[half...]); blocks[bid].deleted.removeSubrange(half...)
        nb.visible = nb.deleted.reduce(0) { $0 + ($1 ? 0 : 1) }
        blocks[bid].visible -= nb.visible
        let nid = blocks.count
        blocks.append(nb)
        order.insert(nid, at: o + 1)
        rank = Array(repeating: 0, count: blocks.count)
        for (p, b) in order.enumerated() { rank[b] = p }
        for k in nb.keys { blockOf[k] = Int32(nid) }
    }

    /// Nạp phần tử đã theo thứ tự văn bản, chia khối.
    private mutating func load(keys: [Key], parents: [Key], sides: [Side], chars: [Character], deleted: [Bool]) {
        let size = Self.maxBlock / 2
        blockOf.reserveCapacity(keys.count)
        var start = 0
        while start < keys.count {
            let stop = min(keys.count, start + size)
            var b = Block()
            b.keys = Array(keys[start ..< stop])
            b.parents = Array(parents[start ..< stop])
            b.sides = Array(sides[start ..< stop])
            b.chars = Array(chars[start ..< stop])
            b.deleted = Array(deleted[start ..< stop])
            b.visible = b.deleted.reduce(0) { $0 + ($1 ? 0 : 1) }
            let bid = blocks.count
            for k in b.keys { blockOf[k] = Int32(bid) }
            blocks.append(b)
            start = stop
        }
        order = Array(blocks.indices)
        rank = order
    }

    // MARK: Sửa cục bộ

    /// Chèn `text` tại vị trí ký tự hiển thị `offset`. `nextSeq` là số thứ tự kế tiếp của replica
    /// (người gọi giữ và tăng thêm `text.count`).
    public mutating func insert(_ text: String, at offset: Int, replica: ReplicaID, nextSeq: UInt32) -> TextOp? {
        guard let op = makeInsert(text, at: offset, replica: replica, nextSeq: nextSeq) else { return nil }
        apply(op)
        return op
    }

    /// Op chèn `text` tại `offset` mà không áp vào (để Command sinh op từ state chỉ đọc).
    public func makeInsert(_ text: String, at offset: Int, replica: ReplicaID, nextSeq: UInt32) -> TextOp? {
        guard !text.isEmpty else { return nil }
        let before = offset > 0 ? visibleLocation(offset - 1) : nil
        let origin = before.map(keyAt) ?? Self.root
        // Fugue: nếu ký tự trái chưa có con phải → làm con phải của nó; ngược lại làm con trái
        // của phần tử kế tiếp trong thứ tự (kể cả bia mộ), vốn nằm trong cây con phải đó.
        let parent: CharID?, side: Side
        if (right[origin] ?? []).isEmpty {
            (parent, side) = (origin == Self.root ? nil : charID(origin), .right)
        } else {
            let nextLocation = before.flatMap(next) ?? (0, 0)
            (parent, side) = (charID(keyAt(nextLocation)), .left)
        }
        return TextOp.insert(start: CharID(replica: replica, seq: nextSeq), parent: parent, side: side, text: text)
    }

    /// Xoá các ký tự hiển thị trong `range`. Trả về op xoá, gộp seq liên tiếp theo replica.
    public mutating func delete(_ range: Range<Int>) -> [TextOp] {
        let ops = makeDelete(range)
        for op in ops { apply(op) }
        return ops
    }

    /// Op xoá `range` mà không áp vào.
    public func makeDelete(_ range: Range<Int>) -> [TextOp] {
        guard !range.isEmpty, var l = visibleLocation(range.lowerBound) else { return [] }
        var keys: [Key] = []
        while keys.count < range.count {
            let b = blocks[order[l.o]]
            if !b.deleted[l.i] { keys.append(b.keys[l.i]) }
            guard let n = next(l) else { break }
            l = n
        }
        var ops: [TextOp] = []
        for (r, group) in Dictionary(grouping: keys, by: { $0 >> 32 }) {
            let replica = replicas[Int(r)]
            let seqs = group.map { UInt32(truncatingIfNeeded: $0) }.sorted()
            var start = seqs[0], last = seqs[0]
            for s in seqs.dropFirst() {
                if s == last + 1 { last = s; continue }
                ops.append(.delete(replica: replica, seqs: start ... last))
                start = s; last = s
            }
            ops.append(.delete(replica: replica, seqs: start ... last))
        }
        return ops.sorted(by: Self.deleteOrder)
    }

    private static func deleteOrder(_ a: TextOp, _ b: TextOp) -> Bool {
        guard case let .delete(ra, sa) = a, case let .delete(rb, sb) = b else { return false }
        return ra.rawValue.uuidString != rb.rawValue.uuidString
            ? ra.rawValue.uuidString < rb.rawValue.uuidString : sa.lowerBound < sb.lowerBound
    }

    /// Số thứ tự kế tiếp chưa dùng của `replica` trong văn bản này.
    public func nextSeq(for replica: ReplicaID) -> UInt32 {
        guard let r = replicaIndex[replica] else { return 0 }
        var next: UInt32 = 0
        for b in blocks {
            for k in b.keys where k >> 32 == Key(r) { next = max(next, UInt32(truncatingIfNeeded: k) + 1) }
        }
        for list in waitingInserts.values {
            for (k, _, _) in list where k >> 32 == Key(r) { next = max(next, UInt32(truncatingIfNeeded: k) + 1) }
        }
        return next
    }

    // MARK: Áp op (cục bộ hoặc từ xa) — lũy đẳng, giao hoán

    @discardableResult
    public mutating func apply(_ op: TextOp) -> Bool {
        switch op {
        case let .insert(start, parent, side, text):
            let first = key(start)
            var previous = parent.map { key($0) } ?? Self.root, previousSide = side
            var changed = false
            for (k, ch) in text.enumerated() {
                let id = first + Key(k)
                changed = integrate(id, parent: previous, side: previousSide, char: ch) || changed
                previous = id
                previousSide = .right
            }
            return changed
        case let .delete(replica, seqs):
            let r = Key(intern(replica)) << 32
            var changed = false
            for s in seqs {
                let k = r | Key(s)
                if let l = locate(k) {
                    let bid = order[l.o]
                    if !blocks[bid].deleted[l.i] {
                        blocks[bid].deleted[l.i] = true
                        blocks[bid].visible -= 1
                        changed = true
                    }
                } else {
                    waitingDeletes.insert(k)
                }
            }
            return changed
        }
    }

    private mutating func integrate(_ id: Key, parent: Key, side: Side, char: Character) -> Bool {
        guard blockOf[id] == nil else { return false }
        if parent != Self.root, blockOf[parent] == nil {
            waitingInserts[parent, default: []].append((id, side, char))
            return false
        }
        let siblings = (side == .left ? left[parent] : right[parent]) ?? []
        let ro = replicaOrder
        let r = siblings.firstIndex { Self.less(id, $0, ro) }
        let at: Location
        if let r {
            at = locate(leftmost(siblings[r]))!
        } else if side == .left {
            at = locate(parent)!
        } else if parent == Self.root {
            at = end
        } else {
            let e = locate(subtreeEnd(parent))!
            at = (e.o, e.i + 1)
        }
        insertElement(id, parent: parent, side: side, char: char, deleted: waitingDeletes.remove(id) != nil, at: at)
        if side == .left { left[parent, default: []].insert(id, at: r ?? siblings.count) }
        else { right[parent, default: []].insert(id, at: r ?? siblings.count) }

        if let waiting = waitingInserts.removeValue(forKey: id) {
            for (child, childSide, ch) in waiting { _ = integrate(child, parent: id, side: childSide, char: ch) }
        }
        return true
    }

    private func leftmost(_ k: Key) -> Key {
        var current = k
        while let first = left[current]?.first { current = first }
        return current
    }

    private func subtreeEnd(_ k: Key) -> Key {
        var current = k
        while let last = right[current]?.last { current = last }
        return current
    }

    // MARK: Dựng lại hàng loạt từ op

    /// Dựng từ toàn bộ op trong một lượt O(n log n), thay vì áp từng op.
    public init(replaying ops: some Sequence<TextOp>) {
        self.init()
        var nodes: [Key: (parent: Key, side: Side, char: Character)] = [:]
        var deleted = Set<Key>()
        for op in ops {
            switch op {
            case let .insert(start, parent, side, text):
                let first = key(start)
                var previous = parent.map { key($0) } ?? Self.root, previousSide = side
                for (k, ch) in text.enumerated() {
                    let id = first + Key(k)
                    nodes[id] = (previous, previousSide, ch)
                    previous = id
                    previousSide = .right
                }
            case let .delete(replica, seqs):
                let r = Key(intern(replica)) << 32
                for s in seqs { deleted.insert(r | Key(s)) }
            }
        }

        var orphans = Set<Key>()
        for (id, n) in nodes {
            if n.parent != Self.root, nodes[n.parent] == nil { orphans.insert(id); continue }
            if n.side == .left { left[n.parent, default: []].append(id) } else { right[n.parent, default: []].append(id) }
        }
        let ro = replicaOrder
        for k in left.compactMap({ $0.value.count > 1 ? $0.key : nil }) { left[k]!.sort { Self.less($0, $1, ro) } }
        for k in right.compactMap({ $0.value.count > 1 ? $0.key : nil }) { right[k]!.sort { Self.less($0, $1, ro) } }

        var keys: [Key] = [], parents: [Key] = [], sides: [Side] = [], chars: [Character] = [], dels: [Bool] = []
        keys.reserveCapacity(nodes.count)
        // Duyệt trung thứ tự không đệ quy: (nút, đã đẩy con trái chưa).
        var stack: [(Key, Bool)] = (right[Self.root] ?? []).reversed().map { ($0, false) }
        while let (id, expanded) = stack.popLast() {
            if !expanded {
                stack.append((id, true))
                for child in (left[id] ?? []).reversed() { stack.append((child, false)) }
            } else {
                let n = nodes[id]!
                keys.append(id); parents.append(n.parent); sides.append(n.side); chars.append(n.char)
                dels.append(deleted.contains(id))
                for child in (right[id] ?? []).reversed() { stack.append((child, false)) }
            }
        }
        load(keys: keys, parents: parents, sides: sides, chars: chars, deleted: dels)

        // Nút mồ côi và cả cây con của nó: chờ cha như khi áp từng op.
        if keys.count < nodes.count {
            for (id, n) in nodes where blockOf[id] == nil {
                if orphans.contains(id) || blockOf[n.parent] == nil {
                    waitingInserts[n.parent, default: []].append((id, n.side, n.char))
                    if n.side == .left { left[n.parent]?.removeAll { $0 == id } } else { right[n.parent]?.removeAll { $0 == id } }
                }
            }
        }
        waitingDeletes = deleted.filter { blockOf[$0] == nil }
    }

    // MARK: Snapshot nhị phân

    // Định dạng: "NTX2" · varint số replica · 16 byte UUID mỗi replica · varint số phần tử ·
    // các đoạn: varint replica, varint seq đầu, varint độ dài, varint cha (0 = gốc, ngược lại
    // replica+1 rồi varint seq), 1 byte (side | deleted << 1), varint số byte UTF-8, UTF-8.
    // Đoạn = phần tử liền nhau theo thứ tự văn bản, cùng replica, seq liên tiếp, mỗi phần tử là con
    // phải của phần tử trước, cùng trạng thái xoá. Op còn chờ cha không vào snapshot (vẫn ở log).

    public func snapshot() throws -> Data {
        var w = ByteWriter()
        w.bytes(Array("NTX2".utf8))
        w.varint(UInt64(replicas.count))
        for r in replicas { withUnsafeBytes(of: r.rawValue.uuid) { w.bytes(Array($0)) } }
        w.varint(UInt64(elementsCount))

        var run: (start: Key, parent: Key, side: Side, deleted: Bool, chars: [Character])?
        func flush(_ run: (start: Key, parent: Key, side: Side, deleted: Bool, chars: [Character]), _ w: inout ByteWriter) {
            let text = String(run.chars)
            // Ký tự tổ hợp có thể dính vào ký tự trước khi nối chuỗi: tách từng ký tự nếu vậy.
            if run.chars.count > 1, text.count != run.chars.count {
                var parent = run.parent, side = run.side
                for (k, ch) in run.chars.enumerated() {
                    flush((run.start + Key(k), parent, side, run.deleted, [ch]), &w)
                    parent = run.start + Key(k); side = .right
                }
                return
            }
            w.varint(run.start >> 32)
            w.varint(run.start & 0xFFFF_FFFF)
            w.varint(UInt64(run.chars.count))
            if run.parent == Self.root { w.varint(0) } else {
                w.varint((run.parent >> 32) + 1)
                w.varint(run.parent & 0xFFFF_FFFF)
            }
            w.bytes([run.side.rawValue | (run.deleted ? 2 : 0)])
            let utf8 = Array(text.utf8)
            w.varint(UInt64(utf8.count))
            w.bytes(utf8)
        }

        for bid in order {
            let b = blocks[bid]
            for i in b.keys.indices {
                let k = b.keys[i]
                if var r = run, k == r.start + Key(r.chars.count), b.parents[i] == k - 1,
                   b.sides[i] == .right, b.deleted[i] == r.deleted {
                    r.chars.append(b.chars[i])
                    run = r
                    continue
                }
                if let r = run { flush(r, &w) }
                run = (k, b.parents[i], b.sides[i], b.deleted[i], [b.chars[i]])
            }
        }
        if let r = run { flush(r, &w) }
        return Data(w.data)
    }

    public init(snapshot data: Data) throws {
        self.init()
        var r = ByteReader(data: [UInt8](data))
        guard try r.bytes(4).elementsEqual("NTX2".utf8) else { throw TextCRDTError.corruptSnapshot }
        for _ in 0 ..< (try r.varint()) {
            let uuid = try r.bytes(16).withUnsafeBytes { $0.loadUnaligned(as: uuid_t.self) }
            _ = intern(ReplicaID(UUID(uuid: uuid)))
        }
        let n = Int(try r.varint())
        var keys: [Key] = [], parents: [Key] = [], sides: [Side] = [], chars: [Character] = [], dels: [Bool] = []
        keys.reserveCapacity(n); parents.reserveCapacity(n); sides.reserveCapacity(n)
        chars.reserveCapacity(n); dels.reserveCapacity(n)
        while keys.count < n {
            let replica = try r.varint(), seq = try r.varint(), length = Int(try r.varint())
            let p = try r.varint()
            let parent: Key = p == 0 ? Self.root : (p - 1) << 32 | (try r.varint())
            let flags = try r.bytes(1).first!
            let utf8 = try r.bytes(Int(try r.varint()))
            guard replica < replicas.count, p <= replicas.count, let side = Side(rawValue: flags & 1) else {
                throw TextCRDTError.corruptSnapshot
            }
            let start = replica << 32 | seq, isDeleted = flags & 2 != 0
            var previous = parent, previousSide = side, k = 0
            for ch in String(decoding: utf8, as: UTF8.self) {
                let id = start + Key(k)
                keys.append(id); parents.append(previous); sides.append(previousSide)
                chars.append(ch); dels.append(isDeleted)
                previous = id; previousSide = .right; k += 1
            }
            guard k == length else { throw TextCRDTError.corruptSnapshot }
        }
        guard keys.count == n else { throw TextCRDTError.corruptSnapshot }
        load(keys: keys, parents: parents, sides: sides, chars: chars, deleted: dels)
        // Theo thứ tự văn bản, anh em xuất hiện đúng thứ tự CharID → chỉ cần nối vào.
        left.reserveCapacity(n / 8); right.reserveCapacity(n)
        for i in keys.indices {
            if sides[i] == .left { left[parents[i], default: []].append(keys[i]) }
            else { right[parents[i], default: []].append(keys[i]) }
        }
    }
}

extension TextCRDT: Equatable {
    /// Bằng nhau theo nội dung CRDT: cùng phần tử (ID, ký tự, xoá) theo cùng thứ tự. Chỉ số
    /// replica nội bộ có thể khác nhau giữa hai bản nên so qua `CharID`.
    public static func == (a: TextCRDT, b: TextCRDT) -> Bool {
        guard a.elementsCount == b.elementsCount else { return false }
        var ia = a.makeElementIterator(), ib = b.makeElementIterator()
        while let ea = ia.next() {
            guard let eb = ib.next(), ea.deleted == eb.deleted, ea.char == eb.char,
                  UInt32(truncatingIfNeeded: ea.key) == UInt32(truncatingIfNeeded: eb.key),
                  a.replicas[Int(ea.key >> 32)] == b.replicas[Int(eb.key >> 32)] else { return false }
        }
        return true
    }

    private func makeElementIterator() -> some IteratorProtocol<(key: Key, char: Character, deleted: Bool)> {
        order.lazy.flatMap { [blocks] bid in
            let b = blocks[bid]
            return b.keys.indices.lazy.map { (key: b.keys[$0], char: b.chars[$0], deleted: b.deleted[$0]) }
        }.makeIterator()
    }
}

/// Lưu trong snapshot canvas dưới dạng snapshot nhị phân của Fugue.
extension TextCRDT: Codable {
    public init(from decoder: Decoder) throws {
        try self.init(snapshot: try decoder.singleValueContainer().decode(Data.self))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(try snapshot())
    }
}

struct ByteWriter {
    var data: [UInt8] = []
    mutating func varint(_ value: UInt64) {
        var v = value
        while v >= 0x80 { data.append(UInt8(v & 0x7F) | 0x80); v >>= 7 }
        data.append(UInt8(v))
    }
    mutating func bytes(_ b: [UInt8]) { data.append(contentsOf: b) }
}

struct ByteReader {
    let data: [UInt8]
    var offset = 0
    mutating func varint() throws -> UInt64 {
        var result: UInt64 = 0, shift: UInt64 = 0
        while true {
            guard offset < data.count, shift < 64 else { throw TextCRDTError.corruptSnapshot }
            let byte = data[offset]; offset += 1
            result |= UInt64(byte & 0x7F) << shift
            if byte < 0x80 { return result }
            shift += 7
        }
    }
    mutating func bytes(_ n: Int) throws -> ArraySlice<UInt8> {
        guard n >= 0, offset + n <= data.count else { throw TextCRDTError.corruptSnapshot }
        defer { offset += n }
        return data[offset ..< offset + n]
    }
}
