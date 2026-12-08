import Geometry

/// Màu RGBA tuyến tính 0…1 (chưa nhân alpha).
public struct RGBA: Sendable, Hashable {
    public var r, g, b, a: Float

    public init(_ r: Float, _ g: Float, _ b: Float, _ a: Float = 1) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }

    public init(hex: UInt32, alpha: Float = 1) {
        self.init(Float((hex >> 16) & 0xFF) / 255, Float((hex >> 8) & 0xFF) / 255, Float(hex & 0xFF) / 255, alpha)
    }

    var simd: SIMD4<Float> { SIMD4(r, g, b, a) }

    public static let clear = RGBA(0, 0, 0, 0)
    public static let black = RGBA(0, 0, 0)
}

public enum ShapeKind: UInt32, Sendable {
    case roundedRect = 0
    case ellipse = 1
    case diamond = 2
    /// Đầu mũi tên tam giác; dùng nội bộ cho connector.
    case arrow = 3
}

public struct ShapeItem: Sendable {
    public var frame: Rect
    public var kind: ShapeKind
    public var cornerRadius: Double
    public var fill: RGBA
    public var stroke: RGBA
    public var strokeWidth: Double
    public var label: String?
    public var fontSize: Double
    public var textColor: RGBA

    public init(frame: Rect, kind: ShapeKind = .roundedRect, cornerRadius: Double = 8,
                fill: RGBA, stroke: RGBA = .black, strokeWidth: Double = 1.5,
                label: String? = nil, fontSize: Double = 14, textColor: RGBA = .black) {
        self.frame = frame
        self.kind = kind
        self.cornerRadius = cornerRadius
        self.fill = fill
        self.stroke = stroke
        self.strokeWidth = strokeWidth
        self.label = label
        self.fontSize = fontSize
        self.textColor = textColor
    }
}

public struct ConnectorItem: Sendable {
    public var points: [Point]
    public var color: RGBA
    public var width: Double
    public var endArrow: Bool

    public init(points: [Point], color: RGBA = .black, width: Double = 1.5, endArrow: Bool = true) {
        self.points = points
        self.color = color
        self.width = width
        self.endArrow = endArrow
    }
}

/// Danh sách vẽ trung gian giữa scene và backend (Metal; sau này Core Graphics cho xuất file).
/// Thứ tự trong mảng là z-order.
public struct DisplayList: Sendable {
    public var shapes: [ShapeItem]
    public var connectors: [ConnectorItem]

    public init(shapes: [ShapeItem] = [], connectors: [ConnectorItem] = []) {
        self.shapes = shapes
        self.connectors = connectors
    }

    public var bounds: Rect? {
        let boxes = shapes.map(\.frame) + connectors.compactMap { Rect.bounding($0.points) }
        guard let first = boxes.first else { return nil }
        return boxes.dropFirst().reduce(first) { $0.union($1) }
    }
}
