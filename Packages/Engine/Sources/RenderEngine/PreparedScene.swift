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
    }

    struct Segment {
        var a: Point
        var b: Point
        var color: SIMD4<Float>
        var halfWidth: Float
    }

    struct Glyph {
        var origin: Point
        var size: SIMD2<Float>
        var uvMin: SIMD2<Float>
        var uvMax: SIMD2<Float>
        var color: SIMD4<Float>
    }

    var shapes: [Shape] = []
    var shapeIndex = RTree()
    var labels: [Range<Int>] = []
    var glyphs: [Glyph] = []

    var segments: [Segment] = []
    var connectorSegments: [Range<Int>] = []
    var arrows: [Shape?] = []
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
                kind: item.kind.rawValue, rotation: 0))
            let start = glyphs.count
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
            for (a, b) in zip(item.points, item.points.dropFirst()) {
                segments.append(Segment(a: a, b: b, color: color, halfWidth: Float(item.width / 2)))
            }
            connectorSegments.append(start ..< segments.count)
            arrows.append(item.endArrow ? Self.arrowHead(for: item) : nil)
            if let box = Rect.bounding(item.points) {
                let pad = item.width + 12 // chỗ cho đầu mũi tên
                connectorBounds.append((i, box.insetBy(dx: -pad, dy: -pad)))
            }
        }
        connectorIndex = RTree(connectorBounds)
    }

    /// Một dòng, căn giữa shape. Glyph lưu theo toạ độ thế giới (y hướng xuống).
    @MainActor
    private mutating func appendLabel(_ text: String, in item: ShapeItem, atlas: GlyphAtlas) {
        let line = atlas.layout(text)
        let scale = item.fontSize / atlas.rasterSize
        let left = item.frame.midX - line.width * scale / 2
        let baseline = item.frame.midY + (line.ascent - line.descent) / 2 * scale
        let color = item.textColor.simd
        for g in line.glyphs {
            let x = left + (g.pen.x + CGFloat(g.entry.bearing.x)) * scale
            let top = baseline - (g.pen.y + CGFloat(g.entry.bearing.y + g.entry.size.y)) * scale
            glyphs.append(Glyph(origin: Point(x, top), size: g.entry.size * Float(scale),
                                uvMin: g.entry.uvMin, uvMax: g.entry.uvMax, color: color))
        }
    }

    private static func arrowHead(for item: ConnectorItem) -> Shape? {
        guard item.points.count >= 2 else { return nil }
        let end = item.points[item.points.count - 1], prev = item.points[item.points.count - 2]
        let delta = end - prev
        let length = (delta * delta).sum().squareRoot()
        guard length > 0 else { return nil }
        let dir = delta / length
        let halfLength = 4 + item.width * 2
        let halfWidth = halfLength * 0.8
        // Tam giác trong shader có đỉnh ở -y cục bộ; quay để -y trùng hướng connector.
        return Shape(center: end - dir * halfLength,
                     halfSize: SIMD2(Float(halfWidth), Float(halfLength)),
                     fill: item.color.simd, stroke: .zero, cornerRadius: 0, strokeWidth: 0,
                     kind: ShapeKind.arrow.rawValue, rotation: Float(atan2(dir.x, -dir.y)))
    }
}
