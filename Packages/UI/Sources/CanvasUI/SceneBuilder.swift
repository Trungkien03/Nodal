import Geometry
import LayoutEngine
import NodalCore
import NodalCRDT
import RenderEngine

/// Chuyển `CanvasState` thành display list.
///
/// Dựng đầy đủ khi state hoặc vùng chọn đổi (`rebuild`). Khi kéo/đổi kích thước, state không đổi
/// nên chỉ sửa frame của nút đang chạm, chi tiết trang trí của nó và connector nối với nó trên bản
/// đã dựng (`applying`).
///
/// Mỗi nút có một shape chính và có thể thêm shape phụ (đầu bảng, dòng chữ…) nằm ngay sau nó.
/// Connector: cạnh cha → con của mindmap, và đối tượng `.edge` của sơ đồ (vuông góc né nút,
/// thẳng hoặc cong; mỗi đầu gắn vào nút hoặc là một điểm tự do). Nhãn connector là shape cuối danh sách.
struct SceneBuilder {
    static let accent = RGBA(hex: Palette.accent)
    static let edgeColor = RGBA(hex: Palette.slate)
    static let treeColor = RGBA(hex: 0x9DB4E8)
    static let router = OrthogonalRouter()

    private(set) var list = DisplayList()
    /// Chủ của từng shape (nút; hoặc connector với nhãn).
    private(set) var owners: [ObjectID] = []
    /// Nút theo z-order.
    private(set) var ids: [ObjectID] = []
    /// Nút → shape chính, và dải shape phụ ngay sau.
    private var index: [ObjectID: Int] = [:]
    private var decor: [ObjectID: Range<Int>] = [:]
    private var info: [ObjectID: NodeInfo] = [:]

    private var edges: [EdgeRec] = []
    private var edgesByObject: [ObjectID: [Int]] = [:]
    private var edgeIndex: [ObjectID: Int] = [:]
    private var labelIndex: [ObjectID: Int] = [:]
    /// Nét vẽ tay: điểm chuẩn hoá và connector tương ứng.
    private var inks: [ObjectID: [Double]] = [:]
    private var inkConnector: [ObjectID: Int] = [:]

    enum LineStyle: String, CaseIterable, Sendable {
        case orthogonal, straight, curved
    }

    enum DashStyle: String, CaseIterable, Sendable {
        case solid, dashed, dotted
    }

    struct EdgeLook {
        var line: LineStyle = .orthogonal
        var color: RGBA = SceneBuilder.edgeColor
        var width: Double = 2
        var endMarker: ConnectorMarker = .arrow
        var startMarker: ConnectorMarker = .none
        var dash: DashStyle = .solid
        var selected = false

        func item(_ points: [Point]) -> ConnectorItem {
            let w = selected ? max(width, 2) + 1 : width
            let (dash, gap): (Double, Double) = switch self.dash {
            case .solid: (0, 0)
            case .dashed: (w * 4, w * 3)
            case .dotted: (0.01, w * 2.2)
            }
            return ConnectorItem(points: points, color: selected ? SceneBuilder.accent : color, width: w,
                                 cornerRadius: line == .orthogonal ? 8 : 0, dash: dash, gap: gap,
                                 startMarker: startMarker, endMarker: endMarker)
        }
    }

    /// Một đầu connector: gắn vào nút hoặc điểm tự do.
    enum End: Equatable {
        case node(ObjectID)
        case point(Point)
    }

    private struct EdgeRec {
        var from: End
        var to: End
        var tree: Bool
        var edge: ObjectID?
        var look: EdgeLook
        var label: String?
    }

    private struct NodeInfo {
        var style: NodeStyle
        var stencil: Stencil?
        var title: String?
        var body: String
        var stroke: RGBA
        var fontSize: Double
        var text: TextLook
        var fill: UInt32?
    }

    // MARK: Dựng

