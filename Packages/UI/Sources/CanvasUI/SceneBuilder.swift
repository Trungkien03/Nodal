import Geometry
import NodalCore
import NodalCRDT
import RenderEngine

/// Chuyển `CanvasState` thành display list.
///
/// Dựng đầy đủ khi state hoặc vùng chọn đổi (`rebuild`). Khi kéo, state không đổi nên chỉ sửa
/// frame của nút đang kéo và connector nối với chúng trên bản đã dựng (`applyingDrag`).
struct SceneBuilder {
    static let accent = RGBA(hex: 0x2F6FEB)
    static let defaultFill: UInt32 = 0xDCEBFF

    /// Chỉ số shape trong display list → đối tượng.
    private(set) var ids: [ObjectID] = []
    private(set) var list = DisplayList()
    private var index: [ObjectID: Int] = [:]
    /// Connector (chỉ số) → (cha, con).
    private var edges: [(parent: ObjectID, child: ObjectID)] = []
    private var edgesByObject: [ObjectID: [Int]] = [:]

    mutating func rebuild(_ state: CanvasState, selection: Set<ObjectID>) {
        var shapes: [ShapeItem] = []
        ids = []
        index = [:]
        for id in state.liveObjects {
            guard let f = state.frame(of: id) else { continue }
            let fill: UInt32 = if case let .int(v)? = state.value(.fill, of: id) { UInt32(truncatingIfNeeded: v) } else { Self.defaultFill }
            let selected = selection.contains(id)
            let kind: ShapeKind = switch state.kind(of: id) {
            case .shape(stencil: "ellipse"): .ellipse
            case .shape(stencil: "diamond"): .diamond
            default: .roundedRect
            }
            index[id] = shapes.count
            shapes.append(ShapeItem(
                frame: Rect(x: f.x, y: f.y, width: f.z, height: f.w), kind: kind, cornerRadius: 12,
                fill: RGBA(hex: fill), stroke: selected ? Self.accent : RGBA(hex: 0x6B7280),
                strokeWidth: selected ? 3 : 1.5, label: state.title(of: id), fontSize: 15))
            ids.append(id)
        }

        // Cạnh cha → con của mindmap.
        edges = []
        edgesByObject = [:]
        var connectors: [ConnectorItem] = []
        let parents = state.effectiveParents()
        for (c, child) in ids.enumerated() {
            guard let parent = parents[child], let p = index[parent] else { continue }
            let i = connectors.count
            edges.append((parent, child))
            edgesByObject[parent, default: []].append(i)
            edgesByObject[child, default: []].append(i)
            connectors.append(Self.connector(from: shapes[p].frame, to: shapes[c].frame))
        }
        list = DisplayList(shapes: shapes, connectors: connectors)
    }

    /// Bản sao display list với các nút `dragging` dời đi `offset`.
    func applyingDrag(_ offset: Point, to dragging: Set<ObjectID>) -> DisplayList {
        var out = list
        var touched = Set<Int>()
        for id in dragging {
            guard let i = index[id] else { continue }
            out.shapes[i].frame.origin += offset
            touched.formUnion(edgesByObject[id] ?? [])
        }
        for e in touched {
            guard let p = index[edges[e].parent], let c = index[edges[e].child] else { continue }
            out.connectors[e] = Self.connector(from: out.shapes[p].frame, to: out.shapes[c].frame)
        }
        return out
    }

    /// Chỉ số shape → ObjectID, cho hit-test.
    func object(at shapeIndex: Int) -> ObjectID? {
        ids.indices.contains(shapeIndex) ? ids[shapeIndex] : nil
    }

    private static func connector(from: Rect, to: Rect) -> ConnectorItem {
        let start = Point(from.maxX, from.midY), end = Point(to.minX, to.midY)
        let midX = (start.x + end.x) / 2
        return ConnectorItem(points: [start, Point(midX, start.y), Point(midX, end.y), end],
                             color: RGBA(hex: 0x6B7280), width: 2, endArrow: false)
    }
}
