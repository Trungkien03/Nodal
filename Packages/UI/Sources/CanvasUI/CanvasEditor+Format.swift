import Foundation
import Geometry
import NodalCore
import NodalCRDT
import RenderEngine

/// Kiểu quan hệ UML cho connector: nét + ký hiệu hai đầu theo chuẩn UML.
public enum UMLRelation: String, CaseIterable, Identifiable, Sendable {
    case association, directedAssociation, aggregation, composition, generalization, realization, dependency
    case syncMessage, asyncMessage, returnMessage, include, extend, transition

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .association: "Liên kết (Association)"
        case .directedAssociation: "Liên kết có hướng"
        case .aggregation: "Tập hợp (Aggregation)"
        case .composition: "Cấu thành (Composition)"
        case .generalization: "Tổng quát hoá / Kế thừa"
        case .realization: "Hiện thực hoá (Interface)"
        case .dependency: "Phụ thuộc (Dependency)"
        case .syncMessage: "Thông điệp đồng bộ"
        case .asyncMessage: "Thông điệp bất đồng bộ"
        case .returnMessage: "Giá trị trả về"
        case .include: "«include»"
        case .extend: "«extend»"
        case .transition: "Chuyển trạng thái"
        }
    }

    /// Nhóm hiển thị trong menu.
    public var section: String {
        switch self {
        case .association, .directedAssociation, .aggregation, .composition, .generalization, .realization, .dependency:
            "Biểu đồ lớp"
        case .syncMessage, .asyncMessage, .returnMessage: "Biểu đồ tuần tự"
        case .include, .extend, .transition: "Ca sử dụng & trạng thái"
        }
    }

    /// (nét, đầu nguồn, đầu đích, nhãn mặc định).
    var look: (dash: String, start: ConnectorMarker, end: ConnectorMarker, label: String?) {
        switch self {
        case .association: ("solid", .none, .none, nil)
        case .directedAssociation: ("solid", .none, .openArrow, nil)
        case .aggregation: ("solid", .diamond, .none, nil)
        case .composition: ("solid", .filledDiamond, .none, nil)
        case .generalization: ("solid", .none, .triangle, nil)
        case .realization: ("dashed", .none, .triangle, nil)
        case .dependency: ("dashed", .none, .openArrow, nil)
        case .syncMessage: ("solid", .none, .arrow, nil)
        case .asyncMessage: ("solid", .none, .openArrow, nil)
        case .returnMessage: ("dashed", .none, .openArrow, nil)
        case .include: ("dashed", .none, .openArrow, "«include»")
        case .extend: ("dashed", .none, .openArrow, "«extend»")
        case .transition: ("solid", .none, .openArrow, nil)
        }
    }

    /// Quan hệ khớp với kiểu hiện tại của connector (nếu có).
    static func matching(dash: String, start: String, end: String) -> UMLRelation? {
        allCases.first { $0.look.dash == dash && $0.look.start.rawValue == start && $0.look.end.rawValue == end }
    }
}

extension ConnectorMarker {
    public var title: String {
        switch self {
        case .none: "Không"
        case .arrow: "Mũi tên đặc"
        case .openArrow: "Mũi tên hở"
        case .triangle: "Tam giác rỗng"
        case .diamond: "Kim cương rỗng"
        case .filledDiamond: "Kim cương đặc"
        case .circle: "Tròn rỗng"
        case .filledCircle: "Tròn đặc"
        case .socket: "Socket (nửa vòng)"
        case .crowsFoot: "Chân chim (nhiều)"
        case .one: "Vạch (một)"
        }
    }
}

extension CanvasEditor {
    /// Trường kiểu được chép bằng "Sao chép định dạng".
    static let formatFields: [Field] = [.fill, .stroke, .strokeWidth, .fontSize, .bold, .italic, .underline, .textColor,
                                        .textAlign, .shadow, .cornerRadius, .dash, .lineStyle, .startMarker, .endMarker,
                                        .startArrow, .endArrow]

    var selectedEdges: Set<ObjectID> {
        selection.filter { state.kind(of: $0) == .edge && !structure.isLocked($0) }
    }

