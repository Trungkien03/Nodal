import CoreGraphics
import Foundation
import Geometry
import NodalCore
import NodalCRDT
import RenderEngine

/// Yêu cầu mở menu tuỳ chọn tại một điểm (toạ độ view).
public struct OptionsMenuRequest: Equatable, Sendable {
    /// Đối tượng được nhấp (nil = chỗ trống).
    public var target: ObjectID?
    public var point: CGPoint
    /// Điểm thế giới (để "thêm hình tại đây").
    public var world: Point
    let serial = UUID()
}

/// Một dòng thêm nhanh vào phần thân (thuộc tính, phương thức, hành động…).
public struct BodyAddition: Identifiable, Sendable {
    public var title: String
    public var systemImage: String
    var section: Int
    var line: String
    public var id: String { title }
}

extension CanvasEditor {
    // MARK: Sửa tại chỗ theo vùng

    /// Khối có phần thân sửa được ngay trên hình (bảng lớp/ERD, CRC, trạng thái, khung alt…).
    func hasBody(_ id: ObjectID) -> Bool {
        let style = NodeStyle.of(state.kind(of: id))
        return state.kind(of: id) != .edge && (style.table != nil || style.headerLabel) && Stencil(state.kind(of: id)) != .lifeline
    }

    /// Vùng chữ (thế giới) của tiêu đề hoặc phần thân, để đặt ô nhập đúng chỗ chữ đang hiện.
    func editRegion(of id: ObjectID, body: Bool) -> Rect? {
        guard let f = liveFrame(of: id) else { return scene.labelFrame(of: id) }
        let kind = state.kind(of: id)
        let style = NodeStyle.of(kind)
        let fontSize = SceneBuilder.number(.fontSize, of: id, in: state) ?? style.fontSize
        if style.table != nil || style.headerLabel {
            let header: Double
            if style.table != nil {
                let heading = (style.stereotype.map { "«\($0)»\n" } ?? "") + (state.title(of: id) ?? "")
                header = min(Decorations.headerHeight(heading, fontSize: fontSize), f.size.height)
            } else {
                header = min(Stencil(kind) == .lifeline ? 48 : fontSize * 1.3 + 16, f.size.height)
            }
            return body
                ? Rect(x: f.minX, y: f.minY + header, width: f.size.width, height: max(f.maxY - f.minY - header, fontSize * 1.6 + 10))
                : Rect(x: f.minX, y: f.minY, width: f.size.width, height: header)
        }
        if style.textAlign == .below {
            let lines = Double(max((state.title(of: id) ?? "").split(whereSeparator: \.isNewline).count, 1))
            return Rect(x: f.minX - 50, y: f.maxY + 2, width: f.size.width + 100, height: lines * fontSize * 1.35 + 12)
        }
        if style.labelAtTop {
            return Rect(x: f.minX, y: f.minY, width: f.size.width, height: fontSize * 2.4 + 16)
        }
        return f
    }

    /// Nhấp vào phần thân (dưới dải tiêu đề) thì sửa thân.
    func editsBody(_ id: ObjectID, at p: Point) -> Bool {
        guard hasBody(id), let header = editRegion(of: id, body: false) else { return false }
        return p.y > header.maxY
    }

    /// Cách đặt ô nhập tại chỗ: khung (view), nhiều dòng, căn trái.
    public struct InlineLayout {
        public var frame: CGRect
        public var multiline: Bool
        public var leading: Bool
        public var below: Bool
    }

