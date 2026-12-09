import Foundation
import Geometry
import simd
import Testing
@testable import LayoutEngine

struct OrthogonalRouterTests {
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

    let router = OrthogonalRouter()

    /// Đường hợp lệ: chỉ đoạn ngang/dọc, đầu trên mép nguồn, cuối trên mép đích, không cắt
    /// phần trong của vật cản nào (trừ hai đầu).
    func check(_ route: OrthogonalRouter.Route, _ s: Rect, _ t: Rect, _ obstacles: [Rect],
               sourceLocation: SourceLocation = #_sourceLocation) {
        let p = route.points
        #expect(p.count >= 2, sourceLocation: sourceLocation)
        for (a, b) in zip(p, p.dropFirst()) {
            #expect(abs(a.x - b.x) < 1e-6 || abs(a.y - b.y) < 1e-6, "đoạn chéo \(a)→\(b)", sourceLocation: sourceLocation)
            for o in obstacles where o != s && o != t {
                #expect(!Self.crosses(a, b, o), "cắt vật cản \(o)", sourceLocation: sourceLocation)
            }
        }
        #expect(Self.onBorder(p.first!, s), sourceLocation: sourceLocation)
        #expect(Self.onBorder(p.last!, t), sourceLocation: sourceLocation)
    }

    static func crosses(_ a: Point, _ b: Point, _ r: Rect) -> Bool {
        let lo = simd_min(a, b), hi = simd_max(a, b)
        return lo.x < r.maxX && hi.x > r.minX && lo.y < r.maxY && hi.y > r.minY
    }

    static func onBorder(_ p: Point, _ r: Rect) -> Bool {
        r.contains(p) && (abs(p.x - r.minX) < 1e-6 || abs(p.x - r.maxX) < 1e-6 || abs(p.y - r.minY) < 1e-6 || abs(p.y - r.maxY) < 1e-6)
    }

    @Test func alignedNodesGetStraightLine() {
        let s = Rect(x: 0, y: 0, width: 100, height: 40), t = Rect(x: 300, y: 0, width: 100, height: 40)
        let r = router.route(from: s, to: t, obstacles: .init([s, t]), sourceIndex: 0, targetIndex: 1)
        #expect(r.avoidsObstacles)
        #expect(r.points == [Point(100, 20), Point(300, 20)])
    }

    @Test func goesAroundObstacleWithFewBends() {
        let s = Rect(x: 0, y: 0, width: 100, height: 40), t = Rect(x: 400, y: 0, width: 100, height: 40)
        let wall = Rect(x: 180, y: -100, width: 60, height: 240)
        let r = router.route(from: s, to: t, obstacles: .init([s, t, wall]), sourceIndex: 0, targetIndex: 1)
        #expect(r.avoidsObstacles)
        check(r, s, t, [wall])
        #expect(r.points.count <= 6) // tối đa 4 lần rẽ
    }

    @Test func targetBelowUsesVerticalPorts() {
        let s = Rect(x: 0, y: 0, width: 100, height: 40), t = Rect(x: 0, y: 200, width: 100, height: 40)
        let r = router.route(from: s, to: t, obstacles: .init([s, t]), sourceIndex: 0, targetIndex: 1)
        #expect(r.points == [Point(50, 40), Point(50, 200)])
    }

    @Test func enclosedTargetFallsBack() {
        let s = Rect(x: 0, y: 0, width: 100, height: 40), t = Rect(x: 400, y: 0, width: 40, height: 40)
        // Bốn bức tường sát quanh đích: không cổng nào ra được.
        let walls = [Rect(x: 380, y: -20, width: 80, height: 10), Rect(x: 380, y: 50, width: 80, height: 10),
                     Rect(x: 380, y: -20, width: 10, height: 80), Rect(x: 450, y: -20, width: 10, height: 80)]
        let r = router.route(from: s, to: t, obstacles: .init([s, t] + walls), sourceIndex: 0, targetIndex: 1)
        #expect(!r.avoidsObstacles)
        #expect(r.points.first == Point(100, 20) && r.points.last == Point(400, 20))
    }

    /// Cảnh ngẫu nhiên kiểu sơ đồ: mọi đường tìm được đều hợp lệ, gần như không phải dùng dự phòng.
    @Test(arguments: 0 ..< 20)
    func randomDiagrams(seed: UInt64) {
        var rng = Rng(state: seed &+ 1)
        let scene = Self.diagram(nodes: 60, connectors: 30, rng: &rng)
        let obstacles = OrthogonalRouter.Obstacles(scene.rects)
        var fallbacks = 0
        for (a, b) in scene.pairs {
            let r = router.route(from: scene.rects[a], to: scene.rects[b], obstacles: obstacles, sourceIndex: a, targetIndex: b)
            if r.avoidsObstacles { check(r, scene.rects[a], scene.rects[b], scene.rects) } else { fallbacks += 1 }
        }
        #expect(fallbacks <= 1)
    }

