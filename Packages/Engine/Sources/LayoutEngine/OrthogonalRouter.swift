import Dispatch
import Foundation
import Geometry

/// Định tuyến connector vuông góc né vật cản (spike S4, TDD §11.1).
///
/// Mỗi connector dựng một lưới thưa riêng trong vùng quanh hai đầu: đường lưới đi qua mép các
/// vật cản (đã nới lề), điểm ra của cổng và đường giữa khe hở giữa hai nút. A* trên lưới với
/// trạng thái (nút lưới, hướng) để phạt mỗi lần rẽ. Không thấy đường trong vùng thì nới vùng; vẫn
/// không thấy thì trả đường gấp khúc đơn giản.
///
/// Cổng tự chọn: trung điểm một trong bốn cạnh của mỗi đầu, đường ra vuông góc với cạnh.
public struct OrthogonalRouter: Sendable {
    /// Khoảng hở tối thiểu giữa đường và nút.
    public var margin: Double
    /// Chi phí một lần rẽ, quy ra điểm ảnh độ dài.
    public var bendPenalty: Double

    public init(margin: Double = 14, bendPenalty: Double = 40) {
        self.margin = margin
        self.bendPenalty = bendPenalty
    }

    /// Vật cản dùng chung cho nhiều lần định tuyến trong một frame.
    public struct Obstacles: Sendable {
        public let rects: [Rect]
        let tree: RTree
        public init(_ rects: [Rect]) {
            self.rects = rects
            tree = RTree(rects.enumerated().map { ($0.offset, $0.element) })
        }
    }

    public struct Route: Sendable, Equatable {
        public var points: [Point]
        /// false = không tìm được đường né vật cản, đây là đường gấp khúc dự phòng.
        public var avoidsObstacles: Bool
    }

    /// Đường từ `source` tới `target`; `sourceIndex`/`targetIndex` là chỉ số của chúng trong
    /// `obstacles` (nếu có) để không coi là vật cản.
    public func route(from source: Rect, to target: Rect, obstacles: Obstacles,
                      sourceIndex: Int? = nil, targetIndex: Int? = nil) -> Route {
        let reach = max(margin * 4, 40)
        var region = source.union(target).insetBy(dx: -reach, dy: -reach)
        for _ in 0 ..< 3 {
            if let points = search(source, target, obstacles, region: region, skip: [sourceIndex, targetIndex]) {
                return Route(points: points, avoidsObstacles: true)
            }
            let grow = max(region.size.width, region.size.height) / 2
            region = region.insetBy(dx: -grow, dy: -grow)
        }
        return Route(points: Self.elbow(source, target), avoidsObstacles: false)
    }

    /// Định tuyến nhiều connector cùng lúc, chia đều cho các lõi CPU (mỗi connector độc lập).
    public func routeAll(_ requests: [(source: Int, target: Int)], in obstacles: Obstacles) -> [Route] {
        let count = requests.count
        guard count > 8 else {
            return requests.map { route(from: obstacles.rects[$0.source], to: obstacles.rects[$0.target],
                                        obstacles: obstacles, sourceIndex: $0.source, targetIndex: $0.target) }
        }
        let results = UnsafeMutableBufferPointer<Route>.allocate(capacity: count)
        defer { results.deallocate() }
        let chunks = min(count, ProcessInfo.processInfo.activeProcessorCount * 2)
        let output = SendableBuffer(results)
        DispatchQueue.concurrentPerform(iterations: chunks) { c in
            for k in stride(from: c, to: count, by: chunks) {
                let r = requests[k]
                (output.base.baseAddress! + k).initialize(to: route(
                    from: obstacles.rects[r.source], to: obstacles.rects[r.target], obstacles: obstacles,
                    sourceIndex: r.source, targetIndex: r.target))
            }
        }
        let routes = Array(results)
        _ = results.deinitialize()
        return routes
    }

    // MARK: Lưới + A*

    private struct Port {
        var point: Point   // trên cạnh nút
        var stub: Point    // ra ngoài một khoảng `margin`
        var dir: Int       // hướng đi ra: 0 phải, 1 xuống, 2 trái, 3 lên
    }

    private static let step: [(Int, Int)] = [(1, 0), (0, 1), (-1, 0), (0, -1)]

    private func ports(_ r: Rect) -> [Port] {
        [
            Port(point: Point(r.maxX, r.midY), stub: Point(r.maxX + margin, r.midY), dir: 0),
            Port(point: Point(r.midX, r.maxY), stub: Point(r.midX, r.maxY + margin), dir: 1),
            Port(point: Point(r.minX, r.midY), stub: Point(r.minX - margin, r.midY), dir: 2),
            Port(point: Point(r.midX, r.minY), stub: Point(r.midX, r.minY - margin), dir: 3),
        ]
    }

