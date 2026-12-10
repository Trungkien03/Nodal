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
        session.onAutopilotChange = { [weak self] in
            self?.autopilotStart = nil
            self?.session.renderer.stats.reset()
        }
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
        let continuous = session.autopilot || session.isAnimating
        view.isPaused = !continuous
        view.enableSetNeedsDisplay = !continuous
        if !session.autopilot {
            autopilotStart = nil
        }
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
        session.viewportDidResize()
        let now = CACurrentMediaTime()
        session.stepAnimations(now: now)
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
    /// Đang pan bằng Space + kéo, chuột phải hoặc chuột giữa.
    private var panning = false
    private var spaceDown = false
    private var rightDragged = false
    private var tracking: NSTrackingArea?

    private func worldPoint(_ event: NSEvent) -> Point? {
        guard let session = coordinator?.session else { return nil }
        let p = convert(event.locationInWindow, from: nil)
        return session.camera.viewToWorld(Point(p.x, p.y))
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    private func hover(_ event: NSEvent?) {
        guard let input = coordinator?.session.input else { return }
        if spaceDown { NSCursor.openHand.set(); return }
        let cursor = input.pointerMoved(to: event.flatMap(worldPoint))
        Self.nsCursor(cursor).set()
    }

    static func nsCursor(_ c: CanvasCursor) -> NSCursor {
        switch c {
        case .arrow, .move: .arrow
        case .pointingHand: .pointingHand
        case .crosshair: .crosshair
        case .grab: .openHand
        case .grabbing: .closedHand
        case let .resize(corner):
            switch corner {
            case .topLeft: .frameResize(position: .topLeft, directions: .all)
            case .topRight: .frameResize(position: .topRight, directions: .all)
            case .bottomRight: .frameResize(position: .bottomRight, directions: .all)
            case .bottomLeft: .frameResize(position: .bottomLeft, directions: .all)
            }
        }
    }

    override func mouseMoved(with event: NSEvent) { hover(event) }
    override func mouseEntered(with event: NSEvent) { hover(event) }
    override func mouseExited(with event: NSEvent) {
        _ = coordinator?.session.input?.pointerMoved(to: nil)
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let session = coordinator?.session, let p = worldPoint(event) else { return }
        if spaceDown {
            panning = true
            NSCursor.closedHand.set()
            return
        }
        draggingObject = session.input?.pointerDown(
            at: p, clickCount: event.clickCount, extend: event.modifierFlags.contains(.shift)) ?? false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let session = coordinator?.session else { return }
        if draggingObject, !panning, let p = worldPoint(event) {
            session.input?.pointerDragged(to: p)
        } else {
            session.pan(byView: Point(event.deltaX, event.deltaY))
        }
    }

    override func mouseUp(with event: NSEvent) {
        if draggingObject, !panning, let p = worldPoint(event) { coordinator?.session.input?.pointerUp(at: p) }
        draggingObject = false
        panning = false
        hover(event)
    }

    // Chuột phải: nhấp = menu tuỳ chọn; kéo = pan.
    override func rightMouseDown(with event: NSEvent) { rightDragged = false }
    override func rightMouseDragged(with event: NSEvent) {
        if !rightDragged { NSCursor.closedHand.set() }
        rightDragged = true
        coordinator?.session.pan(byView: Point(event.deltaX, event.deltaY))
    }
    override func rightMouseUp(with event: NSEvent) {
        if !rightDragged, let p = worldPoint(event) { coordinator?.session.input?.secondaryClick(at: p) }
        rightDragged = false
        hover(event)
    }
    override func otherMouseDragged(with event: NSEvent) { coordinator?.session.pan(byView: Point(event.deltaX, event.deltaY)) }

    override func keyDown(with event: NSEvent) {
        guard let input = coordinator?.session.input else { return super.keyDown(with: event) }
        let shift = event.modifierFlags.contains(.shift)
        let step: Double = shift ? 10 : 1
        if event.modifierFlags.contains(.command), let c = event.charactersIgnoringModifiers?.lowercased() {
            let key: CanvasKey? = switch c {
            case "a": .selectAll
            case "c": .copy
            case "x": .cut
            case "v": .paste
            case "d": .duplicate
            case "g": shift ? .ungroup : .group
            case "]", "}": .bringToFront
            case "[", "{": .sendToBack
            default: nil
            }
            if let key { input.key(key); return }
        }
        switch event.keyCode {
        case 49: // Space: giữ để kéo pan
            if !event.isARepeat { spaceDown = true; NSCursor.openHand.set() }
        case 51, 117: input.key(.delete)   // Delete, Forward Delete
        case 48: input.key(.tab)            // Tab
        case 53: input.key(.escape)
        case 36, 76: input.key(.enter)      // Return, Enter
        case 123: input.key(.nudge(dx: -step, dy: 0))
        case 124: input.key(.nudge(dx: step, dy: 0))
        case 125: input.key(.nudge(dx: 0, dy: step))
        case 126: input.key(.nudge(dx: 0, dy: -step))
        default:
            if event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
               let c = event.charactersIgnoringModifiers?.lowercased().first, c.isLetter {
                input.key(.character(c))
            } else {
                super.keyDown(with: event)
            }
        }
    }

    // Lệnh của menu Sửa (⌘C/⌘X/⌘V) đi qua chuỗi responder.
    @objc func copy(_ sender: Any?) { coordinator?.session.input?.key(.copy) }
    @objc func cut(_ sender: Any?) { coordinator?.session.input?.key(.cut) }
    @objc func paste(_ sender: Any?) { coordinator?.session.input?.key(.paste) }
    @objc func duplicate(_ sender: Any?) { coordinator?.session.input?.key(.duplicate) }
    @objc override func selectAll(_ sender: Any?) { coordinator?.session.input?.key(.selectAll) }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 {
            spaceDown = false
            if !panning { NSCursor.arrow.set() }
        } else {
            super.keyUp(with: event)
        }
    }
}