    /// - objects: đối tượng của trang đang xem, theo z-order (đã lọc lớp ẩn).
    mutating func rebuild(_ state: CanvasState, objects: [ObjectID]? = nil, selection: Set<ObjectID>, editing: ObjectID? = nil,
                          editingBody: Bool = false) {
        let objects = objects ?? state.liveObjects
        var shapes: [ShapeItem] = []
        owners = []; ids = []; index = [:]; decor = [:]; info = [:]
        inks = [:]; inkConnector = [:]
        var inkItems: [(ObjectID, ConnectorItem)] = []
        for id in objects {
            guard let f = state.frame(of: id) else { continue }
            let frame = Rect(x: f.x, y: f.y, width: f.z, height: f.w)
            index[id] = shapes.count
            ids.append(id)
            owners.append(id)
            if state.kind(of: id) == .ink {
                // Shape vô hình để chọn/kéo; nét thật là connector vẽ trên cùng.
                shapes.append(ShapeItem(frame: frame, cornerRadius: 0, fill: .clear, stroke: .clear, strokeWidth: 0))
                let pts: [Double] = if case let .doubles(v)? = state.value(.points, of: id) { v } else { [] }
                let color = Self.color(.stroke, of: id, in: state) ?? Palette.ink
                let width = Self.number(.strokeWidth, of: id, in: state) ?? 3
                inks[id] = pts
                inkItems.append((id, ConnectorItem(points: Self.inkPoints(pts, in: frame), color: RGBA(hex: color), width: width,
                                                   endArrow: false, cornerRadius: 4, onTop: true)))
                continue
            }
            let kind = state.kind(of: id)
            let style = NodeStyle.of(kind)
            let stencil = Stencil(kind)
            let fill = Self.color(.fill, of: id, in: state) ?? style.fill
            let stroke = Self.color(.stroke, of: id, in: state).map { RGBA(hex: $0) } ?? style.stroke
            let fontSize = Self.number(.fontSize, of: id, in: state) ?? style.fontSize
            let title = id == editing && !editingBody ? nil : state.title(of: id)
            let text = TextLook(of: id, in: state, style: style, fill: fill)
            let radius = Self.number(.cornerRadius, of: id, in: state) ?? style.cornerRadius
            var item = ShapeItem(
                frame: frame, kind: style.kind, cornerRadius: min(radius, f.w / 2),
                fill: fill.map { RGBA(hex: $0) } ?? .clear, stroke: stroke,
                strokeWidth: Self.number(.strokeWidth, of: id, in: state) ?? style.strokeWidth,
                label: style.table == nil && !style.headerLabel ? title.map { (style.stereotype.map { "«\($0)»\n" } ?? "") + $0 } : nil,
                fontSize: fontSize, textColor: text.color,
                shadow: (Self.flag(.shadow, of: id, in: state) ?? style.shadow) && fill != nil,
                labelAtTop: style.labelAtTop, behindConnectors: style.labelAtTop || style.behind)
            item.textAlign = text.align
            item.bold = text.bold
            item.italic = text.italic
            item.underline = text.underline
            item.icon = style.icon
            item.iconColor = RGBA(hex: style.iconColor)
            shapes.append(item)
            let node = NodeInfo(style: style, stencil: stencil, title: title,
                                body: (style.table != nil || style.headerLabel) && !(id == editing && editingBody)
                                    ? state.text(.body, of: id) : "", stroke: stroke,
                                fontSize: fontSize, text: text, fill: fill)
            let extra = Decorations.make(style, stencil: stencil, frame: frame, title: node.title, body: node.body,
                                         stroke: stroke, fontSize: fontSize, text: text, fill: fill)
            if !extra.isEmpty {
                info[id] = node
                decor[id] = shapes.count ..< shapes.count + extra.count
                shapes += extra
                owners += Array(repeating: id, count: extra.count)
            }
        }

        // Cạnh cha → con của mindmap.
        edges = []; edgesByObject = [:]; edgeIndex = [:]; labelIndex = [:]
        var connectors: [ConnectorItem] = []
        let parents = state.effectiveParents()
        // Cặp nút đã có connector thật: không vẽ thêm cạnh cây (tránh hai đường giữa cùng hai nút).
        var linked = Set<[ObjectID]>()
        for id in objects where state.kind(of: id) == .edge {
            if case let .object(a?)? = state.value(.source, of: id), case let .object(b?)? = state.value(.target, of: id) {
                linked.insert([a, b]); linked.insert([b, a])
            }
        }
        for child in ids {
            guard let parent = parents[child], let p = index[parent], let c = index[child], !linked.contains([parent, child])
            else { continue }
            add(EdgeRec(from: .node(parent), to: .node(child), tree: true, edge: nil, look: EdgeLook()), at: connectors.count)
            connectors.append(Self.treeConnector(from: shapes[p].frame, to: shapes[c].frame))
        }

        // Connector của sơ đồ.
        var requests: [(source: Int, target: Int, connector: Int)] = []
        for id in objects where state.kind(of: id) == .edge {
            guard let from = Self.end(.source, .sourcePoint, of: id, in: state, nodes: index),
                  let to = Self.end(.target, .targetPoint, of: id, in: state, nodes: index), from != to
            else { continue }
            let look = Self.look(of: id, in: state, selected: selection.contains(id))
            let label = id == editing ? nil : state.title(of: id).flatMap { $0.isEmpty ? nil : $0 }
            let c = connectors.count
            add(EdgeRec(from: from, to: to, tree: false, edge: id, look: look, label: label), at: c)
            if look.line == .orthogonal, case let .node(s) = from, case let .node(t) = to, let si = index[s], let ti = index[t],
               Self.blocks(shapes[si]), Self.blocks(shapes[ti]) {
                requests.append((si, ti, c))
                connectors.append(ConnectorItem(points: []))
            } else {
                connectors.append(look.item(Self.direct(look.line, from: geometry(from, shapes), to: geometry(to, shapes))))
            }
        }
        if !requests.isEmpty {
            let routes = Self.router.routeAll(requests.map { ($0.source, $0.target) }, in: .init(Self.obstacles(shapes)))
            for (r, route) in zip(requests, routes) { connectors[r.connector] = edges[r.connector].look.item(route.points) }
        }
        for (id, item) in inkItems {
            inkConnector[id] = connectors.count
            connectors.append(item)
        }

        // Nhãn connector (trên cùng).
        for (c, e) in edges.enumerated() {
            guard let id = e.edge, let label = e.label else { continue }
            labelIndex[id] = shapes.count
            shapes.append(Self.labelShape(label, on: connectors[c].points))
            owners.append(id)
        }
        list = DisplayList(shapes: shapes, connectors: connectors)
    }

