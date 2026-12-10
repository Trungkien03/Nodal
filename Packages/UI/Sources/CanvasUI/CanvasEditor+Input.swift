import Foundation
import Geometry
import NodalCore
import NodalCRDT
import QuartzCore
import RenderEngine

extension CanvasEditor {
    // MARK: Hit-test

    enum Hit {
        case corner(ObjectID, Corner)
        case port(ObjectID, Side)
        case edgeEnd(ObjectID, source: Bool)
        case badge(ObjectID)
        /// Huy hiệu mô tả ở góc dưới phải của khối.
        case description(ObjectID)
        case node(ObjectID)
        case edge(ObjectID)
        /// Cạnh cây cha → con (chưa là connector thật).
        case treeLink(parent: ObjectID, child: ObjectID)
    }

    func hit(_ p: Point) -> Hit? {
        let px = 1 / session.camera.zoom
        func near(_ a: Point, _ r: Double) -> Bool { (a - p).squaredLength <= r * r * px * px }
        for (target, _) in commentBadges {
            if let f = scene.frame(of: target), near(Point(f.maxX, f.minY - 2 * px), 11) { return .badge(target) }
        }
        for id in describedNodes {
            if let f = liveFrame(of: id), near(descriptionBadgeCenter(f), 11) { return .description(id) }
        }
        if selection.count == 1, let id = selection.first, !structure.isLocked(id) {
            if let f = scene.frame(of: id) {
                for c in Corner.allCases where near(c.point(on: f), 7) { return .corner(id, c) }
            } else if let path = scene.path(of: id), let a = path.first, let b = path.last {
                if near(a, 8) { return .edgeEnd(id, source: true) }
                if near(b, 8) { return .edgeEnd(id, source: false) }
            }
        }
        if let id = portOwner, let f = scene.frame(of: id), !structure.isLocked(id) {
            for s in Side.allCases where near(s.point(on: f), 9) { return .port(id, s) }
        }
        if let i = session.renderer.hitTest(p), let id = scene.object(at: i) {
            return scene.isEdge(id) ? .edge(id) : .node(id)
        }
        if let id = scene.edge(near: p, tolerance: 6 * px) { return .edge(id) }
        if let link = scene.treeLink(near: p, tolerance: 6 * px) { return .treeLink(parent: link.parent, child: link.child) }
        return nil
    }

    /// Nút (khác `excluding`) dưới điểm `p`.
    func node(at p: Point, excluding: ObjectID? = nil) -> ObjectID? {
        scene.nodes.last { $0.id != excluding && $0.frame.insetBy(dx: -6, dy: -6).contains(p) && Stencil(state.kind(of: $0.id)) != .container }?.id
            ?? scene.nodes.last { $0.id != excluding && $0.frame.contains(p) }?.id
    }

    static func nearestSide(of f: Rect, to p: Point) -> Side {
        Side.allCases.min { ($0.point(on: f) - p).squaredLength < ($1.point(on: f) - p).squaredLength }!
    }

    /// Vùng chọn mở rộng theo nhóm: chọn một thành viên là chọn cả nhóm.
    func expandGroups(_ ids: Set<ObjectID>) -> Set<ObjectID> {
        let groups = Set(ids.compactMap { id -> ObjectID? in
            if case let .object(g?)? = state.value(.group, of: id) { return g }
            return nil
        })
        guard !groups.isEmpty else { return ids }
        var out = ids
        for id in scene.ids + scene.diagramEdges.map(\.id) {
            if case let .object(g?)? = state.value(.group, of: id), groups.contains(g) { out.insert(id) }
        }
        return out
    }

    /// Đối tượng kéo theo vùng chọn: nút, connector tự do, và các khối nằm trọn trong vùng chứa đang chọn.
    /// Đối tượng khoá đứng yên.
    func movingSet(for ids: Set<ObjectID>) -> Set<ObjectID> {
        var out = ids.filter { (scene.frame(of: $0) != nil || scene.isEdge($0)) && !structure.isLocked($0) }
        for id in out where Stencil(state.kind(of: id)) == .container || Stencil(state.kind(of: id)) == .umlPackage {
            guard let c = scene.frame(of: id) else { continue }
            for n in scene.nodes where n.id != id && c.contains(n.frame.origin) && c.contains(Point(n.frame.maxX, n.frame.maxY))
                && !structure.isLocked(n.id) {
                out.insert(n.id)
            }
        }
        return out
    }

