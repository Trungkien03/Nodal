import Foundation
import Metal
import QuartzCore
import Geometry
import Observation
import RenderEngine

/// Trạng thái của một canvas đang mở trên màn hình: renderer, camera, số liệu.
@MainActor
@Observable
public final class CanvasSession {
    public let renderer: CanvasRenderer
    public let sceneBounds: Rect

    /// Camera đổi mỗi frame khi tương tác; không theo dõi để SwiftUI không vẽ lại 120 lần/giây.
    @ObservationIgnored public var camera: Camera
    /// Số liệu được đẩy lên ~2 lần/giây cho HUD.
    public internal(set) var stats = FrameStats()
    /// Tự lái camera (zoom 5% ↔ 150% và pan) để đo fps liên tục.
    public var autopilot = false {
        didSet { onAutopilotChange?(); onModeChange?() }
    }
    @ObservationIgnored var onAutopilotChange: (() -> Void)?

    /// Nhận thao tác chuột/chạm trên đối tượng; nil = chỉ pan/zoom.
    @ObservationIgnored public weak var input: (any CanvasInputHandler)?
    @ObservationIgnored var requestRedraw: (() -> Void)?
    @ObservationIgnored var onModeChange: (() -> Void)?
    /// Gọi khi người dùng pan/zoom (không gọi khi camera chạy hoạt ảnh).
    @ObservationIgnored var onCameraChange: (() -> Void)?
    /// Gọi mỗi khi zoom đổi (kể cả hoạt ảnh): lớp phủ tính kích thước theo zoom.
    @ObservationIgnored var onZoomChange: (() -> Void)?
    /// Kéo chỗ trống: `true` = khung chọn (chuột trên Mac), `false` = pan (chạm).
    @ObservationIgnored public var emptyDragSelects = false
    /// Vùng cần vừa khít ngay khi view biết kích thước (lúc mở canvas).
    @ObservationIgnored public var initialFit: Rect?
    /// Mức zoom làm tròn theo %, cho HUD (chỉ đổi khi số % đổi).
    public private(set) var zoomPercent = 100

    /// Hoạt ảnh đang chạy: mỗi frame gọi `step(t)` với t ∈ 0…1.
    private struct Animation {
        let key: String
        let start: Double
        let duration: Double
        let step: @MainActor (Double) -> Void
    }
    @ObservationIgnored private var animations: [Animation] = []
    public var isAnimating: Bool { !animations.isEmpty }

    public init?(displayList: DisplayList) {
        SymbolImages.install()
        guard let renderer = CanvasRenderer() else { return nil }
        renderer.setDisplayList(displayList)
        renderer.clearColor = MTLClearColor(red: 0.973, green: 0.976, blue: 0.988, alpha: 1)
        renderer.grid = CanvasRenderer.Grid()
        self.renderer = renderer
        sceneBounds = displayList.bounds ?? Rect(x: 0, y: 0, width: 1, height: 1)
        camera = Camera(center: sceneBounds.center, zoom: 1)
    }

    public func setDisplayList(_ list: DisplayList) {
        renderer.setDisplayList(list)
        requestRedraw?()
    }

    /// Lớp phủ tương tác (vẽ trên cùng).
    public func setOverlay(_ list: DisplayList) {
        renderer.setOverlay(list)
        requestRedraw?()
    }

    public func pan(byView delta: Point) {
        cancelAnimation("camera")
        camera.pan(byView: delta)
        onCameraChange?()
        requestRedraw?()
    }

    public func zoom(by factor: Double, anchor: Point) {
        cancelAnimation("camera")
        camera.zoom(by: factor, anchor: anchor)
        cameraDidMove()
        onCameraChange?()
        requestRedraw?()
    }

    private func cameraDidMove() {
        onZoomChange?()
        let percent = Int((camera.zoom * 100).rounded())
        if percent != zoomPercent { zoomPercent = percent }
    }

    /// Gọi khi view có kích thước thật: áp `initialFit` (không hoạt ảnh, tối đa 100%).
    func viewportDidResize() {
        guard let rect = initialFit, camera.viewportSize.width > 10, camera.viewportSize.height > 10 else { return }
        initialFit = nil
        let fitted = Camera.fitting(rect, in: camera.viewportSize, padding: 90)
        camera.center = fitted.center
        camera.zoom = min(fitted.zoom, 1)
        cameraDidMove()
    }

