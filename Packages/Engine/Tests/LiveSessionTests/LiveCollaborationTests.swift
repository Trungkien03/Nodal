import DocumentStore
import Foundation
import NodalCore
import NodalCRDT
import Testing
@testable import LiveSession

/// Mạng giả: mọi tin nhắn đến tất cả người khác ngay lập tức.
final class LoopbackHub: @unchecked Sendable {
    private let lock = NSLock()
    private var inboxes: [String: AsyncStream<(LiveMessage, String)>.Continuation] = [:]
    private var rosters: [String: AsyncStream<Set<String>>.Continuation] = [:]
    private(set) var sent: [(LiveMessage, reliable: Bool)] = []

    func transport(_ id: String) -> LoopbackTransport { LoopbackTransport(id: id, hub: self) }

    func register(_ id: String, _ c: AsyncStream<(LiveMessage, String)>.Continuation) {
        lock.withLock { inboxes[id] = c }
    }

    func registerRoster(_ id: String, _ c: AsyncStream<Set<String>>.Continuation) {
        let all = lock.withLock { rosters[id] = c; return Set(inboxes.keys).union(rosters.keys) }
        c.yield(all)
    }

    func deliver(_ message: LiveMessage, from sender: String, reliable: Bool) {
        let targets = lock.withLock {
            sent.append((message, reliable))
            return inboxes.filter { $0.key != sender }.map(\.value)
        }
        for t in targets { t.yield((message, sender)) }
    }

    func depart(_ id: String) {
        let (remaining, all) = lock.withLock {
            inboxes[id] = nil; rosters[id] = nil
            return (Array(rosters.values), Set(inboxes.keys))
        }
        for r in remaining { r.yield(all) }
    }
}

final class LoopbackTransport: LiveTransport, @unchecked Sendable {
    let localParticipant: String
    let hub: LoopbackHub
    private let stream: AsyncStream<(LiveMessage, String)>

    init(id: String, hub: LoopbackHub) {
        localParticipant = id
        self.hub = hub
        let (s, c) = AsyncStream.makeStream(of: (LiveMessage, String).self)
        stream = s
        hub.register(id, c)
    }

    func send(_ message: LiveMessage, reliable: Bool) async throws {
        hub.deliver(message, from: localParticipant, reliable: reliable)
    }

    func incoming() -> AsyncStream<(LiveMessage, String)> { stream }

    func participants() -> AsyncStream<Set<String>> {
        let (s, c) = AsyncStream.makeStream(of: Set<String>.self)
        hub.registerRoster(localParticipant, c)
        return s
    }
}

@MainActor
struct LiveCollaborationTests {
    let root = FileManager.default.temporaryDirectory.appending(path: "nodal live \(UUID().uuidString)")
    let canvas = CanvasID()

    func document(_ folder: String) throws -> CanvasDocument {
        try CanvasDocument(libraryRoot: root.appending(path: folder), canvas: canvas, replica: ReplicaID())
    }

    func collaboration(_ doc: CanvasDocument, _ transport: LoopbackTransport, name: String) async -> LiveCollaboration {
        LiveCollaboration(transport: transport, name: name, color: 0xFF0000,
                          apply: { ops in _ = try? await doc.receive(ops) },
                          history: { (try? await doc.allOperations()) ?? [] },
                          local: await doc.localOperations())
    }

    /// Chờ tới khi điều kiện đúng (tối đa 2 giây).
    func eventually(_ condition: () async -> Bool) async -> Bool {
        for _ in 0 ..< 200 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    @Test func joinerCatchesUpAndEditsFlowBothWays() async throws {
        let hub = LoopbackHub()
        let a = try document("a"), b = try document("b")
        let first = ObjectID()
        _ = try await a.perform(CreateNode(id: first, frame: [0, 0, 100, 40], title: "Có sẵn"))

        let ca = await collaboration(a, hub.transport("A"), name: "An")
        ca.start()
        let cb = await collaboration(b, hub.transport("B"), name: "Bình")
        cb.start()

        // B vào sau: nhận lịch sử của A.
        #expect(await eventually { await b.state.title(of: first) == "Có sẵn" })

        // Sửa trên B tới A, và ngược lại.
        let second = ObjectID()
        _ = try await b.perform(CreateNode(id: second, frame: [200, 0, 100, 40], title: "Từ B"))
        #expect(await eventually { await a.state.title(of: second) == "Từ B" })
        _ = try await a.perform(SetTitle(second, "Sửa bởi A"))
        #expect(await eventually { await b.state.title(of: second) == "Sửa bởi A" })
        #expect(await a.state == b.state)
        ca.stop(); cb.stop()
    }

    @Test func presenceIsThrottledUnreliableAndPrunedOnLeave() async throws {
        let hub = LoopbackHub()
        let a = try document("a"), b = try document("b")
        let ca = await collaboration(a, hub.transport("A"), name: "An")
        let cb = await collaboration(b, hub.transport("B"), name: "Bình")
        ca.start(); cb.start()

        for i in 0 ..< 50 { ca.updatePresence(x: Double(i), y: 1, page: nil, selection: []) }
        #expect(await eventually { cb.peers["A"]?.x == 49 }) // lần cuối luôn tới
        let presences = hub.sent.filter { if case .presence = $0.0 { true } else { false } }
        #expect(presences.allSatisfy { !$0.reliable })
        #expect(presences.count < 10)
        #expect(cb.peers["A"]?.name == "An")

        hub.depart("A")
        #expect(await eventually { cb.peers["A"] == nil })
        ca.stop(); cb.stop()
    }

    @Test func messagesRoundTripThroughCodable() throws {
        let op = NodalCRDT.Operation(id: OpID(wallTime: 1, counter: 0, replica: ReplicaID()), canvas: canvas, payload: .create(ObjectID(), .mindmapNode))
        let messages: [LiveMessage] = [.hello, .bye, .operations([op]), .history([op]),
                                       .presence(LivePresence(participant: "x", name: "N", color: 1, x: 2, y: 3, page: ObjectID(), selection: [ObjectID()]))]
        for m in messages {
            #expect(try JSONDecoder().decode(LiveMessage.self, from: JSONEncoder().encode(m)) == m)
        }
    }
}
