import Geometry

/// Camera của canvas. Toạ độ thế giới dùng Double, trục y hướng xuống.
public struct Camera: Sendable, Equatable {
    public static let zoomRange: ClosedRange<Double> = 0.02 ... 8

    /// Điểm thế giới nằm ở tâm vùng nhìn.
    public var center: Point
    /// Số point màn hình cho mỗi đơn vị thế giới (1 = 100%).
    public var zoom: Double
    /// Kích thước vùng nhìn, đơn vị point.
    public var viewportSize: Size

    public init(center: Point = .zero, zoom: Double = 1, viewportSize: Size = Size(width: 1, height: 1)) {
        self.center = center
        self.zoom = zoom
        self.viewportSize = viewportSize
    }

    private var halfViewport: Point { Point(viewportSize.width, viewportSize.height) / 2 }

    public func viewToWorld(_ p: Point) -> Point { center + (p - halfViewport) / zoom }
    public func worldToView(_ p: Point) -> Point { (p - center) * zoom + halfViewport }

    /// Vùng thế giới đang thấy, nới thêm `margin` (tỉ lệ) mỗi phía để cuộn không lộ mép.
    public func visibleRect(margin: Double = 0.2) -> Rect {
        let w = viewportSize.width / zoom, h = viewportSize.height / zoom
        return Rect(x: center.x - w / 2, y: center.y - h / 2, width: w, height: h)
            .insetBy(dx: -w * margin, dy: -h * margin)
    }

    public mutating func pan(byView delta: Point) {
        center -= delta / zoom
    }

    /// Phóng to/thu nhỏ, giữ nguyên điểm thế giới nằm dưới `anchor` (toạ độ view).
    public mutating func zoom(by factor: Double, anchor: Point) {
        let pinned = viewToWorld(anchor)
        zoom = min(max(zoom * factor, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        center = pinned - (anchor - halfViewport) / zoom
    }

    /// Camera vừa khít `rect` với lề `padding` point.
    public static func fitting(_ rect: Rect, in viewport: Size, padding: Double = 40) -> Camera {
        let zx = (viewport.width - 2 * padding) / max(rect.size.width, 1)
        let zy = (viewport.height - 2 * padding) / max(rect.size.height, 1)
        let zoom = min(max(min(zx, zy), zoomRange.lowerBound), zoomRange.upperBound)
        return Camera(center: rect.center, zoom: zoom, viewportSize: viewport)
    }
}
