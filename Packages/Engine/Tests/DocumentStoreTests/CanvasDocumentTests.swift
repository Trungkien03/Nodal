import Foundation
import NodalCore
import NodalCRDT
import Testing
@testable import DocumentStore

struct CanvasDocumentTests {
    let root: URL
    let canvas = CanvasID()
    let replica = ReplicaID()

    init() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "nodal tests \(UUID().uuidString)") // có khoảng trắng: bắt lỗi URL.path() mã hoá %20
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func open() throws -> CanvasDocument {
        try CanvasDocument(libraryRoot: root, canvas: canvas, replica: replica)
    }

    @Test func crcMatchesStandardCheckValue() {
        #expect(CRC32.checksum(Array("123456789".utf8)) == 0xCBF4_3926)
    }

    @Test func reopenRestoresStateFromLogOnly() async throws {
        let doc = try open()
        let node = CreateNode(frame: [0, 0, 100, 40], title: "Ý tưởng")
        try await doc.perform(node)
        try await doc.perform(SetTitle(node.id, "Ý tưởng hay"))
        try await doc.flush() // không snapshot: mở lại phải phát lại log

        let reopened = try open()
        let state = await reopened.state
        #expect(state.title(of: node.id) == "Ý tưởng hay")
        #expect(state == (await doc.state))
    }

    @Test func reopenFromSnapshotPlusNewerLog() async throws {
        let doc = try open()
        let a = CreateNode(frame: [0, 0, 1, 1], title: "A")
        try await doc.perform(a)
        try await doc.writeSnapshot()
        let b = CreateNode(frame: [0, 0, 1, 1], title: "B", parent: a.id)
        try await doc.perform(b) // chỉ nằm trong log, sau snapshot
        try await doc.flush()

        let state = await (try open()).state
        #expect(state.liveObjects == [a.id, b.id])
        #expect(state.effectiveParent(of: b.id) == a.id)
    }

    @Test func truncatedTailIsDroppedAndLogStaysWritable() async throws {
        let doc = try open()
        let a = CreateNode(frame: [0, 0, 1, 1], title: "A")
        try await doc.perform(a)
        try await doc.flush()

        // Giả lập app bị tắt giữa lúc ghi: thêm nửa bản ghi rác.
        let segment = OpLog.url(CanvasFolder(libraryRoot: root, canvas: canvas).opLog, 1)
        let handle = try FileHandle(forWritingTo: segment)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data([200, 0, 0, 0, 1, 2, 3, 4, 9, 9]))
        try handle.close()

        let reopened = try open()
        #expect(await reopened.state.liveObjects == [a.id])
        let b = CreateNode(frame: [0, 0, 1, 1], title: "B")
        try await reopened.perform(b)
        try await reopened.flush()
        #expect(await (try open()).state.liveObjects == [a.id, b.id])
    }

    @Test func undoRedoAcrossCommands() async throws {
        let doc = try open()
        let a = CreateNode(frame: [0, 0, 1, 1], title: "A")
        try await doc.perform(a)
        try await doc.perform(SetFrames([a.id: [10, 10, 1, 1]]))
        #expect(await doc.undoName == "Di chuyển")

        try await doc.undo()
        #expect(await doc.state.frame(of: a.id) == [0, 0, 1, 1])
        try await doc.undo()
        #expect(await doc.state.liveObjects.isEmpty)
        #expect(await !doc.canUndo)

        try await doc.redo()
        try await doc.redo()
        #expect(await doc.state.frame(of: a.id) == [10, 10, 1, 1])
        #expect(await !doc.canRedo)
    }

    @Test func receivingDuplicatesIsIdempotentAndAdvancesClock() async throws {
        let doc = try open()
        var remote = OperationBuilder(canvas: canvas, clock: HybridLogicalClock(replica: ReplicaID()),
                                      now: UInt64(Date().timeIntervalSince1970 * 1000) + 60_000)
        let id = ObjectID()
        remote.create(id, .sticky)
        remote.set(id, .title, .string("Từ máy khác"))
        #expect(try await doc.receive(remote.operations) == 2)
        #expect(try await doc.receive(remote.operations) == 0) // trùng: không ghi thêm vào log
        #expect(await doc.state.title(of: id) == "Từ máy khác")

        // Sửa cục bộ sau đó phải thắng dù đồng hồ máy khác chạy nhanh hơn 1 phút.
        try await doc.perform(SetTitle(id, "Sửa tại đây"))
        #expect(await doc.state.title(of: id) == "Sửa tại đây")
    }

    @Test func updatesStreamDeliversNewState() async throws {
        let doc = try open()
        var iterator = await doc.updates().makeAsyncIterator()
        #expect(await iterator.next()?.liveObjects.isEmpty == true)
        let a = CreateNode(frame: [0, 0, 1, 1], title: "A")
        try await doc.perform(a)
        #expect(await iterator.next()?.liveObjects == [a.id])
    }

    /// Ghi chú gõ từng phím: không vào ngăn undo canvas, còn nguyên sau khi mở lại (snapshot + log),
    /// gõ tiếp sau khi mở lại không trùng ID ký tự.
    @Test func noteTextSurvivesReopen() async throws {
        let doc = try open()
        let node = CreateNode(frame: [0, 0, 100, 40], title: "Ghi chú")
        try await doc.perform(node)
        let sentence = "Hôm nay chốt phương án đồng bộ ghi chú. "
        var text = ""
        for (k, ch) in (sentence + sentence).enumerated() {
            let next = text + String(ch)
            try await doc.perform(EditText(node.id, from: text, to: next), undoable: false)
            text = next
            if k == sentence.count { try await doc.writeSnapshot() }
        }
        #expect(await doc.state.text(.body, of: node.id) == text)
        #expect(await doc.undoName == node.name)
        try await doc.flush()

        let reopened = try open()
        #expect(await reopened.state.text(.body, of: node.id) == text)
        try await reopened.perform(EditText(node.id, from: text, to: "Mở lại: " + text), undoable: false)
        #expect(await reopened.state.text(.body, of: node.id) == "Mở lại: " + text)

        // Mỗi phím một bản ghi log; mã hoá nhị phân giữ bản ghi nhỏ.
        let logBytes = try FileManager.default.contentsOfDirectory(at: reopened.folder.opLog, includingPropertiesForKeys: [.fileSizeKey])
            .reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        #expect(logBytes / (text.count + 3) < 400)
    }

    /// Outbox chia lô tất định: gọi lại (kể cả sau khi mở lại) ra cùng tên; `after` chỉ lấy phần mới.
    @Test func uploadsAreStableAndIncremental() async throws {
        let doc = try open()
        for k in 0 ..< 5 { try await doc.perform(CreateNode(frame: [0, 0, 1, 1], title: "\(k)")) }
        let all = await doc.uploads(after: nil, maxOperations: 8)
        #expect(all.count == 3) // mỗi nút 4 op: 8 + 8 + 4
        #expect(all.map(\.operations.count) == [8, 8, 4])
        #expect(all.first?.id == (await doc.nextUpload(maxOperations: 8))?.id)
        try await doc.flush()
        let reopened = try open()
        #expect(await reopened.uploads(after: nil, maxOperations: 8).map(\.id) == all.map(\.id))

        try await reopened.perform(CreateNode(frame: [0, 0, 1, 1], title: "mới"))
        let fresh = await reopened.uploads(after: all.last!.through, maxOperations: 8)
        #expect(fresh.count == 1 && fresh[0].operations.count == 4)
    }

    /// Pool: hai người dùng chung một document; người cuối trả thì đóng; mở lại được.
    @Test func poolSharesAndClosesDocuments() async throws {
        let root = self.root, canvas = self.canvas, replica = self.replica
        let opens = Counter()
        let pool = DocumentPool { id in
            await opens.increment()
            return try CanvasDocument(libraryRoot: root, canvas: id, replica: replica)
        }
        async let a = pool.checkout(canvas)
        async let b = pool.checkout(canvas)
        let (da, db) = try await (a, b)
        #expect(da === db)
        #expect(await opens.value == 1)
        try await da.perform(CreateNode(frame: [0, 0, 1, 1], title: "x"))
        await pool.release(canvas)
        #expect(await pool.openCanvases == [canvas])
        await pool.release(canvas)
        #expect(await pool.openCanvases.isEmpty)

        let count = try await pool.withDocument(canvas) { await $0.state.liveObjects.count }
        #expect(count == 1)
        #expect(await opens.value == 2)
    }
}

actor Counter {
    var value = 0
    func increment() { value += 1 }
}
