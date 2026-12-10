import Foundation
import Geometry

/// Hình học đầu connector, dùng chung cho Metal và xuất file để hai bên giống nhau.
public enum MarkerGeometry {
    public enum Part: Sendable {
        /// Hình SDF có sẵn của renderer (tam giác `.arrow`, thoi `.diamond`, `.ellipse`), quay để trục −y cục bộ
        /// trùng hướng tới đầu mút. `filled`: tô màu nét; không thì tô nền giấy và viền màu nét.
        case shape(kind: ShapeKind, center: Point, halfSize: SIMD2<Double>, rotation: Double, filled: Bool)
        /// Nét (mũi tên hở, chân chim, vạch, nửa vòng).
        case polyline([Point])
    }

    /// Màu nền của ký hiệu rỗng (giấy).
    public static let paper = RGBA(1, 1, 1)

    /// Các phần của ký hiệu tại `tip`, `dir` là hướng đơn vị đi tới `tip`; `inset`: lùi đầu đường lại bao nhiêu
    /// để nét không xuyên qua ký hiệu rỗng.
    public static func parts(_ marker: ConnectorMarker, tip: Point, dir: Point, width: Double) -> (parts: [Part], inset: Double) {
        let n = Point(-dir.y, dir.x)
        let rotation = atan2(dir.x, -dir.y)
        let size = 4 + width * 2 // nửa chiều dài mũi tên, như trước
        switch marker {
        case .none:
            return ([], 0)
        case .arrow:
            return ([.shape(kind: .arrow, center: tip - dir * size, halfSize: SIMD2(size * 0.8, size), rotation: rotation, filled: true)],
                    size)
        case .openArrow:
            let back = tip - dir * size * 2
            return ([.polyline([back + n * size * 0.9, tip, back - n * size * 0.9])], 0)
        case .triangle:
            let h = size * 1.25
            return ([.shape(kind: .arrow, center: tip - dir * h, halfSize: SIMD2(h * 0.85, h), rotation: rotation, filled: false)],
                    h * 2)
        case .diamond, .filledDiamond:
            let h = size * 1.4
            return ([.shape(kind: .diamond, center: tip - dir * h, halfSize: SIMD2(h * 0.5, h), rotation: rotation,
                            filled: marker == .filledDiamond)], h * 2)
        case .circle, .filledCircle:
            let r = size * 0.9
            return ([.shape(kind: .ellipse, center: tip - dir * r, halfSize: SIMD2(r, r), rotation: 0,
                            filled: marker == .filledCircle)], r * 2)
        case .socket:
            // Nửa vòng ôm lấy "ball" của đầu kia khi hai connector cùng tới một điểm (assembly connector):
            // tâm vượt qua đầu mút đúng bằng bán kính ball, miệng mở về phía trước.
            let rb = size * 0.9, r = size * 1.3
            let c = tip + dir * rb
            let arc = (0 ... 12).map { k -> Point in
                let t = (Double(k) / 12 - 0.5) * Double.pi
                return c - dir * (r * cos(t)) + n * (r * sin(t))
            }
            return ([.polyline(arc)], r - rb)
        case .crowsFoot:
            let back = tip - dir * size * 2.2
            return ([.polyline([tip + n * size, back, tip - n * size])], 0)
        case .one:
            let c = tip - dir * size * 1.6
            return ([.polyline([c + n * size, c - n * size])], 0)
        }
    }

    /// Đỉnh đa giác của phần `.shape` (cho xuất file); hình tròn trả về nil.
    public static func polygon(kind: ShapeKind, center: Point, halfSize: SIMD2<Double>, rotation: Double) -> [Point]? {
        let local: [Point] = switch kind {
        case .arrow: [Point(0, -halfSize.y), Point(halfSize.x, halfSize.y), Point(-halfSize.x, halfSize.y)]
        case .diamond: [Point(0, -halfSize.y), Point(halfSize.x, 0), Point(0, halfSize.y), Point(-halfSize.x, 0)]
        default: []
        }
        guard !local.isEmpty else { return nil }
        let c = cos(rotation), s = sin(rotation)
        return local.map { center + Point($0.x * c - $0.y * s, $0.x * s + $0.y * c) }
    }

    /// Hướng đi tới đầu cuối của đường (bỏ qua các điểm trùng).
    static func direction(_ points: [Point]) -> (tip: Point, dir: Point)? {
        guard let tip = points.last else { return nil }
        for p in points.dropLast().reversed() {
            let d = tip - p, l = (d * d).sum().squareRoot()
            if l > 1e-6 { return (tip, d / l) }
        }
        return nil
    }

    /// Ký hiệu hai đầu của connector và đường đã lùi lại cho khớp.
    public static func resolve(_ item: ConnectorItem, path: [Point]) -> (path: [Point], parts: [Part]) {
        var path = path
        var parts: [Part] = []
        if item.endMarker != .none, let (tip, dir) = direction(item.points) {
            let r = Self.parts(item.endMarker, tip: tip, dir: dir, width: item.width)
            parts += r.parts
            path = trim(path, end: r.inset)
        }
        if item.startMarker != .none, let (tip, dir) = direction(item.points.reversed()) {
            let r = Self.parts(item.startMarker, tip: tip, dir: dir, width: item.width)
            parts += r.parts
            path = trim(path.reversed(), end: r.inset).reversed()
        }
        return (path, parts)
    }

    /// Lùi điểm cuối lại `amount` dọc đường (không ngắn hơn một điểm).
    static func trim(_ pts: [Point], end amount: Double) -> [Point] {
        guard amount > 0, pts.count >= 2 else { return pts }
        var out = pts
        var remaining = amount
        while out.count >= 2 {
            let a = out[out.count - 2], b = out[out.count - 1]
            let d = b - a, l = (d * d).sum().squareRoot()
            if l > remaining {
                out[out.count - 1] = b - d / l * remaining
                return out
            }
            remaining -= l
            out.removeLast()
        }
        return out
    }
}