    private func search(_ source: Rect, _ target: Rect, _ obstacles: Obstacles, region: Rect, skip: [Int?]) -> [Point]? {
        // Vật cản trong vùng, nới lề. Hai đầu cũng là vật cản (đường không được xuyên qua chính nó).
        var hits: [Int] = []
        obstacles.tree.query(region, into: &hits)
        var blocks: [Rect] = [source, target].map { $0.insetBy(dx: -margin + 0.5, dy: -margin + 0.5) }
        for i in hits where !skip.contains(i) {
            blocks.append(obstacles.rects[i].insetBy(dx: -margin, dy: -margin))
        }
        func inside(_ p: Point) -> Bool {
            blocks.contains { p.x > $0.minX && p.x < $0.maxX && p.y > $0.minY && p.y < $0.maxY }
        }
        let starts = ports(source).filter { !inside($0.stub) && region.contains($0.stub) }
        let ends = ports(target).filter { !inside($0.stub) && region.contains($0.stub) }
        guard !starts.isEmpty, !ends.isEmpty else { return nil }

        // Toạ độ lưới.
        var xs: [Double] = [region.minX, region.maxX], ys: [Double] = [region.minY, region.maxY]
        for b in blocks {
            if b.minX > region.minX, b.minX < region.maxX { xs.append(b.minX) }
            if b.maxX > region.minX, b.maxX < region.maxX { xs.append(b.maxX) }
            if b.minY > region.minY, b.minY < region.maxY { ys.append(b.minY) }
            if b.maxY > region.minY, b.maxY < region.maxY { ys.append(b.maxY) }
        }
        for p in starts + ends { xs.append(p.stub.x); ys.append(p.stub.y) }
        // Giữa khe hở hai nút: đường đẹp hơn mép vật cản.
        if target.minX > source.maxX { xs.append((source.maxX + target.minX) / 2) }
        if source.minX > target.maxX { xs.append((target.maxX + source.minX) / 2) }
        if target.minY > source.maxY { ys.append((source.maxY + target.minY) / 2) }
        if source.minY > target.maxY { ys.append((target.maxY + source.minY) / 2) }
        // Connector dài đi qua vùng có hàng trăm vật cản: lưới đầy đủ tới hàng trăm nghìn nút. Bỏ bớt
        // đường lưới (giữ cổng và biên vùng); cách chặn cạnh bên dưới vẫn đảm bảo không cắt nút.
        let keepX = Set(starts.map(\.stub.x) + ends.map(\.stub.x) + [region.minX, region.maxX])
        let keepY = Set(starts.map(\.stub.y) + ends.map(\.stub.y) + [region.minY, region.maxY])
        xs = Self.thin(Self.unique(xs), keeping: keepX, limit: Self.maxLines)
        ys = Self.thin(Self.unique(ys), keeping: keepY, limit: Self.maxLines)
        let nx = xs.count, ny = ys.count, n = nx * ny

        // Cạnh lưới bị chặn: cạnh chạm phần trong của một vật cản (không tính chạy dọc mép).
        // Đúng cả khi lưới đã bị bỏ bớt đường.
        var blockedH = [Bool](repeating: false, count: n) // (i,j) → (i+1,j)
        var blockedV = [Bool](repeating: false, count: n) // (i,j) → (i,j+1)
        for b in blocks {
            let i0 = max(0, Self.lowerBound(xs, b.minX) - 1), j0 = max(0, Self.lowerBound(ys, b.minY) - 1)
            var j = Self.lowerBound(ys, b.minY)
            while j < ny, ys[j] < b.maxY {
                if ys[j] > b.minY {
                    var i = i0
                    while i < nx - 1, xs[i] < b.maxX {
                        if xs[i + 1] > b.minX { blockedH[j * nx + i] = true }
                        i += 1
                    }
                }
                j += 1
            }
            var i = Self.lowerBound(xs, b.minX)
            while i < nx, xs[i] < b.maxX {
                if xs[i] > b.minX {
                    var j = j0
                    while j < ny - 1, ys[j] < b.maxY {
                        if ys[j + 1] > b.minY { blockedV[j * nx + i] = true }
                        j += 1
                    }
                }
                i += 1
            }
        }

        func node(_ p: Point) -> Int { Self.lowerBound(ys, p.y) * nx + Self.lowerBound(xs, p.x) }
        func pos(_ v: Int) -> Point { Point(xs[v % nx], ys[v / nx]) }

        // Đích: nút lưới ở cổng đích → hướng phải đi vào (ngược hướng ra của cổng).
        let goalNodes = ends.map { node($0.stub) }, goalDirs = ends.map { ($0.dir + 2) % 4 }
        let goals = ends.map(\.stub)
        let goalWants = goalDirs
        let penalty = bendPenalty

        let startStates = starts.map { (node($0.stub) * 4 + $0.dir, pos(node($0.stub))) }
        let (bestState, parent) = Self.astar(
            xs: xs, ys: ys, blockedH: blockedH, blockedV: blockedV, starts: startStates,
            goals: goals, goalNodes: goalNodes, goalDirs: goalWants, margin: margin, penalty: penalty)
        guard bestState >= 0 else { return nil }

        var states: [Int] = []
        var s = bestState
        while s >= 0 { states.append(s); s = Int(parent[s]) }
        states.reverse()
        let first = states.first!, last = states.last!
        let startPort = starts.first { node($0.stub) * 4 + $0.dir == first }!
        let endPort = ends.first { node($0.stub) == last / 4 }!
        let points = [startPort.point] + states.map { pos($0 / 4) } + [endPort.point]
        return Self.simplify(points)
    }

