import NodalCore
import Testing
@testable import NodalCRDT

/// Property test (TDD §9): nhiều replica sửa đồng thời, nhận op theo thứ tự bất kỳ và có trùng lặp,
/// cuối cùng phải ra cùng một state và cây không có chu trình.
struct ConvergenceTests {
    struct Rng: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    struct Replica {
        var state: CanvasState
        var clock: HybridLogicalClock
        var seen: Set<OpID> = []
        var wall: UInt64 = 1_000
    }

    /// Sinh op ngẫu nhiên từ góc nhìn của một replica. Dùng trực tiếp OperationBuilder (không qua
    /// Command) để tạo cả những tổ hợp Command chặn trên máy cục bộ, như đổi cha tạo chu trình.
    static func randomOps(_ r: inout Replica, ids: [ObjectID], rng: inout Rng) -> [Operation] {
        var b = OperationBuilder(canvas: r.state.canvas, clock: r.clock, now: r.wall)
        let live = r.state.liveObjects
        let pick = { (rng: inout Rng) in ids.randomElement(using: &rng)! }
        for _ in 0 ..< Int.random(in: 1 ... 4, using: &rng) {
            switch Int.random(in: 0 ..< 7, using: &rng) {
            case 0: b.create(pick(&rng), .mindmapNode)
            case 1: b.set(pick(&rng), .title, .string("t\(Int.random(in: 0 ..< 100, using: &rng))"))
            case 2: b.set(pick(&rng), .frame, .doubles([.random(in: 0 ... 100, using: &rng), 0, 10, 10]))
            case 3: b.set(pick(&rng), .isDeleted, .bool(Bool.random(using: &rng)))
            case 4, 5: b.set(pick(&rng), .parent, .object(Bool.random(using: &rng) ? live.randomElement(using: &rng) : pick(&rng)))
            default:
                let after = live.randomElement(using: &rng).map(r.state.orderKey(of:))
                b.set(pick(&rng), .orderKey, .string(FractionalIndex.between(after, nil, jitter: rng.next())))
            }
        }
        r.clock = b.clock
        r.wall += UInt64.random(in: 0 ... 3, using: &rng) // đồng hồ có thể đứng yên → HLC dùng bộ đếm
        return b.operations
    }

    @Test(arguments: 0 ..< 200)
    func replicasConverge(seed: UInt64) {
        var rng = Rng(state: seed)
        let canvas = CanvasID()
        let ids = (0 ..< 8).map { _ in ObjectID() }
        var replicas = (0 ..< 3).map { _ in
            Replica(state: CanvasState(canvas: canvas), clock: HybridLogicalClock(replica: ReplicaID()))
        }
        var log: [Operation] = []

        for _ in 0 ..< 30 {
            let i = Int.random(in: 0 ..< replicas.count, using: &rng)
            let ops = Self.randomOps(&replicas[i], ids: ids, rng: &rng)
            replicas[i].state.apply(ops)
            log += ops
            // Đồng bộ một phần: một replica khác nhận một mẫu op ngẫu nhiên (có thể trùng, sai thứ tự).
            let j = Int.random(in: 0 ..< replicas.count, using: &rng)
            for op in log.shuffled(using: &rng).prefix(Int.random(in: 0 ... log.count, using: &rng)) {
                replicas[j].state.apply(op)
                replicas[j].clock.observe(op.id, now: replicas[j].wall)
            }
        }

        // Đồng bộ đầy đủ theo thứ tự khác nhau, kèm gửi trùng.
        for k in replicas.indices {
            replicas[k].state.apply((log + log.prefix(10)).shuffled(using: &rng))
        }
        var reference = CanvasState(canvas: canvas)
        reference.apply(log)

        for r in replicas {
            #expect(r.state == reference)
        }
        for id in reference.liveObjects {
            #expect(!reference.isAncestor(id, of: id), "Cây có chu trình tại \(id)")
        }
    }

    @Test func concurrentMovesFormingCycleResolveDeterministically() {
        let canvas = CanvasID()
        let a = ObjectID(), b = ObjectID()
        var base = OperationBuilder(canvas: canvas, clock: HybridLogicalClock(replica: ReplicaID()), now: 1)
        base.create(a, .mindmapNode)
        base.create(b, .mindmapNode)

        // Máy 1: A dưới B (sớm hơn). Máy 2: B dưới A (muộn hơn).
        var m1 = OperationBuilder(canvas: canvas, clock: HybridLogicalClock(replica: ReplicaID()), now: 10)
        m1.set(a, .parent, .object(b))
        var m2 = OperationBuilder(canvas: canvas, clock: HybridLogicalClock(replica: ReplicaID()), now: 20)
        m2.set(b, .parent, .object(a))

        var s1 = CanvasState(canvas: canvas), s2 = CanvasState(canvas: canvas)
        s1.apply(base.operations + m1.operations + m2.operations)
        s2.apply(m2.operations + base.operations + m1.operations)
        #expect(s1 == s2)
        // Cạnh có HLC nhỏ hơn (A→B) bị bỏ: A thành gốc, B nằm dưới A.
        #expect(s1.effectiveParent(of: a) == nil)
        #expect(s1.effectiveParent(of: b) == a)
    }

    @Test func setBeforeCreateIsKeptAndShownOnceCreated() {
        let canvas = CanvasID(), id = ObjectID()
        var b = OperationBuilder(canvas: canvas, clock: HybridLogicalClock(replica: ReplicaID()), now: 1)
        b.create(id, .sticky)
        b.set(id, .title, .string("Xin chào"))
        var s = CanvasState(canvas: canvas)
        s.apply(b.operations[1])
        #expect(!s.isLive(id))
        s.apply(b.operations[0])
        #expect(s.isLive(id) && s.title(of: id) == "Xin chào")
    }
}

extension ConvergenceTests {
    /// Bản O(n) phải cho cùng kết quả với từng lời gọi effectiveParent(of:), kể cả khi có chu trình.
    @Test(arguments: 0 ..< 100)
    func batchEffectiveParentsMatchPerObject(seed: UInt64) {
        var rng = Rng(state: seed &+ 10_000)
        let canvas = CanvasID()
        let ids = (0 ..< 12).map { _ in ObjectID() }
        var state = CanvasState(canvas: canvas)
        var wall: UInt64 = 1
        for id in ids {
            var b = OperationBuilder(canvas: canvas, clock: HybridLogicalClock(replica: ReplicaID()), now: wall)
            b.create(id, .mindmapNode)
            state.apply(b.operations)
        }
        for _ in 0 ..< 30 { // nhiều máy đổi cha ngẫu nhiên → dễ có chu trình
            wall += UInt64.random(in: 0 ... 2, using: &rng)
            var b = OperationBuilder(canvas: canvas, clock: HybridLogicalClock(replica: ReplicaID()), now: wall)
            b.set(ids.randomElement(using: &rng)!, .parent, .object(ids.randomElement(using: &rng)))
            if Int.random(in: 0 ..< 8, using: &rng) == 0 { b.set(ids.randomElement(using: &rng)!, .isDeleted, .bool(true)) }
            state.apply(b.operations)
        }
        let batch = state.effectiveParents()
        for id in state.liveObjects {
            #expect(batch[id] == state.effectiveParent(of: id))
        }
    }
}
