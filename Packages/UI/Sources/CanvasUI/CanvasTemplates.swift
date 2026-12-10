import Foundation
import Geometry
import ImageIO
import NodalCore
import NodalCRDT
import RenderEngine

/// Mẫu canvas: điểm bắt đầu khi tạo canvas mới hoặc khi canvas còn trống.
public struct CanvasTemplate: Identifiable, Hashable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case blank, flowchart, mindmap, orgChart, swimlane, cloudArchitecture, brainstorm, kanban
        case umlClass, erd, bpmn, network
    }

    public let kind: Kind
    public var id: String { kind.rawValue }

    public init(kind: Kind) { self.kind = kind }

    public static let all = Kind.allCases.map(CanvasTemplate.init(kind:))

    public var title: String {
        switch kind {
        case .blank: "Canvas trống"
        case .flowchart: "Lưu đồ quy trình"
        case .mindmap: "Sơ đồ tư duy"
        case .orgChart: "Sơ đồ tổ chức"
        case .swimlane: "Quy trình liên phòng ban"
        case .cloudArchitecture: "Kiến trúc cloud"
        case .brainstorm: "Động não nhóm"
        case .kanban: "Bảng công việc"
        case .umlClass: "Sơ đồ lớp UML"
        case .erd: "Sơ đồ thực thể (ERD)"
        case .bpmn: "Quy trình BPMN"
        case .network: "Sơ đồ mạng"
        }
    }

    public var subtitle: String {
        switch kind {
        case .blank: "Bắt đầu từ đầu với thanh công cụ"
        case .flowchart: "Bắt đầu, bước, điều kiện, kết thúc"
        case .mindmap: "Chủ đề trung tâm và các nhánh"
        case .orgChart: "Cấp bậc, phòng ban, nhóm"
        case .swimlane: "Các làn theo người phụ trách"
        case .cloudArchitecture: "Người dùng, cân bằng tải, máy chủ, dữ liệu"
        case .brainstorm: "Ghi chú dán theo chủ đề"
        case .kanban: "Cần làm · Đang làm · Xong"
        case .umlClass: "Lớp, thuộc tính, phương thức, kế thừa"
        case .erd: "Bảng, cột, khoá và quan hệ"
        case .bpmn: "Sự kiện, tác vụ, cổng, luồng"
        case .network: "Người dùng, tường lửa, máy chủ, dữ liệu"
        }
    }

    public var symbol: String {
        switch kind {
        case .blank: "plus"
        case .flowchart: "arrow.triangle.branch"
        case .mindmap: "brain.head.profile"
        case .orgChart: "person.3.sequence"
        case .swimlane: "rectangle.split.1x2"
        case .cloudArchitecture: "cloud"
        case .brainstorm: "note.text"
        case .kanban: "rectangle.split.3x1"
        case .umlClass: "square.stack.3d.up"
        case .erd: "tablecells"
        case .bpmn: "point.3.connected.trianglepath.dotted"
        case .network: "network"
        }
    }

    /// Lệnh dựng nội dung mẫu, căn quanh `origin`.
    public func command(at origin: Point = .zero) -> some Command {
        ApplyTemplate(template: self, origin: origin)
    }

    /// State chỉ chứa nội dung mẫu (cho ảnh xem trước và test).
    public func previewState() -> CanvasState {
        let canvas = CanvasID()
        var state = CanvasState(canvas: canvas)
        var b = OperationBuilder(canvas: canvas, clock: HybridLogicalClock(replica: ReplicaID()), now: 1)
        try? command().makeOperations(on: state, into: &b)
        state.apply(b.operations)
        return state
    }

    // MARK: Nội dung

    fileprivate func build(_ t: inout TemplateBuilder) {
        switch kind {
        case .blank:
            break

        case .flowchart:
            let start = t.node(.terminator, "Bắt đầu", at: Point(0, -300))
            let receive = t.node(.process, "Nhận yêu cầu", at: Point(0, -170))
            let check = t.node(.decision, "Hợp lệ?", at: Point(0, -20))
            let fix = t.node(.process, "Bổ sung thông tin", at: Point(-260, -20))
            let handle = t.node(.process, "Xử lý yêu cầu", at: Point(0, 140))
            let record = t.node(.data, "Lưu hồ sơ", at: Point(260, 140))
            let end = t.node(.terminator, "Kết thúc", at: Point(0, 280))
            t.edge(start, receive)
            t.edge(receive, check)
            t.edge(check, handle)
            t.edge(check, fix)
            t.edge(fix, receive)
            t.edge(handle, record, line: "straight")
            t.edge(handle, end)

        case .mindmap:
            let root = t.mind("Chủ đề trung tâm", at: Point(0, 0), size: Size(width: 220, height: 64), fill: Palette.accent)
            let branches: [(String, [String], UInt32)] = [
                ("Mục tiêu", ["Ngắn hạn", "Dài hạn"], 0xEEF4FF),
                ("Ý tưởng", ["Ý tưởng A", "Ý tưởng B"], 0xFFE7DF),
                ("Rủi ro", ["Thời gian", "Ngân sách"], 0xFFF4C2),
                ("Việc cần làm", ["Nghiên cứu", "Phác thảo"], 0xE3F7EA),
            ]
            for (i, (title, kids, fill)) in branches.enumerated() {
                let left = i % 2 == 1
                let y = Double(i / 2) * 220 - 110
                let x: Double = left ? -300 : 300
                let branch = t.mind(title, at: Point(x, y), fill: fill, parent: root)
                for (k, kid) in kids.enumerated() {
                    t.mind(kid, at: Point(left ? x - 260 : x + 260, y - 40 + Double(k) * 80),
                           size: Size(width: 150, height: 48), fill: 0xFFFFFF, parent: branch)
                }
            }

        case .orgChart:
            let ceo = t.node(.process, "Giám đốc", at: Point(0, -220), fill: Palette.indigo)
            let heads = [("Kinh doanh", -380.0), ("Kỹ thuật", 0), ("Vận hành", 380)]
            for (name, x) in heads {
                let head = t.node(.process, "Trưởng phòng \(name)", at: Point(x, -60), size: Size(width: 200, height: 64), fill: 0xD6E4FF)
                t.edge(ceo, head, arrow: false)
                for (k, team) in ["Nhóm 1", "Nhóm 2"].enumerated() {
                    let member = t.node(.process, "\(name) · \(team)", at: Point(x - 95 + Double(k) * 190, 100),
                                        size: Size(width: 170, height: 56))
                    t.edge(head, member, arrow: false)
                }
            }

        case .swimlane:
            let lanes = ["Khách hàng", "Bán hàng", "Kho vận"]
            for (i, lane) in lanes.enumerated() {
                t.node(.container, lane, at: Point(0, Double(i) * 190 - 190), size: Size(width: 1100, height: 170))
            }
            let order = t.node(.terminator, "Đặt hàng", at: Point(-360, -180))
            let confirm = t.node(.process, "Xác nhận đơn", at: Point(-120, 10))
            let stock = t.node(.decision, "Còn hàng?", at: Point(130, 200))
            let ship = t.node(.process, "Giao hàng", at: Point(380, 200))
            let receive = t.node(.terminator, "Nhận hàng", at: Point(380, -180))
            let notify = t.node(.process, "Báo hết hàng", at: Point(130, 10))
            t.edge(order, confirm)
            t.edge(confirm, stock)
            t.edge(stock, ship)
            t.edge(stock, notify)
            t.edge(ship, receive)

        case .cloudArchitecture:
            t.node(.container, "Mạng riêng (VPC)", at: Point(130, 20), size: Size(width: 760, height: 470))
            t.node(.container, "Vùng máy chủ ứng dụng", at: Point(60, -10), size: Size(width: 260, height: 300), fill: 0xFFFFFF)
            let users = t.node(.ellipse, "Người dùng", at: Point(-520, -10), size: Size(width: 140, height: 80))
            let cdn = t.node(.rectangle, "CDN", at: Point(-330, -10), size: Size(width: 120, height: 64))
            let lb = t.node(.process, "Cân bằng tải", at: Point(-140, -10), size: Size(width: 140, height: 64), fill: 0xD6E4FF)
            let app1 = t.node(.process, "Máy chủ app 1", at: Point(60, -80), size: Size(width: 160, height: 60))
            let app2 = t.node(.process, "Máy chủ app 2", at: Point(60, 60), size: Size(width: 160, height: 60))
            let cache = t.node(.rectangle, "Bộ nhớ đệm", at: Point(330, -120), size: Size(width: 140, height: 60), fill: 0xFFE7DF)
            let db = t.node(.data, "Cơ sở dữ liệu", at: Point(330, 10), size: Size(width: 170, height: 64), fill: 0xEEF4FF)
            let queue = t.node(.rectangle, "Hàng đợi", at: Point(330, 150), size: Size(width: 140, height: 56), fill: 0xFFF4C2)
            let worker = t.node(.process, "Tiến trình nền", at: Point(60, 210), size: Size(width: 160, height: 56))
            t.edge(users, cdn)
            t.edge(cdn, lb)
            t.edge(lb, app1)
            t.edge(lb, app2)
            t.edge(app1, cache)
            t.edge(app1, db)
            t.edge(app2, db)
            t.edge(app2, queue)
            t.edge(queue, worker)

        case .brainstorm:
            t.node(.text, "Chủ đề: cải thiện trải nghiệm khách hàng", at: Point(0, -260),
                   size: Size(width: 520, height: 48), fontSize: 24)
            let colors: [UInt32] = [0xFFF4C2, 0xFFE7DF, 0xD6E4FF, 0xE3F7EA]
            let ideas = ["Rút ngắn thời gian chờ", "Chat trực tuyến", "Ứng dụng di động", "Chương trình thành viên",
                         "Khảo sát sau mua", "Giao hàng nhanh", "Hướng dẫn bằng video", "Ưu đãi sinh nhật"]
            for (i, idea) in ideas.enumerated() {
                t.node(.note, idea, at: Point(Double(i % 4) * 190 - 285, Double(i / 4) * 170 - 100),
                       size: Size(width: 160, height: 140), fill: colors[i % 4])
            }

        case .kanban:
            let columns: [(String, [String])] = [
                ("Cần làm", ["Viết đặc tả", "Thiết kế màn hình", "Chuẩn bị dữ liệu"]),
                ("Đang làm", ["Dựng nguyên mẫu", "Kiểm thử nội bộ"]),
                ("Xong", ["Họp khởi động"]),
            ]
            for (i, (title, cards)) in columns.enumerated() {
                let x = Double(i) * 300 - 300
                t.node(.container, title, at: Point(x, 40), size: Size(width: 270, height: 520))
                for (k, card) in cards.enumerated() {
                    t.node(.note, card, at: Point(x, -130 + Double(k) * 110), size: Size(width: 230, height: 90),
                           fill: [0xFFFFFF, 0xFFF4C2, 0xE3F7EA][i])
                }
            }

        case .umlClass:
            let base = t.node(.umlClass, "TaiKhoan", at: Point(0, -200), size: Size(width: 220, height: 150),
                              body: "- id: UUID\n- email: String\n--\n+ dangNhap(): Bool\n+ doiMatKhau()")
            let customer = t.node(.umlClass, "KhachHang", at: Point(-220, 60), size: Size(width: 220, height: 130),
                                  body: "- diaChi: String\n--\n+ datHang(): DonHang")
            let staff = t.node(.umlClass, "NhanVien", at: Point(220, 60), size: Size(width: 220, height: 130),
                               body: "- phongBan: String\n--\n+ duyetDon(d: DonHang)")
            let order = t.node(.umlClass, "DonHang", at: Point(-220, 300), size: Size(width: 220, height: 130),
                               body: "- ma: String\n- tong: Decimal\n--\n+ thanhToan()")
            t.edge(customer, base, line: "straight")
            t.edge(staff, base, line: "straight")
            t.edge(customer, order, arrow: false, label: "1 .. *")
            t.edge(staff, order, dash: "dashed", label: "duyệt")

        case .erd:
            let users = t.node(.entity, "nguoi_dung", at: Point(-300, -60), size: Size(width: 220, height: 150),
                               body: "id  uuid  PK\nemail  text\nten  text\ntao_luc  timestamp")
            let orders = t.node(.entity, "don_hang", at: Point(60, -60), size: Size(width: 220, height: 150),
                                body: "id  uuid  PK\nnguoi_dung_id  uuid  FK\ntong  numeric\ntrang_thai  text")
            let items = t.node(.entity, "dong_hang", at: Point(60, 200), size: Size(width: 220, height: 130),
                               body: "id  uuid  PK\ndon_hang_id  uuid  FK\nsan_pham_id  uuid  FK\nso_luong  int")
            let products = t.node(.entity, "san_pham", at: Point(420, 200), size: Size(width: 220, height: 130),
                                  body: "id  uuid  PK\nten  text\ngia  numeric")
            t.edge(users, orders, label: "1 — n")
            t.edge(orders, items, label: "1 — n")
            t.edge(products, items, label: "1 — n")

        case .bpmn:
            t.node(.container, "Bộ phận bán hàng", at: Point(160, 0), size: Size(width: 1180, height: 300))
            let start = t.node(.bpmnStart, "Nhận đơn", at: Point(-340, 0))
            let check = t.node(.bpmnTask, "Kiểm tra đơn", at: Point(-180, 0))
            let gate = t.node(.bpmnExclusive, "", at: Point(-10, 0))
            let approve = t.node(.bpmnTask, "Xác nhận đơn", at: Point(150, -80))
            let reject = t.node(.bpmnTask, "Từ chối", at: Point(150, 80))
            let split = t.node(.bpmnParallel, "", at: Point(310, -80))
            let invoice = t.node(.bpmnTask, "Xuất hoá đơn", at: Point(460, -120))
            let ship = t.node(.bpmnTask, "Giao hàng", at: Point(460, -20))
            let end = t.node(.bpmnEnd, "Hoàn tất", at: Point(640, -80))
            let cancelled = t.node(.bpmnEnd, "Đã huỷ", at: Point(320, 80))
            t.edge(start, check)
            t.edge(check, gate)
            t.edge(gate, approve, label: "Hợp lệ")
            t.edge(gate, reject, label: "Không")
            t.edge(approve, split)
            t.edge(split, invoice)
            t.edge(split, ship)
            t.edge(invoice, end)
            t.edge(ship, end)
            t.edge(reject, cancelled)

        case .network:
            t.node(.container, "Trung tâm dữ liệu", at: Point(260, 0), size: Size(width: 660, height: 440))
            let users = t.node(.users, "Người dùng", at: Point(-470, -110))
            let phone = t.node(.mobile, "Ứng dụng di động", at: Point(-470, 110))
            let internet = t.node(.internet, "Internet", at: Point(-280, 0))
            let firewall = t.node(.firewall, "Tường lửa", at: Point(-60, 0))
            let lb = t.node(.loadBalancer, "Cân bằng tải", at: Point(110, 0))
            let web1 = t.node(.server, "Web 1", at: Point(290, -110))
            let web2 = t.node(.server, "Web 2", at: Point(290, 110))
            let db = t.node(.database, "CSDL chính", at: Point(470, -110))
            let cache = t.node(.cache, "Bộ nhớ đệm", at: Point(470, 110))
            t.edge(users, internet, line: "curved")
            t.edge(phone, internet, line: "curved")
            t.edge(internet, firewall)
            t.edge(firewall, lb)
            t.edge(lb, web1)
            t.edge(lb, web2)
            t.edge(web1, db)
            t.edge(web2, db, line: "straight")
            t.edge(web2, cache, dash: "dashed")
        }
    }
}

