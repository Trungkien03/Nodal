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
    /// Hai đầu của connector (`ObjectKind.edge`).
    public static let source = Field(rawValue: "source")
    public static let target = Field(rawValue: "target")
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
