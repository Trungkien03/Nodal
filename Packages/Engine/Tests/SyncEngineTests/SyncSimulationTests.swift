import DocumentStore
import Foundation
import NodalCore
import NodalCRDT
import Testing
@testable import SyncEngine

/// Spike S2 (TDD §11.1): đồng bộ qua OpBatch có hội tụ đúng khi offline dài, thứ tự đổi, gửi trùng?
///
/// Mỗi kịch bản: 3 máy sửa ngẫu nhiên một canvas, đồng bộ qua server có lỗi (lưu thất bại, mất phản
/// hồi, kéo thất bại, trả trùng, sai thứ tự, chia trang), máy offline/online, app bị tắt đột ngột
/// (bỏ actor không đóng, mở lại từ đĩa). Cuối cùng hết lỗi, đồng bộ đủ: mọi máy phải cùng state,
/// outbox rỗng, không mất op nào.
///
/// Số kịch bản: biến môi trường NODAL_SYNC_SCENARIOS (mặc định 200; tiêu chí spike là 1.000).
struct SyncSimulationTests {
    static let scenarioCount = ProcessInfo.processInfo.environment["NODAL_SYNC_SCENARIOS"].flatMap(Int.init) ?? 200

    final class Device {
        let root: URL, canvas: CanvasID, replica = ReplicaID(), server: any SyncServer
        var document: CanvasDocument
        var sync: CanvasSync
        var online = true

        init(root: URL, canvas: CanvasID, server: any SyncServer) throws {
            self.root = root; self.canvas = canvas; self.server = server
            document = try CanvasDocument(libraryRoot: root, canvas: canvas, replica: replica)
            sync = CanvasSync(document: document, server: server, maxOperationsPerBatch: 7)
        }

        /// App bị tắt: không close, không snapshot; mở lại từ log + snapshot trên đĩa.
        func crash() throws {
            document = try CanvasDocument(libraryRoot: root, canvas: canvas, replica: replica)
            sync = CanvasSync(document: document, server: server, maxOperationsPerBatch: 7)
        }
    }

    /// Trả về ID nút vừa tạo (nếu có) để kiểm tra không mất op.
    @discardableResult
    static func randomEdit(_ doc: CanvasDocument, rng: inout SplitMix) async -> ObjectID? {
        let state = await doc.state
        let live = state.liveObjects
        let pick = { (rng: inout SplitMix) in live.randomElement(using: &rng) }
        let command: any Command
        switch Int(rng.next() % 6) {
        case 0, 1:
            command = CreateNode(frame: [Double(rng.next() % 500), 0, 100, 40], title: "n\(rng.next() % 1000)",
                                 parent: Bool.random(using: &rng) ? pick(&rng) : nil)
        case 2: guard let id = pick(&rng) else { return nil }; command = SetTitle(id, "t\(rng.next() % 1000)")
        case 3: guard let id = pick(&rng) else { return nil }; command = SetFrames([id: [Double(rng.next() % 900), 5, 100, 40]])
        case 4: guard let id = pick(&rng) else { return nil }; command = DeleteObjects([id])
        default: guard let id = pick(&rng) else { return nil }; command = Reparent(id, to: pick(&rng))
        }
        // Reparent tạo chu trình cục bộ bị từ chối: bình thường.
        guard (try? await doc.perform(command)) != nil else { return nil }
        if Int(rng.next() % 5) == 0 { _ = try? await doc.undo() }
        return (command as? CreateNode)?.id
    }

    @Test(arguments: 0 ..< scenarioCount)
    func devicesConvergeThroughFaultyServer(seed: Int) async throws {
        var rng = SplitMix(state: UInt64(seed) &* 7919 &+ 1)
        var faults = InMemorySyncServer.Faults()
        faults.saveFailure = 0.15
        faults.lostAcknowledgement = 0.15
        faults.fetchFailure = 0.15
        faults.duplicateDelivery = 0.3
        faults.shuffle = true
        faults.pageSize = Int(rng.next() % 4) + 1
        let server = InMemorySyncServer(faults: faults, seed: UInt64(seed))
        let base = FileManager.default.temporaryDirectory.appending(path: "nodal sync \(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let canvas = CanvasID()
        let devices = try (0 ..< 3).map { try Device(root: base.appending(path: "d\($0)"), canvas: canvas, server: server) }

        var created = Set<ObjectID>()
        for _ in 0 ..< 40 {
            let d = devices[Int(rng.next() % 3)]
            switch rng.next() % 100 {
            case 0 ..< 45: if let id = await Self.randomEdit(d.document, rng: &rng) { created.insert(id) }
            case 45 ..< 65: if d.online { _ = try? await d.sync.push() }
            case 65 ..< 85: if d.online { _ = try? await d.sync.pull() }
            case 85 ..< 92: d.online.toggle() // offline dài: tiếp tục sửa, không đồng bộ
            default: try d.crash()
            }
        }

        // Hết lỗi, mọi máy online: đồng bộ đến khi yên.
        await server.setFaults(.none)
        for _ in 0 ..< 2 {
            for d in devices { try await d.sync.push() }
            for d in devices { try await d.sync.pull() }
        }

        let reference = await devices[0].document.state
        // Mọi nút đã tạo ở bất kỳ máy nào đều phải có mặt sau đồng bộ (không mất op).
        #expect(created.isSubset(of: Set(reference.objects.keys)))
        for d in devices {
            #expect(await d.document.state == reference)
            #expect(await d.document.pendingOperationCount == 0)
        }
        // Mở lại từ đĩa vẫn đúng state đã hội tụ.
        try devices[1].crash()
        #expect(await devices[1].document.state == reference)
        for id in reference.liveObjects { #expect(!reference.isAncestor(id, of: id)) }
    }

    @Test func outboxSurvivesCrashAndLostAcknowledgement() async throws {
        var faults = InMemorySyncServer.Faults()
        faults.lostAcknowledgement = 1 // server lưu nhưng máy không biết
        let server = InMemorySyncServer(faults: faults)
        let root = FileManager.default.temporaryDirectory.appending(path: "nodal outbox \(UUID().uuidString)")
        let device = try Device(root: root, canvas: CanvasID(), server: server)

        for i in 0 ..< 10 { try await device.document.perform(CreateNode(frame: [0, 0, 1, 1], title: "\(i)")) }
        #expect(await device.document.pendingOperationCount == 40)
        await #expect(throws: SyncError.self) { try await device.sync.push() }

        try device.crash() // outbox dựng lại từ log
        #expect(await device.document.pendingOperationCount == 40)

        await server.setFaults(.none)
        try await device.sync.push()
        #expect(await device.document.pendingOperationCount == 0)
        // Lô gửi lại cùng tên nên server không lưu trùng lô đầu.
        // 10 transaction × 4 op, tối đa 7 op/lô → mỗi lô một transaction → 10 lô. Lô đầu đã được lưu
        // trước khi "mất phản hồi"; gửi lại cùng tên nên server không lưu thêm bản thứ hai.
        #expect(await server.storedBatchCount == 10)
    }
}
