import Foundation
import Geometry
import NodalCore
import RenderEngine

/// Bảng màu lấy từ icon app (Docs/Brand): nền gradient xanh `#548FFF → #2633C7`,
/// nút trắng, một nút nhấn san hô `#FFB36B → #FF6A4D`.
public enum Palette {
    public static let sky: UInt32 = 0x548FFF
    public static let indigo: UInt32 = 0x2633C7
    public static let accent: UInt32 = 0x2F6FEB
    public static let coral: UInt32 = 0xFF6A4D
    public static let apricot: UInt32 = 0xFFB36B
    public static let ink: UInt32 = 0x1B2559
    public static let slate: UInt32 = 0x5B6B8C

    /// Màu nền chọn nhanh trong inspector.
    public static let fills: [UInt32] = [
        0xFFFFFF, 0xEEF4FF, 0xD6E4FF, 0x548FFF, 0x2633C7,
        0xFFE7DF, 0xFF6A4D, 0xFFF4C2, 0xE3F7EA, 0xF1F3F8,
    ]

    /// Màu viền / nét / bút.
    public static let strokes: [UInt32] = [
        0x2633C7, 0x548FFF, 0x2F6FEB, 0x5B6B8C, 0x1B2559,
        0xFF6A4D, 0xFFB36B, 0x2F9E62, 0xF2D36B, 0xFFFFFF,
    ]

    /// Chữ trắng trên nền đậm, chữ mực trên nền sáng.
    static func text(on fill: UInt32) -> UInt32 {
        let r = Double((fill >> 16) & 0xFF), g = Double((fill >> 8) & 0xFF), b = Double(fill & 0xFF)
        return (0.299 * r + 0.587 * g + 0.114 * b) < 150 ? 0xFFFFFF : ink
    }
}

/// Bốn cạnh của nút: vị trí cổng nối và hướng kéo ra.
public enum Side: CaseIterable, Sendable {
    case top, right, bottom, left

    func point(on r: Rect) -> Point {
        switch self {
        case .top: Point(r.midX, r.minY)
        case .right: Point(r.maxX, r.midY)
        case .bottom: Point(r.midX, r.maxY)
        case .left: Point(r.minX, r.midY)
        }
    }

    var direction: Point {
        switch self {
        case .top: Point(0, -1)
        case .right: Point(1, 0)
        case .bottom: Point(0, 1)
        case .left: Point(-1, 0)
        }
    }
}

/// Bốn góc của khung chọn, kéo để đổi kích thước.
public enum Corner: CaseIterable, Sendable {
    case topLeft, topRight, bottomRight, bottomLeft

    func point(on r: Rect) -> Point {
        switch self {
        case .topLeft: Point(r.minX, r.minY)
        case .topRight: Point(r.maxX, r.minY)
        case .bottomRight: Point(r.maxX, r.maxY)
        case .bottomLeft: Point(r.minX, r.maxY)
        }
    }

    /// Khung mới khi kéo góc này tới `p` (góc đối diện đứng yên), không nhỏ hơn `minimum`.
    func resize(_ r: Rect, to p: Point, minimum: Double = 24) -> Rect {
        let anchor = opposite.point(on: r)
        var x0 = min(anchor.x, p.x), x1 = max(anchor.x, p.x)
        var y0 = min(anchor.y, p.y), y1 = max(anchor.y, p.y)
        // Giữ đúng phía của góc kéo, không lật qua góc đối diện.
        switch self {
        case .topLeft: x1 = anchor.x; x0 = min(p.x, x1 - minimum); y1 = anchor.y; y0 = min(p.y, y1 - minimum)
        case .topRight: x0 = anchor.x; x1 = max(p.x, x0 + minimum); y1 = anchor.y; y0 = min(p.y, y1 - minimum)
        case .bottomRight: x0 = anchor.x; x1 = max(p.x, x0 + minimum); y0 = anchor.y; y1 = max(p.y, y0 + minimum)
        case .bottomLeft: x1 = anchor.x; x0 = min(p.x, x1 - minimum); y0 = anchor.y; y1 = max(p.y, y0 + minimum)
        }
        return Rect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    var opposite: Corner {
        switch self {
        case .topLeft: .bottomRight
        case .topRight: .bottomLeft
        case .bottomRight: .topLeft
        case .bottomLeft: .topRight
        }
    }
}

/// Con trỏ chuột theo thứ nằm dưới nó.
public enum CanvasCursor: Equatable, Sendable {
    case arrow
    case pointingHand
    case crosshair
    case move
    case resize(Corner)
    case grab
    case grabbing
}

/// Đường cong easing cho hoạt ảnh.
enum Ease {
    static func outCubic(_ t: Double) -> Double { 1 - pow(1 - min(max(t, 0), 1), 3) }
    static func inOutCubic(_ t: Double) -> Double {
        let t = min(max(t, 0), 1)
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }
    /// Vượt nhẹ rồi về (pop-in).
    static func outBack(_ t: Double) -> Double {
        let t = min(max(t, 0), 1), c1 = 1.70158, c3 = c1 + 1
        return 1 + c3 * pow(t - 1, 3) + c1 * pow(t - 1, 2)
    }
}
