import Foundation
import Geometry
import NodalCore
import NodalCRDT
import QuartzCore
import RenderEngine

extension CanvasEditor {
    /// Lớp phủ: khung chọn, tay nắm, cổng nối, đầu connector, connector đang kéo, khung kéo chọn,
    /// đường căn lề, huy hiệu bình luận, con trỏ người khác.
    /// Kích thước tính theo point màn hình (chia zoom) để không to nhỏ theo zoom.
    func updateOverlay() {
        updateOptionsAnchor()
        let px = 1 / session.camera.zoom
        let accent = RGBA(hex: Palette.accent)
        let coral = RGBA(hex: Palette.coral)
        let white = RGBA(hex: 0xFFFFFF)
        var shapes: [ShapeItem] = []
        var connectors: [ConnectorItem] = []

        func ring(_ f: Rect, color: RGBA, width: Double, inset: Double) {
            shapes.append(ShapeItem(frame: f.insetBy(dx: -inset * px, dy: -inset * px), cornerRadius: 6 * px,
                                    fill: .clear, stroke: color, strokeWidth: width * px))
        }
        func dot(_ p: Point, radius: Double, fill: RGBA, stroke: RGBA, square: Bool = false) {
            let r = radius * px
            shapes.append(ShapeItem(frame: Rect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r),
                                    kind: square ? .roundedRect : .ellipse, cornerRadius: 2 * px,
                                    fill: fill, stroke: stroke, strokeWidth: 1.5 * px))
        }

        // Đường căn lề (san hô, như nút nhấn trên icon).
        for (a, b) in guides {
            connectors.append(ConnectorItem(points: [a, b], color: coral, width: 1 * px, endArrow: false))
        }

        // Vùng chọn: nút có khung + 4 góc; connector có 2 đầu kéo được. Đối tượng khoá: khung xám, không tay nắm.
        let isMoving = if case .move? = gesture { true } else { false }
        let selectedNodes = selection.compactMap { id in liveFrame(of: id).map { (id, $0) } }
        for (id, f) in selectedNodes {
            ring(f, color: structure.isLocked(id) ? RGBA(hex: 0x9AA3B5) : accent, width: 1.5, inset: 3)
        }
        if selectedNodes.count == 1, let (id, f) = selectedNodes.first, !isMoving, !structure.isLocked(id) {
            for c in Corner.allCases { dot(c.point(on: f), radius: 4.5, fill: white, stroke: accent, square: true) }
        }
        if selection.count == 1, let e = selection.first, scene.isEdge(e), !structure.isLocked(e),
           let path = scene.path(of: e), let a = path.first, let b = path.last {
            dot(a, radius: 5, fill: white, stroke: accent)
            dot(b, radius: 5, fill: white, stroke: accent)
        }

        // Cổng nối của nút đang rê chuột (mờ dần vào).
        let fade = Float(Ease.outCubic((CACurrentMediaTime() - hoverStart) / Self.hoverDuration))
        if gesture == nil, let id = portOwner, let f = liveFrame(of: id), !structure.isLocked(id) {
            let alpha: Float = hovered == id ? max(fade, 0.01) : 1
            for side in Side.allCases {
                let hot = side == hoveredPort && hovered == id
                dot(side.point(on: f), radius: hot ? 6.5 : 4.5,
                    fill: hot ? accent.opacity(alpha) : white.opacity(alpha), stroke: accent.opacity(alpha))
            }
        }

        // Connector đang kéo ra (từ cổng, bằng công cụ đường nối, hoặc đang nối lại một đầu).
        func preview(from: SceneBuilder.EndGeometry, fromSide: Side?, to current: Point, target: ObjectID?) {
            var points: [Point]
            let start: Point
            switch from {
            case let .rect(r): start = (fromSide ?? CanvasEditor.nearestSide(of: r, to: current)).point(on: r)
            case let .point(p): start = p
            }
            if let target, let t = liveFrame(of: target) {
                ring(t, color: accent, width: 2.5, inset: 4)
                for s in Side.allCases { dot(s.point(on: t), radius: 4.5, fill: white, stroke: accent) }
                if case let .rect(r) = from {
                    points = SceneBuilder.router.route(from: r, to: t, obstacles: .init(scene.nodes.map(\.frame))).points
                } else {
                    points = SceneBuilder.direct(.orthogonal, from: from, to: .rect(t))
                }
            } else if let side = fromSide {
                // Gấp khúc: đi thẳng ra khỏi cạnh rồi rẽ tới con trỏ.
                points = side == .left || side == .right
                    ? [start, Point(current.x, start.y), current]
                    : [start, Point(start.x, current.y), current]
            } else {
                points = [start, current]
            }
            dot(start, radius: 4.5, fill: accent, stroke: accent)
            connectors.append(ConnectorItem(points: points, color: accent, width: 2.5 * px, endArrow: true, cornerRadius: 8))
        }
        switch gesture {
        case let .connect(from, side, current, target)?:
            let g: SceneBuilder.EndGeometry? = switch from {
            case let .node(id): liveFrame(of: id).map { .rect($0) }
            case let .point(p): .point(p)
            }
            if let g { preview(from: g, fromSide: side, to: current, target: target) }
        case let .reconnect(edge, source, current, target)?:
            // Đầu còn lại đứng yên; vẽ từ đó tới con trỏ.
            if let ends = scene.ends(of: edge) {
                let fixed = source ? ends.to : ends.from
                let g: SceneBuilder.EndGeometry? = switch fixed {
                case let .node(id): scene.frame(of: id).map { .rect($0) }
                case let .point(p): .point(p)
                }
                if let g { preview(from: g, fromSide: nil, to: current, target: target) }
            }
        default: break
        }