    // MARK: CanvasInputHandler

    @discardableResult
    public func pointerDown(at p: Point, clickCount: Int, extend: Bool) -> Bool {
        commitEditing()
        optionsMenu = nil
        clickToEdit = nil
        guides = []
        switch tool {
        case .select: break
        case .hand: return false
        case let .shape(stencil):
            gesture = .create(stencil: stencil, start: p, current: p)
            return true
        case .text:
            gesture = .create(stencil: .text, start: p, current: p)
            return true
        case .note:
            gesture = .create(stencil: .note, start: p, current: p)
            return true
        case .pen:
            gesture = .ink(points: [p])
            return true
        case .connector:
            if let id = node(at: p), let anchor = sequenceAnchor(id, y: p.y, towardX: nil) {
                gesture = .connect(from: .point(anchor), side: nil, current: p, target: nil)
            } else if let id = node(at: p), let f = scene.frame(of: id) {
                gesture = .connect(from: .node(id), side: Self.nearestSide(of: f, to: p), current: p, target: nil)
            } else {
                gesture = .connect(from: .point(p), side: nil, current: p, target: nil)
            }
            updateOverlay()
            return true
        case .comment:
            let target: ObjectID? = if case let .node(id)? = hit(p) { id } else { nil }
            tool = .select
            if let target { selection = [target]; rebuild() }
            beginComment(on: target)
            return true
        }
        if let brush = formatBrush {
            // Cọ định dạng: áp lên đối tượng được nhấp rồi bỏ cọ.
            formatBrush = nil
            switch hit(p) {
            case let .node(id)?, let .edge(id)?: applyFormat(brush, to: expandGroups([id]))
            default: break
            }
            return false
        }
        switch hit(p) {
        case let .badge(target)?:
            openComments(for: target)
            return true
        case let .description(id)?:
            openDescription(id)
            return false
        case let .corner(id, corner)?:
            guard let f = scene.frame(of: id) else { return false }
            gesture = .resize(id: id, corner: corner, original: f, current: f)
            return true
        case let .port(id, side)?:
            let from: SceneBuilder.End = sequenceAnchor(id, y: p.y, towardX: nil).map { .point($0) } ?? .node(id)
            gesture = .connect(from: from, side: side, current: p, target: nil)
            hovered = nil
            updateOverlay()
            return true
        case let .edgeEnd(id, source)?:
            gesture = .reconnect(edge: id, source: source, current: p, target: nil)
            updateOverlay()
            return true
        case let .node(id)?:
            if clickCount >= 2 {
                selection = [id]
                beginEditing(id, body: editsBody(id, at: p))
                return true
            }
            // Nhấp lần nữa vào hình đang chọn (không kéo) = sửa chữ ngay trên hình.
            if !extend, selection == [id] { clickToEdit = id }
            select(hit: id, extend: extend, at: p)
            return true
        case let .treeLink(parent, child)?:
            // Cạnh cây thành connector thật rồi chọn nó: chọn, đổi kiểu, gắn nhãn, xoá như mọi connector.
            let link = LinkTree(parent: parent, child: child)
            selection = [link.edge]
            run(link)
            return false
        case let .edge(id)?:
            if clickCount >= 2 {
                selection = [id]
                beginEditing(id)
                return true
            }
            if !extend, selection == [id] { clickToEdit = id }
            select(hit: id, extend: extend, at: p)
            return true
        case nil:
            if clickCount >= 2 {
                addNode(at: p)
                if let id = selection.first { editing = id }
                rebuild()
                return false
            }
            if !extend { selection = [] }
            if session.emptyDragSelects {
                gesture = .marquee(start: p, current: p, base: selection)
                rebuild()
                return true
            }
            rebuild()
            return false
        }
    }

    private func select(hit id: ObjectID, extend: Bool, at p: Point) {
        let unit = expandGroups([id])
        if extend {
            selection = selection.isSuperset(of: unit) ? selection.subtracting(unit) : selection.union(unit)
        } else if !selection.contains(id) {
            selection = unit
        }
        gesture = .move(ids: movingSet(for: selection), start: p, offset: .zero)
        rebuild()
    }

