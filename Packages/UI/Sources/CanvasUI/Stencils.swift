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
    case umlInterface = "uml.interface", umlAbstract = "uml.abstract", umlEnum = "uml.enum", crc = "uml.crc"
    case umlNote = "uml.note"
    case umlEntityObject = "uml.entityObject", umlBoundary = "uml.boundary", umlControl = "uml.control"
    case lifeline = "uml.lifeline", activation = "uml.activation", fragment = "uml.fragment"
    case umlState = "uml.state", initialState = "uml.initial", finalState = "uml.final", choice = "uml.choice"
    case deploymentNode = "uml.node", artifact = "uml.artifact"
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
        ("UML · Lớp & CRC", [.umlClass, .umlInterface, .umlAbstract, .umlEnum, .crc, .umlPackage, .umlNote]),
        ("UML · Ca sử dụng & đối tượng", [.umlActor, .useCase, .umlEntityObject, .umlBoundary, .umlControl]),
        ("UML · Tuần tự", [.lifeline, .activation, .fragment]),
        ("UML · Trạng thái", [.umlState, .initialState, .finalState, .choice]),
        ("UML · Thành phần & triển khai", [.umlComponent, .deploymentNode, .artifact]),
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
        case .umlInterface: "Giao diện"
        case .umlAbstract: "Lớp trừu tượng"
        case .umlEnum: "Liệt kê"
        case .crc: "Thẻ CRC"
        case .umlNote: "Ghi chú UML"
        case .umlEntityObject: "Thực thể (Entity)"
        case .umlBoundary: "Biên (Boundary)"
        case .umlControl: "Điều khiển (Control)"
        case .lifeline: "Đường đời"
        case .activation: "Kích hoạt"
        case .fragment: "Khung alt / loop"
        case .umlState: "Trạng thái"
        case .initialState: "Bắt đầu"
        case .finalState: "Kết thúc"
        case .choice: "Rẽ nhánh"
        case .deploymentNode: "Nút triển khai"
        case .artifact: "Artifact"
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
        case .umlInterface: "IGiaoDien"
        case .umlAbstract: "LopTruuTuong"
        case .umlEnum: "TrangThai"
        case .crc: "TenLop"
        case .umlNote: "Ghi chú"
        case .umlEntityObject: "Thực thể"
        case .umlBoundary: "Giao diện"
        case .umlControl: "Điều phối"
        case .lifeline: ":DoiTuong"
        case .activation, .initialState, .finalState, .choice: ""
        case .fragment: "alt"
        case .umlState: "TrangThai"
        case .deploymentNode: "Máy chủ"
        case .artifact: "app.jar"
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
        case .umlInterface: "+ thucHien(): void"
        case .umlAbstract: "# ten: String\n--\n+ veHinh(): void"
        case .umlEnum: "MOI\nDANG_XU_LY\nXONG"
        case .crc: "Trách nhiệm 1\nTrách nhiệm 2\n--\nLopCongTac"
        case .umlState: "entry / batDau()\nexit / ketThuc()"
        case .fragment: "[điều kiện]"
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
        case .umlInterface: Size(width: 200, height: 96)
        case .umlAbstract: Size(width: 200, height: 130)
        case .umlEnum: Size(width: 180, height: 120)
        case .crc: Size(width: 300, height: 170)
        case .umlNote: Size(width: 170, height: 80)
        case .umlEntityObject, .umlBoundary, .umlControl: Size(width: 64, height: 56)
        case .lifeline: Size(width: 130, height: 380)
        case .activation: Size(width: 16, height: 90)
        case .fragment: Size(width: 420, height: 200)
        case .umlState: Size(width: 170, height: 90)
        case .initialState: Size(width: 26, height: 26)
        case .finalState: Size(width: 30, height: 30)
        case .choice: Size(width: 36, height: 36)
        case .deploymentNode: Size(width: 220, height: 130)
        case .artifact: Size(width: 160, height: 64)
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
    var bold = false
    var italic = false
    /// Dòng «stereotype» phía trên tên.
    var stereotype: String?
    var underline = false
    /// Tiêu đề do phần trang trí vẽ (đường đời, khung, trạng thái), shape chính không có chữ.
    var headerLabel = false
    /// Vẽ dưới connector và không chặn đường nối (đường đời, khung alt/loop).
    var behind = false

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
        case .umlClass, .umlInterface, .umlAbstract, .umlEnum:
            var s = NodeStyle(kind: .roundedRect, cornerRadius: 6, fill: 0xFFFFFF, stroke: indigo, strokeWidth: 1.5, shadow: true,
                              fontSize: 14, table: (stencil == .umlInterface ? 0xE3F7EA : stencil == .umlEnum ? 0xFFF4C2 : 0xEEF4FF, Palette.ink))
            s.bold = true
            s.italic = stencil == .umlAbstract
            s.stereotype = switch stencil {
            case .umlInterface: "interface"
            case .umlAbstract: "abstract"
            case .umlEnum: "enumeration"
            default: nil
            }
            return s
        case .crc:
            var s = NodeStyle(kind: .roundedRect, cornerRadius: 4, fill: 0xFFFFFF, stroke: RGBA(hex: Palette.slate), strokeWidth: 1.5,
                              shadow: true, fontSize: 14, table: (0xFFF4C2, Palette.ink))
            s.bold = true
            return s
        case .umlNote:
            return NodeStyle(kind: .roundedRect, cornerRadius: 0, fill: 0xFFFBEA, stroke: RGBA(hex: 0xC9A227), strokeWidth: 1,
                             shadow: false, fontSize: 13)
        case .umlEntityObject, .umlBoundary, .umlControl:
            var s = NodeStyle(kind: .roundedRect, cornerRadius: 0, fill: nil, stroke: .clear, strokeWidth: 0, shadow: false,
                              fontSize: 13, textAlign: .below)
            s.headerLabel = false
            return s
        case .lifeline:
            var s = NodeStyle(kind: .roundedRect, cornerRadius: 0, fill: nil, stroke: .clear, strokeWidth: 0, shadow: false, fontSize: 14)
            s.headerLabel = true
            s.behind = true
            s.underline = true
            return s
        case .activation:
            return NodeStyle(kind: .roundedRect, cornerRadius: 1, fill: 0xFFFFFF, stroke: indigo, strokeWidth: 1.5, shadow: false)
        case .fragment:
            var s = NodeStyle(kind: .roundedRect, cornerRadius: 2, fill: nil, stroke: RGBA(hex: Palette.slate), strokeWidth: 1.5,
                              shadow: false, fontSize: 13)
            s.headerLabel = true
            s.behind = true
            s.bold = true
            return s
        case .umlState:
            var s = NodeStyle(kind: .roundedRect, cornerRadius: 16, fill: 0xEEF4FF, stroke: indigo, strokeWidth: 1.5, shadow: true,
                              fontSize: 14)
            s.headerLabel = true
            s.bold = true
            return s
        case .initialState:
            return NodeStyle(kind: .ellipse, cornerRadius: 0, fill: Palette.ink, stroke: RGBA(hex: Palette.ink), strokeWidth: 0,
                             shadow: false, fontSize: 12, textAlign: .below)
        case .finalState:
            return NodeStyle(kind: .ellipse, cornerRadius: 0, fill: 0xFFFFFF, stroke: RGBA(hex: Palette.ink), strokeWidth: 1.5,
                             shadow: false, fontSize: 12, textAlign: .below)
        case .choice:
            return NodeStyle(kind: .diamond, cornerRadius: 0, fill: 0xFFFFFF, stroke: RGBA(hex: Palette.ink), strokeWidth: 1.5,
                             shadow: false, fontSize: 12, textAlign: .below)
        case .deploymentNode:
            var s = NodeStyle(kind: .roundedRect, cornerRadius: 0, fill: 0xF3F6FD, stroke: indigo, strokeWidth: 1.5, shadow: false,
                              fontSize: 14, labelAtTop: true)
            s.bold = true
            s.stereotype = "device"
            return s
        case .artifact:
            var s = NodeStyle(kind: .roundedRect, cornerRadius: 2, fill: 0xFFFFFF, stroke: indigo, strokeWidth: 1.5, shadow: true, fontSize: 14)
            s.stereotype = "artifact"
            return s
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
    /// Các ngăn của thân bảng: dòng "--" tách ngăn (ngăn có thể rỗng, ví dụ lớp không có thuộc tính).
    static func sections(_ body: String) -> [String] {
        var out = [[Substring]()]
        for line in body.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.trimmingCharacters(in: .whitespaces) == "--" { out.append([]) } else { out[out.count - 1].append(line) }
        }
        return out.map { $0.joined(separator: "\n") }
    }

    static func headerHeight(_ heading: String, fontSize: Double) -> Double {
        max(34, Double(heading.split(separator: "\n", omittingEmptySubsequences: false).count) * fontSize * 1.3 + 12)
    }

    static func sectionHeight(_ section: String, fontSize: Double) -> Double {
        section.isEmpty ? 10 : Double(section.split(separator: "\n", omittingEmptySubsequences: false).count) * fontSize * 1.45 + 12
    }

    /// Chiều cao tối thiểu để bảng (lớp UML, ERD) hiện đủ tiêu đề và mọi ngăn.
    static func fittedHeight(_ stencil: Stencil, title: String, body: String) -> Double? {
        let style = NodeStyle.of(stencil.kind)
        guard style.table != nil, stencil != .crc else { return nil }
        let heading = (style.stereotype.map { "«\($0)»\n" } ?? "") + title
        return headerHeight(heading, fontSize: style.fontSize)
            + sections(body).reduce(0) { $0 + sectionHeight($1, fontSize: style.fontSize) } + 4
    }

    static func make(_ style: NodeStyle, stencil: Stencil?, frame f: Rect, title: String?, body: String,
                     stroke: RGBA, fontSize: Double, text: TextLook, fill: UInt32?) -> [ShapeItem] {
        var out: [ShapeItem] = []
        let ink = RGBA(hex: Palette.ink)
        /// Chữ theo định dạng của khối (đậm, nghiêng, gạch chân, màu).
        func label(_ s: String?, in r: Rect, align: ShapeItem.TextAlign = .centerLines, size: Double? = nil,
                   color: RGBA? = nil, bold: Bool? = nil, italic: Bool? = nil) -> ShapeItem {
            var item = ShapeItem(frame: r, cornerRadius: 0, fill: .clear, stroke: .clear, strokeWidth: 0, label: s,
                                 fontSize: size ?? fontSize, textColor: color ?? text.color)
            item.textAlign = align
            item.bold = bold ?? text.bold
            item.italic = italic ?? text.italic
            item.underline = text.underline
            return item
        }
        func rect(_ r: Rect, fill: RGBA, stroke s: RGBA = .clear, width: Double = 0, radius: Double = 0,
                  kind: ShapeKind = .roundedRect) -> ShapeItem {
            ShapeItem(frame: r, kind: kind, cornerRadius: radius, fill: fill, stroke: s, strokeWidth: width)
        }
        let heading = (style.stereotype.map { "«\($0)»\n" } ?? "") + (title ?? "")

        if let table = style.table {
            let headerColor = text.customColor ? text.color : RGBA(hex: table.headerText)
            let header = min(Self.headerHeight(heading, fontSize: fontSize), f.size.height)
            out.append(rect(Rect(x: f.minX, y: f.minY, width: f.size.width, height: header), fill: RGBA(hex: table.header),
                            radius: min(style.cornerRadius, header / 2)))
            // Che phần bo dưới của dải tiêu đề để thành góc vuông nối với thân.
            out.append(rect(Rect(x: f.minX, y: f.minY + header - 8, width: f.size.width, height: 8), fill: RGBA(hex: table.header)))
            out.append(label(heading, in: Rect(x: f.minX, y: f.minY, width: f.size.width, height: header), color: headerColor))
            var y = f.minY + header
            out.append(line(f.minX, y, f.size.width, stroke))
            let sections = Self.sections(body)
            if stencil == .crc {
                // Thẻ CRC: trách nhiệm bên trái, lớp cộng tác bên phải.
                let split = f.minX + f.size.width * 0.6
                out.append(rect(Rect(x: split - 0.75, y: y, width: 1.5, height: f.maxY - y), fill: stroke))
                let small = max(fontSize - 3, 9)
                out.append(label("Trách nhiệm", in: Rect(x: f.minX, y: y + 2, width: split - f.minX, height: small + 10),
                                 align: .left, size: small, color: RGBA(hex: Palette.slate), bold: true, italic: false))
                out.append(label("Cộng tác", in: Rect(x: split, y: y + 2, width: f.maxX - split, height: small + 10),
                                 align: .left, size: small, color: RGBA(hex: Palette.slate), bold: true, italic: false))
                y += small + 12
                let columns = [(f.minX, split - f.minX, sections.first ?? ""), (split, f.maxX - split, sections.dropFirst().joined(separator: "\n"))]
                for (x, w, s) in columns {
                    var t = label(s, in: Rect(x: x, y: y, width: w, height: max(f.maxY - y, 1)), align: .left, size: fontSize - 1,
                                  color: ink, bold: false, italic: false)
                    t.underline = false
                    out.append(t)
                }
            } else {
                for (k, section) in sections.enumerated() {
                    let h = Self.sectionHeight(section, fontSize: fontSize)
                    var t = label(section, in: Rect(x: f.minX, y: y, width: f.size.width, height: h), align: .left,
                                  size: fontSize - 1, color: ink, bold: false, italic: false)
                    t.underline = false
                    out.append(t)
                    y += h
                    if k < sections.count - 1, y < f.maxY { out.append(line(f.minX, y, f.size.width, stroke)) }
                }
            }
        }
        switch stencil {
        case .umlComponent?:
            var icon = rect(Rect(x: f.maxX - 30, y: f.minY + 6, width: 24, height: 24), fill: .clear)
            icon.icon = "shippingbox"
            icon.iconColor = RGBA(hex: Palette.indigo)
            out.append(icon)
        case .artifact?:
            var icon = rect(Rect(x: f.maxX - 26, y: f.minY + 6, width: 20, height: 20), fill: .clear)
            icon.icon = "doc"
            icon.iconColor = RGBA(hex: Palette.indigo)
            out.append(icon)
        case .umlPackage?:
            out.append(rect(Rect(x: f.minX, y: f.minY - 18, width: min(110, f.size.width * 0.4), height: 22),
                            fill: RGBA(hex: 0xEEF4FF), stroke: stroke, width: 1.5, radius: 3))
        case .umlNote?:
            // Góc gấp trên phải: che góc ngoài bằng màu nền, rồi vẽ tam giác gấp.
            let k = min(16, f.size.width / 4, f.size.height / 4)
            let d = k / 2.squareRoot()
            var cut = rect(Rect(x: f.maxX - k / 4 - d, y: f.minY + k / 4 - d / 2, width: 2 * d, height: d),
                           fill: RGBA(hex: 0xF8F9FC), kind: .arrow)
            cut.rotation = .pi / 4
            var fold = rect(Rect(x: f.maxX - 3 * k / 4 - d, y: f.minY + 3 * k / 4 - d / 2, width: 2 * d, height: d),
                            fill: RGBA(hex: 0xF2E3A0), stroke: stroke, width: 1, kind: .arrow)
            fold.rotation = -3 * .pi / 4
            out.append(cut)
            out.append(fold)
        case .bpmnIntermediate?:
            out.append(rect(f.insetBy(dx: 4, dy: 4), fill: .clear, stroke: RGBA(hex: 0xD9A400), width: 1.5, kind: .ellipse))
        case .umlEntityObject?, .umlBoundary?, .umlControl?:
            // Ký hiệu robustness (Jacobson): thực thể, biên, điều khiển.
            let d = min(f.size.height * 0.78, f.size.width * 0.7)
            let color = text.customColor ? text.color : RGBA(hex: Palette.indigo)
            let paper = RGBA(hex: fill ?? 0xFFFFFF)
            let cx = stencil == .umlBoundary ? f.midX + d * 0.18 : f.midX
            let circle = Rect(x: cx - d / 2, y: f.minY, width: d, height: d)
            out.append(rect(circle, fill: paper, stroke: color, width: 2, kind: .ellipse))
            switch stencil {
            case .umlEntityObject?:
                out.append(rect(Rect(x: circle.minX, y: circle.maxY + 2, width: d, height: 2), fill: color))
            case .umlBoundary?:
                let bar = circle.minX - d * 0.36
                out.append(rect(Rect(x: bar - 1, y: circle.minY + d * 0.1, width: 2, height: d * 0.8), fill: color))
                out.append(rect(Rect(x: bar, y: circle.midY - 1, width: circle.minX - bar, height: 2), fill: color))
            default:
                var head = rect(Rect(x: circle.midX - 1, y: circle.minY - 5, width: 9, height: 10), fill: color, kind: .arrow)
                head.rotation = -.pi / 2
                out.append(head)
            }
        case .lifeline?:
            let header = min(42, f.size.height)
            let box = rect(Rect(x: f.minX, y: f.minY, width: f.size.width, height: header), fill: RGBA(hex: fill ?? 0xFFFFFF),
                           stroke: stroke == .clear ? RGBA(hex: Palette.indigo) : stroke, width: 1.5, radius: 4)
            out.append(box)
            out.append(label(title, in: box.frame))
            // Đường đời nét đứt.
            var y = f.minY + header + 4
            while y < f.maxY {
                out.append(rect(Rect(x: f.midX - 0.75, y: y, width: 1.5, height: min(6, f.maxY - y)), fill: RGBA(hex: Palette.slate)))
                y += 11
            }
        case .fragment?:
            let tabWidth = min(max(Double((title ?? "").count) * fontSize * 0.62 + 26, 56), f.size.width)
            out.append(rect(Rect(x: f.minX, y: f.minY, width: tabWidth, height: 24), fill: RGBA(hex: 0xF3F6FD),
                            stroke: stroke, width: 1.5))
            out.append(label(title, in: Rect(x: f.minX, y: f.minY, width: tabWidth, height: 24)))
            if !body.isEmpty {
                out.append(label(body, in: Rect(x: f.minX + tabWidth + 4, y: f.minY, width: max(f.size.width - tabWidth - 4, 1), height: 26),
                                 align: .left, size: fontSize - 1, color: ink, bold: false, italic: true))
            }
        case .umlState?:
            let head = min(30, f.size.height)
            out.append(label(title, in: Rect(x: f.minX, y: f.minY, width: f.size.width, height: head)))
            if !body.isEmpty {
                out.append(line(f.minX, f.minY + head, f.size.width, stroke))
                var t = label(body, in: Rect(x: f.minX, y: f.minY + head, width: f.size.width, height: max(f.maxY - f.minY - head, 1)),
                              align: .left, size: fontSize - 1, color: ink, bold: false, italic: false)
                t.underline = false
                out.append(t)
            }
        case .finalState?:
            out.append(rect(f.insetBy(dx: f.size.width * 0.22, dy: f.size.height * 0.22), fill: ink, kind: .ellipse))
        case .deploymentNode?:
            // Hộp 3D: mặt trên và mặt bên phải.
            let depth = min(14, f.size.width / 6, f.size.height / 6)
            let face = RGBA(hex: fill ?? 0xF3F6FD)
            out.append(rect(Rect(x: f.minX + depth, y: f.minY - depth, width: f.size.width, height: depth), fill: face.opacity(0.9),
                            stroke: stroke, width: 1.5, kind: .parallelogram))
            out.append(rect(Rect(x: f.maxX, y: f.minY - depth / 2 , width: depth, height: f.size.height), fill: face,
                            stroke: stroke, width: 1.5))
        default:
            break
        }
        if style.behind { for i in out.indices { out[i].behindConnectors = true } }
        return out
    }

    private static func line(_ x: Double, _ y: Double, _ w: Double, _ color: RGBA) -> ShapeItem {
        ShapeItem(frame: Rect(x: x, y: y - 0.75, width: w, height: 1.5), cornerRadius: 0, fill: color, stroke: .clear, strokeWidth: 0)
    }
}
