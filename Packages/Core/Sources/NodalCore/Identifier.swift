import Foundation

/// ID có kiểu: `CanvasID` và `ObjectID` không thể truyền nhầm cho nhau.
public struct Identifier<Tag>: Hashable, Sendable, Codable, CustomStringConvertible {
    public let rawValue: UUID

    public init(_ rawValue: UUID = UUID()) { self.rawValue = rawValue }

    public var description: String { rawValue.uuidString }
}

public enum CanvasTag {}
public enum ObjectTag {}
public enum ReplicaTag {}

/// Một canvas trong thư viện.
public typealias CanvasID = Identifier<CanvasTag>
/// Một đối tượng trên canvas: node, edge, frame, nét mực…
public typealias ObjectID = Identifier<ObjectTag>
/// Một thiết bị/tiến trình ghi op (app, Share Extension…), dùng để phá hòa HLC.
public typealias ReplicaID = Identifier<ReplicaTag>
