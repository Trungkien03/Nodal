import Foundation
import Geometry

/// Display list đã chuẩn bị cho GPU: chỉ mục không gian, glyph đã xếp sẵn, connector đã tách đoạn.
/// Toạ độ vẫn là Double tuyệt đối; mỗi frame chỉ đối tượng thấy được mới đổi sang Float tương đối camera.
struct PreparedScene {
    struct Shape {
        var center: Point
        var halfSize: SIMD2<Float>
        var fill: SIMD4<Float>
        var stroke: SIMD4<Float>
        var cornerRadius: Float
        var strokeWidth: Float
        var kind: UInt32
        var rotation: Float
        var background = false
    }

    struct Segment {
        var a: Point
        var b: Point
        var color: SIMD4<Float>
        var halfWidth: Float
        var dash: Float = 0
        var gap: Float = 0
        var offset: Float = 0
    }

    struct Glyph {
        var origin: Point
        var size: SIMD2<Float>
        var uvMin: SIMD2<Float>
        var uvMax: SIMD2<Float>
        var color: SIMD4<Float>
    }

    /// Bit trong `kind` của GPU: vẽ kèm bóng mềm.
    static let shadowFlag: UInt32 = 0x100

    var shapes: [Shape] = []
    var shapeIndex = RTree()
    var labels: [Range<Int>] = []
    var glyphs: [Glyph] = []

    var segments: [Segment] = []
    var connectorSegments: [Range<Int>] = []
    /// Ký hiệu đầu connector (mũi tên, tam giác, kim cương…), theo connector.
    var markers: [[Shape]] = []
    var markerCount = 0
    var connectorOnTop: [Bool] = []
    var connectorIndex = RTree()

    @MainActor
    init(_ list: DisplayList, atlas: GlyphAtlas) {
        shapes.reserveCapacity(list.shapes.count)
        labels.reserveCapacity(list.shapes.count)
        for item in list.shapes {
            shapes.append(Shape(
                center: item.frame.center,
                halfSize: SIMD2(Float(item.frame.size.width / 2), Float(item.frame.size.height / 2)),
                fill: item.fill.simd, stroke: item.stroke.simd,
                cornerRadius: Float(item.cornerRadius), strokeWidth: Float(item.strokeWidth),
                kind: item.kind.rawValue | (item.shadow ? Self.shadowFlag : 0), rotation: Float(item.rotation),
                background: item.behindConnectors))
            let start = glyphs.count
            if let icon = item.icon { appendIcon(icon, in: item, atlas: atlas) }
            if let label = item.label, !label.isEmpty {
                appendLabel(label, in: item, atlas: atlas)
            }
            labels.append(start ..< glyphs.count)
        }
        shapeIndex = RTree(list.shapes.enumerated().map {
            ($0.offset, $0.element.frame.insetBy(dx: -$0.element.strokeWidth, dy: -$0.element.strokeWidth))
        })

        var connectorBounds: [(id: Int, bounds: Rect)] = []
        for (i, item) in list.connectors.enumerated() {
            let start = segments.count
            let color = item.color.simd
            let (path, parts) = MarkerGeometry.resolve(item, path: Self.rounded(item))
            var travelled = 0.0
            for (a, b) in zip(path, path.dropFirst()) {
                segments.append(Segment(a: a, b: b, color: color, halfWidth: Float(item.width / 2),
                                        dash: Float(item.dash), gap: Float(item.gap), offset: Float(travelled)))
                let d = b - a
                travelled += (d * d).sum().squareRoot()
            }
            var heads: [Shape] = []
            for part in parts {
                switch part {
                case let .shape(kind, center, half, rotation, filled):
                    heads.append(Shape(center: center, halfSize: SIMD2(Float(half.x), Float(half.y)),
                                       fill: filled ? color : MarkerGeometry.paper.simd, stroke: color, cornerRadius: 0,
                                       strokeWidth: filled ? 0 : Float(item.width), kind: kind.rawValue, rotation: Float(rotation)))
                case let .polyline(pts):
                    for (a, b) in zip(pts, pts.dropFirst()) {
                        segments.append(Segment(a: a, b: b, color: color, halfWidth: Float(item.width / 2)))
                    }
                }
            }
            connectorSegments.append(start ..< segments.count)
            connectorOnTop.append(item.onTop)
            markers.append(heads)
            markerCount += heads.count
            if let box = Rect.bounding(item.points) {
                let pad = item.width + 12 // chỗ cho đầu mũi tên
                connectorBounds.append((i, box.insetBy(dx: -pad, dy: -pad)))
            }
        }
        connectorIndex = RTree(connectorBounds)
    }

