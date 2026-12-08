import Foundation
import NodalCore

/// Server giả trong bộ nhớ, có thể chèn lỗi giống mạng thật: lưu thất bại, lưu được nhưng mất
/// phản hồi, kéo thất bại, trả trùng, trả sai thứ tự, chia trang. Dùng cho test và chế độ demo.
public actor InMemorySyncServer: SyncServer {
    public struct Faults: Sendable {
        public var saveFailure = 0.0
        public var lostAcknowledgement = 0.0
        public var fetchFailure = 0.0
        public var duplicateDelivery = 0.0
        public var shuffle = false
        public var pageSize = 1_000

        public init() {}
        public static let none = Faults()
    }

    private var batches: [CanvasID: [OpBatch]] = [:]
    private var ids: Set<String> = []
    private var faults: Faults
    private var rng: SplitMix

    public init(faults: Faults = .none, seed: UInt64 = 1) {
        self.faults = faults
        self.rng = SplitMix(state: seed)
    }

    public func setFaults(_ faults: Faults) { self.faults = faults }
    public var storedBatchCount: Int { ids.count }

    public func save(_ batch: OpBatch) async throws {
        if roll(faults.saveFailure) { throw SyncError("save: mạng lỗi") }
        if ids.insert(batch.id).inserted { batches[batch.canvas, default: []].append(batch) }
        if roll(faults.lostAcknowledgement) { throw SyncError("save: mất phản hồi") }
    }

    public func fetchChanges(canvas: CanvasID, since token: Data?) async throws -> ServerChanges {
        if roll(faults.fetchFailure) { throw SyncError("fetch: mạng lỗi") }
        let all = batches[canvas] ?? []
        let start = min(token.flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0, all.count)
        let end = min(start + faults.pageSize, all.count)
        var page = Array(all[start ..< end])
        if !all.isEmpty, roll(faults.duplicateDelivery) { page.append(all[Int(rng.next() % UInt64(end > 0 ? end : 1))]) }
        if faults.shuffle { page.shuffle(using: &rng) }
        return ServerChanges(batches: page, token: Data(String(end).utf8), moreComing: end < all.count)
    }

    private func roll(_ probability: Double) -> Bool {
        probability > 0 && Double(rng.next() % 1_000_000) / 1_000_000 < probability
    }
}

struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