    /// A* trên lưới, trạng thái = nút * 4 + hướng. Vòng lặp nóng dùng con trỏ bộ đệm (không ARC,
    /// không kiểm tra biên lặp lại). Trả về trạng thái cuối tốt nhất (-1 nếu không có) và bảng cha.
    static func astar(xs: [Double], ys: [Double], blockedH: [Bool], blockedV: [Bool], starts: [(Int, Point)],
                      goals: [Point], goalNodes: [Int], goalDirs: [Int], margin: Double, penalty: Double) -> (Int, [Int32]) {
        let nx = xs.count, ny = ys.count, n = nx * ny
        var parent = [Int32](repeating: -1, count: n * 4)
        var best = Double.infinity, bestState = -1
        var heap = MinHeap()
        xs.withUnsafeBufferPointer { xs in
        ys.withUnsafeBufferPointer { ys in
        blockedH.withUnsafeBufferPointer { blockedH in
        blockedV.withUnsafeBufferPointer { blockedV in
        goals.withUnsafeBufferPointer { goals in
        goalDirs.withUnsafeBufferPointer { wants in
        parent.withUnsafeMutableBufferPointer { parent in
            let g = UnsafeMutableBufferPointer<Double>.allocate(capacity: n * 4)
            g.initialize(repeating: .infinity)
            defer { g.deallocate() }
            for (s, p) in starts {
                g[s] = margin
                heap.push(margin + estimate(p, s & 3, goals, wants, penalty), margin, s)
            }
            while let (f, cost, s) = heap.pop() {
                if f >= best { break }
                if cost > g[s] { continue } // bản cũ trong heap
                let v = s >> 2, d = s & 3
                for k in goalNodes.indices where goalNodes[k] == v {
                    let want = wants[k]
                    let turns = d == want ? 0 : (d == (want + 2) & 3 ? 2 : 1)
                    let total = cost + margin + Double(turns) * penalty
                    if total < best { best = total; bestState = s }
                }
                let i = v % nx, j = v / nx
                for nd in 0 ..< 4 where nd != (d + 2) & 3 {
                    let w: Int, length: Double
                    switch nd {
                    case 0: guard i + 1 < nx, !blockedH[v] else { continue }; w = v + 1; length = xs[i + 1] - xs[i]
                    case 1: guard j + 1 < ny, !blockedV[v] else { continue }; w = v + nx; length = ys[j + 1] - ys[j]
                    case 2: guard i > 0, !blockedH[v - 1] else { continue }; w = v - 1; length = xs[i] - xs[i - 1]
                    default: guard j > 0, !blockedV[v - nx] else { continue }; w = v - nx; length = ys[j] - ys[j - 1]
                    }
                    let ns = w << 2 | nd
                    let ng = cost + length + (nd == d ? 0 : penalty)
                    if ng < g[ns] {
                        g[ns] = ng
                        parent[ns] = Int32(s)
                        let wi = nd == 0 ? i + 1 : (nd == 2 ? i - 1 : i), wj = nd == 1 ? j + 1 : (nd == 3 ? j - 1 : j)
                        heap.push(ng + estimate(Point(xs[wi], ys[wj]), nd, goals, wants, penalty), ng, ns)
                    }
                }
            }
        }}}}}}}
        return (bestState, parent)
    }

    // MARK: Phụ trợ