    public func inlineLayout(of id: ObjectID) -> InlineLayout? {
        let body = editing == id && editingBody
        guard let r = editRegion(of: id, body: body) else { return nil }
        let a = session.camera.worldToView(r.origin), b = session.camera.worldToView(Point(r.maxX, r.maxY))
        let style = NodeStyle.of(state.kind(of: id))
        let align = TextLook(of: id, in: state, style: style, fill: nil).align
        return InlineLayout(frame: CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y), multiline: body,
                            leading: body || (state.kind(of: id) != .edge && align == .left), below: style.textAlign == .below)
    }

    /// Nội dung đang sửa (thân hoặc tiêu đề).
    public func editingText(of id: ObjectID) -> String {
        if let seed = editingSeed { return seed }
        return editing == id && editingBody ? state.text(.body, of: id) : state.title(of: id) ?? ""
    }

    // MARK: Thêm thông tin vào phần thân

    /// Những gì thêm nhanh được vào thân của khối (theo loại khối).
    public func bodyAdditions(for id: ObjectID) -> [BodyAddition] {
        switch Stencil(state.kind(of: id)) {
        case .umlClass?, .umlAbstract?:
            [BodyAddition(title: "Thêm thuộc tính", systemImage: "plus.square", section: 0, line: "- thuocTinh: Kieu"),
             BodyAddition(title: "Thêm phương thức", systemImage: "function", section: 1, line: "+ phuongThuc(): void")]
        case .umlInterface?:
            [BodyAddition(title: "Thêm phương thức", systemImage: "function", section: 0, line: "+ phuongThuc(): void")]
        case .umlEnum?:
            [BodyAddition(title: "Thêm giá trị", systemImage: "list.bullet", section: 0, line: "GIA_TRI")]
        case .entity?:
            [BodyAddition(title: "Thêm cột", systemImage: "tablecells", section: 0, line: "cot: kieu")]
        case .crc?:
            [BodyAddition(title: "Thêm trách nhiệm", systemImage: "checklist", section: 0, line: "Trách nhiệm mới"),
             BodyAddition(title: "Thêm lớp cộng tác", systemImage: "person.2", section: 1, line: "LopCongTac")]
        case .umlState?:
            [BodyAddition(title: "Thêm entry", systemImage: "arrow.right.to.line", section: 0, line: "entry / hanhDong()"),
             BodyAddition(title: "Thêm do", systemImage: "arrow.triangle.2.circlepath", section: 0, line: "do / hanhDong()"),
             BodyAddition(title: "Thêm exit", systemImage: "arrow.left.to.line", section: 0, line: "exit / hanhDong()")]
        case .fragment?:
            [BodyAddition(title: "Đặt điều kiện", systemImage: "questionmark.diamond", section: 0, line: "[dieuKien]")]
        default: []
        }
    }

    /// Thêm một dòng vào ngăn `section` của thân, nới khung cho vừa, rồi mở sửa thân ngay trên hình.
    public func add(_ addition: BodyAddition, to id: ObjectID) {
        let old = state.text(.body, of: id)
        var sections = old.isEmpty ? [] : Decorations.sections(old)
        while sections.count <= addition.section { sections.append("") }
        sections[addition.section] = sections[addition.section].isEmpty ? addition.line
            : sections[addition.section] + "\n" + addition.line
        let text = sections.joined(separator: "\n--\n")
        var commands: [any Command] = [EditText(id, field: .body, from: old, to: text)]
        if let stencil = Stencil(state.kind(of: id)), let f = state.frame(of: id),
           let fit = Decorations.fittedHeight(stencil, title: state.title(of: id) ?? "", body: text), fit > f.w {
            commands.append(SetFrames([id: [f.x, f.y, f.z, fit]], name: addition.title))
        }
        run(Batch(commands: commands, name: addition.title))
        selection = [id]
        optionsMenu = nil
        Task { @MainActor [weak self] in
            // Đợi state mới (thân đã có dòng mới) rồi mở ô sửa thân.
            for _ in 0 ..< 200 {
                guard let self else { return }
                if self.state.text(.body, of: id) == text { break }
                try? await Task.sleep(for: .milliseconds(5))
            }
            self?.beginEditing(id, body: true)
        }
    }

    // MARK: Menu tuỳ chọn

    /// Chuột phải: chọn đối tượng dưới con trỏ (nếu chưa chọn) rồi mở menu tuỳ chọn tại đó.
    public func secondaryClick(at p: Point) {
        commitEditing()
        var target: ObjectID?
        switch hit(p) {
        case let .node(id)?, let .edge(id)?, let .corner(id, _)?, let .port(id, _)?, let .edgeEnd(id, _)?, let .badge(id)?,
             let .description(id)?:
            target = id
        case let .treeLink(parent, child)?:
            let link = LinkTree(parent: parent, child: child)
            run(link)
            target = link.edge
        case nil:
            target = nil
        }
        if let target {
            if !selection.contains(target) { selection = expandGroups([target]) }
        } else {
            selection = []
        }
        rebuild()
        let v = session.camera.worldToView(p)
        optionsMenu = OptionsMenuRequest(target: target, point: CGPoint(x: v.x, y: v.y), world: p)
    }

    /// Nút "…" cạnh vùng chọn: mở cùng menu tuỳ chọn.
    public func showOptionsForSelection() {
        guard let anchor = optionsAnchor, let target = selection.first else { return }
        commitEditing()
        let world = session.camera.viewToWorld(Point(anchor.x, anchor.y))
        optionsMenu = OptionsMenuRequest(target: target, point: anchor, world: world)
    }

    /// Khung bao vùng chọn (thế giới), kể cả vị trí tạm khi đang kéo.
    var selectionBounds: Rect? {
        var box: Rect?
        for id in selection {
            let r = liveFrame(of: id) ?? scene.path(of: id).flatMap(Rect.bounding)
            guard let r else { continue }
            box = box.map { $0.union(r) } ?? r
        }
        return box
    }

    func updateOptionsAnchor() {
        let anchor: CGPoint?
        if editing == nil, gesture == nil, tool == .select, let box = selectionBounds {
            let v = session.camera.worldToView(Point(box.maxX, box.minY))
            anchor = CGPoint(x: v.x + 18, y: v.y - 18)
        } else {
            anchor = nil
        }
        if anchor != optionsAnchor { optionsAnchor = anchor }
    }

    /// Đặt kiểu đường cho connector đang chọn.
    public func setLineStyle(_ style: String) {
        setStyle(.lineStyle, .string(style), name: "Đổi kiểu đường")
    }

    /// Thêm chữ tự do tại điểm thế giới và mở sửa ngay.
    public func addText(at p: Point) {
        place(.text, at: p)
        if let id = selection.first { editing = id; editingDraft = nil; editingBody = false }
        rebuild()
    }

    /// Thêm hình (loại vừa dùng) tại điểm thế giới.
    public func addShape(_ stencil: Stencil? = nil, at p: Point) {
        place(stencil ?? lastStencil, at: p)
        rebuild()
    }
}
