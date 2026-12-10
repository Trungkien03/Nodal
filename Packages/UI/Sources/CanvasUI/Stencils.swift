import Foundation
import Geometry
import NodalCore
import RenderEngine

/// Khối của thư viện. Lưu trong `ObjectKind.shape(stencil: rawValue)`.
public enum Stencil: String, CaseIterable, Identifiable, Sendable {
    // Cơ bản
    case rectangle, ellipse, text, note
    // Lưu đồ
    case process, decision, terminator, data
    // Nhóm & làn
    case container
    // UML
    case umlClass = "uml.class", umlActor = "uml.actor", useCase = "uml.useCase"
    case umlComponent = "uml.component", umlPackage = "uml.package"
    // ERD
    case entity = "erd.entity"
    // BPMN
    case bpmnTask = "bpmn.task", bpmnStart = "bpmn.start", bpmnEnd = "bpmn.end"
    case bpmnIntermediate = "bpmn.intermediate", bpmnExclusive = "bpmn.exclusive", bpmnParallel = "bpmn.parallel"
    case bpmnData = "bpmn.data"
    // Mạng & cloud (biểu tượng chung, không theo nhà cung cấp nào)
    case user = "net.user", users = "net.users", laptop = "net.laptop", mobile = "net.mobile"
    case internet = "net.internet", cloud = "net.cloud", firewall = "net.firewall", router = "net.router"
    case loadBalancer = "net.loadBalancer", server = "net.server", database = "net.database"
    case storage = "net.storage", queue = "net.queue", function = "net.function", cache = "net.cache"
    case api = "net.api", containerApp = "net.container", email = "net.email", analytics = "net.analytics"

    public var id: String { rawValue }

    /// Nhóm trong bảng chọn khối.
    public static let groups: [(title: String, stencils: [Stencil])] = [
        ("Cơ bản", [.rectangle, .ellipse, .text, .note]),
        ("Lưu đồ", [.process, .decision, .terminator, .data]),
        ("Nhóm & làn", [.container]),
        ("UML", [.umlClass, .umlActor, .useCase, .umlComponent, .umlPackage]),
        ("ERD", [.entity]),
        ("BPMN", [.bpmnTask, .bpmnStart, .bpmnIntermediate, .bpmnEnd, .bpmnExclusive, .bpmnParallel, .bpmnData]),
        ("Mạng & cloud", [.user, .users, .laptop, .mobile, .internet, .cloud, .firewall, .router, .loadBalancer,
                          .server, .database, .storage, .queue, .function, .cache, .api, .containerApp, .email, .analytics]),
    ]

    public var title: String {
        switch self {
        case .rectangle: "Hình chữ nhật"
        case .ellipse: "Elip"
        case .text: "Văn bản"
        case .note: "Ghi chú dán"
        case .process: "Quy trình"
        case .decision: "Quyết định"
        case .terminator: "Bắt đầu / Kết thúc"
        case .data: "Dữ liệu"
        case .container: "Vùng chứa / Làn"
        case .umlClass: "Lớp"
        case .umlActor: "Tác nhân"
        case .useCase: "Ca sử dụng"
        case .umlComponent: "Thành phần"
        case .umlPackage: "Gói"
        case .entity: "Thực thể"
        case .bpmnTask: "Tác vụ"
        case .bpmnStart: "Sự kiện bắt đầu"
        case .bpmnIntermediate: "Sự kiện trung gian"
        case .bpmnEnd: "Sự kiện kết thúc"
        case .bpmnExclusive: "Cổng loại trừ"
        case .bpmnParallel: "Cổng song song"
        case .bpmnData: "Đối tượng dữ liệu"
        case .user: "Người dùng"
        case .users: "Nhóm người dùng"
        case .laptop: "Máy tính"
        case .mobile: "Điện thoại"
        case .internet: "Internet"
        case .cloud: "Đám mây"
        case .firewall: "Tường lửa"
        case .router: "Bộ định tuyến"
        case .loadBalancer: "Cân bằng tải"
        case .server: "Máy chủ"
        case .database: "Cơ sở dữ liệu"
        case .storage: "Lưu trữ"
        case .queue: "Hàng đợi"
        case .function: "Hàm"
        case .cache: "Bộ nhớ đệm"
        case .api: "API"
        case .containerApp: "Container"
        case .email: "Email"
        case .analytics: "Phân tích"
        }
    }