/// Ghi op cho nội dung mẫu (nút và connector trong cùng một lệnh, nên không dùng CreateNode/CreateEdge
/// vốn kiểm tra đối tượng đã có trong state).
struct TemplateBuilder {
    var b: OperationBuilder
    var key: String?
    let origin: Point

    @discardableResult
    mutating func node(_ stencil: Stencil, _ title: String, at center: Point, size: Size? = nil,
                       fill: UInt32? = nil, fontSize: Double? = nil, body: String? = nil) -> ObjectID {
        let id = add(stencil.kind, title, at: center, size: size ?? stencil.size, fill: fill, fontSize: fontSize, parent: nil)
        if let body, let op = TextCRDT().makeInsert(body, at: 0, replica: b.replica, nextSeq: 0) {
            b.text(id, .body, op)
        }
        return id
    }

    @discardableResult
    mutating func mind(_ title: String, at center: Point, size: Size = Size(width: 180, height: 56),
                       fill: UInt32? = nil, parent: ObjectID? = nil) -> ObjectID {
        add(.mindmapNode, title, at: center, size: size, fill: fill, fontSize: nil, parent: parent)
    }

    private mutating func add(_ kind: ObjectKind, _ title: String, at center: Point, size: Size,
                              fill: UInt32?, fontSize: Double?, parent: ObjectID?) -> ObjectID {
        let id = ObjectID()
        let c = center + origin
        b.create(id, kind)
        b.set(id, .frame, .doubles([c.x - size.width / 2, c.y - size.height / 2, size.width, size.height]))
        b.set(id, .title, .string(title))
        nextKey(id)
        if let fill { b.set(id, .fill, .int(Int64(fill))) }
        if let fontSize { b.set(id, .fontSize, .double(fontSize)) }
        if let parent { b.set(id, .parent, .object(parent)) }
        return id
    }