    /// Đặt kiểu quan hệ UML cho connector đang chọn (một bước undo).
    public func applyRelation(_ relation: UMLRelation) {
        let ids = selectedEdges
        guard !ids.isEmpty else { return }
        let look = relation.look
        var commands: [any Command] = [
            SetStyle(ids: ids, field: .dash, value: .string(look.dash), name: ""),
            SetStyle(ids: ids, field: .startMarker, value: .string(look.start.rawValue), name: ""),
            SetStyle(ids: ids, field: .endMarker, value: .string(look.end.rawValue), name: ""),
        ]
        if let label = look.label {
            let unlabeled = ids.filter { (state.title(of: $0) ?? "").isEmpty }
            if !unlabeled.isEmpty { commands.append(SetStyle(ids: unlabeled, field: .title, value: .string(label), name: "")) }
        }
        run(Batch(commands: commands, name: relation.title))
    }

    public func setMarker(start: Bool, _ marker: ConnectorMarker) {
        let ids = selectedEdges
        guard !ids.isEmpty else { return }
        run(SetStyle(ids: ids, field: start ? .startMarker : .endMarker, value: .string(marker.rawValue),
                     name: start ? "Đổi đầu nguồn" : "Đổi đầu đích"))
    }

    /// Đảo chiều connector đang chọn (nguồn ↔ đích, ký hiệu đi theo đầu của nó).
    public func reverseSelectedEdges() {
        var commands: [any Command] = []
        for id in selectedEdges {
            guard let ends = scene.ends(of: id) else { continue }
            let look = SceneBuilder.look(of: id, in: state, selected: false)
            commands.append(SetEdgeEnd(edge: id, source: true, end: ends.to))
            commands.append(SetEdgeEnd(edge: id, source: false, end: ends.from))
            commands.append(SetStyle(ids: [id], field: .startMarker, value: .string(look.endMarker.rawValue), name: ""))
            commands.append(SetStyle(ids: [id], field: .endMarker, value: .string(look.startMarker.rawValue), name: ""))
        }
        guard !commands.isEmpty else { return }
        run(Batch(commands: commands, name: "Đảo chiều"))
    }

    public func toggleStyle(_ field: Field, current: Bool, name: String) {
        setStyle(field, .bool(!current), name: name)
    }

    // MARK: Sao chép định dạng (cọ định dạng)

    /// Lấy định dạng của khối/connector đang chọn; lần nhấp kế tiếp vào đối tượng khác sẽ áp định dạng đó.
    public func copyFormat() {
        guard let source = selection.first(where: { state.isLive($0) }) else { return }
        var brush: [Field: FieldValue] = [:]
        for f in Self.formatFields {
            if let v = state.value(f, of: source) { brush[f] = v }
        }
        formatBrush = FormatBrush(fields: brush, fromEdge: state.kind(of: source) == .edge)
    }

    /// Áp định dạng đang cầm lên `ids` (connector chỉ nhận trường của connector và ngược lại).
    func applyFormat(_ brush: FormatBrush, to ids: Set<ObjectID>) {
        let edgeOnly: Set<Field> = [.dash, .lineStyle, .startMarker, .endMarker, .startArrow, .endArrow]
        var commands: [any Command] = []
        for id in ids where !structure.isLocked(id) {
            let isEdge = state.kind(of: id) == .edge
            for (field, value) in brush.fields {
                if isEdge, !edgeOnly.contains(field), field != .stroke, field != .strokeWidth { continue }
                if !isEdge, edgeOnly.contains(field) { continue }
                commands.append(SetStyle(ids: [id], field: field, value: value, name: ""))
            }
        }
        guard !commands.isEmpty else { return }
        run(Batch(commands: commands, name: "Dán định dạng"))
    }

    // MARK: Biểu đồ tuần tự

    /// Điểm neo của thông điệp trên đường đời / thanh kích hoạt ở cao độ `y` (nil nếu không phải khối tuần tự).
    func sequenceAnchor(_ id: ObjectID, y: Double, towardX x: Double?) -> Point? {
        guard let stencil = Stencil(state.kind(of: id)), stencil == .lifeline || stencil == .activation,
              let f = scene.frame(of: id) else { return nil }
        let top = stencil == .lifeline ? min(f.minY + 48, f.maxY) : f.minY
        let yy = min(max(y, top), f.maxY)
        if stencil == .activation {
            return Point((x ?? f.maxX) < f.midX ? f.minX : f.maxX, yy)
        }
        return Point(f.midX, yy)
    }
}

/// Định dạng đang "cầm" để dán sang đối tượng khác.
public struct FormatBrush: Equatable, Sendable {
    var fields: [Field: FieldValue]
    var fromEdge: Bool
}
