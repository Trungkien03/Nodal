import Geometry

/// Scene giả lập cho spike S1: lưới node có nhãn tiếng Việt và connector trực giao 3 đoạn.
/// Sinh tất định theo `seed` để mọi lần đo dùng cùng dữ liệu.
public enum BenchmarkScene {
    public static func make(nodes: Int = 5_000, connectors: Int = 8_000, seed: UInt64 = 42) -> DisplayList {
        var rng = SplitMix64(seed: seed)
        let columns = Int((Double(nodes) * 1.6).squareRoot().rounded(.up))
        let spacing = Point(240, 140)
        let size = Size(width: 160, height: 64)

        let fills: [RGBA] = [0xDCEBFF, 0xE3F6E5, 0xFFF1D6, 0xF5E1FF, 0xFFE0E0, 0xE0F7F7].map { RGBA(hex: $0) }
        let strokes: [RGBA] = [0x3A6FD8, 0x3B9A4A, 0xC98A1B, 0x8E4FC2, 0xC94A4A, 0x2E9C9C].map { RGBA(hex: $0) }
        let titles = ["Ý tưởng", "Quy trình duyệt", "Khách hàng", "Đơn hàng", "Thanh toán",
                      "Kho dữ liệu", "Người dùng", "Báo cáo tuần", "Kiểm thử", "Triển khai"]

        var shapes: [ShapeItem] = []
        shapes.reserveCapacity(nodes)
        for i in 0 ..< nodes {
            let col = i % columns, row = i / columns
            let jitter = Point(rng.double(in: -20 ... 20), rng.double(in: -12 ... 12))
            let origin = Point(Double(col) * spacing.x, Double(row) * spacing.y) + jitter
            let roll = rng.double(in: 0 ... 1)
            let kind: ShapeKind = roll < 0.7 ? .roundedRect : roll < 0.85 ? .ellipse : .diamond
            let palette = i % fills.count
            shapes.append(ShapeItem(
                frame: Rect(origin: origin, size: size), kind: kind, cornerRadius: 10,
                fill: fills[palette], stroke: strokes[palette], strokeWidth: 1.5,
                label: "\(titles[i % titles.count]) \(i)", fontSize: 14))
        }

        let rows = (nodes + columns - 1) / columns
        var links: [ConnectorItem] = []
        links.reserveCapacity(connectors)
        while links.count < connectors {
            let col = Int(rng.next() % UInt64(columns - 2)), row = Int(rng.next() % UInt64(rows))
            let dCol = 1 + Int(rng.next() % 2), dRow = Int(rng.next() % 3) - 1
            let a = row * columns + col, b = (row + dRow) * columns + col + dCol
            guard a < nodes, (0 ..< nodes).contains(b), row + dRow >= 0 else { continue }
            let from = shapes[a].frame, to = shapes[b].frame
            let midX = (from.maxX + to.minX) / 2
            links.append(ConnectorItem(points: [
                Point(from.maxX, from.midY), Point(midX, from.midY),
                Point(midX, to.midY), Point(to.minX, to.midY),
            ], color: RGBA(hex: 0x5A6170), width: 1.5))
        }
        return DisplayList(shapes: shapes, connectors: links)
    }
}

struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func double(in range: ClosedRange<Double>) -> Double { .random(in: range, using: &self) }
}
