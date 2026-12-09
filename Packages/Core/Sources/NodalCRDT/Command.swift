import NodalCore

/// Gom op của một Command, mỗi op một dấu HLC mới.
public struct OperationBuilder: Sendable {
    public let canvas: CanvasID
    public private(set) var clock: HybridLogicalClock
    public private(set) var operations: [Operation] = []
    private let now: UInt64

    public init(canvas: CanvasID, clock: HybridLogicalClock, now: UInt64) {
        self.canvas = canvas
        self.clock = clock
        self.now = now
    }

    public var replica: ReplicaID { clock.replica }

    public mutating func create(_ id: ObjectID, _ kind: ObjectKind) {
        operations.append(Operation(id: clock.tick(now: now), canvas: canvas, payload: .create(id, kind)))
    }

    public mutating func set(_ id: ObjectID, _ field: Field, _ value: FieldValue) {
        operations.append(Operation(id: clock.tick(now: now), canvas: canvas, payload: .set(id, field, value)))
    }

    public mutating func text(_ id: ObjectID, _ field: Field, _ op: TextOp) {
        operations.append(Operation(id: clock.tick(now: now), canvas: canvas, payload: .text(id, field, op)))
    }
}

/// Một thao tác người dùng = một Command = một bước undo (TDD §5).
public protocol Command: Sendable {
    var name: String { get }
    func makeOperations(on state: CanvasState, into builder: inout OperationBuilder) throws
}

public struct FieldKey: Hashable, Sendable {
    public let object: ObjectID
    public let field: Field
}

/// Kết quả của một Command đã áp dụng: các op và giá trị cũ của từng trường bị đổi.
public struct Transaction: Sendable {
    public let name: String
    public let operations: [Operation]
    /// Giá trị trước khi đổi; `nil` = trường chưa từng được ghi.
    public let previous: [FieldKey: FieldValue?]
    /// Đối tượng do transaction này tạo.
    public let created: Set<ObjectID>

    /// Áp `command` lên `state`, trả về transaction đã áp dụng.
    public static func perform(_ command: some Command, on state: inout CanvasState,
                               builder: inout OperationBuilder) throws -> Transaction {
        let before = state
        let start = builder.operations.count
        try command.makeOperations(on: state, into: &builder)
        let ops = Array(builder.operations[start...])
        state.apply(ops)
        return Transaction(name: command.name, operations: ops, before: before)
    }

    init(name: String, operations: [Operation], before: CanvasState) {
        self.name = name
        self.operations = operations
        var previous: [FieldKey: FieldValue?] = [:]
        var created: Set<ObjectID> = []
        for op in operations {
            switch op.payload {
            case let .create(id, _):
                created.insert(id)
            case let .set(id, field, _):
                let key = FieldKey(object: id, field: field)
                if previous[key] == nil { previous[key] = .some(before.value(field, of: id)) }
            case .text:
                break // văn bản có undo riêng của ô soạn thảo, không vào ngăn undo của canvas
            }
        }
        self.previous = previous
        self.created = created
    }

    /// Command đưa các trường về giá trị trước transaction này (undo).
    ///
    /// Undo chọn lọc: chỉ trả lại trường mà giá trị hiện tại vẫn do chính transaction này ghi.
    /// Nếu người khác đã sửa trường đó sau, giữ thay đổi của họ (TDD §5).
    public func inverse() -> some Command { Inverse(transaction: self) }

    private struct Inverse: Command {
        let transaction: Transaction
        var name: String { transaction.name }

        func makeOperations(on state: CanvasState, into builder: inout OperationBuilder) throws {
            var lastWrite: [FieldKey: OpID] = [:]
            for op in transaction.operations {
                if case let .set(id, field, _) = op.payload { lastWrite[FieldKey(object: id, field: field)] = op.id }
            }
            for (key, old) in transaction.previous.sorted(by: { $0.key.field.rawValue < $1.key.field.rawValue }) {
                guard state.register(key.field, of: key.object)?.timestamp == lastWrite[key] else { continue }
                if let old {
                    builder.set(key.object, key.field, old)
                } else if transaction.created.contains(key.object) {
                    continue // đối tượng mới tạo: xử lý bằng isDeleted bên dưới
                } else if key.field == .isDeleted {
                    builder.set(key.object, key.field, .bool(false)) // chưa từng xoá = đang sống
                } else if key.field == .parent {
                    builder.set(key.object, key.field, .object(nil))
                }
            }
            for id in transaction.created.sorted(by: { $0.rawValue.uuidString < $1.rawValue.uuidString }) {
                builder.set(id, .isDeleted, .bool(true))
            }
        }
    }
}