    /// Connector dài xuyên sơ đồ lớn (lưới bị bỏ bớt đường): vẫn hợp lệ, không cắt nút.
    @Test func longConnectorsAcrossLargeDiagram() {
        var rng = Rng(state: 7)
        let scene = Self.diagram(nodes: 500, connectors: 0, rng: &rng)
        let obstacles = OrthogonalRouter.Obstacles(scene.rects)
        var fallbacks = 0
        for _ in 0 ..< 25 {
            let a = Int.random(in: 0 ..< 250, using: &rng), b = Int.random(in: 250 ..< 500, using: &rng)
            let r = router.route(from: scene.rects[a], to: scene.rects[b], obstacles: obstacles, sourceIndex: a, targetIndex: b)
            if r.avoidsObstacles { check(r, scene.rects[a], scene.rects[b], scene.rects) } else { fallbacks += 1 }
        }
        #expect(fallbacks <= 2)
    }

    /// Nút xếp lưới có xê dịch (giống sơ đồ quy trình), connector nối các nút gần nhau.
    static func diagram(nodes: Int, connectors: Int, rng: inout Rng) -> (rects: [Rect], pairs: [(Int, Int)]) {
        let columns = Int(Double(nodes).squareRoot().rounded(.up))
        let rects = (0 ..< nodes).map { k in
            Rect(x: Double(k % columns) * 260 + Double.random(in: -40 ... 40, using: &rng),
                 y: Double(k / columns) * 160 + Double.random(in: -30 ... 30, using: &rng),
                 width: Double.random(in: 100 ... 180, using: &rng), height: Double.random(in: 40 ... 70, using: &rng))
        }
        let pairs: [(Int, Int)] = (0 ..< connectors).map { _ in
            let a = Int.random(in: 0 ..< nodes, using: &rng)
            let dx = Int.random(in: -2 ... 2, using: &rng), dy = Int.random(in: -2 ... 2, using: &rng)
            let b = min(nodes - 1, max(0, a + dx + dy * columns))
            return (a, b == a ? (a + 1) % nodes : b)
        }
        return (rects, pairs)
    }

    /// Tiêu chí S4: định tuyến lại 200 connector trong ≤ 16 ms (đo bản tối ưu:
    /// `swift test -Xswiftc -O --scratch-path .build-opt --filter OrthogonalRouterTests`).
    @Test func benchmarkTwoHundredConnectors() {
        var rng = Rng(state: 42)
        let scene = Self.diagram(nodes: 500, connectors: 200, rng: &rng)
        var samples: [Double] = []
        var fallbacks = 0
        for run in 0 ..< 15 {
            let start = ContinuousClock.now
            let obstacles = OrthogonalRouter.Obstacles(scene.rects)
            var count = 0
            for (a, b) in scene.pairs {
                let r = router.route(from: scene.rects[a], to: scene.rects[b], obstacles: obstacles, sourceIndex: a, targetIndex: b)
                count += r.points.count
                if run == 0, !r.avoidsObstacles { fallbacks += 1 }
            }
            let d = ContinuousClock.now - start
            samples.append(Double(d.components.attoseconds) / 1e15 + Double(d.components.seconds) * 1000)
            #expect(count > 0)
        }
        samples.sort()
        let median = samples[samples.count / 2]
        print("S4: 200 connector / 500 nút — trung vị \(String(format: "%.2f", median)) ms, nhanh nhất \(String(format: "%.2f", samples[0])) ms, chậm nhất \(String(format: "%.2f", samples.last!)) ms, dự phòng \(fallbacks)")

        // Song song trên mọi lõi: cùng kết quả.
        let obstacles = OrthogonalRouter.Obstacles(scene.rects)
        let requests = scene.pairs.map { (source: $0.0, target: $0.1) }
        let serial = requests.map { router.route(from: scene.rects[$0.source], to: scene.rects[$0.target], obstacles: obstacles, sourceIndex: $0.source, targetIndex: $0.target) }
        #expect(router.routeAll(requests, in: obstacles) == serial)
        var parallel: [Double] = []
        for _ in 0 ..< 15 {
            let start = ContinuousClock.now
            _ = router.routeAll(requests, in: OrthogonalRouter.Obstacles(scene.rects))
            let d = ContinuousClock.now - start
            parallel.append(Double(d.components.attoseconds) / 1e15 + Double(d.components.seconds) * 1000)
        }
        parallel.sort()
        let parallelMedian = parallel[parallel.count / 2]
        print("S4 song song (\(ProcessInfo.processInfo.activeProcessorCount) lõi): trung vị \(String(format: "%.2f", parallelMedian)) ms")
        #if !DEBUG
        #expect(parallelMedian <= 16)
        #endif
    }
}
