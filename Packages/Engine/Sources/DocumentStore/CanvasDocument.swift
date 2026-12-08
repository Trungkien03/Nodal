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

    public let canvas: CanvasID
    public let folder: CanvasFolder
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
        var replayed = Set<ObjectID>()
        let log = try OpLog(directory: folder.opLog, replayFrom: position) { ops in
            state.apply(ops)
            replayed.formUnion(ops.map(\.objectID))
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
    }

    // MARK: Thay đổi

    @discardableResult
    public func perform(_ command: some Command) throws -> Transaction {
        let tx = try commit(command)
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
    public func receive(_ ops: [Operation]) throws {
        let fresh = ops.filter { $0.canvas == canvas }
        guard !fresh.isEmpty else { return }
        try log.append(fresh)
        for op in fresh { clock.observe(op.id, now: now()) }
        if state.apply(fresh) { didChange(fresh) }
    }

    private func commit(_ command: some Command) throws -> Transaction {
        var builder = OperationBuilder(canvas: canvas, clock: clock, now: now())
        var next = state
        let tx = try Transaction.perform(command, on: &next, builder: &builder)
        try log.append(tx.operations) // ghi log trước khi công bố state
        clock = builder.clock
        state = next
        didChange(tx.operations)
        return tx
    }

    private func didChange(_ ops: [Operation]) {
        dirtyObjects.formUnion(ops.map(\.objectID))
        opsSinceSnapshot += ops.count
        for continuation in observers.values { continuation.yield(state) }
        scheduleSync()
        if opsSinceSnapshot >= Self.snapshotEvery { try? writeSnapshot() }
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
}

extension Operation {
    var objectID: ObjectID {
        switch payload {
        case let .create(id, _), let .set(id, _, _): id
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
