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
        case crc, useCase, sequence, stateMachine, mvc
        case observer, mediator, composite, factoryMethod, adapter, decorator
        case componentDeployment, packages, fourPlusOne
        case iosStaffRoadmap, flutterRoadmap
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
        case .crc: "Thẻ CRC từ User Story"
        case .useCase: "Biểu đồ ca sử dụng"
        case .sequence: "Biểu đồ tuần tự"
        case .stateMachine: "Biểu đồ trạng thái"
        case .mvc: "MVC · Entity–Boundary–Control"
        case .observer: "Observer"
        case .mediator: "Mediator"
        case .composite: "Composite"
        case .factoryMethod: "Factory Method"
        case .adapter: "Adapter"
        case .decorator: "Decorator"
        case .componentDeployment: "Thành phần & triển khai"
        case .packages: "Biểu đồ gói"
        case .fourPlusOne: "Mô hình 4+1 View (Kruchten)"
        case .iosStaffRoadmap: "Lộ trình iOS → Staff Engineer"
        case .flutterRoadmap: "Lộ trình React Native → Flutter"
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
        case .crc: "Danh từ → lớp, động từ → trách nhiệm"
        case .useCase: "Tác nhân, ca sử dụng, «include» / «extend»"
        case .sequence: "Đường đời, kích hoạt, thông điệp, alt"
        case .stateMachine: "Trạng thái, entry/exit, chuyển trạng thái"
        case .mvc: "Model · View · Controller và Observer"
        case .iosStaffRoadmap: "12 tháng · kiến trúc & system design · mô tả Markdown"
        case .flutterRoadmap: "16 tuần · Dart, rendering, native, production · mô tả Markdown"
        case .observer: "Subject thông báo cho các Observer"
        case .mediator: "Trung gian điều phối các Colleague"
        case .composite: "Cây Leaf / Composite dùng chung giao diện"
        case .factoryMethod: "Lớp con quyết định đối tượng được tạo"
        case .adapter: "Chuyển giao diện Adaptee thành Target"
        case .decorator: "Xếp chồng hành vi lúc chạy"
        case .componentDeployment: "Ball/socket, nút, artifact, «manifest»"
        case .packages: "Gói, phần tử public/private, «import»"
        case .fourPlusOne: "Logical · Process · Development · Physical + Scenarios"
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
        case .crc: "rectangle.split.2x1"
        case .useCase: "person.crop.circle.badge.checkmark"
        case .sequence: "arrow.left.arrow.right"
        case .stateMachine: "circle.circle"
        case .mvc: "square.3.layers.3d"
        case .observer: "dot.radiowaves.left.and.right"
        case .mediator: "point.3.filled.connected.trianglepath.dotted"
        case .composite: "list.bullet.indent"
        case .factoryMethod: "hammer"
        case .adapter: "powerplug"
        case .decorator: "square.stack"
        case .componentDeployment: "server.rack"
        case .packages: "folder"
        case .fourPlusOne: "square.grid.2x2"
        case .iosStaffRoadmap: "map"
        case .flutterRoadmap: "arrow.triangle.branch"
        }
    }

    /// Nhóm trong bộ sưu tập mẫu.
    public var category: String {
        switch kind {
        case .blank, .flowchart, .mindmap, .orgChart, .swimlane, .brainstorm, .kanban: "Cơ bản"
        case .crc, .umlClass, .useCase, .sequence, .stateMachine, .mvc: "Thiết kế hướng đối tượng (UML)"
        case .observer, .mediator, .composite, .factoryMethod, .adapter, .decorator: "Mẫu thiết kế (GoF)"
        case .componentDeployment, .packages, .fourPlusOne, .cloudArchitecture, .network: "Kiến trúc phần mềm"
        case .erd, .bpmn: "Dữ liệu & quy trình"
        case .iosStaffRoadmap, .flutterRoadmap: "Lộ trình & kế hoạch"
        }
    }

    public static let categories = ["Lộ trình & kế hoạch", "Thiết kế hướng đối tượng (UML)", "Mẫu thiết kế (GoF)", "Kiến trúc phần mềm",
                                    "Cơ bản", "Dữ liệu & quy trình"]

    /// Từ khoá tìm kiếm (tên, mô tả, nhóm).
    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty || [title, subtitle, category].contains { $0.lowercased().contains(q) }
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

        case .iosStaffRoadmap:
            t.iosStaffRoadmap()

        case .flutterRoadmap:
            t.flutterRoadmap()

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
            let account = t.node(.umlAbstract, "TaiKhoan", at: Point(-120, -250), size: Size(width: 230, height: 160),
                                 body: "# id: UUID\n# email: String\n--\n+ dangNhap(): Bool\n+ doiMatKhau()")
            let pay = t.node(.umlInterface, "IThanhToan", at: Point(340, -250), size: Size(width: 220, height: 96),
                             body: "+ thanhToan(soTien): Bool")
            let customer = t.node(.umlClass, "KhachHang", at: Point(-300, 20), size: Size(width: 220, height: 120),
                                  body: "- diaChi: String\n--\n+ datHang(): DonHang")
            let staff = t.node(.umlClass, "NhanVien", at: Point(60, 20), size: Size(width: 220, height: 120),
                               body: "- phongBan: String\n--\n+ duyetDon(d: DonHang)")
            let card = t.node(.umlClass, "TheNganHang", at: Point(340, 20), size: Size(width: 200, height: 110),
                              body: "- soThe: String\n--\n+ thanhToan(soTien): Bool")
            let order = t.node(.umlClass, "DonHang", at: Point(-300, 290), size: Size(width: 220, height: 130),
                               body: "- ma: String\n- tong: Decimal\n--\n+ themDong(d)\n+ thanhToan(p: IThanhToan)")
            let line = t.node(.umlClass, "DongHang", at: Point(60, 290), size: Size(width: 200, height: 110),
                              body: "- soLuong: Int\n--\n+ thanhTien(): Decimal")
            t.edge(customer, account, relation: .generalization)
            t.edge(staff, account, relation: .generalization)
            t.edge(card, pay, relation: .realization)
            t.edge(customer, order, relation: .directedAssociation, label: "đặt  1..*")
            t.edge(order, line, relation: .composition, label: "1..*")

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

        case .crc:
            t.node(.umlNote, "User story: As a khách hàng, I want to đặt hàng trực tuyến, so that tôi không phải đến cửa hàng.\n"
                   + "Danh từ (khách hàng, giỏ hàng, đơn hàng, thanh toán) → lớp · Động từ (đặt, thêm, thanh toán) → trách nhiệm.",
                   at: Point(0, -230), size: Size(width: 660, height: 76))
            let cards: [(String, String, Point)] = [
                ("KhachHang", "Xem sản phẩm\nĐặt hàng\nThanh toán đơn\n--\nGioHang\nDonHang", Point(-170, -40)),
                ("GioHang", "Thêm / bớt sản phẩm\nTính tổng tiền\n--\nSanPham", Point(170, -40)),
                ("DonHang", "Lưu thông tin đơn\nCập nhật trạng thái\n--\nKhachHang\nThanhToan", Point(-170, 170)),
                ("ThanhToan", "Xử lý thanh toán\nXác nhận giao dịch\n--\nDonHang", Point(170, 170)),
            ]
            for (name, body, p) in cards {
                t.node(.crc, name, at: p, size: Size(width: 300, height: 170), body: body)
            }

        case .useCase:
            t.node(.container, "Hệ thống bán hàng", at: Point(40, 0), size: Size(width: 520, height: 470))
            let customer = t.node(.umlActor, "Khách hàng", at: Point(-380, -60))
            let staff = t.node(.umlActor, "Nhân viên", at: Point(-380, 150))
            let order = t.node(.useCase, "Đặt hàng", at: Point(-60, -130))
            let pay = t.node(.useCase, "Thanh toán", at: Point(200, -130))
            let login = t.node(.useCase, "Đăng nhập", at: Point(-60, 30))
            let coupon = t.node(.useCase, "Áp mã giảm giá", at: Point(200, 30))
            let approve = t.node(.useCase, "Duyệt đơn", at: Point(-60, 170))
            t.edge(customer, order, relation: .association)
            t.edge(staff, approve, relation: .association)
            t.edge(order, pay, relation: .include)
            t.edge(order, login, relation: .include)
            t.edge(coupon, pay, relation: .extend)

        case .sequence:
            let names = [":GiaoDien", ":BoDieuKhien", ":DonHang", ":CSDL"]
            let xs: [Double] = [-330, -110, 110, 330]
            t.node(.fragment, "alt", at: Point(0, 110), size: Size(width: 800, height: 170), body: "[thanh toán thành công]")
            for (name, x) in zip(names, xs) {
                t.node(.lifeline, name, at: Point(x, -20), size: Size(width: 130, height: 460))
            }
            t.node(.activation, "", at: Point(-110, 0), size: Size(width: 16, height: 330))
            t.node(.activation, "", at: Point(110, -65), size: Size(width: 16, height: 110))
            t.node(.activation, "", at: Point(330, -50), size: Size(width: 16, height: 40))
            t.message(from: Point(-330, -160), to: Point(-118, -160), relation: .syncMessage, label: "datHang(gioHang)")
            t.message(from: Point(-102, -115), to: Point(102, -115), relation: .syncMessage, label: "taoDon()")
            t.message(from: Point(118, -65), to: Point(322, -65), relation: .syncMessage, label: "luu(don)")
            t.message(from: Point(322, -35), to: Point(118, -35), relation: .returnMessage, label: "ok")
            t.message(from: Point(102, -15), to: Point(-102, -15), relation: .returnMessage, label: "don")
            t.message(from: Point(-118, 75), to: Point(-330, 75), relation: .syncMessage, label: "hienXacNhan()")
            t.message(from: Point(-400, 125), to: Point(400, 125), relation: .association, dash: "dashed")
            t.node(.text, "[thất bại]", at: Point(-330, 145), size: Size(width: 110, height: 24), fontSize: 13)
            t.message(from: Point(-118, 165), to: Point(-330, 165), relation: .syncMessage, label: "baoLoi()")

        case .stateMachine:
            let start = t.node(.initialState, "", at: Point(-520, 0))
            let waiting = t.node(.umlState, "ChoXuLy", at: Point(-340, 0), body: "entry / guiEmail()")
            let shipping = t.node(.umlState, "DangGiao", at: Point(0, 0), body: "entry / ganShipper()\nexit / capNhatKho()")
            let done = t.node(.umlState, "DaGiao", at: Point(340, 0), body: "entry / xuatHoaDon()")
            let cancelled = t.node(.umlState, "DaHuy", at: Point(-340, 230), body: "entry / hoanTien()")
            let end = t.node(.finalState, "", at: Point(520, 0))
            let end2 = t.node(.finalState, "", at: Point(-340, 360))
            t.edge(start, waiting, relation: .transition)
            t.edge(waiting, shipping, relation: .transition, label: "xác nhận")
            t.edge(shipping, done, relation: .transition, label: "giao thành công")
            t.edge(done, end, relation: .transition)
            t.edge(waiting, cancelled, relation: .transition, label: "huỷ đơn")
            t.edge(shipping, cancelled, relation: .transition, label: "giao thất bại")
            t.edge(cancelled, end2, relation: .transition)

        case .mvc:
            let user = t.node(.umlActor, "Người dùng", at: Point(-440, -60))
            let view = t.node(.umlBoundary, "View", at: Point(-200, -60), size: Size(width: 80, height: 64))
            let controller = t.node(.umlControl, "Controller", at: Point(60, 120), size: Size(width: 80, height: 64))
            let model = t.node(.umlEntityObject, "Model", at: Point(320, -60), size: Size(width: 80, height: 64))
            t.edge(user, view, relation: .association, label: "thao tác")
            t.edge(view, controller, relation: .directedAssociation, label: "sự kiện")
            t.edge(controller, model, relation: .directedAssociation, label: "cập nhật")
            t.edge(model, view, line: "straight", relation: .dependency, label: "notify() · Observer")
            t.node(.umlNote, "Model (Entity): dữ liệu và logic nghiệp vụ\nView (Boundary): hiển thị, nhận thao tác\n"
                   + "Controller (Control): nhận sự kiện, điều phối\nModel báo View qua Observer → View luôn mới.",
                   at: Point(40, 320), size: Size(width: 430, height: 100))

        case .observer:
            let subject = t.node(.umlInterface, "Subject", at: Point(-240, -170), size: Size(width: 220, height: 110),
                                 body: "+ attach(o: Observer)\n+ detach(o: Observer)\n+ notify()")
            let observer = t.node(.umlInterface, "Observer", at: Point(240, -170), size: Size(width: 200, height: 80),
                                  body: "+ update()")
            let concrete = t.node(.umlClass, "ConcreteSubject", at: Point(-240, 110), size: Size(width: 220, height: 120),
                                  body: "- state\n--\n+ getState()\n+ setState(s)")
            let concreteObserver = t.node(.umlClass, "ConcreteObserver", at: Point(240, 110), size: Size(width: 220, height: 100),
                                          body: "- observerState\n--\n+ update()")
            t.edge(concrete, subject, relation: .realization)
            t.edge(concreteObserver, observer, relation: .realization)
            t.edge(subject, observer, relation: .aggregation, label: "observers 0..*")
            t.edge(concreteObserver, concrete, relation: .directedAssociation, label: "subject")
            t.node(.umlNote, "Subject đổi trạng thái → notify() gọi update() trên mọi Observer đã attach.",
                   at: Point(0, 290), size: Size(width: 460, height: 56))

        case .mediator:
            let mediator = t.node(.umlInterface, "Mediator", at: Point(-240, -170), size: Size(width: 240, height: 80),
                                  body: "+ notify(sender, event)")
            let concrete = t.node(.umlClass, "ConcreteMediator", at: Point(-240, 110), size: Size(width: 240, height: 110),
                                  body: "- a: ColleagueA\n- b: ColleagueB\n--\n+ notify(sender, event)")
            let colleague = t.node(.umlAbstract, "Colleague", at: Point(220, -170), size: Size(width: 220, height: 100),
                                   body: "# mediator: Mediator\n--\n+ send(event)")
            let a = t.node(.umlClass, "ColleagueA", at: Point(110, 110), size: Size(width: 170, height: 80), body: "--\n+ doA()")
            let b = t.node(.umlClass, "ColleagueB", at: Point(330, 110), size: Size(width: 170, height: 80), body: "--\n+ doB()")
            t.edge(concrete, mediator, relation: .realization)
            t.edge(a, colleague, relation: .generalization)
            t.edge(b, colleague, relation: .generalization)
            t.edge(colleague, mediator, relation: .directedAssociation, label: "mediator")
            t.edge(concrete, a, line: "straight", relation: .directedAssociation)
            t.node(.umlNote, "Colleague không gọi nhau trực tiếp mà qua Mediator → loose coupling.\nCẩn thận: Mediator dễ phình thành Large Class.",
                   at: Point(0, 290), size: Size(width: 480, height: 64))

        case .composite:
            let component = t.node(.umlInterface, "Component", at: Point(0, -180), size: Size(width: 220, height: 80),
                                   body: "+ operation()")
            let leaf = t.node(.umlClass, "Leaf", at: Point(-230, 90), size: Size(width: 190, height: 80), body: "--\n+ operation()")
            let composite = t.node(.umlClass, "Composite", at: Point(230, 90), size: Size(width: 240, height: 130),
                                   body: "- children: List<Component>\n--\n+ add(c: Component)\n+ remove(c: Component)\n+ operation()")
            t.edge(leaf, component, relation: .realization)
            t.edge(composite, component, relation: .realization)
            t.edge(composite, component, line: "curved", relation: .aggregation, label: "children 0..*")
            t.node(.umlNote, "Client xử lý Leaf và Composite như nhau qua Component (cấu trúc cây đệ quy).",
                   at: Point(0, 270), size: Size(width: 470, height: 56))

        case .factoryMethod:
            let creator = t.node(.umlAbstract, "Creator", at: Point(-230, -160), size: Size(width: 240, height: 100),
                                 body: "--\n+ factoryMethod(): Product\n+ anOperation()")
            let concreteCreator = t.node(.umlClass, "ConcreteCreator", at: Point(-230, 110), size: Size(width: 240, height: 80),
                                         body: "--\n+ factoryMethod(): Product")
            let product = t.node(.umlInterface, "Product", at: Point(230, -160), size: Size(width: 200, height: 80), body: "+ use()")
            let concreteProduct = t.node(.umlClass, "ConcreteProduct", at: Point(230, 110), size: Size(width: 200, height: 80),
                                         body: "--\n+ use()")
            t.edge(concreteCreator, creator, relation: .generalization)
            t.edge(concreteProduct, product, relation: .realization)
            t.edge(creator, product, relation: .dependency, label: "dùng")
            t.edge(concreteCreator, concreteProduct, relation: .dependency, label: "«create»")
            t.node(.umlNote, "Lớp cha định nghĩa factoryMethod(); lớp con quyết định tạo Product cụ thể nào.",
                   at: Point(0, 260), size: Size(width: 470, height: 56))

        case .adapter:
            let client = t.node(.umlClass, "Client", at: Point(-360, -150), size: Size(width: 160, height: 70), body: "")
            let target = t.node(.umlInterface, "Target", at: Point(0, -150), size: Size(width: 200, height: 80), body: "+ request()")
            let adapter = t.node(.umlClass, "Adapter", at: Point(0, 110), size: Size(width: 220, height: 100),
                                 body: "- adaptee: Adaptee\n--\n+ request()")
            let adaptee = t.node(.umlClass, "Adaptee", at: Point(340, 110), size: Size(width: 210, height: 80),
                                 body: "--\n+ specificRequest()")
            t.edge(client, target, relation: .directedAssociation)
            t.edge(adapter, target, relation: .realization)
            t.edge(adapter, adaptee, relation: .directedAssociation, label: "adaptee")
            t.node(.umlNote, "request() của Adapter gọi adaptee.specificRequest():\nClient dùng hệ thống ngoài qua giao diện nó mong đợi.",
                   at: Point(-40, 270), size: Size(width: 450, height: 64))

        case .decorator:
            let component = t.node(.umlInterface, "Component", at: Point(0, -220), size: Size(width: 220, height: 80), body: "+ operation()")
            let concrete = t.node(.umlClass, "ConcreteComponent", at: Point(-270, 30), size: Size(width: 220, height: 80),
                                  body: "--\n+ operation()")
            let decorator = t.node(.umlAbstract, "Decorator", at: Point(220, 30), size: Size(width: 240, height: 100),
                                   body: "- wrappee: Component\n--\n+ operation()")
            let a = t.node(.umlClass, "ConcreteDecoratorA", at: Point(90, 270), size: Size(width: 210, height: 80),
                           body: "--\n+ operation()")
            let b = t.node(.umlClass, "ConcreteDecoratorB", at: Point(350, 270), size: Size(width: 210, height: 80),
                           body: "--\n+ operation()\n+ addedBehavior()")
            t.edge(concrete, component, relation: .realization)
            t.edge(decorator, component, relation: .realization)
            t.edge(decorator, component, line: "curved", relation: .aggregation, label: "wrappee 1")
            t.edge(a, decorator, relation: .generalization)
            t.edge(b, decorator, relation: .generalization)

        case .componentDeployment:
            let web = t.node(.umlComponent, "WebApp", at: Point(-300, -170))
            let service = t.node(.umlComponent, "DichVuDonHang", at: Point(60, -170), size: Size(width: 200, height: 80))
            let db = t.node(.umlComponent, "KhoDuLieu", at: Point(400, -170))
            // Assembly connector: ball (cung cấp) của dịch vụ lồng trong socket (yêu cầu) của WebApp.
            t.lollipop(provider: service, requirer: web, at: Point(-120, -170), label: "IDonHang")
            t.lollipop(provider: db, requirer: service, at: Point(230, -170), label: "IKho")
            let appServer = t.node(.deploymentNode, "Máy chủ ứng dụng", at: Point(-140, 120), size: Size(width: 330, height: 170))
            let dbServer = t.node(.deploymentNode, "Máy chủ CSDL", at: Point(330, 120), size: Size(width: 260, height: 170))
            let jar = t.node(.artifact, "donhang.jar", at: Point(-140, 140))
            t.node(.artifact, "postgres", at: Point(330, 140))
            t.edge(appServer, dbServer, relation: .association, label: "TCP/IP")
            t.edge(jar, service, line: "straight", relation: .dependency, label: "«manifest»")

        case .packages:
            let ui = t.node(.umlPackage, "giaoDien", at: Point(-320, 0), size: Size(width: 260, height: 200))
            let domain = t.node(.umlPackage, "nghiepVu", at: Point(0, 0), size: Size(width: 260, height: 200))
            let data = t.node(.umlPackage, "duLieu", at: Point(320, 0), size: Size(width: 260, height: 200))
            t.node(.text, "+ ManHinhDatHang\n+ ManHinhGioHang\n- BoDinhDang", at: Point(-320, 20), size: Size(width: 200, height: 90), fontSize: 14)
            t.node(.text, "+ DonHang\n+ KhachHang\n- BoTinhGia", at: Point(0, 20), size: Size(width: 200, height: 90), fontSize: 14)
            t.node(.text, "+ KhoDonHang\n- KetNoiCSDL", at: Point(320, 20), size: Size(width: 200, height: 90), fontSize: 14)
            t.edge(ui, domain, relation: .dependency, label: "«import»")
            t.edge(domain, data, relation: .dependency, label: "«import»")
            t.node(.umlNote, "+ public: dùng được từ gói khác · - private: chỉ trong gói", at: Point(0, 190), size: Size(width: 420, height: 48))

        case .fourPlusOne:
            let views: [(String, String, Point, UInt32)] = [
                ("Logical View", "Chức năng: lớp, đối tượng\nBiểu đồ lớp, trạng thái", Point(-300, -170), 0xEEF4FF),
                ("Development View", "Tổ chức mã nguồn\nBiểu đồ gói, thành phần", Point(300, -170), 0xE3F7EA),
                ("Process View", "Phi chức năng: hiệu năng,\nđồng thời, sẵn sàng", Point(-300, 170), 0xFFF4C2),
                ("Physical View", "Triển khai lên phần cứng\nBiểu đồ triển khai", Point(300, 170), 0xFFE7DF),
            ]
            let scenarios = t.node(.ellipse, "Scenarios (+1)\nkịch bản ca sử dụng", at: .zero, size: Size(width: 230, height: 110),
                                   fill: Palette.accent)
            for (title, detail, p, fill) in views {
                let v = t.node(.process, "\(title)\n\(detail)", at: p, size: Size(width: 260, height: 110), fill: fill)
                t.edge(scenarios, v, line: "straight", relation: .dependency)
            }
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
        var size = size ?? stencil.size
        if let body, let fit = Decorations.fittedHeight(stencil, title: title, body: body), fit > size.height {
            size.height = fit
        }
        let id = add(stencil.kind, title, at: center, size: size, fill: fill, fontSize: fontSize, parent: nil)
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
                       dash: String? = nil, relation: UMLRelation? = nil, label: String? = nil) {
        let id = ObjectID()
        b.create(id, .edge)
        style(id, relation: relation, dash: dash, label: label)
        b.set(id, .source, .object(source))
        b.set(id, .target, .object(target))
        nextKey(id)
        if let line { b.set(id, .lineStyle, .string(line)) }
        if !arrow { b.set(id, .endArrow, .bool(false)) }
    }

    /// Connector hai đầu tự do (thông điệp tuần tự, vạch chia khung alt), nét thẳng.
    mutating func message(from a: Point, to c: Point, relation: UMLRelation, label: String? = nil, dash: String? = nil) {
        let id = ObjectID()
        b.create(id, .edge)
        let p = a + origin, q = c + origin
        b.set(id, .sourcePoint, .doubles([p.x, p.y]))
        b.set(id, .targetPoint, .doubles([q.x, q.y]))
        b.set(id, .lineStyle, .string("straight"))
        style(id, relation: relation, dash: dash, label: label)
        if dash != nil { b.set(id, .endMarker, .string("none")) }
        nextKey(id)
    }

    /// Giao diện cung cấp (ball, từ `provider`) lồng trong giao diện yêu cầu (socket, từ `requirer`) tại `point`.
    mutating func lollipop(provider: ObjectID, requirer: ObjectID, at point: Point, label: String) {
        let p = point + origin
        for (node, marker, text) in [(provider, ConnectorMarker.circle, label), (requirer, .socket, nil)] {
            let id = ObjectID()
            b.create(id, .edge)
            b.set(id, .source, .object(node))
            b.set(id, .targetPoint, .doubles([p.x, p.y]))
            b.set(id, .lineStyle, .string("straight"))
            b.set(id, .endMarker, .string(marker.rawValue))
            if let text { b.set(id, .title, .string(text)) }
            nextKey(id)
        }
    }

    private mutating func style(_ id: ObjectID, relation: UMLRelation?, dash: String?, label: String?) {
        if let relation {
            let look = relation.look
            b.set(id, .dash, .string(look.dash))
            b.set(id, .startMarker, .string(look.start.rawValue))
            b.set(id, .endMarker, .string(look.end.rawValue))
            if label == nil, let l = look.label { b.set(id, .title, .string(l)) }
        }
        if let dash { b.set(id, .dash, .string(dash)) }
        if let label { b.set(id, .title, .string(label)) }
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
