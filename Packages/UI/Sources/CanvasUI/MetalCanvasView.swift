import Geometry
import MetalKit
import QuartzCore
import RenderEngine
import SwiftUI

/// Bọc MTKView vào SwiftUI. Vẽ theo yêu cầu (chỉ khi camera đổi); chế độ autopilot vẽ liên tục 120 Hz.
@MainActor
final class CanvasCoordinator: NSObject, MTKViewDelegate {
    let session: CanvasSession
    weak var view: MTKView?
    private var autopilotStart: CFTimeInterval?
    private var lastPublish: CFTimeInterval = 0

    init(session: CanvasSession) {
        self.session = session
        super.init()
        session.requestRedraw = { [weak self] in self?.setNeedsDisplay() }
        session.onModeChange = { [weak self] in self?.applyMode() }
    }

    func configure(_ view: MTKView) {
        self.view = view
        view.device = session.renderer.device
        view.colorPixelFormat = CanvasRenderer.colorPixelFormat
        view.framebufferOnly = true
        view.preferredFramesPerSecond = 120
        view.delegate = self
        applyMode()
    }

    private func applyMode() {
        guard let view else { return }
        view.isPaused = !session.autopilot
        view.enableSetNeedsDisplay = !session.autopilot
        autopilotStart = nil
        session.renderer.stats.reset()
        setNeedsDisplay()
    }

    private func setNeedsDisplay() {
        #if os(macOS)
        view?.needsDisplay = true
        #else
        view?.setNeedsDisplay()
        #endif
    }

    nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        MainActor.assumeIsolated { setNeedsDisplay() }
    }

    nonisolated func draw(in view: MTKView) {
        MainActor.assumeIsolated { render(in: view) }
    }

    private func render(in view: MTKView) {
        let bounds = view.bounds.size
        session.camera.viewportSize = Size(width: bounds.width, height: bounds.height)
        let now = CACurrentMediaTime()
        if session.autopilot {
            let start = autopilotStart ?? now
            autopilotStart = start
            session.advanceAutopilot(time: now - start)
        }
        guard bounds.width > 0, let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable
        else { return }
        session.renderer.draw(camera: session.camera, pass: pass, drawable: drawable)

        if now - lastPublish > 0.5 {
            lastPublish = now
            session.stats = session.renderer.stats.snapshot()
        }
    }
}

#if os(macOS)
final class CanvasMTKView: MTKView {
    weak var coordinator: CanvasCoordinator?
    override var isFlipped: Bool { true } // y hướng xuống, khớp toạ độ thế giới
    override var acceptsFirstResponder: Bool { true }

    override func scrollWheel(with event: NSEvent) {
        guard let session = coordinator?.session else { return }
        if event.modifierFlags.contains(.command) {
            let anchor = convert(event.locationInWindow, from: nil)
            session.zoom(by: exp(-event.scrollingDeltaY * 0.01), anchor: Point(anchor.x, anchor.y))
        } else {
            session.pan(byView: Point(event.scrollingDeltaX, event.scrollingDeltaY))
        }
    }

    override func magnify(with event: NSEvent) {
        let anchor = convert(event.locationInWindow, from: nil)
        coordinator?.session.zoom(by: 1 + event.magnification, anchor: Point(anchor.x, anchor.y))
    }

    private var draggingObject = false

    private func worldPoint(_ event: NSEvent) -> Point? {
        guard let session = coordinator?.session else { return nil }
        let p = convert(event.locationInWindow, from: nil)
        return session.camera.viewToWorld(Point(p.x, p.y))
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let session = coordinator?.session, let p = worldPoint(event) else { return }
        draggingObject = session.input?.pointerDown(
            at: p, clickCount: event.clickCount, extend: event.modifierFlags.contains(.shift)) ?? false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let session = coordinator?.session else { return }
        if draggingObject, let p = worldPoint(event) {
            session.input?.pointerDragged(to: p)
        } else {
            session.pan(byView: Point(event.deltaX, event.deltaY))
        }
    }

    override func mouseUp(with event: NSEvent) {
        if draggingObject, let p = worldPoint(event) { coordinator?.session.input?.pointerUp(at: p) }
        draggingObject = false
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 51, 117: coordinator?.session.input?.key(.delete)   // Delete, Forward Delete
        case 48: coordinator?.session.input?.key(.tab)            // Tab
        default: super.keyDown(with: event)
        }
    }
}

struct MetalCanvasView: NSViewRepresentable {
    let session: CanvasSession

    func makeCoordinator() -> CanvasCoordinator { CanvasCoordinator(session: session) }

    func makeNSView(context: Context) -> CanvasMTKView {
        let view = CanvasMTKView()
        view.coordinator = context.coordinator
        context.coordinator.configure(view)
        return view
    }

    func updateNSView(_ view: CanvasMTKView, context: Context) {}
}
#else
final class CanvasMTKView: MTKView {
    weak var coordinator: CanvasCoordinator?

    private var draggingObject = false

    private func worldPoint(_ g: UIGestureRecognizer) -> Point? {
        guard let session = coordinator?.session else { return nil }
        let p = g.location(in: self)
        return session.camera.viewToWorld(Point(p.x, p.y))
    }

    @objc func handlePan(_ g: UIPanGestureRecognizer) {
        guard let session = coordinator?.session, let p = worldPoint(g) else { return }
        switch g.state {
        case .began:
            draggingObject = session.input?.pointerDown(at: p, clickCount: 1, extend: false) ?? false
        case .changed where draggingObject:
            session.input?.pointerDragged(to: p)
        case .ended where draggingObject, .cancelled where draggingObject:
            session.input?.pointerUp(at: p)
            draggingObject = false
        default:
            let t = g.translation(in: self)
            session.pan(byView: Point(t.x, t.y))
        }
        g.setTranslation(.zero, in: self)
    }

    @objc func handleTap(_ g: UITapGestureRecognizer) {
        guard let session = coordinator?.session, let p = worldPoint(g) else { return }
        _ = session.input?.pointerDown(at: p, clickCount: g.numberOfTapsRequired, extend: false)
        session.input?.pointerUp(at: p)
    }

    @objc func handlePinch(_ g: UIPinchGestureRecognizer) {
        let p = g.location(in: self)
        coordinator?.session.zoom(by: g.scale, anchor: Point(p.x, p.y))
        g.scale = 1
    }
}

struct MetalCanvasView: UIViewRepresentable {
    let session: CanvasSession

    func makeCoordinator() -> CanvasCoordinator { CanvasCoordinator(session: session) }

    func makeUIView(context: Context) -> CanvasMTKView {
        let view = CanvasMTKView()
        view.coordinator = context.coordinator
        view.addGestureRecognizer(UIPanGestureRecognizer(target: view, action: #selector(CanvasMTKView.handlePan)))
        view.addGestureRecognizer(UIPinchGestureRecognizer(target: view, action: #selector(CanvasMTKView.handlePinch)))
        let doubleTap = UITapGestureRecognizer(target: view, action: #selector(CanvasMTKView.handleTap))
        doubleTap.numberOfTapsRequired = 2
        let tap = UITapGestureRecognizer(target: view, action: #selector(CanvasMTKView.handleTap))
        tap.require(toFail: doubleTap)
        view.addGestureRecognizer(doubleTap)
        view.addGestureRecognizer(tap)
        context.coordinator.configure(view)
        return view
    }

    func updateUIView(_ view: CanvasMTKView, context: Context) {}
}
#endif