    private mutating func add(_ e: EdgeRec, at i: Int) {
        edges.append(e)
        if let id = e.edge { edgeIndex[id] = i }
        if case let .node(a) = e.from { edgesByObject[a, default: []].append(i) }
        if case let .node(b) = e.to { edgesByObject[b, default: []].append(i) }
    }

    private func geometry(_ end: End, _ shapes: [ShapeItem]) -> EndGeometry {
        switch end {
        case let .node(id): .rect(shapes[index[id]!].frame)
        case let .point(p): .point(p)
        }
    }

    // MARK: Bản tạm (kéo, đổi kích thước, hoạt ảnh)

    /// Bản sao display list với các nút `dragging` dời đi `offset`.
    func applyingDrag(_ offset: Point, to dragging: Set<ObjectID>) -> DisplayList {
        var frames: [ObjectID: Rect] = [:]
        for id in dragging {
            guard let f = frame(of: id) else { continue }
            frames[id] = Rect(origin: f.origin + offset, size: f.size)
        }
        return applying(frames)
    }

    /// Bản sao display list với frame tạm của vài nút, đầu tự do của vài connector dời đi `shift`,
    /// và hoạt ảnh xuất hiện.
    func applying(_ frames: [ObjectID: Rect], shift: (edges: Set<ObjectID>, offset: Point)? = nil,
                  scales: [ObjectID: (scale: Double, alpha: Float)] = [:]) -> DisplayList {
        var out = list
        var touched = Set<Int>()
        for (id, f) in frames {
            guard let i = index[id] else { continue }
            out.shapes[i].frame = f
            touched.formUnion(edgesByObject[id] ?? [])
            if let c = inkConnector[id], let pts = inks[id] { out.connectors[c].points = Self.inkPoints(pts, in: f) }
            if let range = decor[id], let n = info[id] {
                let extra = Decorations.make(n.style, stencil: n.stencil, frame: f, title: n.title, body: n.body,
                                             stroke: n.stroke, fontSize: n.fontSize, text: n.text, fill: n.fill)
                for (k, item) in zip(range, extra) { out.shapes[k] = item }
            }
        }
        if let shift { for id in shift.edges { if let c = edgeIndex[id] { touched.insert(c) } } }

        func endGeometry(_ end: End, edge: ObjectID?) -> EndGeometry {
            switch end {
            case let .node(id): return .rect(out.shapes[index[id]!].frame)
            case let .point(p):
                if let shift, let edge, shift.edges.contains(edge) { return .point(p + shift.offset) }
                return .point(p)
            }
        }
        // Chỉ định tuyến lại connector chạm tới (tiêu chí S4: ≤ 16 ms/frame).
        var routed: [(connector: Int, request: (source: Int, target: Int))] = []
        for e in touched {
            let rec = edges[e]
            if rec.tree {
                guard case let .node(a) = rec.from, case let .node(b) = rec.to, let p = index[a], let c = index[b] else { continue }
                out.connectors[e] = Self.treeConnector(from: out.shapes[p].frame, to: out.shapes[c].frame)
            } else if rec.look.line == .orthogonal, case let .node(a) = rec.from, case let .node(b) = rec.to,
                      let p = index[a], let c = index[b], Self.blocks(out.shapes[p]), Self.blocks(out.shapes[c]) {
                routed.append((e, (p, c)))
            } else {
                out.connectors[e] = rec.look.item(Self.direct(rec.look.line, from: endGeometry(rec.from, edge: rec.edge),
                                                              to: endGeometry(rec.to, edge: rec.edge)))
            }
        }
        if !routed.isEmpty {
            let routes = Self.router.routeAll(routed.map(\.request), in: .init(Self.obstacles(out.shapes)))
            for (k, r) in zip(routed, routes) { out.connectors[k.connector] = edges[k.connector].look.item(r.points) }
        }
        for e in touched {
            guard let id = edges[e].edge, let l = labelIndex[id], let text = edges[e].label else { continue }
            out.shapes[l] = Self.labelShape(text, on: out.connectors[e].points)
        }
        // Pop-in: phóng từ tâm, mờ dần vào. Chữ phóng theo.
        for (id, a) in scales {
            guard let i = index[id] else { continue }
            let range = i ..< (decor[id]?.upperBound ?? i + 1)
            let c = out.shapes[i].frame.center
            for k in range {
                var s = out.shapes[k]
                let o = s.frame.origin - c
                s.frame = Rect(x: c.x + o.x * a.scale, y: c.y + o.y * a.scale,
                               width: s.frame.size.width * a.scale, height: s.frame.size.height * a.scale)
                s.fontSize *= a.scale
                s.fill = s.fill.opacity(a.alpha)
                s.stroke = s.stroke.opacity(a.alpha)
                s.textColor = s.textColor.opacity(a.alpha)
                s.iconColor = s.iconColor.opacity(a.alpha)
                if a.alpha < 0.6 { s.shadow = false }
                out.shapes[k] = s
            }
            for e in edgesByObject[id] ?? [] { out.connectors[e].color = out.connectors[e].color.opacity(a.alpha) }
        }
        return out
    }

