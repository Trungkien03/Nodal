import DocumentStore
import Foundation
import Geometry
import NodalCore
import NodalCRDT
import Observation
import QuartzCore
import RenderEngine

/// Thao tác chỉnh sửa trên canvas: nhận input từ view, sinh Command gửi `CanvasDocument`,
/// nhận state mới và vẽ lại.
///
/// Chia file: lõi (đây) · `+Overlay` (lớp phủ tương tác) · `+Input` (chuột, phím, công cụ) ·
/// `+Arrange` (clipboard, nhóm, căn lề, thứ tự, khoá) · `+Pages` (trang, lớp, bình luận).
@MainActor
@Observable
public final class CanvasEditor: CanvasInputHandler {
    public let document: CanvasDocument
    public let session: CanvasSession
    public private(set) var state: CanvasState
    public internal(set) var selection: Set<ObjectID> = []
    public private(set) var canUndo = false
    public private(set) var canRedo = false
    public internal(set) var lastError: String?

    /// Đối tượng đang sửa chữ tại chỗ (nút: tiêu đề; connector: nhãn).
    public internal(set) var editing: ObjectID?
    /// Tăng khi camera đổi lúc đang sửa tại chỗ, để ô nhập đi theo nút.
    public internal(set) var cameraTick = 0
    /// Chữ đang gõ trong ô sửa tại chỗ.
    @ObservationIgnored public var editingDraft: String?
    /// Đang sửa phần thân (không phải tiêu đề) của `editing`.
    public internal(set) var editingBody = false
    /// Chữ thay nội dung cũ khi bắt đầu sửa bằng cách gõ phím.
    @ObservationIgnored public internal(set) var editingSeed: String?
    /// Menu tuỳ chọn đang mở (chuột phải, hoặc nút "…" cạnh vùng chọn).
    public var optionsMenu: OptionsMenuRequest?
    /// Vị trí nút "…" (toạ độ view) cạnh vùng chọn; nil khi không có gì để hiện.
    public internal(set) var optionsAnchor: CGPoint?
    /// Khối (hoặc connector) đang mở mô tả Markdown trong ngăn kéo bên phải.
    public var descriptionPanel: ObjectID? {
        didSet { if descriptionPanel != nil { showsComments = false } }
    }
    /// Khối có mô tả trên trang đang xem (hiện huy hiệu để bấm mở).
    @ObservationIgnored var describedNodes: Set<ObjectID> = []
    @ObservationIgnored var clickToEdit: ObjectID?

    /// Trang đang xem (nil = trang đầu / trang ngầm định).
    public internal(set) var currentPage: ObjectID?
    /// Lớp nhận đối tượng mới (nil = lớp mặc định).
    public var activeLayer: ObjectID?
    /// Bình luận đang mở trong bảng bình luận.
    public var focusedComment: ObjectID?
    public var showsComments = false {
        didSet { if showsComments { descriptionPanel = nil } }
    }
    /// Cọ định dạng: nhấp đối tượng kế tiếp để áp định dạng này.
    public var formatBrush: FormatBrush?
    /// Khối đang chờ bình luận mới (nil = cả trang).
    public var commentDraftTarget: ObjectID?
    /// Tên hiện trong bình luận và con trỏ cộng tác.
    @ObservationIgnored public var authorName = CanvasEditor.defaultAuthorName

    /// Con trỏ của người cùng chỉnh sửa (SharePlay).
    public var remoteCursors: [RemoteCursor] = [] {
        didSet { updateOverlay() }
    }
    /// Báo vị trí con trỏ của mình (để phát cho người khác); nil = rời canvas.
    @ObservationIgnored public var onLocalCursor: ((Point?, ObjectID?) -> Void)?

