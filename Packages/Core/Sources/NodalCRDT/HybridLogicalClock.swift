import NodalCore

/// Dấu thời gian HLC. Thứ tự toàn phần: thời gian vật lý → bộ đếm → ReplicaID.
public struct Timestamp: Sendable, Codable, Hashable, Comparable {
    public let wallTime: UInt64   // mili giây từ epoch
    public let counter: UInt32
    public let replica: ReplicaID

    public init(wallTime: UInt64, counter: UInt32, replica: ReplicaID) {
        self.wallTime = wallTime
        self.counter = counter
        self.replica = replica
    }

    public static func < (lhs: Timestamp, rhs: Timestamp) -> Bool {
        if lhs.wallTime != rhs.wallTime { return lhs.wallTime < rhs.wallTime }
        if lhs.counter != rhs.counter { return lhs.counter < rhs.counter }
        return lhs.replica.rawValue.uuidString < rhs.replica.rawValue.uuidString
    }
}

/// Đồng hồ HLC của một replica. Không phải Sendable-shared: mỗi DocumentActor giữ một bản.
public struct HybridLogicalClock: Sendable {
    public let replica: ReplicaID
    public private(set) var last: Timestamp

    public init(replica: ReplicaID) {
        self.replica = replica
        self.last = Timestamp(wallTime: 0, counter: 0, replica: replica)
    }

    /// Sinh dấu thời gian cho một op cục bộ.
    public mutating func tick(now wall: UInt64) -> Timestamp {
        last = if wall > last.wallTime {
            Timestamp(wallTime: wall, counter: 0, replica: replica)
        } else {
            Timestamp(wallTime: last.wallTime, counter: last.counter + 1, replica: replica)
        }
        return last
    }

    /// Cập nhật khi nhận op từ replica khác, để op cục bộ tiếp theo luôn lớn hơn.
    public mutating func observe(_ remote: Timestamp, now wall: UInt64) {
        let maxWall = max(wall, last.wallTime, remote.wallTime)
        let counter: UInt32 = switch (maxWall == last.wallTime, maxWall == remote.wallTime) {
        case (true, true): max(last.counter, remote.counter) + 1
        case (true, false): last.counter + 1
        case (false, true): remote.counter + 1
        case (false, false): 0
        }
        last = Timestamp(wallTime: maxWall, counter: counter, replica: replica)
    }
}