    public func pointerDragged(to p: Point) {
        onLocalCursor?(p, currentPage ?? structure.firstPage)
        switch gesture {
        case let .create(stencil, start, _):
            gesture = .create(stencil: stencil, start: start, current: p)
            updateOverlay()
        case var .ink(points):
            // Bỏ điểm quá sát (< 1.5 pt màn hình) cho nét gọn.
            if let last = points.last, (p - last).squaredLength < pow(1.5 / session.camera.zoom, 2) { return }
            points.append(p)
            gesture = .ink(points: points)
            updateOverlay()
        case let .move(ids, start, _):
            let (offset, lines) = snap(ids, offset: p - start)
            guides = lines
            gesture = .move(ids: ids, start: start, offset: offset)
            redraw()
        case let .resize(id, corner, original, _):
            gesture = .resize(id: id, corner: corner, original: original, current: corner.resize(original, to: p))
            redraw()
        case let .connect(from, side, _, _):
            let exclude: ObjectID? = if case let .node(id) = from { id } else { nil }
            gesture = .connect(from: from, side: side, current: p, target: node(at: p, excluding: exclude))
            updateOverlay()
        case let .reconnect(edge, source, _, _):
            gesture = .reconnect(edge: edge, source: source, current: p, target: node(at: p))
            updateOverlay()
        case let .marquee(start, _, base):
            gesture = .marquee(start: start, current: p, base: base)
            let r = Rect.bounding([start, p])!
            func inside(_ f: Rect) -> Bool { r.contains(f.origin) && r.contains(Point(f.maxX, f.maxY)) }
            let hits = scene.nodes.filter { inside($0.frame) }.map(\.id) + scene.diagramEdges.filter { inside($0.bounds) }.map(\.id)
            let next = base.union(expandGroups(Set(hits)))
            if next != selection { selection = next }
            updateOverlay()
        case nil:
            break
        }
    }

    public func pointerUp(at p: Point) {
        // Điểm thả là vị trí cuối cùng (có thể chưa có sự kiện kéo nào tới đó).
        if gesture != nil { pointerDragged(to: p) }
        guard let g = gesture else { return }
        guides = []
        switch g {
        case let .create(stencil, start, current):
            gesture = nil
            let r = Rect.bounding([start, current])!
            // Nhấp (không kéo) = cỡ mặc định đặt giữa điểm nhấp; kéo = đúng khung đã vẽ.
            let dragged = r.size.width * session.camera.zoom > 6 && r.size.height * session.camera.zoom > 6
            let frame = dragged ? Rect(x: r.minX, y: r.minY, width: max(r.size.width, 20), height: max(r.size.height, 20)) : nil
            place(stencil, at: dragged ? r.center : start, frame: frame)
            if stencil == .text || stencil == .note, let id = selection.first { editing = id; editingDraft = nil }
            tool = .select
            rebuild()
        case let .ink(points):
            gesture = nil
            if let ink = CreateInk(points: points, color: penColor, width: penWidth) { run(ink) }
            updateOverlay()
        case let .move(ids, _, offset):
            guard offset != .zero else {
                gesture = nil
                if let id = clickToEdit, ids.contains(id) {
                    clickToEdit = nil
                    beginEditing(id, body: editsBody(id, at: p))
                    return
                }
                redraw()
                return
            }
            clickToEdit = nil
            var frames: [ObjectID: SIMD4<Double>] = [:]
            var shifted: [ObjectID: (source: Point?, target: Point?)] = [:]
            for id in ids {
                if let f = scene.frame(of: id) {
                    frames[id] = [f.minX + offset.x, f.minY + offset.y, f.size.width, f.size.height]
                    pendingFrames[id] = Rect(x: f.minX + offset.x, y: f.minY + offset.y, width: f.size.width, height: f.size.height)
                } else if let ends = scene.ends(of: id) {
                    var s: Point?, t: Point?
                    if case let .point(a) = ends.from { s = a + offset }
                    if case let .point(b) = ends.to { t = b + offset }
                    if s != nil || t != nil { shifted[id] = (s, t) }
                }
            }
            pendingShift = (Set(shifted.keys), offset)
            gesture = nil
            redraw()
            var commands: [any Command] = []
            if !frames.isEmpty { commands.append(SetFrames(frames)) }
            if !shifted.isEmpty { commands.append(ShiftEdges(points: shifted)) }
            commit(Batch(commands: commands, name: "Di chuyển"))
        case let .resize(id, _, original, current):
            gesture = nil
            guard current != original else { redraw(); return }
            pendingFrames[id] = current
            redraw()
            commit(SetFrames([id: [current.minX, current.minY, current.size.width, current.size.height]], name: "Đổi kích thước"))
        case let .connect(from, side, current, target):
            gesture = nil
            if tool == .connector { tool = .select }
            let start: Point = switch from {
            case let .node(id): scene.frame(of: id).map { (side ?? Self.nearestSide(of: $0, to: current)).point(on: $0) } ?? current
            case let .point(q): q
            }
            let far = (current - start).squaredLength > pow(30 / session.camera.zoom, 2)
            if let target, let anchor = sequenceAnchor(target, y: start.y, towardX: start.x) {
                // Thông điệp giữa hai đường đời: nằm ngang, nét thẳng.
                let end = Point(anchor.x, start.y)
                let command = CreateConnector(from: from, to: .point(end))
                selection = [command.id]
                run(Batch(commands: [command, SetStyle(ids: [command.id], field: .lineStyle, value: .string("straight"), name: "")],
                          name: "Thông điệp"))
            } else if let target {
                let command = CreateConnector(from: from, to: .node(target))
                selection = [command.id]
                run(command)
            } else if case let .node(source) = from, let side, far {
                connectToNewNode(from: source, side: side, at: current)
            } else if far {
                let command = CreateConnector(from: from, to: .point(current))
                selection = [command.id]
                run(command)
            }
            rebuild()
        case let .reconnect(edge, source, current, target):
            gesture = nil
            run(SetEdgeEnd(edge: edge, source: source, end: target.map { .node($0) } ?? .point(current)))
            updateOverlay()
        case .marquee:
            gesture = nil
            rebuild()
        }
    }