    public var defaultTitle: String {
        switch self {
        case .rectangle: "Khối"
        case .decision: "Điều kiện?"
        case .terminator: "Bắt đầu"
        case .ellipse: "Sự kiện"
        case .note: "Ghi chú"
        case .container: "Vùng chứa"
        case .umlClass: "TenLop"
        case .entity: "bang"
        case .umlPackage: "goi"
        case .bpmnTask: "Tác vụ"
        case .bpmnStart: "Bắt đầu"
        case .bpmnEnd: "Kết thúc"
        case .bpmnExclusive, .bpmnParallel: ""
        default: title
        }
    }

    /// Nội dung mặc định của phần thân (bảng ERD, lớp UML). "--" tách ngăn.
    public var defaultBody: String? {
        switch self {
        case .umlClass: "- id: UUID\n- ten: String\n--\n+ luu(): Bool"
        case .entity: "id  uuid  PK\nten  text\ntao_luc  timestamp"
        default: nil
        }
    }

    public var size: Size {
        switch self {
        case .rectangle: Size(width: 160, height: 80)
        case .ellipse: Size(width: 140, height: 84)
        case .text: Size(width: 160, height: 40)
        case .note: Size(width: 150, height: 120)
        case .process: Size(width: 160, height: 72)
        case .decision: Size(width: 160, height: 100)
        case .terminator: Size(width: 160, height: 56)
        case .data: Size(width: 170, height: 72)
        case .container: Size(width: 520, height: 300)
        case .umlClass: Size(width: 200, height: 150)
        case .umlActor: Size(width: 60, height: 80)
        case .useCase: Size(width: 170, height: 76)
        case .umlComponent: Size(width: 180, height: 80)
        case .umlPackage: Size(width: 320, height: 220)
        case .entity: Size(width: 220, height: 130)
        case .bpmnTask: Size(width: 150, height: 80)
        case .bpmnStart, .bpmnEnd, .bpmnIntermediate: Size(width: 48, height: 48)
        case .bpmnExclusive, .bpmnParallel: Size(width: 60, height: 60)
        case .bpmnData: Size(width: 52, height: 64)
        default: Size(width: 72, height: 72) // biểu tượng mạng & cloud
        }
    }

    /// SF Symbol của khối dạng biểu tượng.
    var symbol: String? {
        switch self {
        case .umlActor: "figure.stand"
        case .umlComponent: "shippingbox"
        case .bpmnExclusive: "xmark"
        case .bpmnParallel: "plus"
        case .bpmnData: "doc"
        case .user: "person.fill"
        case .users: "person.3.fill"
        case .laptop: "laptopcomputer"
        case .mobile: "iphone"
        case .internet: "globe"
        case .cloud: "cloud.fill"
        case .firewall: "shield.lefthalf.filled"
        case .router: "wifi.router"
        case .loadBalancer: "arrow.triangle.branch"
        case .server: "server.rack"
        case .database: "cylinder.split.1x2"
        case .storage: "externaldrive.fill"
        case .queue: "tray.full.fill"
        case .function: "function"
        case .cache: "bolt.fill"
        case .api: "network"
        case .containerApp: "shippingbox.fill"
        case .email: "envelope.fill"
        case .analytics: "chart.bar.fill"
        default: nil
        }
    }

    var isNetworkIcon: Bool { rawValue.hasPrefix("net.") }

    public var kind: ObjectKind { .shape(stencil: rawValue) }

    /// Stencil của một đối tượng (tên cũ "diamond", "rect" vẫn đọc được).
    init?(_ kind: ObjectKind?) {
        guard case let .shape(name)? = kind else { return nil }
        switch name {
        case "diamond": self = .decision
        case "rect": self = .process
        default:
            guard let s = Stencil(rawValue: name) else { return nil }
            self = s
        }
    }
}

extension RGBA {
    var hex: UInt32 {
        func c(_ v: Float) -> UInt32 { UInt32((min(max(v, 0), 1) * 255).rounded()) }
        return c(r) << 16 | c(g) << 8 | c(b)
    }
}

/// Cách vẽ một nút: hình, bo góc, màu, vị trí chữ.
struct NodeStyle {
    var kind: ShapeKind
    var cornerRadius: Double
    var fill: UInt32?
    var stroke: RGBA
    var strokeWidth: Double
    var shadow: Bool
    var fontSize: Double = 15
    var labelAtTop = false
    var textAlign: ShapeItem.TextAlign = .center
    var icon: String?
    var iconColor: UInt32 = Palette.indigo
    /// Vẽ tiêu đề và phần thân thành bảng (lớp UML, thực thể ERD).
    var table: (header: UInt32, headerText: UInt32)?

    static let mindmap = NodeStyle(kind: .roundedRect, cornerRadius: 14, fill: 0xEEF4FF,
                                   stroke: RGBA(hex: Palette.sky), strokeWidth: 1.5, shadow: true)

