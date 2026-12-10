import Geometry

/// Màu RGBA tuyến tính 0…1 (chưa nhân alpha).
public struct RGBA: Sendable, Hashable {
    /// Cùng màu với độ đục nhân thêm `factor`.
    public func opacity(_ factor: Float) -> RGBA { RGBA(r, g, b, a * factor) }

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
    /// Hình bình hành (khối "Dữ liệu" của lưu đồ), cạnh trên lệch phải.
    case parallelogram = 4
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
    /// Bóng mềm phía dưới (độ cao nhẹ kiểu thẻ giấy).
    public var shadow: Bool
    /// Nhãn ở góc trên trái (tiêu đề vùng chứa / làn) thay vì giữa shape.
    public var labelAtTop: Bool
    /// Vẽ dưới connector (vùng chứa, làn) để đường nối bên trong không bị che.
    public var behindConnectors: Bool
    /// Cách đặt chữ: giữa (tự xuống dòng), trái (từng dòng, bảng ERD/UML), dưới shape (biểu tượng, sự kiện BPMN).
    public var textAlign: TextAlign = .center
    public var bold = false
    public var italic = false
    /// Góc quay quanh tâm (radian; chỉ dùng cho tam giác/thoi trang trí).
    public var rotation: Double = 0
    public var underline = false
    /// SF Symbol vẽ giữa shape (màu `iconColor`).
    public var icon: String?
    public var iconColor: RGBA = .black

    public enum TextAlign: Sendable {
        case center
        case left
        case below
        /// Như `left` nhưng sát lề phải (mỗi dòng giữ nguyên, không tự xuống dòng).
        case right
        /// Từng dòng căn giữa, không tự xuống dòng (bảng, nhãn ngắn).
        case centerLines
    }

    public init(frame: Rect, kind: ShapeKind = .roundedRect, cornerRadius: Double = 8,
                fill: RGBA, stroke: RGBA = .black, strokeWidth: Double = 1.5,
                label: String? = nil, fontSize: Double = 14, textColor: RGBA = .black, shadow: Bool = false,
                labelAtTop: Bool = false, behindConnectors: Bool = false) {
        self.frame = frame
        self.kind = kind
        self.cornerRadius = cornerRadius
        self.fill = fill
        self.stroke = stroke
        self.strokeWidth = strokeWidth
        self.label = label
        self.fontSize = fontSize
        self.textColor = textColor
        self.shadow = shadow
        self.labelAtTop = labelAtTop
        self.behindConnectors = behindConnectors
    }
}

/// Đầu connector: mũi tên lưu đồ và ký hiệu quan hệ UML / ERD.
public enum ConnectorMarker: String, CaseIterable, Sendable {
    case none
    /// Tam giác đặc (lưu đồ, thông điệp đồng bộ).
    case arrow
    /// Mũi tên hở hai nét (liên kết có hướng, phụ thuộc, thông điệp bất đồng bộ).
    case openArrow
    /// Tam giác rỗng (tổng quát hoá / kế thừa, hiện thực hoá).
    case triangle
    /// Kim cương rỗng (tập hợp – aggregation).
    case diamond
    /// Kim cương đặc (cấu thành – composition).
    case filledDiamond
    /// Vòng tròn rỗng (giao diện cung cấp – ball; ERD "không").
    case circle
    case filledCircle
    /// Nửa vòng tròn (giao diện yêu cầu – socket).
    case socket
    /// Chân chim (ERD "nhiều").
    case crowsFoot
    /// Vạch ngang (ERD "một").
    case one
}

public struct ConnectorItem: Sendable {
    public var points: [Point]
    public var color: RGBA
    public var width: Double
    public var startMarker: ConnectorMarker
    public var endMarker: ConnectorMarker
    /// Bo góc tại các điểm gấp (đơn vị thế giới); 0 = góc vuông.
    public var cornerRadius: Double
    /// Vẽ trên shape và chữ (nét vẽ tay), thay vì dưới shape như connector.
    public var onTop: Bool
    /// Nét đứt: độ dài vạch và khoảng hở (đơn vị thế giới); 0 = nét liền.
    public var dash: Double
    public var gap: Double

    public var endArrow: Bool {
        get { endMarker != .none }
        set { endMarker = newValue ? .arrow : .none }
    }

    public var startArrow: Bool {
        get { startMarker != .none }
        set { startMarker = newValue ? .arrow : .none }
    }

    public init(points: [Point], color: RGBA = .black, width: Double = 1.5, endArrow: Bool = true,
                cornerRadius: Double = 0, onTop: Bool = false, startArrow: Bool = false,
                dash: Double = 0, gap: Double = 0,
                startMarker: ConnectorMarker? = nil, endMarker: ConnectorMarker? = nil) {
        self.startMarker = startMarker ?? (startArrow ? .arrow : .none)
        self.endMarker = endMarker ?? (endArrow ? .arrow : .none)
        self.dash = dash
        self.gap = gap
        self.points = points
        self.color = color
        self.width = width
        self.cornerRadius = cornerRadius
        self.onTop = onTop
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