    /// Ghi thay đổi vị trí; vị trí tạm giữ đến khi state mới về.
    func commit(_ command: some Command) {
        let scoped = Scoped(inner: command, page: nil, layer: nil)
        Task {
            do {
                let tx = try await document.perform(scoped)
                registerUndo(named: tx.name)
            } catch {
                lastError = "\(error)"
                pendingFrames = [:]
                pendingShift = nil
                rebuild()
            }
        }
    }

    /// Thả connector vào chỗ trống: tạo nút cùng loại, cạnh gần nhất chạm con trỏ.
    private func connectToNewNode(from source: ObjectID, side: Side, at p: Point) {
        let kind = state.kind(of: source) ?? .mindmapNode
        let size = Stencil(kind)?.size ?? Self.nodeSize
        let c = p + side.direction * Point(size.width / 2, size.height / 2)
        let title = Stencil(kind)?.defaultTitle ?? "Ý tưởng mới"
        let node = CreateNode(kind: kind, frame: [c.x - size.width / 2, c.y - size.height / 2, size.width, size.height], title: title)
        selection = [node.id]
        appear(node.id)
        run(CreateConnectedNode(node: node, source: source))
    }

    public func pointerMoved(to p: Point?) -> CanvasCursor {
        onLocalCursor?(p, currentPage ?? structure.firstPage)
        guard let p, gesture == nil else {
            if p == nil, hovered != nil { hovered = nil; hoveredPort = nil; updateOverlay() }
            return .arrow
        }
        switch tool {
        case .select: break
        case .hand: return .grab
        case .connector:
            let id = node(at: p)
            if hovered != id { hovered = id; hoverStart = CACurrentMediaTime(); updateOverlay() }
            return .crosshair
        case .shape, .text, .note, .pen, .comment: return .crosshair
        }
        let found = hit(p)
        var node: ObjectID?, port: Side?
        let cursor: CanvasCursor
        switch found {
        case let .corner(_, c)?: cursor = .resize(c); node = hovered
        case let .port(id, s)?: cursor = .crosshair; node = id; port = s
        case .edgeEnd?: cursor = .crosshair
        case .badge?, .description?: cursor = .pointingHand
        case let .node(id)?: cursor = structure.isLocked(id) ? .arrow : .move; node = structure.isLocked(id) ? nil : id
        case .edge?, .treeLink?: cursor = .pointingHand
        case nil:
            cursor = .arrow
            // Giữ cổng nối khi chuột vừa ra khỏi mép nút (để kịp với tới cổng).
            if let h = hovered, let f = scene.frame(of: h), f.insetBy(dx: -14 / session.camera.zoom, dy: -14 / session.camera.zoom).contains(p) {
                node = h
            }
        }
        if node != hovered {
            hovered = node
            hoverStart = CACurrentMediaTime()
            hoveredPort = port
            session.animate("hover", duration: Self.hoverDuration) { [weak self] _ in self?.updateOverlay() }
        } else if port != hoveredPort {
            hoveredPort = port
            updateOverlay()
        }
        return cursor
    }