    // MARK: Truy vấn

    /// Chỉ số shape → chủ (nút, hoặc connector nếu là nhãn của nó).
    func object(at shapeIndex: Int) -> ObjectID? {
        owners.indices.contains(shapeIndex) ? owners[shapeIndex] : nil
    }

    func frame(of id: ObjectID) -> Rect? {
        index[id].map { list.shapes[$0].frame }
    }

    func isEdge(_ id: ObjectID) -> Bool { edgeIndex[id] != nil }

    /// Điểm đường đi hiện tại của connector.
    func path(of edge: ObjectID) -> [Point]? {
        edgeIndex[edge].map { list.connectors[$0].points }
    }

    func ends(of edge: ObjectID) -> (from: End, to: End)? {
        edgeIndex[edge].map { (edges[$0].from, edges[$0].to) }
    }

    /// Khung nhãn của connector (hoặc ô quanh điểm giữa nếu chưa có nhãn), để sửa tại chỗ.
    func labelFrame(of edge: ObjectID) -> Rect? {
        if let l = labelIndex[edge] { return list.shapes[l].frame }
        guard let pts = path(of: edge) else { return nil }
        let m = Self.midpoint(pts)
        return Rect(x: m.x - 60, y: m.y - 14, width: 120, height: 28)
    }

