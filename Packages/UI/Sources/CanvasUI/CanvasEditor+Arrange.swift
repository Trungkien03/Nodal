import Foundation
import Geometry
import NodalCore
import NodalCRDT

extension CanvasEditor {
    // MARK: Sao chép / dán / nhân bản

    /// Bản sao vùng chọn (cùng nội dung vùng chứa, như khi kéo).
    func payload(for ids: Set<ObjectID>) -> ClipboardPayload {
        ClipboardPayload(copySet(for: ids), state: state, paths: { [scene] in scene.path(of: $0) })
    }

    /// Vùng chọn mở rộng: cả nhóm, nội dung vùng chứa, connector nối giữa các khối trong vùng.
    func copySet(for ids: Set<ObjectID>) -> Set<ObjectID> {
        var all = movingSet(for: expandGroups(ids)).union(ids)
        // Connector có cả hai đầu trong vùng chép đi theo.
        for (id, _) in scene.diagramEdges {
            guard let ends = scene.ends(of: id) else { continue }
            if case let .node(a) = ends.from, case let .node(b) = ends.to, all.contains(a), all.contains(b) { all.insert(id) }
        }
        return all
    }

    public func copySelection() {
        guard !selection.isEmpty else { return }
        payload(for: selection).write()
        pasteCount = 0
    }

    public func cutSelection() {
        copySelection()
        deleteSelection()
    }

    /// Dán từ bảng tạm: lệch dần mỗi lần dán; chọn bản dán.
    public func paste() {
        guard let payload = ClipboardPayload.read(), !payload.isEmpty else { return }
        pasteCount += 1
        insert(payload, offset: Point(24, 24) * Double(pasteCount), name: "Dán")
    }

    /// ⌘D: nhân bản ngay cạnh, không đụng bảng tạm.
    public func duplicateSelection() {
        guard !selection.isEmpty else { return }
        insert(payload(for: selection), offset: Point(24, 24), name: "Nhân bản")
    }

    func insert(_ payload: ClipboardPayload, offset: Point, name: String) {
        let command = PasteObjects(payload, offset: offset, name: name)
        selection = Set(command.mapping.values)
        for id in command.mapping.values { appear(id) }
        run(command)
    }

    // MARK: Nhóm

    public func groupSelection() {
        let ids = selection.filter { state.isLive($0) }
        guard ids.count >= 2 else { return }
        run(SetStyle(ids: ids, field: .group, value: .object(ObjectID()), name: "Nhóm"))
    }

    public func ungroupSelection() {
        let ids = selection.filter { if case .object(_?)? = state.value(.group, of: $0) { true } else { false } }
        guard !ids.isEmpty else { return }
        run(SetStyle(ids: ids, field: .group, value: .object(nil), name: "Bỏ nhóm"))
    }

    // MARK: Thứ tự, khoá

    public func reorderSelection(toFront: Bool) {
        let ids = state.liveObjects.filter(selection.contains)
        guard !ids.isEmpty else { return }
        run(Reorder(ids: ids, toFront: toFront))
    }

    public func toggleLock() {
        let ids = selection.filter { state.isLive($0) }
        guard !ids.isEmpty else { return }
        let lock = !ids.allSatisfy { if case .bool(true)? = state.value(.locked, of: $0) { true } else { false } }
        run(SetStyle(ids: ids, field: .locked, value: .bool(lock), name: lock ? "Khoá" : "Mở khoá"))
    }

    // MARK: Căn lề, phân bố

    public enum Alignment: String, CaseIterable, Sendable {
        case left, centerX, right, top, centerY, bottom
    }

    public func align(_ a: Alignment) {
        let items = selection.compactMap { id in scene.frame(of: id).map { (id, $0) } }.filter { !structure.isLocked($0.0) }
        guard items.count >= 2, var box = items.first?.1 else { return }
        for (_, f) in items.dropFirst() { box = box.union(f) }
        var frames: [ObjectID: SIMD4<Double>] = [:]
        for (id, f) in items {
            var o = f.origin
            switch a {
            case .left: o.x = box.minX
            case .centerX: o.x = box.midX - f.size.width / 2
            case .right: o.x = box.maxX - f.size.width
            case .top: o.y = box.minY
            case .centerY: o.y = box.midY - f.size.height / 2
            case .bottom: o.y = box.maxY - f.size.height
            }
            if o != f.origin { frames[id] = [o.x, o.y, f.size.width, f.size.height] }
        }
        guard !frames.isEmpty else { return }
        run(SetFrames(frames, name: "Căn lề"))
    }

