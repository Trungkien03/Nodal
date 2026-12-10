import Foundation
import NodalCore

/// ID của op chính là dấu HLC của nó: duy nhất nhờ ReplicaID.
public typealias OpID = Timestamp

/// Tên trường của đối tượng (frame, style.fill, title, parent, orderKey, isDeleted…).
/// Dạng chuỗi để app cũ giữ nguyên được trường chưa biết (TDD §3.2).
public struct Field: RawRepresentable, Hashable, Sendable, Codable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let isDeleted = Field(rawValue: "isDeleted")
    public static let parent = Field(rawValue: "parent")
    public static let orderKey = Field(rawValue: "orderKey")
    public static let frame = Field(rawValue: "frame")
    public static let title = Field(rawValue: "title")
    /// Màu nền dạng 0xRRGGBB.
    public static let fill = Field(rawValue: "style.fill")
    /// Nội dung ghi chú (văn bản dài, CRDT Fugue).
    public static let body = Field(rawValue: "body")
    /// Mô tả Markdown của khối có phần thân riêng (lớp UML, bảng…); khối thường dùng `body` làm mô tả.
    public static let description = Field(rawValue: "description")
    /// Hai đầu của connector (`ObjectKind.edge`).
    public static let source = Field(rawValue: "source")
    public static let target = Field(rawValue: "target")
    /// Màu viền / màu nét dạng 0xRRGGBB.
    public static let stroke = Field(rawValue: "style.stroke")
    /// Độ dày viền / nét (đơn vị thế giới).
    public static let strokeWidth = Field(rawValue: "style.strokeWidth")
    public static let fontSize = Field(rawValue: "style.fontSize")
    /// Kiểu đường của connector: "orthogonal" | "straight" | "curved".
    public static let lineStyle = Field(rawValue: "style.line")
    /// Connector có mũi tên ở đầu đích không.
    public static let endArrow = Field(rawValue: "style.endArrow")
    /// Nét vẽ tay: [x0, y0, x1, y1, …] chuẩn hoá 0…1 theo frame.
    public static let points = Field(rawValue: "points")
    /// Connector có mũi tên ở đầu nguồn không.
    public static let startArrow = Field(rawValue: "style.startArrow")
    /// Kiểu nét: "solid" | "dashed" | "dotted".
    public static let dash = Field(rawValue: "style.dash")
    /// Đầu tự do của connector (không gắn khối): [x, y].
    public static let sourcePoint = Field(rawValue: "sourcePoint")
    public static let targetPoint = Field(rawValue: "targetPoint")
    /// Nhóm: các đối tượng cùng giá trị được chọn và kéo cùng nhau.
    public static let group = Field(rawValue: "group")
    /// Khoá: không kéo, đổi kích thước hay xoá được.
    public static let locked = Field(rawValue: "locked")
    /// Trang chứa đối tượng (nil = trang đầu).
    public static let page = Field(rawValue: "page")
    /// Lớp chứa đối tượng (nil = lớp mặc định của trang).
    public static let layer = Field(rawValue: "layer")
    /// Lớp: ẩn / hiện.
    public static let hidden = Field(rawValue: "hidden")
    /// Bình luận: tên người viết, thời điểm (giây từ 1970), đã giải quyết.
    public static let author = Field(rawValue: "author")
    public static let createdAt = Field(rawValue: "createdAt")
    public static let resolved = Field(rawValue: "resolved")
    /// Ký hiệu đầu connector (ghi đè `startArrow`/`endArrow`): "none" | "arrow" | "openArrow" | "triangle" |
    /// "diamond" | "filledDiamond" | "circle" | "filledCircle" | "socket" | "crowsFoot" | "one".
    public static let startMarker = Field(rawValue: "style.startMarker")
    public static let endMarker = Field(rawValue: "style.endMarker")
    /// Định dạng chữ của khối.
    public static let bold = Field(rawValue: "style.bold")
    public static let italic = Field(rawValue: "style.italic")
    public static let underline = Field(rawValue: "style.underline")
    public static let textColor = Field(rawValue: "style.textColor")
    /// Căn chữ: "center" | "left" | "right".
    public static let textAlign = Field(rawValue: "style.textAlign")
    /// Bóng đổ của khối (mặc định theo loại khối).
    public static let shadow = Field(rawValue: "style.shadow")
    /// Bo góc của khối hình chữ nhật (đơn vị thế giới).
    public static let cornerRadius = Field(rawValue: "style.cornerRadius")
}

public enum FieldValue: Sendable, Codable, Hashable {
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case object(ObjectID?)
    case data(Data)
    /// Vector số, ví dụ frame = [x, y, width, height].
    case doubles([Double])
}

/// Đơn vị duy nhất đi qua log, CloudKit và SharePlay.
public struct Operation: Sendable, Codable, Hashable {
    public let id: OpID
    public let canvas: CanvasID
    public let payload: Payload

    public init(id: OpID, canvas: CanvasID, payload: Payload) {
        self.id = id
        self.canvas = canvas
        self.payload = payload
    }

    public enum Payload: Sendable, Codable, Hashable {
        case create(ObjectID, ObjectKind)
        case set(ObjectID, Field, FieldValue)
        /// Sửa văn bản của một trường dạng văn bản (ADR-002: Fugue).
        case text(ObjectID, Field, TextOp)
        // TODO: case tagAdd / tagRemove (OR-Set).
    }
}