    /// Mọi nút cùng frame, theo z-order.
    var nodes: [(id: ObjectID, frame: Rect)] {
        ids.map { ($0, list.shapes[index[$0]!].frame) }
    }

    /// Connector của sơ đồ trên trang, kèm khung bao.
    var diagramEdges: [(id: ObjectID, bounds: Rect)] {
        edges.enumerated().compactMap { c, e in
            guard let id = e.edge, let b = Rect.bounding(list.connectors[c].points) else { return nil }
            return (id, b)
        }
    }

    /// Cạnh cây (cha → con, chưa thành connector thật) gần `p` nhất.
    func treeLink(near p: Point, tolerance: Double) -> (parent: ObjectID, child: ObjectID)? {
        var best: (parent: ObjectID, child: ObjectID, d: Double)?
        for (i, e) in edges.enumerated() where e.tree {
            guard case let .node(a) = e.from, case let .node(b) = e.to else { continue }
            let pts = list.connectors[i].points
            for (u, v) in zip(pts, pts.dropFirst()) {
                let d = Self.distance(p, u, v)
                if d <= tolerance, d < (best?.d ?? .infinity) { best = (a, b, d) }
            }
        }
        return best.map { ($0.parent, $0.child) }
    }

    /// Connector của sơ đồ gần `p` nhất trong phạm vi `tolerance` (đơn vị thế giới).
    func edge(near p: Point, tolerance: Double) -> ObjectID? {
        var best: (id: ObjectID, d: Double)?
        for (i, e) in edges.enumerated() {
            guard let id = e.edge else { continue }
            let pts = list.connectors[i].points
            for (a, b) in zip(pts, pts.dropFirst()) {
                let d = Self.distance(p, a, b)
                if d <= tolerance, d < (best?.d ?? .infinity) { best = (id, d) }
            }
        }
        return best?.id
    }

    // MARK: Hình học

    enum EndGeometry {
        case rect(Rect)
        case point(Point)

        var center: Point {
            switch self {
            case let .rect(r): r.center
            case let .point(p): p
            }
        }
    }

    static func end(_ object: Field, _ point: Field, of id: ObjectID, in state: CanvasState, nodes: [ObjectID: Int]) -> End? {
        if case let .object(o?)? = state.value(object, of: id), nodes[o] != nil, state.isLive(o) { return .node(o) }
        if case let .doubles(v)? = state.value(point, of: id), v.count >= 2 { return .point(Point(v[0], v[1])) }
        return nil
    }

    static func look(of id: ObjectID, in state: CanvasState, selected: Bool) -> EdgeLook {
        var look = EdgeLook(selected: selected)
        if case let .string(v)? = state.value(.lineStyle, of: id) { look.line = LineStyle(rawValue: v) ?? .orthogonal }
        if case let .string(v)? = state.value(.dash, of: id) { look.dash = DashStyle(rawValue: v) ?? .solid }
        if case let .bool(v)? = state.value(.endArrow, of: id) { look.endMarker = v ? .arrow : .none }
        if case let .bool(v)? = state.value(.startArrow, of: id) { look.startMarker = v ? .arrow : .none }
        if case let .string(v)? = state.value(.endMarker, of: id), let m = ConnectorMarker(rawValue: v) { look.endMarker = m }
        if case let .string(v)? = state.value(.startMarker, of: id), let m = ConnectorMarker(rawValue: v) { look.startMarker = m }
        if let c = color(.stroke, of: id, in: state) { look.color = RGBA(hex: c) }
        if let w = number(.strokeWidth, of: id, in: state) { look.width = w }
        return look
    }