    /// Phân bố đều khoảng cách giữa các khối theo chiều ngang (hoặc dọc).
    public func distribute(horizontally: Bool) {
        let items = selection.compactMap { id in scene.frame(of: id).map { (id, $0) } }.filter { !structure.isLocked($0.0) }
            .sorted { horizontally ? $0.1.minX < $1.1.minX : $0.1.minY < $1.1.minY }
        guard items.count >= 3, let first = items.first?.1, let last = items.last?.1 else { return }
        let span = horizontally ? last.maxX - first.minX : last.maxY - first.minY
        let used = items.map { horizontally ? $0.1.size.width : $0.1.size.height }.reduce(0, +)
        let gap = (span - used) / Double(items.count - 1)
        var cursor = horizontally ? first.minX : first.minY
        var frames: [ObjectID: SIMD4<Double>] = [:]
        for (id, f) in items {
            let o = horizontally ? Point(cursor, f.minY) : Point(f.minX, cursor)
            if o != f.origin { frames[id] = [o.x, o.y, f.size.width, f.size.height] }
            cursor += (horizontally ? f.size.width : f.size.height) + gap
        }
        guard !frames.isEmpty else { return }
        run(SetFrames(frames, name: "Phân bố đều"))
    }

    // MARK: Trang

    public var pages: [(id: ObjectID?, title: String)] {
        if structure.pages.isEmpty { return [(nil, "Trang 1")] }
        return structure.pages.map { ($0, state.title(of: $0) ?? "Trang") }
    }

    /// Trang đang xem không có gì để vẽ (hiện gợi ý mẫu).
    public var isPageEmpty: Bool {
        _ = state.liveObjects.count
        return structure.drawable(on: visiblePage).isEmpty
    }

    /// Trang đang xem (nil khi tài liệu mới có trang ngầm định).
    public var visiblePage: ObjectID? { currentPage ?? structure.firstPage }

    public func show(page: ObjectID?) {
        guard page != visiblePage || currentPage == nil else { return }
        commitEditing()
        currentPage = page
        activeLayer = nil
        selection = []
        hovered = nil
        rebuild()
        if let bounds = scene.list.bounds { session.fit(bounds, maxZoom: 1) }
    }

    public func addPage() {
        let command = AddPage(title: "Trang \(max(structure.pages.count, 1) + 1)")
        Task {
            do {
                let tx = try await document.perform(command)
                registerUndo(named: tx.name)
                currentPage = command.id
                selection = []
                rebuild()
            } catch {
                lastError = "\(error)"
            }
        }
    }

    public func duplicatePage(_ page: ObjectID?) {
        let source = page ?? structure.firstPage
        let ids = Set(scene.ids + scene.diagramEdges.map(\.id))
        let onPage = source == visiblePage ? ids
            : Set(state.liveObjects.filter { structure.belongs($0, to: source) && ![.page, .layer, .comment].contains(state.kind(of: $0)) })
        let payload = ClipboardPayload(onPage, state: state, paths: { [scene] in scene.path(of: $0) })
        let add = AddPage(title: "\(source.flatMap { state.title(of: $0) } ?? "Trang 1") (bản sao)")
        Task {
            do {
                let tx = try await document.perform(Batch(commands: [add, Scoped(inner: PasteObjects(payload, offset: .zero), page: add.id, layer: nil)],
                                                          name: "Nhân bản trang"))
                registerUndo(named: tx.name)
                currentPage = add.id
                rebuild()
            } catch {
                lastError = "\(error)"
            }
        }
    }

    public func deletePage(_ page: ObjectID) {
        guard structure.pages.count > 1 else { return }
        if visiblePage == page {
            let i = structure.pages.firstIndex(of: page) ?? 0
            currentPage = structure.pages[i == 0 ? 1 : i - 1]
        }
        run(DeletePage(page: page))
    }

    public func renamePage(_ page: ObjectID?, to title: String) {
        if let page {
            rename(page, to: title)
        } else {
            // Trang ngầm định: tạo trang thật mang tên mới.
            let command = NamedFirstPage(title: title)
            currentPage = command.id
            run(command)
        }
    }

    // MARK: Lớp

    public struct LayerInfo: Identifiable, Equatable {
        public var id: ObjectID?
        public var title: String
        public var hidden: Bool
        public var locked: Bool
    }

    /// Lớp của trang đang xem, trên cùng trước (như bảng lớp).
    public var layers: [LayerInfo] {
        let page = visiblePage
        var out = [LayerInfo(id: nil, title: "Lớp nền", hidden: false, locked: false)]
        for l in structure.layers(on: page) {
            out.append(LayerInfo(id: l, title: state.title(of: l) ?? "Lớp", hidden: structure.isHidden(layer: l),
                                 locked: { if case .bool(true)? = state.value(.locked, of: l) { true } else { false } }()))
        }
        return out.reversed()
    }