    static func of(_ kind: ObjectKind?) -> NodeStyle {
        guard case let .shape(name)? = kind else { return .mindmap }
        guard let stencil = Stencil(kind) else {
            return name == "ellipse" ? of(Stencil.ellipse.kind) : of(Stencil.process.kind)
        }
        let sky = RGBA(hex: Palette.sky), indigo = RGBA(hex: Palette.indigo)
        switch stencil {
        case .rectangle:
            return NodeStyle(kind: .roundedRect, cornerRadius: 2, fill: 0xFFFFFF, stroke: RGBA(hex: Palette.slate), strokeWidth: 1.5, shadow: true)
        case .container:
            return NodeStyle(kind: .roundedRect, cornerRadius: 14, fill: 0xF3F6FD, stroke: RGBA(hex: Palette.sky, alpha: 0.55),
                             strokeWidth: 1.5, shadow: false, labelAtTop: true)
        case .umlPackage:
            return NodeStyle(kind: .roundedRect, cornerRadius: 4, fill: 0xFAFBFF, stroke: indigo, strokeWidth: 1.5, shadow: false,
                             labelAtTop: true)
        case .process:
            return NodeStyle(kind: .roundedRect, cornerRadius: 10, fill: 0xFFFFFF, stroke: sky, strokeWidth: 2, shadow: true)
        case .bpmnTask:
            return NodeStyle(kind: .roundedRect, cornerRadius: 12, fill: 0xFFFFFF, stroke: indigo, strokeWidth: 1.5, shadow: true)
        case .decision:
            return NodeStyle(kind: .diamond, cornerRadius: 0, fill: 0xFFE7DF, stroke: RGBA(hex: Palette.coral), strokeWidth: 2, shadow: true)
        case .terminator:
            return NodeStyle(kind: .roundedRect, cornerRadius: 999, fill: Palette.accent, stroke: indigo, strokeWidth: 1.5, shadow: true)
        case .data:
            return NodeStyle(kind: .parallelogram, cornerRadius: 0, fill: 0xEEF4FF, stroke: indigo, strokeWidth: 1.5, shadow: true)
        case .ellipse, .useCase:
            return NodeStyle(kind: .ellipse, cornerRadius: 0, fill: 0xFFFFFF, stroke: sky, strokeWidth: 2, shadow: true)
        case .note:
            return NodeStyle(kind: .roundedRect, cornerRadius: 3, fill: 0xFFF4C2, stroke: RGBA(hex: 0xF2D36B), strokeWidth: 1, shadow: true)
        case .text:
            return NodeStyle(kind: .roundedRect, cornerRadius: 0, fill: nil, stroke: .clear, strokeWidth: 0, shadow: false, fontSize: 16)
        case .umlClass:
            return NodeStyle(kind: .roundedRect, cornerRadius: 6, fill: 0xFFFFFF, stroke: indigo, strokeWidth: 1.5, shadow: true,
                             fontSize: 14, table: (0xEEF4FF, Palette.ink))
        case .entity:
            return NodeStyle(kind: .roundedRect, cornerRadius: 6, fill: 0xFFFFFF, stroke: indigo, strokeWidth: 1.5, shadow: true,
                             fontSize: 14, table: (Palette.indigo, 0xFFFFFF))
        case .umlActor:
            return NodeStyle(kind: .roundedRect, cornerRadius: 0, fill: nil, stroke: .clear, strokeWidth: 0, shadow: false,
                             fontSize: 13, textAlign: .below, icon: stencil.symbol, iconColor: Palette.ink)
        case .umlComponent:
            return NodeStyle(kind: .roundedRect, cornerRadius: 6, fill: 0xFFFFFF, stroke: indigo, strokeWidth: 1.5, shadow: true)
        case .bpmnStart:
            return NodeStyle(kind: .ellipse, cornerRadius: 0, fill: 0xE3F7EA, stroke: RGBA(hex: 0x2F9E62), strokeWidth: 2,
                             shadow: false, fontSize: 13, textAlign: .below)
        case .bpmnIntermediate:
            return NodeStyle(kind: .ellipse, cornerRadius: 0, fill: 0xFFF4C2, stroke: RGBA(hex: 0xD9A400), strokeWidth: 2,
                             shadow: false, fontSize: 13, textAlign: .below)
        case .bpmnEnd:
            return NodeStyle(kind: .ellipse, cornerRadius: 0, fill: 0xFFE7DF, stroke: RGBA(hex: Palette.coral), strokeWidth: 4.5,
                             shadow: false, fontSize: 13, textAlign: .below)
        case .bpmnExclusive, .bpmnParallel:
            return NodeStyle(kind: .diamond, cornerRadius: 0, fill: 0xFFF4C2, stroke: RGBA(hex: 0xD9A400), strokeWidth: 2,
                             shadow: true, fontSize: 13, textAlign: .below, icon: stencil.symbol, iconColor: 0x8A6A00)
        case .bpmnData:
            return NodeStyle(kind: .roundedRect, cornerRadius: 0, fill: nil, stroke: .clear, strokeWidth: 0, shadow: false,
                             fontSize: 13, textAlign: .below, icon: stencil.symbol, iconColor: Palette.ink)
        default:
            // Biểu tượng mạng & cloud: ô bo tròn trắng, biểu tượng xanh chàm, tên bên dưới.
            return NodeStyle(kind: .roundedRect, cornerRadius: 16, fill: 0xFFFFFF, stroke: RGBA(hex: 0xD6E4FF), strokeWidth: 1.5,
                             shadow: true, fontSize: 13, textAlign: .below, icon: stencil.symbol,
                             iconColor: stencil == .firewall ? Palette.coral : Palette.indigo)
        }
    }
}