struct MetalCanvasView: NSViewRepresentable {
    let session: CanvasSession

    func makeCoordinator() -> CanvasCoordinator { CanvasCoordinator(session: session) }

    func makeNSView(context: Context) -> CanvasMTKView {
        let view = CanvasMTKView()
        view.coordinator = context.coordinator
        session.emptyDragSelects = true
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
        becomeFirstResponder()
        _ = session.input?.pointerDown(at: p, clickCount: g.numberOfTapsRequired, extend: false)
        session.input?.pointerUp(at: p)
    }

    @objc func handleHover(_ g: UIHoverGestureRecognizer) {
        guard let session = coordinator?.session else { return }
        switch g.state {
        case .began, .changed: _ = session.input?.pointerMoved(to: worldPoint(g))
        default: _ = session.input?.pointerMoved(to: nil)
        }
    }

    // Bàn phím ngoài trên iPad: ⌘C/⌘X/⌘V qua UIResponder, còn lại qua keyCommands.
    override var canBecomeFirstResponder: Bool { true }
    override func copy(_ sender: Any?) { coordinator?.session.input?.key(.copy) }
    override func cut(_ sender: Any?) { coordinator?.session.input?.key(.cut) }
    override func paste(_ sender: Any?) { coordinator?.session.input?.key(.paste) }
    override func selectAll(_ sender: Any?) { coordinator?.session.input?.key(.selectAll) }
    override func duplicate(_ sender: Any?) { coordinator?.session.input?.key(.duplicate) }
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        [#selector(copy(_:)), #selector(cut(_:)), #selector(paste(_:)), #selector(selectAll(_:)), #selector(duplicate(_:))].contains(action)
            || super.canPerformAction(action, withSender: sender)
    }

    override var keyCommands: [UIKeyCommand]? {
        func command(_ title: String, _ input: String, _ flags: UIKeyModifierFlags = .command) -> UIKeyCommand {
            let c = UIKeyCommand(title: title, action: #selector(handleKeyCommand), input: input, modifierFlags: flags)
            c.wantsPriorityOverSystemBehavior = true
            return c
        }
        return [
            command("Nhóm", "g"), command("Bỏ nhóm", "g", [.command, .shift]),
            command("Đưa lên trên cùng", "]"), command("Đưa xuống dưới cùng", "["),
            command("Xoá", "\u{8}", []), command("Thoát", UIKeyCommand.inputEscape, []),
            command("Trái", UIKeyCommand.inputLeftArrow, []), command("Phải", UIKeyCommand.inputRightArrow, []),
            command("Lên", UIKeyCommand.inputUpArrow, []), command("Xuống", UIKeyCommand.inputDownArrow, []),
        ]
    }

    @objc func handleKeyCommand(_ c: UIKeyCommand) {
        guard let input = coordinator?.session.input else { return }
        switch (c.input, c.modifierFlags.contains(.shift)) {
        case ("g", false): input.key(.group)
        case ("g", true): input.key(.ungroup)
        case ("]", _): input.key(.bringToFront)
        case ("[", _): input.key(.sendToBack)
        case ("\u{8}", _): input.key(.delete)
        case (UIKeyCommand.inputEscape, _): input.key(.escape)
        case (UIKeyCommand.inputLeftArrow, _): input.key(.nudge(dx: -1, dy: 0))
        case (UIKeyCommand.inputRightArrow, _): input.key(.nudge(dx: 1, dy: 0))
        case (UIKeyCommand.inputUpArrow, _): input.key(.nudge(dx: 0, dy: -1))
        case (UIKeyCommand.inputDownArrow, _): input.key(.nudge(dx: 0, dy: 1))
        default: break
        }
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
        view.addGestureRecognizer(UIHoverGestureRecognizer(target: view, action: #selector(CanvasMTKView.handleHover)))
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