    public func addLayer() {
        let command = AddLayer(title: "Lớp \(structure.layers(on: visiblePage).count + 2)", page: visiblePage)
        Task {
            do {
                let tx = try await document.perform(command)
                registerUndo(named: tx.name)
                activeLayer = command.id
            } catch {
                lastError = "\(error)"
            }
        }
    }

    public func setLayer(_ layer: ObjectID, hidden: Bool? = nil, locked: Bool? = nil) {
        var commands: [any Command] = []
        if let hidden { commands.append(SetStyle(ids: [layer], field: .hidden, value: .bool(hidden), name: hidden ? "Ẩn lớp" : "Hiện lớp")) }
        if let locked { commands.append(SetStyle(ids: [layer], field: .locked, value: .bool(locked), name: locked ? "Khoá lớp" : "Mở khoá lớp")) }
        guard !commands.isEmpty else { return }
        run(Batch(commands: commands, name: commands.count == 1 ? commands[0].name : "Đổi lớp"))
    }

    public func deleteLayer(_ layer: ObjectID) {
        // Xoá lớp: nội dung chuyển về lớp nền (không mất).
        let members = Set(state.liveObjects.filter { structure.layer(of: $0) == layer })
        var commands: [any Command] = []
        if !members.isEmpty { commands.append(SetStyle(ids: members, field: .layer, value: .object(nil), name: "")) }
        commands.append(DeleteObjects([layer]))
        if activeLayer == layer { activeLayer = nil }
        run(Batch(commands: commands, name: "Xoá lớp"))
    }

    /// Chuyển vùng chọn sang lớp `layer` (nil = lớp nền).
    public func moveSelection(to layer: ObjectID?) {
        let ids = selection.filter { state.isLive($0) }
        guard !ids.isEmpty else { return }
        run(SetStyle(ids: ids, field: .layer, value: .object(layer), name: "Chuyển lớp"))
    }

    // MARK: Bình luận

    public struct CommentInfo: Identifiable, Equatable {
        public var id: ObjectID
        public var target: ObjectID?
        public var targetTitle: String?
        public var author: String
        public var date: Date
        public var text: String
        public var resolved: Bool
        public var replies: [CommentInfo]
    }

    /// Chuỗi bình luận của trang đang xem, mới nhất cuối.
    public var comments: [CommentInfo] {
        func info(_ id: ObjectID) -> CommentInfo {
            let target = structure.commentTarget(id)
            let author: String = if case let .string(a)? = state.value(.author, of: id) { a } else { "" }
            let date: Date = if case let .double(t)? = state.value(.createdAt, of: id) { Date(timeIntervalSince1970: t) } else { .distantPast }
            let resolved = if case .bool(true)? = state.value(.resolved, of: id) { true } else { false }
            return CommentInfo(id: id, target: target, targetTitle: target.flatMap { state.title(of: $0) }, author: author,
                               date: date, text: state.title(of: id) ?? "", resolved: resolved,
                               replies: structure.replies(to: id).map(info))
        }
        return structure.comments(on: visiblePage).map(info)
    }

    /// Mở bảng bình luận để viết bình luận mới cho `target` (nil = cả trang).
    public func beginComment(on target: ObjectID?) {
        commentDraftTarget = target
        showsComments = true
        focusedComment = nil
    }

    func openComments(for target: ObjectID) {
        showsComments = true
        focusedComment = comments.first { $0.target == target && !$0.resolved }?.id
        selection = [target]
        rebuild()
    }

    public func addComment(_ text: String, on target: ObjectID?, replyTo parent: ObjectID? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let command = AddComment(target: target, parent: parent, text: trimmed, author: authorName, date: Date(), page: nil)
        if parent == nil { focusedComment = command.id }
        run(command)
    }

    public func resolveComment(_ id: ObjectID, resolved: Bool = true) {
        run(SetStyle(ids: [id], field: .resolved, value: .bool(resolved), name: resolved ? "Giải quyết bình luận" : "Mở lại bình luận"))
    }

    public func deleteComment(_ id: ObjectID) {
        run(DeleteObjects(Set([id] + structure.replies(to: id))))
    }
}

/// Biến trang ngầm định thành trang thật đứng trước mọi đối tượng.
struct NamedFirstPage: Command {
    let id = ObjectID()
    var title: String
    var name: String { "Đổi tên trang" }

    func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        guard !state.liveObjects.contains(where: { state.kind(of: $0) == .page }) else { return }
        b.create(id, .page)
        b.set(id, .title, .string(title))
        b.set(id, .orderKey, .string(FractionalIndex.between(nil, state.liveObjects.first.map(state.orderKey(of:)),
                                                             jitter: b.replica.jitter)))
    }
}