/// Chi tiết vẽ thêm của nút (shape phụ, cùng chủ với nút): đầu bảng và các dòng của lớp UML / thực thể ERD,
/// biểu tượng của thành phần UML, tab của gói.
enum Decorations {
    static func make(_ style: NodeStyle, stencil: Stencil?, frame f: Rect, title: String?, body: String,
                     stroke: RGBA, fontSize: Double) -> [ShapeItem] {
        var out: [ShapeItem] = []
        if let table = style.table {
            let header = min(34, f.size.height)
            out.append(ShapeItem(frame: Rect(x: f.minX, y: f.minY, width: f.size.width, height: header),
                                 kind: .roundedRect, cornerRadius: min(style.cornerRadius, header / 2), fill: RGBA(hex: table.header),
                                 stroke: .clear, strokeWidth: 0, label: title, fontSize: fontSize,
                                 textColor: RGBA(hex: table.headerText)))
            out[0].bold = true
            // Che phần bo dưới của dải tiêu đề để thành góc vuông nối với thân.
            out.append(ShapeItem(frame: Rect(x: f.minX, y: f.minY + header - 8, width: f.size.width, height: 8),
                                 cornerRadius: 0, fill: RGBA(hex: table.header), stroke: .clear, strokeWidth: 0))
            var y = f.minY + header
            out.append(line(f.minX, y, f.size.width, stroke))
            let sections = body.components(separatedBy: "\n--\n")
            for (k, section) in sections.enumerated() {
                let rows = section.split(separator: "\n", omittingEmptySubsequences: false).count
                let h = Double(rows) * fontSize * 1.45 + 12
                var text = ShapeItem(frame: Rect(x: f.minX, y: y, width: f.size.width, height: h), cornerRadius: 0,
                                     fill: .clear, stroke: .clear, strokeWidth: 0, label: section, fontSize: fontSize - 1,
                                     textColor: RGBA(hex: Palette.ink))
                text.textAlign = .left
                out.append(text)
                y += h
                if k < sections.count - 1, y < f.maxY { out.append(line(f.minX, y, f.size.width, stroke)) }
            }
        }
        switch stencil {
        case .umlComponent?:
            var icon = ShapeItem(frame: Rect(x: f.maxX - 30, y: f.minY + 6, width: 24, height: 24), cornerRadius: 0,
                                 fill: .clear, stroke: .clear, strokeWidth: 0)
            icon.icon = "shippingbox"
            icon.iconColor = RGBA(hex: Palette.indigo)
            out.append(icon)
        case .umlPackage?:
            out.append(ShapeItem(frame: Rect(x: f.minX, y: f.minY - 18, width: min(110, f.size.width * 0.4), height: 22),
                                 cornerRadius: 3, fill: RGBA(hex: 0xEEF4FF), stroke: stroke, strokeWidth: 1.5))
        case .bpmnIntermediate?:
            out.append(ShapeItem(frame: f.insetBy(dx: 4, dy: 4), kind: .ellipse, cornerRadius: 0, fill: .clear,
                                 stroke: RGBA(hex: 0xD9A400), strokeWidth: 1.5))
        case .bpmnData?:
            break
        default:
            break
        }
        return out
    }

    private static func line(_ x: Double, _ y: Double, _ w: Double, _ color: RGBA) -> ShapeItem {
        ShapeItem(frame: Rect(x: x, y: y - 0.75, width: w, height: 1.5), cornerRadius: 0, fill: color, stroke: .clear, strokeWidth: 0)
    }
}