    @ObservationIgnored private(set) var scene = SceneBuilder()
    @ObservationIgnored private(set) var structure: DocumentStructure
    /// UndoManager của cửa sổ: menu Edit, ⌘Z trong đúng ngữ cảnh, cử chỉ 3 ngón trên iPad.
    /// Không có (test) thì undo/redo gọi thẳng `CanvasDocument`.
    @ObservationIgnored public weak var undoManager: UndoManager?
    /// Gọi sau mỗi state mới (để thư viện cập nhật số nút, thời gian sửa).
    @ObservationIgnored public var onStateChange: ((CanvasState) -> Void)?
    @ObservationIgnored private var receivedInitialState = false
    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    /// Lần sửa văn bản chạy nối tiếp: mỗi lần tính trên văn bản sau lần trước.
    @ObservationIgnored private var textQueue: Task<Void, Never>?
    /// Số lần sửa văn bản đã gửi mà document chưa áp xong.
    public private(set) var pendingTextEdits = 0

    /// Công cụ của thanh công cụ vẽ.
    public enum Tool: Hashable, Sendable {
        /// Chọn, kéo, đổi kích thước, nối bằng cổng.
        case select
        /// Kéo để pan.
        case hand
        /// Nhấp để đặt hoặc kéo để vẽ khối.
        case shape(Stencil)
        /// Kéo để vẽ đường nối (gắn vào khối hoặc tự do).
        case connector
        /// Nhấp để đặt ô chữ rồi gõ ngay.
        case text
        /// Nhấp để dán ghi chú.
        case note
        /// Vẽ tay.
        case pen
        /// Nhấp vào khối (hoặc chỗ trống) để bình luận.
        case comment
    }

    /// Công cụ đang dùng. Khối, chữ, ghi chú, đường nối dùng một lần rồi về `select`; bút và pan giữ nguyên.
    public var tool: Tool = .select {
        didSet { if tool != oldValue { gesture = nil; hovered = nil; updateOverlay() } }
    }
    /// Khối gần nhất đã chọn trong menu công cụ khối.
    public var lastStencil: Stencil = .process
    public var penColor: UInt32 = Palette.indigo
    public var penWidth: Double = 3

    /// Thao tác chuột đang diễn ra.
    enum Gesture {
        case create(stencil: Stencil, start: Point, current: Point)
        case ink(points: [Point])
        case move(ids: Set<ObjectID>, start: Point, offset: Point)
        case resize(id: ObjectID, corner: Corner, original: Rect, current: Rect)
        case connect(from: SceneBuilder.End, side: Side?, current: Point, target: ObjectID?)
        /// Kéo một đầu của connector đang chọn để nối lại / tháo ra.
        case reconnect(edge: ObjectID, source: Bool, current: Point, target: ObjectID?)
        case marquee(start: Point, current: Point, base: Set<ObjectID>)
    }
    @ObservationIgnored var gesture: Gesture?
    /// Frame tạm giữ sau khi thả (chờ state mới về để không giật hình).
    @ObservationIgnored var pendingFrames: [ObjectID: Rect] = [:]
    @ObservationIgnored var pendingShift: (edges: Set<ObjectID>, offset: Point)?
    @ObservationIgnored var fitOnNextState = false
    @ObservationIgnored var hovered: ObjectID?
    @ObservationIgnored var hoveredPort: Side?
    @ObservationIgnored var hoverStart: Double = 0
    @ObservationIgnored var appearing: [ObjectID: Double] = [:]
    /// Đường căn lề thông minh khi kéo (đoạn thẳng, toạ độ thế giới).
    @ObservationIgnored var guides: [(Point, Point)] = []
    /// Lần dán liên tiếp: mỗi lần lệch thêm một bậc.
    @ObservationIgnored var pasteCount = 0

    public static let nodeSize = Size(width: 180, height: 56)
    static let appearDuration = 0.38
    static let hoverDuration = 0.16

    static var defaultAuthorName: String {
        #if os(macOS)
        let name = NSFullUserName()
        return name.isEmpty ? "Tôi" : name
        #else
        return "Tôi"
        #endif
    }