        // Khối đang vẽ bằng công cụ khối: bóng mờ của khối thật.
        if case let .create(stencil, start, current)? = gesture {
            let r = Rect.bounding([start, current])!
            if r.size.width * session.camera.zoom > 6, r.size.height * session.camera.zoom > 6 {
                let style = NodeStyle.of(stencil.kind)
                shapes.append(ShapeItem(frame: r, kind: style.kind, cornerRadius: min(style.cornerRadius, r.size.height / 2),
                                        fill: RGBA(hex: style.fill ?? 0xFFFFFF, alpha: 0.6), stroke: accent,
                                        strokeWidth: 1.5 * px))
            }
        }

        // Nét bút đang vẽ.
        if case let .ink(points)? = gesture, points.count >= 2 {
            connectors.append(ConnectorItem(points: points, color: RGBA(hex: penColor), width: penWidth, endArrow: false,
                                            cornerRadius: 4, onTop: true))
        }

        // Khung kéo chọn.
        if case let .marquee(start, current, _)? = gesture {
            let r = Rect.bounding([start, current])!
            shapes.append(ShapeItem(frame: r, cornerRadius: 0, fill: accent.opacity(0.08), stroke: accent.opacity(0.8),
                                    strokeWidth: 1 * px))
        }

        // Huy hiệu bình luận: bong bóng san hô ở góc trên phải của khối, có số bình luận.
        for (target, count) in commentBadges {
            guard let f = liveFrame(of: target) else { continue }
            let r = 10 * px
            var badge = ShapeItem(frame: Rect(x: f.maxX - r, y: f.minY - r * 1.2, width: 2 * r, height: 2 * r), kind: .ellipse,
                                  cornerRadius: 0, fill: coral, stroke: white, strokeWidth: 1.5 * px,
                                  label: "\(count)", fontSize: 11 * px, textColor: white)
            badge.bold = true
            shapes.append(badge)
        }

        // Huy hiệu mô tả: ô trắng có biểu tượng tài liệu ở góc dưới phải, bấm để mở ngăn kéo mô tả.
        for id in describedNodes {
            guard let f = liveFrame(of: id), f.size.width * session.camera.zoom > 40 else { continue }
            let c = descriptionBadgeCenter(f)
            let r = 9 * px
            let open = descriptionPanel == id
            var badge = ShapeItem(frame: Rect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), cornerRadius: 5 * px,
                                  fill: open ? accent : white, stroke: accent.opacity(open ? 1 : 0.55), strokeWidth: 1 * px)
            badge.icon = "text.alignleft"
            badge.iconColor = open ? white : accent
            badge.shadow = true
            shapes.append(badge)
        }

        // Con trỏ người khác: mũi tên màu riêng + tên.
        let page = currentPage ?? structure.firstPage
        for cursor in remoteCursors where cursor.page == page {
            let color = RGBA(hex: cursor.color)
            for id in cursor.selection { if let f = scene.frame(of: id) { ring(f, color: color, width: 2, inset: 5) } }
            let p = cursor.point
            var arrow = ShapeItem(frame: Rect(x: p.x - 1 * px, y: p.y - 2 * px, width: 13 * px, height: 18 * px),
                                  kind: .arrow, cornerRadius: 0, fill: color, stroke: white, strokeWidth: 1.5 * px)
            arrow.shadow = true
            shapes.append(arrow)
            let w = (Double(cursor.name.count) * 7 + 16) * px
            shapes.append(ShapeItem(frame: Rect(x: p.x + 10 * px, y: p.y + 16 * px, width: w, height: 20 * px),
                                    cornerRadius: 10 * px, fill: color, stroke: .clear, strokeWidth: 0,
                                    label: cursor.name, fontSize: 12 * px, textColor: white))
        }
        session.setOverlay(DisplayList(shapes: shapes, connectors: connectors))
    }

    /// Nút đang hiện cổng nối: nút dưới chuột, hoặc nút duy nhất đang chọn.
    var portOwner: ObjectID? {
        if let hovered { return hovered }
        if selection.count == 1, let id = selection.first, scene.frame(of: id) != nil { return id }
        return nil
    }

    /// Số bình luận chưa giải quyết theo khối trên trang đang xem.
    var commentBadges: [(ObjectID, Int)] {
        var counts: [ObjectID: Int] = [:]
        for c in structure.comments(on: currentPage) {
            if case .bool(true)? = state.value(.resolved, of: c) { continue }
            guard let t = structure.commentTarget(c), scene.frame(of: t) != nil else { continue }
            counts[t, default: 0] += 1 + structure.replies(to: c).count
        }
        return counts.sorted { $0.key.rawValue.uuidString < $1.key.rawValue.uuidString }.map { ($0.key, $0.value) }
    }
}