    /// Cận dưới chi phí còn lại từ (p, hướng d) tới cổng đích gần nhất: Manhattan + số lần rẽ tối
    /// thiểu (bỏ qua vật cản) × phạt rẽ. Không vượt chi phí thật nên A* vẫn ra đường tối ưu, nhưng
    /// cắt được phần lớn lưới vì phạt rẽ lớn so với độ dài.
    @inline(__always)
    static func estimate(_ p: Point, _ d: Int, _ goals: UnsafeBufferPointer<Point>, _ wants: UnsafeBufferPointer<Int>, _ penalty: Double) -> Double {
        var best = Double.infinity
        for k in goals.indices {
            let dx = goals[k].x - p.x, dy = goals[k].y - p.y
            let want = wants[k]
            var bends = 0
            if d == want {
                // Đi thẳng tới được chỉ khi đích nằm ngay phía trước trên cùng trục.
                let ahead: Bool = switch d {
                case 0: abs(dy) < 1e-6 && dx >= -1e-6
                case 1: abs(dx) < 1e-6 && dy >= -1e-6
                case 2: abs(dy) < 1e-6 && dx <= 1e-6
                default: abs(dx) < 1e-6 && dy <= 1e-6
                }
                bends = ahead ? 0 : 2
            } else if d == (want + 2) & 3 {
                bends = 2
            } else {
                bends = 1
            }
            best = min(best, abs(dx) + abs(dy) + Double(bends) * penalty)
        }
        return best
    }

    /// Đường gấp khúc qua điểm giữa, dùng khi không tìm được đường.
    public static func elbow(_ from: Rect, _ to: Rect) -> [Point] {
        let start = Point(from.maxX, from.midY), end = Point(to.minX, to.midY)
        let midX = (start.x + end.x) / 2
        return simplify([start, Point(midX, start.y), Point(midX, end.y), end])
    }

    /// Bỏ điểm trùng và điểm nằm giữa đoạn thẳng.
    static func simplify(_ points: [Point]) -> [Point] {
        var out: [Point] = []
        for p in points {
            if let last = out.last, abs(last.x - p.x) < 1e-6, abs(last.y - p.y) < 1e-6 { continue }
            if out.count >= 2 {
                let a = out[out.count - 2], b = out[out.count - 1]
                if (abs(a.x - b.x) < 1e-6 && abs(b.x - p.x) < 1e-6) || (abs(a.y - b.y) < 1e-6 && abs(b.y - p.y) < 1e-6) {
                    out[out.count - 1] = p
                    continue
                }
            }
            out.append(p)
        }
        return out
    }

    /// Số đường lưới tối đa mỗi trục (lưới ≤ 120 × 120 nút).
    static let maxLines = 120

    /// Bỏ bớt toạ độ cho tới khi còn khoảng `limit`: giữ các toạ độ bắt buộc, còn lại cách nhau đều.
    static func thin(_ values: [Double], keeping keep: Set<Double>, limit: Int) -> [Double] {
        guard values.count > limit, let first = values.first, let last = values.last else { return values }
        let spacing = (last - first) / Double(limit - keep.count / 2)
        var out: [Double] = []
        for v in values where keep.contains(v) || out.last.map({ v - $0 >= spacing }) ?? true {
            out.append(v)
        }
        return out
    }

    private static func unique(_ values: [Double]) -> [Double] {
        var out: [Double] = []
        for v in values.sorted() where out.last.map({ v - $0 > 1e-6 }) ?? true { out.append(v) }
        return out
    }

    /// Chỉ số đầu tiên có giá trị ≥ v - 1e-6.
    private static func lowerBound(_ a: [Double], _ v: Double) -> Int {
        var lo = 0, hi = a.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if a[mid] < v - 1e-6 { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }
}

/// Heap nhị phân nhỏ nhất theo chi phí.
struct MinHeap {
    private var items: [(Double, Double, Int)] = []

    /// f nhỏ hơn trước; bằng nhau thì ưu tiên trạng thái đã đi xa hơn (g lớn).
    @inline(__always)
    static func less(_ a: (Double, Double, Int), _ b: (Double, Double, Int)) -> Bool {
        a.0 < b.0 || (a.0 == b.0 && a.1 > b.1)
    }

    mutating func push(_ key: Double, _ cost: Double, _ value: Int) {
        items.append((key, cost, value))
        var i = items.count - 1
        while i > 0 {
            let p = (i - 1) / 2
            guard Self.less(items[i], items[p]) else { break }
            items.swapAt(i, p)
            i = p
        }
    }

    mutating func pop() -> (Double, Double, Int)? {
        guard !items.isEmpty else { return nil }
        let top = items[0]
        let last = items.removeLast()
        if !items.isEmpty {
            items[0] = last
            var i = 0
            while true {
                let l = 2 * i + 1, r = l + 1
                var m = i
                if l < items.count, Self.less(items[l], items[m]) { m = l }
                if r < items.count, Self.less(items[r], items[m]) { m = r }
                if m == i { break }
                items.swapAt(i, m)
                i = m
            }
        }
        return top
    }
}


/// Bộ đệm kết quả: mỗi luồng ghi vào ô riêng, không chồng lấn.
private struct SendableBuffer<T>: @unchecked Sendable {
    let base: UnsafeMutableBufferPointer<T>
    init(_ base: UnsafeMutableBufferPointer<T>) { self.base = base }
}