    /// Nét vẽ tay (shape vô hình), vùng chứa và shape phụ không phải vật cản của connector.
    private static func obstacles(_ shapes: [ShapeItem]) -> [Rect] {
        shapes.map { blocks($0) ? $0.frame : Rect(x: -1e9, y: -1e9, width: 0, height: 0) }
    }

    /// Shape là vật cản của bộ định tuyến (và đầu nối định tuyến được). Vùng chứa, nút triển khai, đường đời
    /// và shape vô hình thì không: connector tới chúng đi đường gấp khúc trực tiếp.
    static func blocks(_ s: ShapeItem) -> Bool {
        !(s.behindConnectors || (s.strokeWidth == 0 && s.fill.a == 0 && s.icon == nil && s.textAlign != .below))
    }

    static func inkPoints(_ normalized: [Double], in f: Rect) -> [Point] {
        stride(from: 0, to: normalized.count - 1, by: 2).map {
            Point(f.minX + normalized[$0] * f.size.width, f.minY + normalized[$0 + 1] * f.size.height)
        }
    }

    static func color(_ field: Field, of id: ObjectID, in state: CanvasState) -> UInt32? {
        if case let .int(v)? = state.value(field, of: id) { return UInt32(truncatingIfNeeded: v) }
        return nil
    }

    static func flag(_ field: Field, of id: ObjectID, in state: CanvasState) -> Bool? {
        if case let .bool(v)? = state.value(field, of: id) { return v }
        return nil
    }

    static func number(_ field: Field, of id: ObjectID, in state: CanvasState) -> Double? {
        switch state.value(field, of: id) {
        case let .double(v)?: v
        case let .int(v)?: Double(v)
        default: nil
        }
    }

    /// Đường không cần định tuyến: thẳng, cong, hoặc gấp khúc khi có đầu tự do.
    static func direct(_ line: LineStyle, from a: EndGeometry, to b: EndGeometry) -> [Point] {
        let d = b.center - a.center
        let sizeA: Size = if case let .rect(r) = a { r.size } else { Size(width: 0, height: 0) }
        let sizeB: Size = if case let .rect(r) = b { r.size } else { Size(width: 0, height: 0) }
        let horizontal = abs(d.x) / max(sizeA.width + sizeB.width, 1) >= abs(d.y) / max(sizeA.height + sizeB.height, 1)
        let (sa, sb): (Side, Side) = horizontal ? (d.x >= 0 ? (.right, .left) : (.left, .right))
                                                : (d.y >= 0 ? (.bottom, .top) : (.top, .bottom))
        func anchor(_ g: EndGeometry, _ side: Side) -> Point {
            switch g {
            case let .rect(r): side.point(on: r)
            case let .point(p): p
            }
        }
        let p0 = anchor(a, sa), p3 = anchor(b, sb)
        switch line {
        case .straight:
            return [p0, p3]
        case .curved:
            let span = p3 - p0, k = max(40, (span * span).sum().squareRoot() * 0.4)
            let p1 = p0 + sa.direction * k, p2 = p3 + sb.direction * k
            return (0 ... 24).map { i in
                let t = Double(i) / 24, u = 1 - t
                return p0 * (u * u * u) + p1 * (3 * u * u * t) + p2 * (3 * u * t * t) + p3 * (t * t * t)
            }
        case .orthogonal:
            // Gấp khúc chữ Z theo trục chính (có đầu tự do nên không cần né).
            let pts = horizontal
                ? [p0, Point((p0.x + p3.x) / 2, p0.y), Point((p0.x + p3.x) / 2, p3.y), p3]
                : [p0, Point(p0.x, (p0.y + p3.y) / 2), Point(p3.x, (p0.y + p3.y) / 2), p3]
            return pts.enumerated().filter { i, p in i == 0 || (p - pts[i - 1]).squaredLength > 1e-6 }.map(\.element)
        }
    }

