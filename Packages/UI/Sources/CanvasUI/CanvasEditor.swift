import DocumentStore
import Foundation
import Geometry
import NodalCore
import NodalCRDT
import Observation
import RenderEngine

/// Thao tác chỉnh sửa trên canvas: nhận input từ view, sinh Command gửi `CanvasDocument`,
/// nhận state mới và vẽ lại.
@MainActor
@Observable
public final class CanvasEditor: CanvasInputHandler {
    public let document: CanvasDocument
    public let session: CanvasSession
    public private(set) var state: CanvasState
    public private(set) var selection: Set<ObjectID> = []
    public private(set) var canUndo = false
    public private(set) var canRedo = false
    public private(set) var lastError: String?

    @ObservationIgnored private var ids: [ObjectID] = []
    @ObservationIgnored private var drag: (ids: Set<ObjectID>, start: Point, offset: Point)?
    @ObservationIgnored private var updatesTask: Task<Void, Never>?

    public static let nodeSize = Size(width: 180, height: 56)

    public init?(document: CanvasDocument) async {
        guard let session = CanvasSession(displayList: DisplayList()) else { return nil }
        self.document = document
        self.session = session
        self.state = await document.state
        session.input = self
        rebuild()
        if let bounds = SceneBuilder.build(state, selection: []).list.bounds {
            session.camera.center = bounds.center
        }
        updatesTask = Task { [weak self, document] in
            for await state in await document.updates() {
                await self?.receive(state)
            }
        }
    }

    isolated deinit { updatesTask?.cancel() }

    private func receive(_ newState: CanvasState) async {
        state = newState
        // Chỉ bỏ đối tượng đã bị xoá; đối tượng vừa tạo có thể chưa có trong state cũ đang tới.
        selection = selection.filter { newState.isLive($0) || newState.objects[$0] == nil }
        canUndo = await document.canUndo
        canRedo = await document.canRedo
        rebuild()
    }

    private func rebuild() {
        let out = SceneBuilder.build(state, selection: selection,
                                     dragOffset: drag?.offset ?? .zero, dragging: drag?.ids ?? [])
        ids = out.ids
        session.setDisplayList(out.list)
    }

    // MARK: Command

    private func run(_ command: some Command) {
        Task {
            do { try await document.perform(command) } catch { lastError = "\(error)" }
        }
    }

    public func undo() { Task { _ = try? await document.undo() } }
    public func redo() { Task { _ = try? await document.redo() } }

    public func rename(_ id: ObjectID, to title: String) {
        guard state.title(of: id) != title else { return }
        run(SetTitle(id, title))
    }

    public func addNode(at center: Point, parent: ObjectID? = nil) {
        let size = Self.nodeSize
        let node = CreateNode(frame: [center.x - size.width / 2, center.y - size.height / 2, size.width, size.height],
                              title: parent == nil ? "Ý tưởng mới" : "Nhánh mới", parent: parent)
        selection = [node.id]
        run(node)
    }

    /// Thêm nút con bên phải nút đang chọn, dưới các con hiện có.
    public func addChildToSelection() {
        guard selection.count == 1, let parent = selection.first, let f = state.frame(of: parent) else { return }
        let siblings = state.children(of: parent).compactMap(state.frame(of:))
        let y = (siblings.map { $0.y + $0.w }.max().map { $0 + 20 } ?? f.y) + Self.nodeSize.height / 2
        addNode(at: Point(f.x + f.z + 80 + Self.nodeSize.width / 2, y), parent: parent)
    }

    public func deleteSelection() {
        guard !selection.isEmpty else { return }
        run(DeleteObjects(selection))
    }

    // MARK: CanvasInputHandler

    public func pointerDown(at p: Point, clickCount: Int, extend: Bool) -> Bool {
        guard let index = session.renderer.hitTest(p), ids.indices.contains(index) else {
            if clickCount >= 2 { addNode(at: p) } else if !extend { selection = [] }
            rebuild()
            return false
        }
        let id = ids[index]
        if extend { selection.formSymmetricDifference([id]) } else if !selection.contains(id) { selection = [id] }
        drag = (selection, p, .zero)
        rebuild()
        return true
    }

    public func pointerDragged(to p: Point) {
        guard let d = drag else { return }
        drag?.offset = p - d.start
        rebuild()
    }

    public func pointerUp(at p: Point) {
        guard let d = drag else { return }
        drag = nil
        let offset = p - d.start
        guard offset != .zero else { rebuild(); return }
        var frames: [ObjectID: SIMD4<Double>] = [:]
        for id in d.ids {
            guard let f = state.frame(of: id) else { continue }
            frames[id] = [f.x + offset.x, f.y + offset.y, f.z, f.w]
        }
        // Giữ vị trí tạm đến khi state mới về để không giật hình.
        drag = (d.ids, d.start, offset)
        Task {
            do { try await document.perform(SetFrames(frames)) } catch { lastError = "\(error)" }
            drag = nil
            rebuild()
        }
    }

    public func key(_ key: CanvasKey) {
        switch key {
        case .delete: deleteSelection()
        case .tab: addChildToSelection()
        }
    }
}
