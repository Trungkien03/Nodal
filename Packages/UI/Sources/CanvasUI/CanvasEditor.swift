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
    public internal(set) var lastError: String?

    @ObservationIgnored private var scene = SceneBuilder()
    /// UndoManager của cửa sổ: menu Edit, ⌘Z trong đúng ngữ cảnh, cử chỉ 3 ngón trên iPad.
    /// Không có (test) thì undo/redo gọi thẳng `CanvasDocument`.
    @ObservationIgnored public weak var undoManager: UndoManager?
    /// Gọi sau mỗi state mới (để thư viện cập nhật số nút, thời gian sửa).
    @ObservationIgnored public var onStateChange: ((CanvasState) -> Void)?
    @ObservationIgnored private var receivedInitialState = false
    @ObservationIgnored private var drag: (ids: Set<ObjectID>, start: Point, offset: Point)?
    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    /// Lần sửa văn bản chạy nối tiếp: mỗi lần tính trên văn bản sau lần trước.
    @ObservationIgnored private var textQueue: Task<Void, Never>?
    /// Số lần sửa văn bản đã gửi mà document chưa áp xong.
    public private(set) var pendingTextEdits = 0

    public static let nodeSize = Size(width: 180, height: 56)

    public init?(document: CanvasDocument) async {
        guard let session = CanvasSession(displayList: DisplayList()) else { return nil }
        self.document = document
        self.session = session
        self.state = await document.state
        session.input = self
        rebuild()
        if let bounds = scene.list.bounds {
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
        // Bản đầu tiên của luồng là state lúc mở, không phải thay đổi.
        if receivedInitialState { onStateChange?(newState) }
        receivedInitialState = true
    }

    /// Dựng lại từ state (state hoặc vùng chọn đổi).
    private func rebuild() {
        scene.rebuild(state, selection: selection)
        redraw()
    }

    /// Vẽ lại bản đã dựng, áp vị trí kéo tạm thời (không đọc lại state).
    private func redraw() {
        if let drag, drag.offset != .zero {
            session.setDisplayList(scene.applyingDrag(drag.offset, to: drag.ids))
        } else {
            session.setDisplayList(scene.list)
        }
    }

    // MARK: Command

    /// Đặt vùng chọn (ID chưa có trong state cũng giữ, vì state mới đang tới).
    func select(_ ids: some Sequence<ObjectID>) {
        selection = Set(ids)
        rebuild()
    }

    func run(_ command: some Command) {
        Task {
            do {
                let tx = try await document.perform(command)
                registerUndo(named: tx.name)
            } catch {
                lastError = "\(error)"
            }
        }
    }

    /// Chọn và đưa nút vào giữa màn hình (từ kết quả tìm kiếm).
    public func reveal(_ id: ObjectID) {
        guard state.isLive(id), let f = state.frame(of: id) else { return }
        selection = [id]
        session.camera.center = Point(f.x + f.z / 2, f.y + f.w / 2)
        session.camera.zoom = max(session.camera.zoom, 0.8)
        rebuild()
    }

    public func undo() {
        if let undoManager { undoManager.undo() } else { Task { _ = try? await document.undo() } }
    }

    public func redo() {
        if let undoManager { undoManager.redo() } else { Task { _ = try? await document.redo() } }
    }

    // MARK: UndoManager
    //
    // Ngăn xếp thật nằm trong CanvasDocument; UndoManager chỉ giữ "vé" theo đúng thứ tự,
    // mỗi vé gọi document.undo()/redo(). Đăng ký lại trong handler để có redo.

    private func registerUndo(named name: String) {
        guard let undoManager else { return }
        let manual = !undoManager.groupsByEvent
        if manual { undoManager.beginUndoGrouping() }
        undoManager.registerUndo(withTarget: self) { $0.performUndo(named: name) }
        undoManager.setActionName(name)
        if manual { undoManager.endUndoGrouping() }
    }

    private func performUndo(named name: String) {
        undoManager?.registerUndo(withTarget: self) { $0.performRedo(named: name) }
        undoManager?.setActionName(name)
        Task { _ = try? await document.undo() }
    }

    private func performRedo(named name: String) {
        undoManager?.registerUndo(withTarget: self) { $0.performUndo(named: name) }
        undoManager?.setActionName(name)
        Task { _ = try? await document.redo() }
    }

    /// Ô soạn ghi chú đổi từ `base` thành `new`. Không vào undo canvas: ô soạn thảo có undo riêng.
    public func editText(_ id: ObjectID, field: Field = .body, from base: String, to new: String) {
        guard base != new else { return }
        pendingTextEdits += 1
        let previous = textQueue
        textQueue = Task { [document] in
            await previous?.value
            do {
                try await document.perform(EditText(id, field: field, from: base, to: new), undoable: false)
            } catch {
                lastError = "\(error)"
            }
            pendingTextEdits -= 1
        }
    }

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

    /// Thêm nút con cho nút đang chọn (xếp dưới cùng các con hiện có) rồi sắp xếp lại cây.
    public func addChildToSelection() {
        guard selection.count == 1, let parent = selection.first, let f = state.frame(of: parent) else { return }
        let siblings = state.children(of: parent).compactMap(state.frame(of:))
        let y = siblings.map { $0.y + $0.w }.max().map { $0 + 20 } ?? f.y
        let node = CreateNode(frame: [f.x + f.z + 80, y, Self.nodeSize.width, Self.nodeSize.height],
                              title: "Nhánh mới", parent: parent)
        selection = [node.id]
        run(AddChildArranged(node: node))
    }

    /// Sắp xếp cây chứa nút đang chọn (hoặc mọi cây nếu không chọn gì).
    public func arrange() {
        let targets = selection.isEmpty
            ? state.liveObjects.filter { state.effectiveParent(of: $0) == nil && !state.children(of: $0).isEmpty }
            : Array(selection)
        let roots = Set(targets.map { treeRoot(of: $0, in: state) })
        for root in roots.sorted(by: { $0.rawValue.uuidString < $1.rawValue.uuidString }) {
            run(ArrangeTree(node: root))
        }
    }

    /// Nối hai nút đang chọn: từ nút bên trái (hoặc bên trên) sang nút còn lại.
    public func connectSelection() {
        let nodes = selection.filter { state.isLive($0) && state.frame(of: $0) != nil }
        guard nodes.count == 2 else { return }
        let ordered = nodes.sorted {
            let a = state.frame(of: $0)!, b = state.frame(of: $1)!
            return a.x != b.x ? a.x < b.x : a.y < b.y
        }
        run(CreateEdge(from: ordered[0], to: ordered[1]))
    }

    public var canConnectSelection: Bool {
        selection.filter { state.isLive($0) && state.frame(of: $0) != nil }.count == 2
    }

    public func deleteSelection() {
        guard !selection.isEmpty else { return }
        run(DeleteObjects(selection))
    }

    // MARK: CanvasInputHandler

    public func pointerDown(at p: Point, clickCount: Int, extend: Bool) -> Bool {
        guard let index = session.renderer.hitTest(p), let id = scene.object(at: index) else {
            if clickCount >= 2 { addNode(at: p) } else if !extend { selection = [] }
            rebuild()
            return false
        }
        if extend { selection.formSymmetricDifference([id]) } else if !selection.contains(id) { selection = [id] }
        drag = (selection, p, .zero)
        rebuild()
        return true
    }

    public func pointerDragged(to p: Point) {
        guard let d = drag else { return }
        drag?.offset = p - d.start
        redraw()
    }

    public func pointerUp(at p: Point) {
        guard let d = drag else { return }
        drag = nil
        let offset = p - d.start
        guard offset != .zero else { redraw(); return }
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
