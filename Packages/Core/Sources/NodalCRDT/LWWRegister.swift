/// Thanh ghi last-writer-wins: HLC lớn hơn thắng. Hợp nhất giao hoán, kết hợp, lũy đẳng.
public struct LWWRegister<Value: Sendable>: Sendable {
    public private(set) var value: Value
    public private(set) var timestamp: Timestamp

    public init(_ value: Value, at timestamp: Timestamp) {
        self.value = value
        self.timestamp = timestamp
    }

    /// Ghi nếu `timestamp` mới hơn. Trả về `true` khi giá trị thay đổi.
    @discardableResult
    public mutating func set(_ newValue: Value, at newTimestamp: Timestamp) -> Bool {
        guard newTimestamp > timestamp else { return false }
        value = newValue
        timestamp = newTimestamp
        return true
    }

    public mutating func merge(_ other: LWWRegister) {
        set(other.value, at: other.timestamp)
    }
}

extension LWWRegister: Equatable where Value: Equatable {}
extension LWWRegister: Codable where Value: Codable {}
