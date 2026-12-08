import Geometry
import NodalCore
import NodalCRDT
import RenderEngine

/// Chuyển `CanvasState` thành display list. Vị trí đang kéo (chưa thành op) áp ở đây.
enum SceneBuilder {
    struct Output {
        var list: DisplayList
        /// Chỉ số shape trong display list → đối tượng.
        var ids: [ObjectID]
    }

    static let accent = RGBA(hex: 0x2F6FEB)
    static let defaultFill: UInt32 = 0xDCEBFF

    static func build(_ state: CanvasState, selection: Set<ObjectID>,
                      dragOffset: Point = .zero, dragging: Set<ObjectID> = []) -> Output {
        var shapes: [ShapeItem] = [], ids: [ObjectID] = [], frames: [ObjectID: Rect] = [:]
        for id in state.liveObjects {
            guard let f = state.frame(of: id) else { continue }
            var rect = Rect(x: f.x, y: f.y, width: f.z, height: f.w)
            if dragging.contains(id) { rect.origin += dragOffset }
            frames[id] = rect

            let fill: UInt32 = if case let .int(v)? = state.value(.fill, of: id) { UInt32(truncatingIfNeeded: v) } else { defaultFill }
            let selected = selection.contains(id)
            let kind: ShapeKind = switch state.kind(of: id) {
            case .shape(stencil: "ellipse"): .ellipse
            case .shape(stencil: "diamond"): .diamond
            default: .roundedRect
            }
            shapes.append(ShapeItem(
                frame: rect, kind: kind, cornerRadius: 12, fill: RGBA(hex: fill),
                stroke: selected ? accent : RGBA(hex: 0x6B7280), strokeWidth: selected ? 3 : 1.5,
                label: state.title(of: id), fontSize: 15))
            ids.append(id)
        }

        // Cạnh cha → con của mindmap, vẽ từ mép phải cha tới mép trái con.
        var connectors: [ConnectorItem] = []
        for id in ids {
            guard let parent = state.effectiveParent(of: id), let from = frames[parent], let to = frames[id] else { continue }
            let start = Point(from.maxX, from.midY), end = Point(to.minX, to.midY)
            let midX = (start.x + end.x) / 2
            connectors.append(ConnectorItem(points: [start, Point(midX, start.y), Point(midX, end.y), end],
                                            color: RGBA(hex: 0x6B7280), width: 2, endArrow: false))
        }
        return Output(list: DisplayList(shapes: shapes, connectors: connectors), ids: ids)
    }
}