    /// Điểm nằm giữa đường (theo chiều dài).
    static func midpoint(_ pts: [Point]) -> Point {
        guard pts.count >= 2 else { return pts.first ?? .zero }
        let lengths = zip(pts, pts.dropFirst()).map { ($1 - $0).squaredLength.squareRoot() }
        var remaining = lengths.reduce(0, +) / 2
        for (k, l) in lengths.enumerated() {
            if remaining <= l, l > 0 { return pts[k] + (pts[k + 1] - pts[k]) * (remaining / l) }
            remaining -= l
        }
        return pts[pts.count - 1]
    }

    /// Nhãn connector: viên nền trắng giữa đường.
    static func labelShape(_ text: String, on points: [Point]) -> ShapeItem {
        let m = midpoint(points)
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let longest = lines.map(\.count).max() ?? 0
        let w = Double(longest) * 7.4 + 18, h = Double(lines.count) * 17 + 8
        return ShapeItem(frame: Rect(x: m.x - w / 2, y: m.y - h / 2, width: w, height: h), cornerRadius: 7,
                         fill: RGBA(hex: 0xFFFFFF), stroke: RGBA(hex: 0xD6E4FF), strokeWidth: 1,
                         label: text, fontSize: 13, textColor: RGBA(hex: Palette.ink))
    }

    static func distance(_ p: Point, _ a: Point, _ b: Point) -> Double {
        let ab = b - a, ap = p - a
        let len2 = (ab * ab).sum()
        let t = len2 > 0 ? min(max((ap * ab).sum() / len2, 0), 1) : 0
        let q = a + ab * t - p
        return (q * q).sum().squareRoot()
    }

    private static func treeConnector(from: Rect, to: Rect) -> ConnectorItem {
        // Nhánh bên trái gốc (sơ đồ tư duy hai phía) đi từ mép trái sang mép phải.
        let leftward = to.midX < from.midX
        let start = Point(leftward ? from.minX : from.maxX, from.midY), end = Point(leftward ? to.maxX : to.minX, to.midY)
        let midX = (start.x + end.x) / 2
        return ConnectorItem(points: [start, Point(midX, start.y), Point(midX, end.y), end],
                             color: treeColor, width: 2, endArrow: false, cornerRadius: 12)
    }
}

/// Định dạng chữ của một khối: mặc định theo loại khối, ghi đè bằng trường style của đối tượng.
struct TextLook: Equatable {
    var color: RGBA
    var bold: Bool
    var italic: Bool
    var underline: Bool
    var align: ShapeItem.TextAlign
    /// Người dùng đã chọn màu chữ (giữ nguyên cả trên dải tiêu đề màu).
    var customColor: Bool

    init(of id: ObjectID, in state: CanvasState, style: NodeStyle, fill: UInt32?) {
        let custom = SceneBuilder.color(.textColor, of: id, in: state)
        customColor = custom != nil
        color = RGBA(hex: custom ?? Palette.text(on: style.textAlign == .below ? 0xFFFFFF : fill ?? 0xFFFFFF))
        bold = SceneBuilder.flag(.bold, of: id, in: state) ?? style.bold
        italic = SceneBuilder.flag(.italic, of: id, in: state) ?? style.italic
        underline = SceneBuilder.flag(.underline, of: id, in: state) ?? style.underline
        align = style.textAlign
        if style.textAlign == .center || style.textAlign == .left || style.textAlign == .right,
           case let .string(a)? = state.value(.textAlign, of: id) {
            align = switch a {
            case "left": .left
            case "right": .right
            default: .center
            }
        }
    }
}

extension Point {
    var squaredLength: Double { (self * self).sum() }
}