    public init?(document: CanvasDocument) async {
        guard let session = CanvasSession(displayList: DisplayList()) else { return nil }
        self.document = document
        self.session = session
        let state = await document.state
        self.state = state
        structure = DocumentStructure(state)
        session.input = self
        rebuild()
        if let bounds = scene.list.bounds {
            session.camera.center = bounds.center
            session.initialFit = bounds
        }
        session.onCameraChange = { [weak self] in
            guard let self else { return }
            if editing != nil { cameraTick &+= 1 }
            updateOptionsAnchor()
            optionsMenu = nil
        }
        session.onZoomChange = { [weak self] in
            guard let self else { return }
            if editing != nil { cameraTick &+= 1 }
            updateOverlay()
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
        structure = DocumentStructure(newState)
        if let page = currentPage, !newState.isLive(page) { currentPage = nil }
        if let layer = activeLayer, !newState.isLive(layer) { activeLayer = nil }
        // Chỉ bỏ đối tượng đã bị xoá; đối tượng vừa tạo có thể chưa có trong state cũ đang tới.
        selection = selection.filter { newState.isLive($0) || newState.objects[$0] == nil }
        if let editing, newState.objects[editing] != nil, !newState.isLive(editing) { self.editing = nil }
        pendingFrames = [:]
        pendingShift = nil
        rebuild()
        if fitOnNextState {
            fitOnNextState = false
            zoomToFit()
        }
        canUndo = await document.canUndo
        canRedo = await document.canRedo
        // Bản đầu tiên của luồng là state lúc mở, không phải thay đổi.
        if receivedInitialState { onStateChange?(newState) }
        receivedInitialState = true
    }

    // MARK: Vẽ

    /// Dựng lại từ state (state, vùng chọn, trang hoặc nút đang sửa đổi).
    func rebuild() {
        scene.rebuild(state, objects: structure.drawable(on: currentPage), selection: selection, editing: editing,
                      editingBody: editingBody)
        describedNodes = Set(scene.ids.filter { !descriptionText(of: $0).isEmpty })
        redraw()
    }

    /// Vẽ lại bản đã dựng, áp vị trí tạm (kéo, đổi kích thước) và hoạt ảnh xuất hiện.
    func redraw() {
        var frames = pendingFrames
        var shift = pendingShift
        switch gesture {
        case let .move(ids, _, offset) where offset != .zero:
            for id in ids { if let f = scene.frame(of: id) { frames[id] = Rect(origin: f.origin + offset, size: f.size) } }
            shift = (ids.filter(scene.isEdge), offset)
        case let .resize(id, _, _, current):
            frames[id] = current
        default: break
        }
        let now = CACurrentMediaTime()
        var scales: [ObjectID: (scale: Double, alpha: Float)] = [:]
        for (id, start) in appearing {
            let t = (now - start) / Self.appearDuration
            if t >= 1 { appearing[id] = nil; continue }
            scales[id] = (0.7 + 0.3 * Ease.outBack(t), Float(Ease.outCubic(min(t * 1.6, 1))))
        }
        let plain = frames.isEmpty && scales.isEmpty && (shift?.edges.isEmpty ?? true)
        session.setDisplayList(plain ? scene.list : scene.applying(frames, shift: shift, scales: scales))
        updateOverlay()
    }

    /// Frame hiện trên màn hình (kể cả vị trí tạm khi đang kéo).
    func liveFrame(of id: ObjectID) -> Rect? {
        switch gesture {
        case let .move(ids, _, offset) where ids.contains(id):
            return scene.frame(of: id).map { Rect(origin: $0.origin + offset, size: $0.size) }
        case let .resize(rid, _, _, current) where rid == id:
            return current
        default:
            return pendingFrames[id] ?? scene.frame(of: id)
        }
    }

    // MARK: Command

    /// Đặt vùng chọn (ID chưa có trong state cũ cũng giữ, vì state mới đang tới).
    func select(_ ids: some Sequence<ObjectID>) {
        selection = Set(ids)
        rebuild()
    }

    /// Chạy lệnh trong trang và lớp đang làm việc (đối tượng mới vào đúng chỗ), một bước undo.
    func run(_ command: some Command) {
        let scoped = Scoped(inner: command, page: currentPage ?? structure.firstPage, layer: activeLayer)
        Task {
            do {
                let tx = try await document.perform(scoped)
                registerUndo(named: tx.name)
            } catch {
                lastError = "\(error)"
            }
        }
    }

    /// Chọn và lướt camera tới đối tượng (từ kết quả tìm kiếm), đổi trang nếu cần.
    public func reveal(_ id: ObjectID) {
        guard state.isLive(id) else { return }
        let page = structure.page(of: id)
        if page != (currentPage ?? structure.firstPage) { show(page: page) }
        guard let f = state.frame(of: id) else { return }
        selection = [id]
        session.animateCamera(to: Point(f.x + f.z / 2, f.y + f.w / 2), zoom: max(session.camera.zoom, 0.8))
        rebuild()
    }

    /// Dựng nội dung mẫu vào trang này, quanh giữa màn hình (một bước undo).
    public func apply(_ template: CanvasTemplate) {
        commitEditing()
        selection = []
        let origin = scene.nodes.isEmpty ? Point.zero : session.camera.center
        fitOnNextState = true
        run(template.command(at: origin))
    }

    /// Vừa khít toàn bộ nội dung của trang.
    public func zoomToFit() {
        guard let bounds = scene.list.bounds else { return }
        session.fit(bounds, maxZoom: 1)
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

    func registerUndo(named name: String) {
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

    // MARK: Sửa tại chỗ

    /// Sửa chữ ngay trên hình. `body`: sửa phần thân (thuộc tính/phương thức của lớp, hành động của trạng thái…)
    /// thay vì tiêu đề. `seed`: chữ thay cho nội dung cũ (gõ phím khi đang chọn hình).
    public func beginEditing(_ id: ObjectID, body: Bool = false, seed: String? = nil) {
        guard !structure.isLocked(id) else { return }
        optionsMenu = nil
        editingBody = body && hasBody(id)
        editingSeed = seed
        editing = id
        rebuild()
    }

    /// Kết thúc sửa; `text` nil = huỷ.
    public func endEditing(_ text: String?) {
        guard let id = editing else { return }
        let body = editingBody
        editing = nil
        editingDraft = nil
        editingSeed = nil
        editingBody = false
        if let text { save(text, of: id, body: body) }
        rebuild()
    }

    /// Lưu chữ đang gõ trong ô sửa tại chỗ (khi người dùng nhấp ra ngoài).
    func commitEditing() {
        guard let id = editing else { return }
        let body = editingBody
        editing = nil
        editingBody = false
        editingSeed = nil
        if let draft = editingDraft { save(draft, of: id, body: body) }
        editingDraft = nil
    }

    private func save(_ text: String, of id: ObjectID, body: Bool) {
        guard body else { return rename(id, to: text) }
        let old = state.text(.body, of: id)
        guard old != text else { return }
        var commands: [any Command] = [EditText(id, field: .body, from: old, to: text)]
        // Thân dài hơn khung: nới chiều cao để hiện đủ mọi dòng.
        if let stencil = Stencil(state.kind(of: id)), let f = state.frame(of: id),
           let fit = Decorations.fittedHeight(stencil, title: state.title(of: id) ?? "", body: text), fit > f.w {
            commands.append(SetFrames([id: [f.x, f.y, f.z, fit]]))
        }
        run(Batch(commands: commands, name: "Sửa nội dung"))
    }

    /// Khung của nút (hoặc nhãn connector) trong toạ độ view (point), để đặt ô nhập lên trên.
    public func viewFrame(of id: ObjectID) -> CGRect? {
        let world: Rect? = scene.frame(of: id) ?? scene.labelFrame(of: id)
            ?? state.frame(of: id).map { Rect(x: $0.x, y: $0.y, width: $0.z, height: $0.w) }
        guard let f = world else { return nil }
        let a = session.camera.worldToView(f.origin), b = session.camera.worldToView(Point(f.maxX, f.maxY))
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }

    /// Cỡ chữ (point màn hình) và màu chữ, cho ô nhập tại chỗ.
    public func textStyle(of id: ObjectID) -> (size: Double, color: UInt32) {
        if state.kind(of: id) == .edge { return (13 * session.camera.zoom, Palette.ink) }
        let style = NodeStyle.of(state.kind(of: id))
        let fill = SceneBuilder.color(.fill, of: id, in: state) ?? style.fill
        let size = SceneBuilder.number(.fontSize, of: id, in: state) ?? style.fontSize
        return (size * session.camera.zoom, Palette.text(on: style.textAlign == .below ? 0xFFFFFF : fill ?? 0xFFFFFF))
    }

    // MARK: Thêm / sửa

    public func rename(_ id: ObjectID, to title: String) {
        guard state.title(of: id) != title else { return }
        run(SetTitle(id, title))
    }

    func appear(_ id: ObjectID) {
        appearing[id] = CACurrentMediaTime()
        session.animate("appear", duration: Self.appearDuration + 0.02) { [weak self] _ in self?.redraw() }
    }

    public func addNode(at center: Point, parent: ObjectID? = nil) {
        let size = Self.nodeSize
        let node = CreateNode(frame: [center.x - size.width / 2, center.y - size.height / 2, size.width, size.height],
                              title: parent == nil ? "Ý tưởng mới" : "Nhánh mới", parent: parent)
        selection = [node.id]
        appear(node.id)
        run(node)
    }

    /// Thêm khối. `center` nil = giữa màn hình, lệch dần nếu đã có nút ở đó.
    public func add(_ stencil: Stencil, at center: Point? = nil) {
        let size = stencil.size
        var c = center ?? session.camera.center
        if center == nil {
            for _ in 0 ..< 12 {
                let r = Rect(x: c.x - size.width / 2, y: c.y - size.height / 2, width: size.width, height: size.height)
                guard scene.nodes.contains(where: { $0.frame.intersects(r) }) else { break }
                c += Point(28, 28)
            }
        }
        commitEditing()
        place(stencil, at: c)
    }

    /// Tạo khối tại `center` (cỡ mặc định) hoặc đúng `frame`.
    func place(_ stencil: Stencil, at center: Point, frame: Rect? = nil) {
        let size = stencil.size
        let f = frame ?? Rect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
        let node = CreateNode(kind: stencil.kind, frame: [f.minX, f.minY, f.size.width, f.size.height],
                              title: stencil == .text || stencil == .note ? "" : stencil.defaultTitle)
        selection = [node.id]
        appear(node.id)
        if let body = stencil.defaultBody {
            run(Batch(commands: [node, EditText(node.id, from: "", to: body)], name: node.name))
        } else {
            run(node)
        }
    }

    /// Đặt thuộc tính kiểu dáng cho vùng chọn (một bước undo).
    public func setStyle(_ field: Field, _ value: FieldValue, name: String = "Đổi kiểu") {
        let ids = selection.filter { state.isLive($0) && !structure.isLocked($0) }
        guard !ids.isEmpty else { return }
        run(SetStyle(ids: ids, field: field, value: value, name: name))
    }

    public func setFill(_ fill: UInt32) {
        setStyle(.fill, .int(Int64(fill)), name: "Đổi màu nền")
    }

    /// Vùng chọn gồm những loại gì và thuộc tính hiện tại (của phần tử đầu tiên mỗi loại).
    public struct SelectionInfo: Equatable {
        public var nodes = 0, edges = 0, inks = 0
        public var fill: UInt32?
        public var stroke: UInt32?
        public var strokeWidth: Double?
        public var fontSize: Double?
        public var lineStyle = "orthogonal"
        public var dash = "solid"
        public var startMarker = "none"
        public var endMarker = "arrow"
        public var locked = false
        public var grouped = false
        // Định dạng chữ / khối (khối đầu tiên trong vùng chọn).
        public var bold = false
        public var italic = false
        public var underline = false
        public var textColor: UInt32?
        public var textAlign = "center"
        public var shadow = false
        public var cornerRadius: Double?
        /// Khối đầu tiên có chữ căn được (không phải biểu tượng).
        public var alignable = false
        public var endArrow: Bool { endMarker != "none" }
        public var startArrow: Bool { startMarker != "none" }
        public var isEmpty: Bool { nodes + edges + inks == 0 }
    }

    public var selectionInfo: SelectionInfo {
        var info = SelectionInfo()
        for id in selection.sorted(by: { $0.rawValue.uuidString < $1.rawValue.uuidString }) where state.isLive(id) {
            let kind = state.kind(of: id)
            if structure.isLocked(id) { info.locked = true }
            if case .object(_?)? = state.value(.group, of: id) { info.grouped = true }
            switch kind {
            case .edge?:
                if info.edges == 0 {
                    let look = SceneBuilder.look(of: id, in: state, selected: false)
                    info.lineStyle = look.line.rawValue
                    info.dash = look.dash.rawValue
                    info.endMarker = look.endMarker.rawValue
                    info.startMarker = look.startMarker.rawValue
                    if info.nodes == 0 {
                        info.stroke = look.color.hex
                        info.strokeWidth = look.width
                    }
                }
                info.edges += 1
            case .ink?:
                if info.nodes + info.edges == 0, info.inks == 0 {
                    info.stroke = SceneBuilder.color(.stroke, of: id, in: state)
                    info.strokeWidth = SceneBuilder.number(.strokeWidth, of: id, in: state)
                }
                info.inks += 1
            case .page?, .layer?, .comment?:
                break
            default:
                if info.nodes == 0 {
                    let style = NodeStyle.of(kind)
                    info.fill = SceneBuilder.color(.fill, of: id, in: state) ?? style.fill
                    info.stroke = SceneBuilder.color(.stroke, of: id, in: state) ?? style.stroke.hex
                    info.strokeWidth = SceneBuilder.number(.strokeWidth, of: id, in: state) ?? style.strokeWidth
                    info.fontSize = SceneBuilder.number(.fontSize, of: id, in: state) ?? style.fontSize
                    let text = TextLook(of: id, in: state, style: style, fill: info.fill)
                    info.bold = text.bold
                    info.italic = text.italic
                    info.underline = text.underline
                    info.textColor = text.color.hex
                    info.textAlign = switch text.align {
                    case .left: "left"
                    case .right: "right"
                    default: "center"
                    }
                    info.alignable = [.center, .left, .right].contains(style.textAlign)
                    info.shadow = (SceneBuilder.flag(.shadow, of: id, in: state) ?? style.shadow) && info.fill != nil
                    if style.kind == .roundedRect, style.table == nil {
                        info.cornerRadius = SceneBuilder.number(.cornerRadius, of: id, in: state) ?? style.cornerRadius
                    }
                }
                info.nodes += 1
            }
        }
        return info
    }

    /// Màu nền hiện tại của nút đầu tiên đang chọn.
    public var selectionFill: UInt32? { selectionInfo.fill }

    /// Thêm nút con cho nút đang chọn (xếp dưới cùng các con hiện có) rồi sắp xếp lại cây.
    public func addChildToSelection() {
        guard selection.count == 1, let parent = selection.first, let f = state.frame(of: parent) else { return }
        if case .shape? = state.kind(of: parent) {
            addConnectedShape(from: parent)
            return
        }
        let siblings = state.children(of: parent).compactMap(state.frame(of:))
        let y = siblings.map { $0.y + $0.w }.max().map { $0 + 20 } ?? f.y
        let node = CreateNode(frame: [f.x + f.z + 80, y, Self.nodeSize.width, Self.nodeSize.height],
                              title: "Nhánh mới", parent: parent)
        selection = [node.id]
        run(AddChildArranged(node: node))
    }

    /// Khối sơ đồ: thêm khối cùng loại bên phải, nối bằng connector (không tạo quan hệ cha–con của sơ đồ tư duy).
    public func addConnectedShape(from source: ObjectID) {
        guard let kind = state.kind(of: source), let f = scene.frame(of: source) else { return }
        let size = Stencil(kind)?.size ?? Self.nodeSize
        var r = Rect(x: f.maxX + 80, y: f.midY - size.height / 2, width: size.width, height: size.height)
        for _ in 0 ..< 20 where scene.nodes.contains(where: { $0.frame.insetBy(dx: -10, dy: -10).intersects(r) }) {
            r.origin.y += size.height + 30
        }
        let node = CreateNode(kind: kind, frame: [r.minX, r.minY, r.size.width, r.size.height],
                              title: Stencil(kind)?.defaultTitle ?? "Ý tưởng mới")
        selection = [node.id]
        appear(node.id)
        run(CreateConnectedNode(node: node, source: source))
    }

    /// Sắp xếp cây chứa nút đang chọn (hoặc mọi cây nếu không chọn gì).
    public func arrange() {
        let targets = selection.isEmpty
            ? scene.ids.filter { state.effectiveParent(of: $0) == nil && !state.children(of: $0).isEmpty }
            : Array(selection)
        let roots = Set(targets.map { treeRoot(of: $0, in: state) })
        for root in roots.sorted(by: { $0.rawValue.uuidString < $1.rawValue.uuidString }) {
            run(ArrangeTree(node: root))
        }
    }

    /// Nối hai nút đang chọn: từ nút bên trái (hoặc bên trên) sang nút còn lại.
    public func connectSelection() {
        let nodes = selection.filter { scene.frame(of: $0) != nil }
        guard nodes.count == 2 else { return }
        let ordered = nodes.sorted {
            let a = scene.frame(of: $0)!, b = scene.frame(of: $1)!
            return a.minX != b.minX ? a.minX < b.minX : a.minY < b.minY
        }
        run(CreateEdge(from: ordered[0], to: ordered[1]))
    }

    public var canConnectSelection: Bool {
        selection.filter { scene.frame(of: $0) != nil }.count == 2
    }

    public func deleteSelection() {
        let ids = selection.filter { !structure.isLocked($0) }
        guard !ids.isEmpty else { return }
        // Xoá connector cha → con thì gỡ luôn quan hệ cha–con, để cạnh cây không hiện lại.
        var commands: [any Command] = [DeleteObjects(ids)]
        for id in ids where state.kind(of: id) == .edge {
            guard let ends = state.edgeEnds(of: id), !ids.contains(ends.target), !ids.contains(ends.source) else { continue }
            for (parent, child) in [(ends.source, ends.target), (ends.target, ends.source)]
            where state.effectiveParent(of: child) == parent {
                commands.append(Reparent(child, to: nil))
            }
        }
        if commands.count == 1 { run(DeleteObjects(ids)) } else { run(Batch(commands: commands, name: "Xoá")) }
    }
}

/// Con trỏ của người khác trên canvas.
public struct RemoteCursor: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var color: UInt32
    public var point: Point
    public var page: ObjectID?
    public var selection: [ObjectID]

    public init(id: String, name: String, color: UInt32, point: Point, page: ObjectID?, selection: [ObjectID] = []) {
        self.id = id; self.name = name; self.color = color; self.point = point; self.page = page; self.selection = selection
    }
}
