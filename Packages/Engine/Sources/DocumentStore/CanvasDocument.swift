import Foundation
import NodalCore
import NodalCRDT

/// Một canvas đang mở: giữ `CanvasState`, log, snapshot, undo/redo (TDD §2.4, §5).
///
/// Mọi thay đổi đi qua `perform` (cục bộ) hoặc `receive` (từ CloudKit/SharePlay); cả hai đều
/// ghi op vào log trước, rồi phát state mới cho UI qua `updates()`.
public actor CanvasDocument {
    public static let snapshotEvery = 500
    public static let syncInterval: Duration = .seconds(1)

    public nonisolated let canvas: CanvasID
    public nonisolated let folder: CanvasFolder
    public private(set) var state: CanvasState

    private var clock: HybridLogicalClock
    private let log: OpLog
    private let snapshots: SnapshotStore
    private let now: @Sendable () -> UInt64
    private var undoStack: [Transaction] = []
    private var redoStack: [Transaction] = []
    private var dirtyObjects: Set<ObjectID> = []
    private var opsSinceSnapshot = 0
    private var syncTask: Task<Void, Never>?
    private var observers: [UUID: AsyncStream<CanvasState>.Continuation] = [:]
    private var localObservers: [UUID: AsyncStream<[Operation]>.Continuation] = [:]

    // Đồng bộ: log chính là outbox. Op của replica này nằm sau `uploadCursor` là op chưa được
    // server xác nhận; mở lại sau khi app bị tắt vẫn dựng lại được danh sách này từ log.
    private struct PendingRecord {
        var operations: [Operation]
        var end: LogPosition
    }
    private var uploadCursor: LogPosition
    private var pending: [PendingRecord] = []
    public nonisolated let replica: ReplicaID

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    public var undoName: String? { undoStack.last?.name }
    public var redoName: String? { redoStack.last?.name }

    /// Mở (hoặc tạo) canvas: đọc snapshot rồi phát lại phần log sau snapshot.
    public init(libraryRoot: URL, canvas: CanvasID, replica: ReplicaID,
                now: @escaping @Sendable () -> UInt64 = { UInt64(Date().timeIntervalSince1970 * 1000) }) throws {
        let folder = CanvasFolder(libraryRoot: libraryRoot, canvas: canvas)
        try FileManager.default.createDirectory(at: folder.root, withIntermediateDirectories: true)
        try Manifest.writeIfMissing(folder: folder, canvas: canvas)

        let snapshots = try SnapshotStore(url: folder.snapshot)
        var (state, position) = try snapshots.load(canvas: canvas)
        let uploadCursor = try snapshots.metaValue(Self.uploadCursorKey)
            .flatMap { try? JSONDecoder().decode(LogPosition.self, from: $0) } ?? .start
        var replayed = Set<ObjectID>()
        var pending: [PendingRecord] = []
        // Đọc từ vị trí sớm hơn giữa snapshot và con trỏ upload. Áp lại op đã có trong snapshot
        // là vô hại (lũy đẳng).
        let log = try OpLog(directory: folder.opLog, replayFrom: min(position, uploadCursor)) { ops, end in
            if end > position, state.apply(ops) { replayed.formUnion(ops.map(\.objectID)) }
            if end > uploadCursor {
                let mine = ops.filter { $0.id.replica == replica }
                if !mine.isEmpty { pending.append(PendingRecord(operations: mine, end: end)) }
            }
        }

        var clock = HybridLogicalClock(replica: replica)
        if let latest = state.latestTimestamp { clock.observe(latest, now: now()) }

        self.canvas = canvas
        self.folder = folder
        self.state = state
        self.clock = clock
        self.log = log
        self.snapshots = snapshots
        self.now = now
        self.dirtyObjects = replayed
        self.opsSinceSnapshot = replayed.isEmpty ? 0 : 1
        self.uploadCursor = uploadCursor
        self.pending = pending
        self.replica = replica
    }

    // MARK: Thay đổi

    /// - undoable: `false` cho thay đổi có undo riêng (gõ chữ trong ô soạn thảo dùng undo của
    ///   hệ thống) — không vào ngăn undo của canvas và không xoá ngăn redo.
    @discardableResult
    public func perform(_ command: some Command, undoable: Bool = true) throws -> Transaction {
        let tx = try commit(command)
        guard undoable, !tx.operations.isEmpty else { return tx }
        undoStack.append(tx)
        redoStack.removeAll()
        return tx
    }

    @discardableResult
    public func undo() throws -> Transaction? {
        guard let tx = undoStack.popLast() else { return nil }
        let inverse = try commit(tx.inverse())
        redoStack.append(inverse)
        return inverse
    }

    @discardableResult
    public func redo() throws -> Transaction? {
        guard let tx = redoStack.popLast() else { return nil }
        let again = try commit(tx.inverse())
        undoStack.append(again)
        return again
    }

    /// Op từ máy khác. Lũy đẳng: nhận trùng không sao.
    ///
    /// Chỉ ghi vào log op làm state đổi. Op không làm đổi gì đã bị một op khác trong log/snapshot
    /// lấn át (cùng op, hoặc ghi mới hơn), nên phát lại log mà thiếu nó vẫn ra đúng state.
    /// Trả về số op mới.
    @discardableResult
    public func receive(_ ops: [Operation]) throws -> Int {
        var next = state
        var fresh: [Operation] = []
        for op in ops where op.canvas == canvas {
            clock.observe(op.id, now: now())
            if next.apply(op) { fresh.append(op) }
        }
        guard !fresh.isEmpty else { return 0 }
        try log.append(fresh) // ghi log trước khi công bố state
        state = next
        didChange(fresh)
        return fresh.count
    }

    private func commit(_ command: some Command) throws -> Transaction {
        var builder = OperationBuilder(canvas: canvas, clock: clock, now: now())
        var next = state
        let tx = try Transaction.perform(command, on: &next, builder: &builder)
        let end = try log.append(tx.operations) // ghi log trước khi công bố state
        if !tx.operations.isEmpty { pending.append(PendingRecord(operations: tx.operations, end: end)) }
        clock = builder.clock
        state = next
        didChange(tx.operations)
        if !tx.operations.isEmpty { for c in localObservers.values { c.yield(tx.operations) } }
        return tx
    }

    private func didChange(_ ops: [Operation]) {
        dirtyObjects.formUnion(ops.map(\.objectID))
        opsSinceSnapshot += ops.count
        for continuation in observers.values { continuation.yield(state) }
        scheduleSync()
        if opsSinceSnapshot >= Self.snapshotEvery { try? writeSnapshot() }
    }

    // MARK: Đồng bộ (outbox)

    static let uploadCursorKey = "uploadCursor"
    static let serverTokenKey = "serverToken"

    /// Lô op cục bộ chưa được server xác nhận.
    public struct UploadBatch: Sendable {
        /// Tên tất định: thử lại sau khi app bị tắt tạo cùng tên, server coi là trùng.
        public var id: String
        public var operations: [Operation]
        public var through: LogPosition
    }

    public var pendingOperationCount: Int { pending.reduce(0) { $0 + $1.operations.count } }

    /// Lô tiếp theo cần gửi: các bản ghi đầu outbox, tối đa `maxOperations` op (ít nhất một bản ghi).
    public func nextUpload(maxOperations: Int = 400) -> UploadBatch? {
        guard let first = pending.first else { return nil }
        var ops: [Operation] = [], through = first.end
        for record in pending {
            if !ops.isEmpty, ops.count + record.operations.count > maxOperations { break }
            ops += record.operations
            through = record.end
        }
        return UploadBatch(id: batchID(first.end, through), operations: ops, through: through)
    }

    /// Toàn bộ outbox sau vị trí `after` (nil = từ đầu), chia lô như `nextUpload`. Tên lô tất định
    /// theo vị trí log nên gọi lại sau khi app khởi động lại ra cùng tên. Lô cuối có thể còn lớn
    /// thêm khi có op mới: người gọi nhớ vị trí đã xếp hàng và lần sau chỉ hỏi phần sau đó.
    public func uploads(after position: LogPosition?, maxOperations: Int = 400) -> [UploadBatch] {
        var out: [UploadBatch] = []
        var ops: [Operation] = [], first: LogPosition?, through = LogPosition.start
        for record in pending where position.map({ record.end > $0 }) ?? true {
            if !ops.isEmpty, ops.count + record.operations.count > maxOperations, let f = first {
                out.append(UploadBatch(id: batchID(f, through), operations: ops, through: through))
                ops = []; first = nil
            }
            if first == nil { first = record.end }
            ops += record.operations
            through = record.end
        }
        if let f = first { out.append(UploadBatch(id: batchID(f, through), operations: ops, through: through)) }
        return out
    }

    private func batchID(_ first: LogPosition, _ through: LogPosition) -> String {
        "\(replica)-\(first.segment).\(first.offset)-\(through.segment).\(through.offset)"
    }

    /// Server đã lưu mọi op tới `through`: bỏ khỏi outbox và ghi con trỏ xuống đĩa.
    public func confirmUpload(through position: LogPosition) throws {
        guard position > uploadCursor else { return }
        try log.sync() // con trỏ không được đi trước dữ liệu trên đĩa
        try snapshots.setMetaValue(Self.uploadCursorKey, try JSONEncoder().encode(position))
        uploadCursor = position
        pending.removeAll { $0.end <= position }
    }

    /// Token "đã nhận tới đâu" của server cho canvas này.
    public func serverToken() throws -> Data? {
        try snapshots.metaValue(Self.serverTokenKey)
    }

    /// Lưu token sau khi op đã nhận được ghi vào log (nhận lại khi mất token là vô hại).
    public func saveServerToken(_ token: Data?) throws {
        try log.sync()
        try snapshots.setMetaValue(Self.serverTokenKey, token)
    }

    // MARK: Lưu

    /// fsync log. Tự chạy tối đa 1 giây sau thay đổi; gọi trực tiếp khi app vào nền.
    public func flush() throws {
        syncTask?.cancel()
        syncTask = nil
        try log.sync()
    }

    public func writeSnapshot() throws {
        try log.sync()
        guard opsSinceSnapshot > 0 else { return }
        try snapshots.save(state, objects: dirtyObjects, position: log.end)
        dirtyObjects.removeAll()
        opsSinceSnapshot = 0
    }

    public func close() throws {
        try writeSnapshot()
        try log.close()
        for continuation in observers.values { continuation.finish() }
        observers.removeAll()
        for continuation in localObservers.values { continuation.finish() }
        localObservers.removeAll()
    }

    private func scheduleSync() {
        guard syncTask == nil else { return }
        syncTask = Task { [weak self] in
            try? await Task.sleep(for: Self.syncInterval)
            await self?.syncFromTimer()
        }
    }

    private func syncFromTimer() {
        syncTask = nil
        try? log.sync()
    }

    // MARK: Theo dõi

    /// Luồng state mới sau mỗi thay đổi, bắt đầu bằng state hiện tại.
    public func updates() -> AsyncStream<CanvasState> {
        let (stream, continuation) = AsyncStream.makeStream(of: CanvasState.self, bufferingPolicy: .bufferingNewest(1))
        let key = UUID()
        observers[key] = continuation
        continuation.yield(state)
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeObserver(key) }
        }
        return stream
    }

    private func removeObserver(_ key: UUID) { observers[key] = nil }

    /// Op do máy này tạo (perform/undo/redo), theo thứ tự, để phát trực tiếp cho người cùng sửa (SharePlay).
    /// Op nhận qua `receive` không có trong luồng này.
    public func localOperations() -> AsyncStream<[Operation]> {
        let (stream, continuation) = AsyncStream.makeStream(of: [Operation].self)
        let key = UUID()
        localObservers[key] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeLocalObserver(key) }
        }
        return stream
    }

    private func removeLocalObserver(_ key: UUID) { localObservers[key] = nil }

    /// Toàn bộ lịch sử op (log), để người mới vào phiên dựng lại đúng state.
    public func allOperations() throws -> [Operation] {
        try log.allOperations()
    }
}

extension Operation {
    var objectID: ObjectID {
        switch payload {
        case let .create(id, _), let .set(id, _, _), let .text(id, _, _): id
        }
    }
}

struct Manifest: Codable {
    var formatVersion: Int
    var canvasID: CanvasID
    var createdWith: String

    static func writeIfMissing(folder: CanvasFolder, canvas: CanvasID) throws {
        guard !FileManager.default.fileExists(atPath: folder.manifest.path(percentEncoded: false)) else { return }
        let manifest = Manifest(formatVersion: CanvasFolder.currentFormatVersion, canvasID: canvas,
                                createdWith: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(manifest).write(to: folder.manifest, options: .atomic)
    }
}