    mutating func edge(_ source: ObjectID, _ target: ObjectID, line: String? = nil, arrow: Bool = true,
                       dash: String? = nil, label: String? = nil) {
        let id = ObjectID()
        b.create(id, .edge)
        if let dash { b.set(id, .dash, .string(dash)) }
        if let label { b.set(id, .title, .string(label)) }
        b.set(id, .source, .object(source))
        b.set(id, .target, .object(target))
        nextKey(id)
        if let line { b.set(id, .lineStyle, .string(line)) }
        if !arrow { b.set(id, .endArrow, .bool(false)) }
    }

    private mutating func nextKey(_ id: ObjectID) {
        key = FractionalIndex.between(key, nil, jitter: b.replica.jitter)
        b.set(id, .orderKey, .string(key!))
    }
}

struct ApplyTemplate: Command {
    var template: CanvasTemplate
    var origin: Point
    var name: String { "Dùng mẫu “\(template.title)”" }

    func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        var t = TemplateBuilder(b: b, key: state.liveObjects.last.map(state.orderKey(of:)), origin: origin)
        template.build(&t)
        b = t.b
    }
}

/// Ảnh xem trước của mẫu (vẽ bằng cùng SceneBuilder như canvas thật), dựng một lần rồi giữ lại.
@MainActor
public enum TemplateThumbnails {
    private static var cache: [CanvasTemplate.Kind: CGImage] = [:]

    public static func image(for template: CanvasTemplate) -> CGImage? {
        if let hit = cache[template.kind] { return hit }
        guard template.kind != .blank else { return nil }
        var scene = SceneBuilder()
        scene.rebuild(template.previewState(), selection: [])
        guard let data = DisplayListExport.png(scene.list, scale: 0.7),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        cache[template.kind] = image
        return image
    }
}