    /// Lướt camera tới `center`/`zoom` (zoom nội suy theo log nên cảm giác đều).
    public func animateCamera(to center: Point, zoom: Double, duration: Double = 0.45) {
        let from = camera
        let target = min(max(zoom, Camera.zoomRange.lowerBound), Camera.zoomRange.upperBound)
        onCameraChange?()
        animate("camera", duration: duration) { [weak self] t in
            guard let self else { return }
            let e = Ease.inOutCubic(t)
            camera.zoom = exp(log(from.zoom) + (log(target) - log(from.zoom)) * e)
            camera.center = from.center + (center - from.center) * e
            cameraDidMove()
        }
    }

    /// Phóng/thu quanh tâm màn hình theo bậc, có hoạt ảnh.
    public func zoomStep(_ factor: Double) {
        animateCamera(to: camera.center, zoom: camera.zoom * factor, duration: 0.25)
    }

    /// Vừa khít `rect` trong vùng nhìn.
    public func fit(_ rect: Rect, maxZoom: Double = 1.5) {
        let fitted = Camera.fitting(rect, in: camera.viewportSize, padding: 80)
        animateCamera(to: fitted.center, zoom: min(fitted.zoom, maxZoom))
    }

    /// Chạy hoạt ảnh `key` (thay hoạt ảnh cùng key đang chạy). Không có view (test) thì
    /// không có frame nào: bước cuối được áp ngay để state luôn đúng.
    func animate(_ key: String, duration: Double, step: @escaping @MainActor (Double) -> Void) {
        animations.removeAll { $0.key == key }
        guard requestRedraw != nil else { step(1); return }
        animations.append(Animation(key: key, start: CACurrentMediaTime(), duration: duration, step: step))
        if animations.count == 1 { onModeChange?() }
        requestRedraw?()
    }

    func cancelAnimation(_ key: String) {
        let before = animations.count
        animations.removeAll { $0.key == key }
        if before > 0, animations.isEmpty { onModeChange?() }
    }

    /// Gọi đầu mỗi frame.
    func stepAnimations(now: Double) {
        guard !animations.isEmpty else { return }
        let running = animations
        animations.removeAll { now - $0.start >= $0.duration }
        for a in running { a.step(min((now - a.start) / a.duration, 1)) }
        if animations.isEmpty { onModeChange?() }
    }

    func advanceAutopilot(time t: Double) {
        let phase = (1 - cos(t * 0.35)) / 2
        camera.zoom = exp(log(0.05) + (log(1.5) - log(0.05)) * phase)
        camera.center = Point(
            sceneBounds.midX + sceneBounds.size.width * 0.3 * sin(t * 0.21),
            sceneBounds.midY + sceneBounds.size.height * 0.3 * sin(t * 0.33))
    }
}

public enum CanvasKey: Sendable {
    case delete
    case tab
    case escape
    case enter
    case selectAll
    /// Mũi tên: dời vùng chọn (⇧ = bước lớn).
    case nudge(dx: Double, dy: Double)
    /// Phím chữ không kèm phím bổ trợ (phím tắt công cụ: V, H, R, L, T, N, P).
    case character(Character)
    case copy, cut, paste, duplicate
    case group, ungroup
    case bringToFront, sendToBack
}

/// Bộ xử lý thao tác trên canvas. Toạ độ là toạ độ thế giới.
@MainActor
public protocol CanvasInputHandler: AnyObject {
    /// Trả về `true` nếu bắt đầu kéo đối tượng (view không pan nữa).
    func pointerDown(at point: Point, clickCount: Int, extend: Bool) -> Bool
    func pointerDragged(to point: Point)
    func pointerUp(at point: Point)
    /// Chuột rê (không nhấn); nil = ra khỏi canvas. Trả về con trỏ nên hiện.
    func pointerMoved(to point: Point?) -> CanvasCursor
    func key(_ key: CanvasKey)
    /// Chuột phải (không kéo): mở menu tuỳ chọn.
    func secondaryClick(at point: Point)
}