    public func key(_ key: CanvasKey) {
        switch key {
        case .delete: deleteSelection()
        case .tab: addChildToSelection()
        case .escape:
            if tool != .select {
                tool = .select
            } else if gesture != nil {
                gesture = nil
                guides = []
                redraw()
            } else {
                selection = []
                rebuild()
            }
        case .enter:
            if selection.count == 1, let id = selection.first, scene.frame(of: id) != nil || scene.isEdge(id) { beginEditing(id) }
        case let .character(c):
            switch Character(c.lowercased()) {
            case "v": tool = .select
            case "h": tool = .hand
            case "r": tool = .shape(lastStencil)
            case "l": tool = .connector
            case "t": tool = .text
            case "n": tool = .note
            case "p": tool = .pen
            case "c": tool = .comment
            default: break
            }
        case .selectAll:
            selection = Set(scene.ids + scene.diagramEdges.map(\.id))
            rebuild()
        case let .nudge(dx, dy):
            var frames: [ObjectID: SIMD4<Double>] = [:]
            for id in movingSet(for: selection) {
                guard let f = scene.frame(of: id) else { continue }
                frames[id] = [f.minX + dx, f.minY + dy, f.size.width, f.size.height]
                pendingFrames[id] = Rect(x: f.minX + dx, y: f.minY + dy, width: f.size.width, height: f.size.height)
            }
            guard !frames.isEmpty else { return }
            redraw()
            commit(SetFrames(frames))
        case .copy: copySelection()
        case .cut: cutSelection()
        case .paste: paste()
        case .duplicate: duplicateSelection()
        case .group: groupSelection()
        case .ungroup: ungroupSelection()
        case .bringToFront: reorderSelection(toFront: true)
        case .sendToBack: reorderSelection(toFront: false)
        }
    }

    // MARK: Căn lề thông minh

    /// Hít `offset` để mép/tâm của khối đang kéo thẳng hàng với nút khác gần đó (≤ 6 pt màn hình).
    func snap(_ ids: Set<ObjectID>, offset: Point) -> (Point, [(Point, Point)]) {
        let moving = ids.compactMap { scene.frame(of: $0) }
        guard var box = moving.first else { return (offset, []) }
        for f in moving.dropFirst() { box = box.union(f) }
        box.origin += offset
        let tolerance = 6 / session.camera.zoom
        let view = session.camera.visibleRect(margin: 0)
        let others = scene.nodes.filter { !ids.contains($0.id) && $0.frame.intersects(view) }.map(\.frame)

        func xs(_ r: Rect) -> [Double] { [r.minX, r.midX, r.maxX] }
        func ys(_ r: Rect) -> [Double] { [r.minY, r.midY, r.maxY] }
        var bestX: (delta: Double, x: Double)?, bestY: (delta: Double, y: Double)?
        for o in others {
            for a in xs(box) { for b in xs(o) where abs(b - a) <= tolerance && abs(b - a) < abs(bestX?.delta ?? .infinity) { bestX = (b - a, b) } }
            for a in ys(box) { for b in ys(o) where abs(b - a) <= tolerance && abs(b - a) < abs(bestY?.delta ?? .infinity) { bestY = (b - a, b) } }
        }
        var out = offset
        if let bestX { out.x += bestX.delta; box.origin.x += bestX.delta }
        if let bestY { out.y += bestY.delta; box.origin.y += bestY.delta }

        // Vẽ đường qua mọi nút thẳng hàng với vị trí đã hít.
        var lines: [(Point, Point)] = []
        if let bestX {
            let hits = others.filter { xs($0).contains { abs($0 - bestX.x) < 0.01 } } + [box]
            let y0 = hits.map(\.minY).min()!, y1 = hits.map(\.maxY).max()!
            lines.append((Point(bestX.x, y0 - 12), Point(bestX.x, y1 + 12)))
        }
        if let bestY {
            let hits = others.filter { ys($0).contains { abs($0 - bestY.y) < 0.01 } } + [box]
            let x0 = hits.map(\.minX).min()!, x1 = hits.map(\.maxX).max()!
            lines.append((Point(x0 - 12, bestY.y), Point(x1 + 12, bestY.y)))
        }
        return (out, lines)
    }
}
