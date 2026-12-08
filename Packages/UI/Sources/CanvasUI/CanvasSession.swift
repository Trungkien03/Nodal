import Foundation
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
        didSet { onModeChange?() }
    }

    @ObservationIgnored var requestRedraw: (() -> Void)?
    @ObservationIgnored var onModeChange: (() -> Void)?

    public init?(displayList: DisplayList) {
        guard let renderer = CanvasRenderer() else { return nil }
        renderer.setDisplayList(displayList)
        self.renderer = renderer
        sceneBounds = displayList.bounds ?? Rect(x: 0, y: 0, width: 1, height: 1)
        camera = Camera(center: sceneBounds.center, zoom: 1)
    }

    public func pan(byView delta: Point) {
        camera.pan(byView: delta)
        requestRedraw?()
    }

    public func zoom(by factor: Double, anchor: Point) {
        camera.zoom(by: factor, anchor: anchor)
        requestRedraw?()
    }

    func advanceAutopilot(time t: Double) {
        let phase = (1 - cos(t * 0.35)) / 2
        camera.zoom = exp(log(0.05) + (log(1.5) - log(0.05)) * phase)
        camera.center = Point(
            sceneBounds.midX + sceneBounds.size.width * 0.3 * sin(t * 0.21),
            sceneBounds.midY + sceneBounds.size.height * 0.3 * sin(t * 0.33))
    }
}