    /// Chữ của shape: tách dòng theo "\n", tự xuống dòng theo bề rộng shape, căn giữa / trái / dưới.
    /// Glyph lưu theo toạ độ thế giới (y hướng xuống).
    @MainActor
    private mutating func appendLabel(_ text: String, in item: ShapeItem, atlas: GlyphAtlas) {
        let scale = item.fontSize / atlas.rasterSize
        let f = item.frame
        let inset = item.textAlign == .left ? 10.0 : 8.0
        let maxWidth: Double = switch item.textAlign {
        case .below: max(f.size.width * 1.8, 120)
        default: max(f.size.width - 2 * inset, 10)
        }
        let wraps = item.textAlign == .center || item.textAlign == .below
        func layout(_ s: String) -> GlyphAtlas.Line { atlas.layout(s, bold: item.bold, italic: item.italic) }
        var lines: [GlyphAtlas.Line] = []
        for paragraph in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let words = paragraph.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
            var current = ""
            for word in words {
                let candidate = current.isEmpty ? word : current + " " + word
                if !current.isEmpty, wraps, layout(candidate).width * scale > maxWidth {
                    lines.append(layout(current))
                    current = word
                } else {
                    current = candidate
                }
            }
            lines.append(layout(current))
        }
        guard let first = lines.first else { return }
        let lineHeight = (first.ascent + first.descent) * scale * 1.25
        let total = lineHeight * Double(lines.count)
        var top: Double = switch item.textAlign {
        case _ where item.labelAtTop: f.minY + 12
        case .below: f.maxY + 6
        case .left, .right: f.minY + 8
        case .center, .centerLines: f.midY - total / 2
        }
        let color = item.textColor.simd
        for line in lines {
            let left: Double = if item.labelAtTop || item.textAlign == .left { f.minX + (item.labelAtTop ? 16 : inset) }
                               else if item.textAlign == .right { f.maxX - inset - line.width * scale }
                               else { f.midX - line.width * scale / 2 }
            let baseline = top + (lineHeight - (line.ascent + line.descent) * scale) / 2 + line.ascent * scale
            for g in line.glyphs {
                let x = left + (g.pen.x + CGFloat(g.entry.bearing.x)) * scale
                let gy = baseline - (g.pen.y + CGFloat(g.entry.bearing.y + g.entry.size.y)) * scale
                glyphs.append(Glyph(origin: Point(x, gy), size: g.entry.size * Float(scale),
                                    uvMin: g.entry.uvMin, uvMax: g.entry.uvMax, color: color))
            }
            if item.underline, line.width > 0, let solid = atlas.solid {
                let thickness = max(item.fontSize / 15, 0.8)
                glyphs.append(Glyph(origin: Point(left, baseline + thickness * 1.6), size: SIMD2(Float(line.width * scale), Float(thickness)),
                                    uvMin: solid.uvMin, uvMax: solid.uvMax, color: color))
            }
            top += lineHeight
        }
    }

    /// Biểu tượng SF Symbol giữa shape, chiếm ~55% cạnh ngắn.
    @MainActor
    private mutating func appendIcon(_ name: String, in item: ShapeItem, atlas: GlyphAtlas) {
        guard let entry = atlas.icon(name) else { return }
        let side = min(item.frame.size.width, item.frame.size.height) * 0.62
        let c = item.frame.center
        glyphs.append(Glyph(origin: Point(c.x - side / 2, c.y - side / 2), size: SIMD2(Float(side), Float(side)),
                            uvMin: entry.uvMin, uvMax: entry.uvMax, color: item.iconColor.simd))
    }

    /// Polyline đã bo các góc gấp bằng cung xấp xỉ vài đoạn thẳng.
    static func rounded(_ item: ConnectorItem) -> [Point] {
        let pts = item.points
        guard item.cornerRadius > 0, pts.count >= 3 else { return pts }
        func length(_ v: Point) -> Double { (v * v).sum().squareRoot() }
        var out = [pts[0]]
        for i in 1 ..< pts.count - 1 {
            let p = pts[i], a = pts[i - 1], b = pts[i + 1]
            let la = length(p - a), lb = length(b - p)
            let r = min(item.cornerRadius, la / 2, lb / 2)
            guard r > 0.5 else { out.append(p); continue }
            let p0 = p + (a - p) / la * r, p1 = p + (b - p) / lb * r
            // Bezier bậc hai p0 → p → p1.
            for k in 0 ... 4 {
                let t = Double(k) / 4
                out.append(p0 * ((1 - t) * (1 - t)) + p * (2 * (1 - t) * t) + p1 * (t * t))
            }
        }
        out.append(pts[pts.count - 1])
        return out
    }

}
