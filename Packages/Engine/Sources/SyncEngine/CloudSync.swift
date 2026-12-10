import CloudKit
import DocumentStore
import Foundation
import NodalCore
import os

/// Đồng bộ thư viện với cơ sở dữ liệu riêng của người dùng trên iCloud qua `CKSyncEngine` (TDD §6).
///
/// - Mỗi canvas một zone `Canvas-<id>`; mỗi lô op một record `OpBatch` bất biến (chỉ tác giả ghi).
/// - Gửi: outbox của từng canvas (log op sau con trỏ upload) → record. Con trỏ chỉ tiến sau khi
///   server xác nhận liền mạch (`CloudOutbox`).
/// - Nhận: record → `CanvasDocument.receive` (ghi log, fsync) trước khi lưu trạng thái engine, nên
///   app bị tắt giữa chừng thì lần sau nhận lại, CRDT bỏ qua trùng.
/// - Lịch đồng bộ, thông báo đẩy, thử lại khi lỗi mạng: do CKSyncEngine lo.
public actor CloudSync: CKSyncEngineDelegate {
    public enum Status: Sendable, Equatable {
        case off, syncing, upToDate, noAccount
        /// Đã đăng nhập nhưng iCloud tạm không dùng được (cần xác minh lại tài khoản trong Cài đặt).
        case accountNeedsAttention
        case failed(String)
    }

    private let container: CKContainer
    private let stateURL: URL
    private let replica: ReplicaID
    private let documents: DocumentPool
    /// Canvas lạ tới từ thiết bị khác: thêm vào thư viện trước khi mở.
    private let ensureCanvas: @Sendable (CanvasID) async throws -> Void
    private var engine: CKSyncEngine?
    private var outbox = CloudOutbox()
    private var zonesScheduled: Set<CanvasID> = []
    private var observers: [UUID: AsyncStream<Status>.Continuation] = [:]
    private var accountWatcher: Task<Void, Never>?
    private let log = Logger(subsystem: "com.nodal.sync", category: "CloudSync")

    public private(set) var status: Status = .off {
        didSet { if status != oldValue { for c in observers.values { c.yield(status) } } }
    }

    public init(containerIdentifier: String, stateURL: URL, replica: ReplicaID, documents: DocumentPool,
                ensureCanvas: @escaping @Sendable (CanvasID) async throws -> Void) {
        self.container = CKContainer(identifier: containerIdentifier)
        self.stateURL = stateURL
        self.replica = replica
        self.documents = documents
        self.ensureCanvas = ensureCanvas
    }

    public func statusUpdates() -> AsyncStream<Status> {
        let (stream, continuation) = AsyncStream.makeStream(of: Status.self, bufferingPolicy: .bufferingNewest(1))
        let key = UUID()
        observers[key] = continuation
        continuation.yield(status)
        continuation.onTermination = { [weak self] _ in Task { await self?.removeObserver(key) } }
        return stream
    }

    private func removeObserver(_ key: UUID) { observers[key] = nil }

    // MARK: Điều khiển

    /// Bắt đầu đồng bộ (gọi một lần khi app mở). Không có tài khoản iCloud thì chờ, không lỗi.
    public func start() async {
        guard engine == nil else { return }
        do {
            let account = try await container.accountStatus()
            log.notice("Tài khoản iCloud: \(String(describing: account), privacy: .public)")
            guard account == .available else {
                status = account == .temporarilyUnavailable ? .accountNeedsAttention : .noAccount
                watchAccount()
                return
            }
        } catch {
            log.error("Không kiểm tra được tài khoản iCloud: \(error, privacy: .public)")
            status = .failed(error.localizedDescription)
            return
        }
        let saved = try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: Data(contentsOf: stateURL))
        let configuration = CKSyncEngine.Configuration(database: container.privateCloudDatabase,
                                                       stateSerialization: saved, delegate: self)
        engine = CKSyncEngine(configuration)
        status = .syncing
        log.notice("CloudSync bắt đầu, container \(self.container.containerIdentifier ?? "?", privacy: .public), có trạng thái cũ: \(saved != nil)")
    }

    /// Tài khoản iCloud đổi (đăng nhập, xác minh xong): thử bắt đầu lại.
    private func watchAccount() {
        guard accountWatcher == nil else { return }
        accountWatcher = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .CKAccountChanged).map({ _ in () }) {
                guard let self else { return }
                await self.retryStart()
            }
        }
    }

    private func retryStart() async {
        guard engine == nil else { return }
        await start()
        guard engine != nil else { return }
        accountWatcher?.cancel()
        accountWatcher = nil
        for canvas in pendingCanvases { await scheduleUpload(canvas) }
        pendingCanvases.removeAll()
    }

    /// Canvas cần gửi khi engine chưa chạy (chưa có tài khoản): gửi ngay khi bắt đầu được.
    private var pendingCanvases: Set<CanvasID> = []

    /// Xếp hàng phần outbox mới của canvas. Gọi sau khi canvas đổi (đã gộp nhịp) và khi app mở.
    public func scheduleUpload(_ canvas: CanvasID) async {
        guard let engine else {
            pendingCanvases.insert(canvas)
            return
        }
        let after = outbox.enqueuedThrough[canvas]
        let uploads: [CanvasDocument.UploadBatch]
        do {
            uploads = try await documents.withDocument(canvas) { await $0.uploads(after: after) }
        } catch {
            log.error("Không mở được canvas \(canvas) để gửi: \(error)")
            return
        }
        guard !uploads.isEmpty else { return }
        let items = uploads.map {
            CloudOutbox.Item(batch: OpBatch(id: $0.id, canvas: canvas, replica: replica, operations: $0.operations),
                             through: $0.through)
        }
        let names = outbox.enqueue(items, canvas: canvas)
        let zone = CloudRecordCodec.zone(for: canvas)
        if zonesScheduled.insert(canvas).inserted {
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zone))])
        }
        engine.state.add(pendingRecordZoneChanges: names.map { .saveRecord(CKRecord.ID(recordName: $0, zoneID: zone)) })
        log.notice("Xếp hàng \(names.count) lô của canvas \(canvas, privacy: .public)")
        status = .syncing
    }

    /// Đồng bộ ngay (kéo để làm mới, vào nền).
    public func syncNow() async {
        guard let engine else { return }
        do {
            try await engine.fetchChanges()
            try await engine.sendChanges()
            status = .upToDate
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    // MARK: CKSyncEngineDelegate

    public func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case let .stateUpdate(update):
            saveState(update.stateSerialization)

        case let .accountChange(change):
            switch change.changeType {
            case .signIn:
                status = .syncing
            case .signOut, .switchAccounts:
                // Dữ liệu cục bộ giữ nguyên. Con trỏ upload trỏ vào tài khoản cũ: cần gửi lại toàn bộ
                // khi đăng nhập tài khoản mới (Backlog).
                outbox.reset()
                zonesScheduled.removeAll()
                try? FileManager.default.removeItem(at: stateURL)
                status = .noAccount
            @unknown default:
                break
            }

        case let .fetchedRecordZoneChanges(changes):
            log.notice("Nhận \(changes.modifications.count) record")
            await receive(changes.modifications.map(\.record))

        case let .sentRecordZoneChanges(sent):
            await handleSent(sent, engine: syncEngine)

        case let .sentDatabaseChanges(sent):
            log.notice("Đã tạo \(sent.savedZones.count) zone, lỗi \(sent.failedZoneSaves.count)")
            for failure in sent.failedZoneSaves {
                log.error("Không tạo được zone \(failure.zone.zoneID.zoneName, privacy: .public): \(failure.error, privacy: .public)")
            }

        case .didFetchChanges, .didSendChanges:
            if syncEngine.state.pendingRecordZoneChanges.isEmpty, syncEngine.state.pendingDatabaseChanges.isEmpty {
                status = .upToDate
            }

        case .willFetchChanges, .willSendChanges:
            status = .syncing

        default:
            break
        }
    }

    public func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext,
                                          syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let scope = context.options.scope
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { scope.contains($0) }
        guard !changes.isEmpty else { return nil }
        var records: [CKRecord.ID: CKRecord] = [:]
        var stale: [CKSyncEngine.PendingRecordZoneChange] = []
        for change in changes {
            guard case let .saveRecord(id) = change else { continue }
            if let batch = outbox.batch(named: id.recordName), let record = try? CloudRecordCodec.record(for: batch) {
                records[id] = record
            } else {
                // Lô của phiên trước (outbox dựng lại khi canvas được xếp hàng lại): bỏ.
                stale.append(change)
            }
        }
        if !stale.isEmpty { syncEngine.state.remove(pendingRecordZoneChanges: stale) }
        let ready = records
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes.filter { !stale.contains($0) }) { ready[$0] }
    }

    // MARK: Nhận / xác nhận

    private func receive(_ records: [CKRecord]) async {
        var byCanvas: [CanvasID: [OpBatch]] = [:]
        for record in records where record.recordType == CloudRecordCodec.recordType {
            do {
                let batch = try CloudRecordCodec.batch(from: record)
                guard batch.replica != replica else { continue } // lô của chính mình
                byCanvas[batch.canvas, default: []].append(batch)
            } catch {
                log.error("Bỏ record hỏng \(record.recordID.recordName): \(error)")
            }
        }
        for (canvas, batches) in byCanvas {
            do {
                try await ensureCanvas(canvas)
                try await documents.withDocument(canvas) { document in
                    for batch in batches { try await document.receive(batch.operations) }
                    try await document.flush() // op phải nằm trên đĩa trước khi engine lưu "đã nhận"
                }
            } catch {
                log.error("Không ghi được op vào canvas \(canvas): \(error)")
                status = .failed("Không ghi được thay đổi từ iCloud")
            }
        }
    }

    private func handleSent(_ sent: CKSyncEngine.Event.SentRecordZoneChanges, engine: CKSyncEngine) async {
        var acknowledged = sent.savedRecords.map(\.recordID.recordName)
        log.notice("Đã gửi \(sent.savedRecords.count) lô, lỗi \(sent.failedRecordSaves.count)")
        for failure in sent.failedRecordSaves {
            let id = failure.record.recordID
            switch failure.error.code {
            case .serverRecordChanged:
                acknowledged.append(id.recordName) // lô bất biến, đã có trên server = đã lưu
            case .zoneNotFound:
                engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: id.zoneID))])
                engine.state.add(pendingRecordZoneChanges: [.saveRecord(id)])
            case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable, .notAuthenticated,
                 .operationCancelled, .requestRateLimited:
                break // CKSyncEngine tự thử lại
            default:
                log.error("Gửi lô \(id.recordName, privacy: .public) lỗi: \(failure.error, privacy: .public)")
                status = .failed(failure.error.localizedDescription)
            }
        }
        for name in acknowledged {
            guard let (canvas, through) = outbox.acknowledge(name) else { continue }
            do {
                try await documents.withDocument(canvas) { try await $0.confirmUpload(through: through) }
            } catch {
                log.error("Không lưu được con trỏ upload của \(canvas): \(error)")
            }
        }
    }

    private func saveState(_ state: CKSyncEngine.State.Serialization) {
        do {
            try JSONEncoder().encode(state).write(to: stateURL, options: .atomic)
        } catch {
            log.error("Không lưu được trạng thái CKSyncEngine: \(error)")
        }
    }
}
